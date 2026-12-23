import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'export_html.dart';
import 'pocket/client.dart';
import 'pocket/link.dart';
import 'pocket/protocol.dart';
import 'pocket/wifi_join.dart';
import 'speech/chat.dart';
import 'speech/model_store.dart';
import 'speech/summariser.dart';
import 'speech/transcriber.dart';
import 'speech/transcript.dart';
import 'store.dart';

enum Connection { off, searching, connecting, on }

/// One row in the list: a recording, where it is, and what is happening to it.
class Item {
  Item(this.recording);
  Recording recording;
  bool onPocket = false;
  bool saved = false;
  Transcript? transcript;

  /// The saved chats about this recording, once they have been read.
  List<Chat>? chats;

  /// Set while the recording is queued, downloading or being transcribed.
  String? activity;
  double? progress;
  String? error;

  bool get busy => activity != null;
}

class AppState extends ChangeNotifier {
  AppState(
    this.store, {
    this.findPocket,
    this.openLink,
    this.wifiJoiner,
    this.wifiMinSeconds = 15 * 60,
    this.builtInModels,
    ModelStore? modelStore,
    this.modelListUrl,
    this.unmetered,
    this.modelsInBackground = true,
    this.builtInSummaryModel,
    ModelStore? summaryStore,
    this.summaryListUrl,
    this.summariser,
    this.openChatModel,
    this.keepAwake,
  }) : summaryStore =
           summaryStore ??
           ModelStore.summary(
             Directory(
               '${store.root.path}${Platform.pathSeparator}summary-model',
             ),
           ),
       modelStore =
           modelStore ??
           ModelStore(
             Directory('${store.root.path}${Platform.pathSeparator}models'),
           ) {
    _rebuild();
  }

  final Store store;

  /// Replaceable for tests; default to Bluetooth.
  final Future<FoundPocket?> Function(String? preferredId)? findPocket;
  final Future<PocketLink> Function(String id)? openLink;
  final Future<WifiJoiner?> Function()? wifiJoiner;

  /// The model set this build of the app was made with; used when no newer
  /// list can be fetched. Null in tests that do not transcribe.
  final ModelSet? builtInModels;
  final ModelStore modelStore;
  final Uri? modelListUrl;

  /// The same for the optional model that writes summaries.
  final ModelSet? builtInSummaryModel;
  final ModelStore summaryStore;
  final Uri? summaryListUrl;

  /// Replaceable for tests; defaults to the model on this device.
  final Future<String> Function(
    String modelPath,
    String text, {
    void Function(double fraction)? onProgress,
  })?
  summariser;
  final Future<ChatModel> Function(String modelPath, int context)?
  openChatModel;

  /// Tells the phone whether there is work it must not suspend, and what
  /// to call it. Replaceable for tests; defaults to the Android service.
  final void Function(bool on, String? what)? keepAwake;

  /// False in tests, which download from a local server on this thread.
  final bool modelsInBackground;

  /// Whether the phone is on a connection without a data allowance (Wi-Fi,
  /// usually). Replaceable for tests.
  final Future<bool> Function()? unmetered;

  /// Recordings at least this long go over Wi-Fi. Joining the Pocket's
  /// network takes 15 to 60 seconds, so Bluetooth wins for short ones.
  final int wifiMinSeconds;

  /// Whether this device has a way to join the Pocket's Wi-Fi at all.
  static bool get wifiPossible => Platform.isAndroid;

  /// Set after a failed Wi-Fi transfer, so one failure does not cost a long
  /// wait on every recording that follows. Cleared when the app restarts.
  bool _wifiGaveUp = false;

  Connection connection = Connection.off;
  PocketStatus? status;
  PocketClient? _client;
  List<Recording>? _onPocket;
  final Map<String, Item> _items = {};
  List<Item> items = [];
  Future<void> _work = Future.value();

  /// One-off messages for the UI to show and clear.
  final List<String> notices = [];

  Settings get settings => store.settings;
  bool get isSetUp => settings.sessionKey != null;
  bool get isConnected => connection == Connection.on;

  /// Whether the Pocket has said it is recording right now.
  bool get pocketRecording => _client?.recordingName != null;

  /// Tries to start a recording on the Pocket from here.
  Future<void> startRecording() async {
    final client = _client;
    if (client == null) return;
    try {
      if (!await client.startRecording()) {
        _notice('The Pocket did not start recording. Use its button instead.');
      }
    } catch (error) {
      _notice('$error');
    }
  }

  /// Tries to stop the Pocket's recording from here.
  Future<void> stopRecording() async {
    final client = _client;
    if (client == null) return;
    try {
      if (await client.stopRecording()) {
        await refresh();
      } else {
        _notice(
          'The Pocket is still recording. Stop it with its button and '
          'watch this card change.',
        );
      }
    } catch (error) {
      _notice('$error');
    }
  }

  /// What the home-screen widget's Record and Stop buttons do: connect to
  /// the Pocket if that has not been done, then start or stop a recording
  /// and say how it went.
  Future<void> fromWidget({required bool start}) async {
    if (!isSetUp) {
      _notice('Set up your Pocket first.');
      return;
    }
    while (connection == Connection.searching ||
        connection == Connection.connecting) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    if (!isConnected && !await connect()) return;
    final before = notices.length;
    if (start) {
      await startRecording();
    } else {
      await stopRecording();
    }
    // Either of them has said so itself if it did not work.
    if (notices.length == before) {
      _notice(
        start
            ? 'The Pocket is recording.'
            : 'The Pocket has stopped recording.',
      );
    }
  }

  /// Whether [item] is the recording the Pocket is making right now. It
  /// cannot be fetched or deleted until the recording stops.
  bool beingRecorded(Item item) {
    final name = _client?.recordingName;
    if (name == null || !item.onPocket || item.saved) return false;
    if (name.isNotEmpty) return item.recording.name == name;
    // Recording, but the Pocket has not said which: it is the newest.
    return items.where((i) => i.onPocket).firstOrNull == item;
  }

  /// Whether the phone's Bluetooth is switched off, as far as is known.
  bool bluetoothOff = false;

  /// Follows the phone's Bluetooth switch, so the app can say when it is off.
  void watchBluetooth(Stream<bool> switchedOff) {
    switchedOff.listen((off) {
      if (off == bluetoothOff) return;
      bluetoothOff = off;
      notifyListeners();
    }, onError: (_) {});
  }

  void _notice(String message) {
    notices.add(message);
    notifyListeners();
  }

  // ── The list ───────────────────────────────────────────────────────────

  void _rebuild() {
    final local = {for (final r in store.localRecordings()) r.id: r};
    final remote = {for (final r in _onPocket ?? const <Recording>[]) r.id: r};
    final ids = {...local.keys, ...remote.keys};
    _items.removeWhere((id, item) => !ids.contains(id) && !item.busy);
    for (final id in ids) {
      final recording = remote[id] ?? local[id]!;
      final item = _items.putIfAbsent(id, () => Item(recording));
      item.recording = recording;
      item.onPocket = remote.containsKey(id);
      item.saved = local.containsKey(id);
      item.transcript = item.saved
          ? item.transcript ?? store.loadTranscript(recording)
          : null;
      if (!item.saved) item.chats = null;
    }
    items = _items.values.toList()
      ..sort((a, b) => b.recording.compareTo(a.recording));
    notifyListeners();
  }

  // ── Connecting ─────────────────────────────────────────────────────────

  /// Saves a session key that another device paired the Pocket with, so
  /// that both can use it (one at a time).
  void useSessionKey(String key) {
    settings.sessionKey = key;
    store.saveSettings();
    notifyListeners();
  }

  void saveSettings() {
    store.saveSettings();
    notifyListeners();
  }

  void forgetPocket() {
    disconnect();
    settings
      ..sessionKey = null
      ..deviceId = null
      ..deviceName = null;
    store.saveSettings();
    notifyListeners();
  }

  /// Finds the Pocket, connects and lists its recordings.
  ///
  /// With [pairNew], a new random key is sent first. A Pocket that has just
  /// been hardware-reset adopts it; it then drops the connection about a
  /// second later (the vendor app sees the same), so we connect again.
  Future<bool> connect({bool pairNew = false}) async {
    if (connection != Connection.off) return false;
    final key = pairNew ? generateSessionKey() : settings.sessionKey;
    if (key == null) return false;
    if (bluetoothOff) {
      _notice(kBluetoothOff);
      return false;
    }
    try {
      connection = Connection.searching;
      notifyListeners();
      final found = await (findPocket ?? _find)(
        pairNew ? null : settings.deviceId,
      );
      if (found == null) {
        _notice(
          'No Pocket found. Press its button to wake it, and close the '
          'official app: the Pocket talks to one app at a time.',
        );
        return false;
      }
      connection = Connection.connecting;
      notifyListeners();

      var client = PocketClient(await (openLink ?? BleLink.connect)(found.id));
      var auth = await client.authenticate(key);
      if (auth == AuthResult.noAnswer) {
        // New connections sometimes go silent; a second one answers.
        await client.close();
        client = PocketClient(await (openLink ?? BleLink.connect)(found.id));
        auth = await client.authenticate(key);
      }
      if (auth != AuthResult.ok) {
        await client.close();
        _notice(
          auth == AuthResult.refused
              ? (pairNew
                    ? 'This Pocket already has a key. Reset it first: with '
                          'the light blue, press the side button three times '
                          'quickly, then hold it until the red blinking '
                          'stops.'
                    : 'The Pocket refused the session key. If the key came '
                          'from another device, check it: forget this '
                          'Pocket in Settings and set it up again.')
              : 'The Pocket did not answer. Try again.',
        );
        return false;
      }
      if (pairNew) {
        settings.sessionKey = key;
        store.saveSettings();
        await client.link.closed.timeout(
          const Duration(seconds: 4),
          onTimeout: () {},
        );
        await client.close();
        await Future<void>.delayed(const Duration(seconds: 1));
        client = PocketClient(await (openLink ?? BleLink.connect)(found.id));
        if (await client.authenticate(key) != AuthResult.ok) {
          await client.close();
          _notice('Paired, but reconnecting failed. Tap Connect to try again.');
          return false;
        }
      }

      settings
        ..deviceId = found.id
        ..deviceName = found.name;
      store.saveSettings();
      _client = client;
      client.onRecordingChanged = () {
        notifyListeners();
        // A finished recording is ready to list a moment after it stops.
        if (client.recordingName == null) {
          Future<void>.delayed(const Duration(seconds: 1), refresh);
        }
      };
      connection = Connection.on;
      unawaited(
        client.link.closed.then((_) {
          if (identical(_client, client)) _dropped();
        }),
      );
      notifyListeners();
      await client.setClock();
      await refresh();
      return true;
    } catch (error) {
      _notice(
        error is BluetoothUnavailable ? '$error' : 'Could not connect: $error',
      );
      return false;
    } finally {
      if (_client == null) {
        connection = Connection.off;
        notifyListeners();
      }
    }
  }

  static Future<FoundPocket?> _find(String? preferredId) =>
      BleLink.find(preferredId: preferredId);

  void _dropped() {
    _client = null;
    status = null;
    connection = Connection.off;
    notifyListeners();
  }

  Future<void> disconnect() async {
    final client = _client;
    _dropped();
    await client?.close();
  }

  Future<void> refresh() async {
    final client = _client;
    if (client == null) return;
    try {
      status = await client.status();
      // The Pocket's own stop message can go missing: ask the audio channel.
      if (client.recordingName != null) await client.checkRecording();
      _onPocket = await client.listAll();
      _rebuild();
    } catch (error) {
      _notice('$error');
    }
  }

  // ── Staying awake ──────────────────────────────────────────────────────

  String? _awakeFor;

  /// What the app is busy with, in the words of the notification, or null.
  String? get working {
    final busy = items.where((item) => item.busy).toList();
    if (busy.isNotEmpty) {
      final now = busy.firstWhere(
        (item) => item.activity != 'Waiting',
        orElse: () => busy.first,
      );
      final more = busy.length - 1;
      return '${now.activity}'
          '${more > 0 ? ', and $more more waiting' : ''}';
    }
    if (modelDownloading) return 'Downloading the speech model';
    if (summaryDownloading) return 'Downloading the summary model';
    return null;
  }

  /// Android suspends an app that is off screen. While there is work, a
  /// foreground service (`WorkService.kt`) and its notification stop that,
  /// so a long transcription finishes with the screen off.
  @override
  void notifyListeners() {
    super.notifyListeners();
    final now = working;
    if (now == _awakeFor) return;
    _awakeFor = now;
    final tell = keepAwake;
    if (tell != null) {
      tell(now != null, now);
    } else if (Platform.isAndroid) {
      const MethodChannel('pickpocket/work')
          .invokeMethod<void>('set', {'on': now != null, 'text': now})
          .ignore();
    }
  }

  // ── Download and transcribe ────────────────────────────────────────────

  void _set(Item item, {String? activity, double? progress, String? error}) {
    item
      ..activity = activity
      ..progress = progress
      ..error = error;
    notifyListeners();
  }

  /// Queues the whole job for one recording: download it if it isn't saved
  /// here yet, then transcribe it. Jobs run one at a time.
  void process(Item item, {bool transcribeIt = true, int? speakers}) {
    if (item.busy) return;
    if (transcribeIt && !hasModels) {
      _notice(
        modelDownloading
            ? 'The speech model is still downloading.'
            : 'Download the speech model first.',
      );
      return;
    }
    _set(item, activity: 'Waiting');
    _work = _work.then((_) async {
      await _closeChatModel();
      try {
        if (!item.saved) await _download(item);
        if (transcribeIt) await _transcribe(item, speakers);
        _set(item);
      } catch (error) {
        _set(item, error: '$error');
      }
      _rebuild();
    });
  }

  /// What a swipe down does: connects if need be, reads the Pocket's list
  /// again and downloads every recording not saved here yet. Returns once
  /// the list is up to date; the downloads carry on in the queue.
  Future<void> sync() async {
    if (!isSetUp) return;
    if (isConnected) {
      await refresh();
    } else if (!await connect()) {
      return;
    }
    for (final item in items.reversed) {
      if (item.onPocket && !item.saved && !item.busy && !beingRecorded(item)) {
        process(item, transcribeIt: false);
      }
    }
  }

  void processAllNew() {
    for (final item in items.reversed) {
      if (item.transcript == null && (item.saved || item.onPocket)) {
        process(item);
      }
    }
  }

  Future<void> _download(Item item) async {
    if (await _downloadOverWifi(item)) return;
    PocketException? last;
    for (var attempt = 1; attempt <= 3; attempt++) {
      final client = _client;
      if (client == null) {
        throw last ?? const PocketException('Connect to the Pocket first.');
      }
      _set(item, activity: 'Downloading', progress: 0);
      try {
        final mp3 = await client.download(
          item.recording,
          onProgress: _progress(item, 'Downloading'),
        );
        store.saveAudio(item.recording, mp3);
        item.saved = true;
        return;
      } on PocketBusy {
        rethrow;
      } on PocketException catch (error) {
        last = error;
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    }
    throw last!;
  }

  void Function(int, int) _progress(Item item, String activity) {
    var shown = 0.0;
    return (received, total) {
      final fraction = received / total;
      if (fraction - shown >= 0.01 || fraction >= 1) {
        shown = fraction;
        _set(item, activity: activity, progress: fraction);
      }
    };
  }

  /// Tries the fast path. False means "use Bluetooth": Wi-Fi is switched
  /// off, not available here, not worth it for a short recording, or failed.
  Future<bool> _downloadOverWifi(Item item) async {
    final client = _client;
    if (client == null ||
        !settings.wifi ||
        _wifiGaveUp ||
        item.recording.seconds < wifiMinSeconds) {
      return false;
    }
    final joiner = await (wifiJoiner ?? WifiJoiner.forThisDevice)();
    if (joiner == null) return false;
    try {
      final mp3 = await client.downloadWifi(
        item.recording,
        joiner,
        onStage: (stage) => _set(item, activity: stage),
        onProgress: _progress(item, 'Downloading over Wi-Fi'),
      );
      store.saveAudio(item.recording, mp3);
      item.saved = true;
      return true;
    } on PocketBusy {
      rethrow;
    } on PocketException catch (error) {
      _wifiGaveUp = true;
      _notice('Wi-Fi transfer did not work ($error). Using Bluetooth.');
      // Let the Pocket settle before asking it for the file again.
      await Future<void>.delayed(const Duration(seconds: 3));
      return false;
    }
  }

  // ── Speech models ──────────────────────────────────────────────────────

  ModelPaths? _models;

  /// A model set that should be downloaded: the first one, or a newer one.
  ModelSet? modelWanted;
  bool modelDownloading = false;
  double modelProgress = 0;
  String? modelError;

  bool get hasModels => _models != null;
  int? get modelVersion => _models?.version;

  /// Finds the models already on this device, then looks for a newer set.
  /// A newer set is fetched straight away on Wi-Fi; on mobile data the user
  /// is asked. The first set is always the user's choice, since it is large.
  Future<void> loadModels() async {
    final override = Platform.environment['PICKPOCKET_MODELS'];
    if (override != null && ModelPaths(override).complete) {
      _models = ModelPaths(override);
      notifyListeners();
      return;
    }
    modelStore.tidy();
    _models = modelStore.current();
    final have = _models?.version ?? 0;
    final builtIn = builtInModels;
    if (builtIn != null && builtIn.version > have) modelWanted = builtIn;
    notifyListeners();

    final newer = await modelStore.newer(
      modelWanted?.version ?? have,
      listUrl: modelListUrl,
    );
    if (newer != null && !modelDownloading) {
      modelWanted = newer;
      notifyListeners();
    }
    if (_models != null && modelWanted != null && await _isUnmetered()) {
      await downloadModels();
    }
  }

  Future<bool> _isUnmetered() async {
    final check = unmetered;
    if (check != null) return check();
    if (!Platform.isAndroid) return true;
    try {
      return await const MethodChannel('pickpocket/wifi')
              .invokeMethod<bool>('unmetered') ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Downloads [modelWanted]. Models already here stay in use until the new
  /// set is complete and checked.
  Future<void> downloadModels() async {
    final wanted = modelWanted;
    if (wanted == null || modelDownloading) return;
    modelDownloading = true;
    modelError = null;
    modelProgress = 0;
    notifyListeners();
    try {
      void onProgress(double fraction) {
        if ((fraction * 200).floor() != (modelProgress * 200).floor()) {
          modelProgress = fraction;
          notifyListeners();
        }
      }

      final paths = modelsInBackground
          ? await modelStore.downloadInBackground(
              wanted,
              onProgress: onProgress,
            )
          : await modelStore.download(wanted, onProgress: onProgress);
      _models = paths;
      modelWanted = null;
    } on ModelDownloadFailed catch (error) {
      modelError = '$error';
    } on FileSystemException catch (error) {
      modelError = 'Could not save the speech model (${error.message}).';
    } finally {
      modelDownloading = false;
      notifyListeners();
    }
  }

  Future<void> _transcribe(Item item, int? speakers) async {
    _set(item, activity: 'Preparing', progress: null);
    final models = _models;
    if (models == null) {
      throw StateError('Download the speech model first.');
    }
    final transcript = await transcribe(
      TranscribeJob(
        mp3Path: store.audioFile(item.recording).path,
        encoder: models.encoder,
        decoder: models.decoder,
        joiner: models.joiner,
        tokens: models.tokens,
        segmentation: models.segmentation,
        embedding: models.embedding,
        speakers: speakers ?? settings.speakers,
      ),
      onProgress: (stage, fraction) =>
          _set(item, activity: stage, progress: fraction),
    );
    store.saveTranscript(item.recording, transcript);
    item.transcript = transcript;
  }

  // ── Summaries ──────────────────────────────────────────────────────────

  ModelPaths? _summaryModel;

  /// The summary model that could be downloaded: the first, or a newer one.
  ModelSet? summaryWanted;
  bool summaryDownloading = false;
  double summaryProgress = 0;
  String? summaryError;

  bool get hasSummaryModel => _summaryModel != null;

  /// Finds the summary model if it is here and looks for a newer one. It is
  /// optional and large, so the first download waits until the user asks
  /// for a summary; a newer one is fetched by itself on Wi-Fi.
  Future<void> loadSummaryModel() async {
    summaryStore.tidy();
    _summaryModel = summaryStore.current();
    final have = _summaryModel?.version ?? 0;
    final builtIn = builtInSummaryModel;
    if (builtIn != null && builtIn.version > have) summaryWanted = builtIn;
    notifyListeners();

    final newer = await summaryStore.newer(
      summaryWanted?.version ?? have,
      listUrl: summaryListUrl,
    );
    if (newer != null && !summaryDownloading) {
      summaryWanted = newer;
      notifyListeners();
    }
    if (_summaryModel != null &&
        summaryWanted != null &&
        await _isUnmetered()) {
      await downloadSummaryModel();
    }
  }

  /// Downloads [summaryWanted], then summarises [then] if one is given.
  Future<void> downloadSummaryModel({Item? then}) async {
    final wanted = summaryWanted;
    if (wanted == null || summaryDownloading) return;
    summaryDownloading = true;
    summaryError = null;
    summaryProgress = 0;
    notifyListeners();
    try {
      void onProgress(double fraction) {
        if ((fraction * 200).floor() != (summaryProgress * 200).floor()) {
          summaryProgress = fraction;
          notifyListeners();
        }
      }

      _summaryModel = modelsInBackground
          ? await summaryStore.downloadInBackground(
              wanted,
              onProgress: onProgress,
            )
          : await summaryStore.download(wanted, onProgress: onProgress);
      summaryWanted = null;
    } on ModelDownloadFailed catch (error) {
      summaryError = '$error';
    } on FileSystemException catch (error) {
      summaryError = 'Could not save the summary model (${error.message}).';
    } finally {
      summaryDownloading = false;
      notifyListeners();
    }
    if (then != null && summaryError == null) summarise(then);
  }

  /// Frees the space the summary model takes. Summaries already written
  /// are kept; the model can be downloaded again.
  void removeSummaryModel() {
    if (summaryDownloading) return;
    try {
      summaryStore.removeAll();
    } on FileSystemException {
      // Still in use; it stays for now.
    }
    _summaryModel = summaryStore.current();
    if (_summaryModel == null) summaryWanted ??= builtInSummaryModel;
    notifyListeners();
  }

  /// Queues a summary of [item]'s transcript. It waits its turn behind any
  /// download or transcription, so the two models are never loaded at once.
  void summarise(Item item) {
    if (item.busy || item.transcript == null) return;
    if (!hasSummaryModel) {
      _notice('Download the summary model first.');
      return;
    }
    _set(item, activity: 'Waiting');
    _work = _work.then((_) async {
      final transcript = item.transcript;
      final model = _summaryModel;
      await _closeChatModel();
      try {
        if (transcript == null || model == null) return;
        _set(item, activity: 'Summarising', progress: null);
        final summary = await (summariser ?? summariseWithModel)(
          model.summary,
          transcriptForSummary(transcript),
          onProgress: (fraction) =>
              _set(item, activity: 'Summarising', progress: fraction),
        );
        if (summary.trim().isEmpty) {
          throw StateError('The model wrote nothing. Try again.');
        }
        // The transcript may have been made again in the meantime.
        if (identical(item.transcript, transcript)) {
          transcript.summary = summary.trim();
          store.saveTranscript(item.recording, transcript);
        }
        _set(item);
      } catch (error) {
        _set(item, error: 'Could not summarise: $error');
      }
    });
  }

  // ── Asking about a recording ───────────────────────────────────────────

  /// The model while a chat is open. Loading it takes a while, so it stays
  /// between questions and is freed when the chat is left or other work
  /// starts.
  ChatModel? _chatModel;
  bool _stopAnswer = false;

  List<Chat> chatsOf(Item item) =>
      item.chats ??= store.loadChats(item.recording);

  /// Why [item] cannot be asked about, or null if it can.
  String? cannotAsk(Item item) {
    final transcript = item.transcript;
    if (transcript == null || transcript.turns.isEmpty) {
      return 'There is no transcript to ask about.';
    }
    if (transcriptForSummary(transcript).length > kChatMaxChars) {
      return '${const ChatTooLong()} For now, asking works for recordings '
          'of up to about a quarter of an hour of talk.';
    }
    return null;
  }

  /// Puts [question] to the model in [chat], which is saved from its first
  /// question on. The answer appears in [Chat.answering] as it is written.
  /// Completes with whether an answer came; if none did, the question is
  /// taken out of the chat again and [Chat.error] says why.
  Future<bool> ask(Item item, Chat chat, String question) {
    final transcript = item.transcript;
    question = question.trim();
    if (item.busy || transcript == null || question.isEmpty) {
      return Future.value(false);
    }
    if (!hasSummaryModel) {
      _notice('Download the summary model first.');
      return Future.value(false);
    }
    final chats = chatsOf(item);
    if (!chats.contains(chat)) chats.insert(0, chat);
    final asked = ChatMessage(mine: true, text: question);
    chat.messages.add(asked);
    chat
      ..error = null
      ..answering = '';
    store.saveChats(item.recording, chats);
    _stopAnswer = false;
    _set(item, activity: 'Waiting');
    final done = _work.then((_) async {
      final written = StringBuffer();
      try {
        _set(item, activity: 'Answering');
        final text = transcriptForSummary(transcript);
        final model = _chatModel ??=
            await (openChatModel ?? LlamaChatModel.open)(
              _summaryModel!.summary,
              chatContextFor(text),
            );
        final pieces = model.answer(text, chat.messages);
        await for (final piece in pieces) {
          if (_stopAnswer) break;
          written.write(piece);
          chat.answering = cleanSummary('$written');
          notifyListeners();
        }
      } catch (error) {
        chat.error = error is ChatTooLong
            ? '$error'
            : 'Could not answer: $error';
        await _closeChatModel();
      }
      // An answer that was stopped or cut short is kept as far as it got.
      final answer = cleanSummary('$written');
      chat.answering = null;
      if (answer.isNotEmpty) {
        chat.messages.add(ChatMessage(mine: false, text: answer));
      } else {
        chat.messages.remove(asked);
        if (chat.messages.isEmpty) chats.remove(chat);
        if (!_stopAnswer) chat.error ??= 'The model wrote nothing. Try again.';
      }
      store.saveChats(item.recording, chats);
      _set(item);
      return answer.isNotEmpty;
    });
    _work = done;
    return done;
  }

  /// Stops the answer being written; what there is of it is kept.
  void stopAnswer() => _stopAnswer = true;

  void deleteChat(Item item, Chat chat) {
    if (item.busy) return;
    final chats = chatsOf(item);
    if (!chats.remove(chat)) return;
    store.saveChats(item.recording, chats);
    notifyListeners();
  }

  /// Called when the chat is left: frees the model's memory.
  void closeChat() {
    _stopAnswer = true;
    _work = _work.then((_) => _closeChatModel());
  }

  Future<void> _closeChatModel() async {
    final model = _chatModel;
    _chatModel = null;
    try {
      await model?.close();
    } catch (_) {
      // Nothing more can be done with it either way.
    }
  }

  void renameSpeaker(Item item, int speaker, String name) {
    final transcript = item.transcript;
    if (transcript == null) return;
    if (name.trim().isEmpty) {
      transcript.speakerNames.remove(speaker);
    } else {
      transcript.speakerNames[speaker] = name.trim();
    }
    store.saveTranscript(item.recording, transcript);
    notifyListeners();
  }

  // ── Deleting ───────────────────────────────────────────────────────────

  /// Deletes the recording from the Pocket itself. This cannot be undone.
  Future<void> deleteFromPocket(Item item) async {
    final client = _client;
    if (client == null || item.busy) return;
    _set(item, activity: 'Deleting from Pocket');
    try {
      final gone = await client.delete(item.recording);
      if (gone) {
        _onPocket?.remove(item.recording);
      } else {
        _notice('The Pocket still lists this recording.');
      }
    } catch (error) {
      _notice('Could not confirm the deletion: $error');
    }
    _set(item);
    _rebuild();
  }

  void deleteLocal(Item item) {
    if (item.busy) return;
    store.deleteLocal(item.recording);
    item
      ..transcript = null
      ..chats = null;
    _rebuild();
  }

  // ── Export ─────────────────────────────────────────────────────────────

  /// A title such as "Recording 9 Oct 2026, 15:26" in local time.
  static String titleOf(Recording r) {
    final t = r.startedAt?.toLocal();
    if (t == null) return 'Recording ${r.name}';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    String two(int v) => v.toString().padLeft(2, '0');
    return 'Recording ${t.day} ${months[t.month - 1]} ${t.year}, '
        '${two(t.hour)}:${two(t.minute)}';
  }

  static String fileStem(Recording r) => 'Pocket ${r.date} ${r.name}';

  /// Writes the transcript as a standalone HTML file ready to share.
  Future<File> exportHtml(Item item) async {
    final temp = await getTemporaryDirectory();
    final file = File(
      '${temp.path}${Platform.pathSeparator}${fileStem(item.recording)}.html',
    );
    await file.writeAsString(
      transcriptToHtml(item.transcript!, title: titleOf(item.recording)),
      flush: true,
    );
    return file;
  }

  /// A copy of the MP3 under a readable name, ready to share or save.
  Future<File> exportAudio(Item item) async {
    final temp = await getTemporaryDirectory();
    return store
        .audioFile(item.recording)
        .copy(
          '${temp.path}${Platform.pathSeparator}'
          '${fileStem(item.recording)}.mp3',
        );
  }
}
