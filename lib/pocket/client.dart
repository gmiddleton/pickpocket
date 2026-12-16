import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'link.dart';
import 'protocol.dart';
import 'trace.dart';
import 'wifi_join.dart';

class PocketException implements Exception {
  const PocketException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The Pocket cannot do this right now, and trying again at once won't help.
class PocketBusy extends PocketException {
  const PocketBusy(super.message);
}

const _recordingNow =
    'The Pocket is recording. Stop the recording, then try again.';

enum AuthResult { ok, refused, noAnswer }

class PocketStatus {
  const PocketStatus({this.battery, this.freeMb, this.totalMb, this.firmware});
  final int? battery;
  final int? freeMb;
  final int? totalMb;
  final String? firmware;
}

/// Talks to one connected Pocket. Commands run one at a time.
class PocketClient {
  PocketClient(this.link) {
    _subscription = link.replies.listen(_onReply);
    link.closed.then((_) => _wake());
  }

  final PocketLink link;
  late final StreamSubscription<Uint8List> _subscription;

  /// Every message received, in order. Waiters look from a mark onwards, so
  /// replies that arrive on the device's own schedule are not lost.
  final List<String> _messages = [];
  final _arrived = StreamController<void>.broadcast();
  Future<void> _queue = Future.value();

  bool get isConnected => link.isOpen;

  /// The name of the recording the Pocket is making right now, if it has
  /// said so. While it records it streams that audio live on the same
  /// channel a download uses, so the two cannot be told apart.
  String? recordingName;

  /// Called when a recording starts or stops.
  void Function()? onRecordingChanged;

  /// How long to listen for live audio. A recording sends a piece about
  /// every 36 ms, so silence this long means the Pocket is not recording.
  static const _liveListen = 500;

  /// The Pocket's start and stop messages can be missed (a recording that
  /// began before the app connected, a stop that never arrived), so what is
  /// heard on the audio channel with no download running has the last word.
  void _heardLive(bool live) {
    if (live == (recordingName != null)) return;
    Trace.note(live ? 'live audio heard: recording' : 'no live audio: idle');
    recordingName = live ? (recordingName ?? '') : null;
    onRecordingChanged?.call();
  }

  /// Asks the Pocket to start recording. `APP&STA` is not documented; the
  /// owner confirmed it works on firmware 1.8. The answer is taken from the
  /// Pocket's own start message or, failing that, from the audio channel:
  /// true if it is recording afterwards.
  Future<bool> startRecording() async {
    await _exclusive(() async {
      final since = _messages.length;
      await _write('STA');
      await _waitFor('STA', since, const Duration(seconds: 3));
      // Live audio begins about half a second after a recording starts.
      await _pause(700);
    });
    return checkRecording();
  }

  /// Asks the Pocket to stop recording. `APP&STO` is not documented, but it
  /// stopped a recording on the owner's Pocket (firmware 1.8). The answer is
  /// still taken from the audio channel: true if it is no longer recording.
  Future<bool> stopRecording() async {
    await _exclusive(() async {
      final since = _messages.length;
      await _write('STO');
      await _waitFor('STO', since, const Duration(seconds: 3));
    });
    return !await checkRecording();
  }

  /// Listens briefly to find out whether the Pocket is recording right now.
  Future<bool> checkRecording() => _exclusive(() async {
    var heard = 0;
    final sink = link.audio.listen((_) => heard++);
    try {
      await link.setAudioSubscribed(true);
      await _pause(_liveListen);
      _heardLive(heard > 0);
    } finally {
      await sink.cancel();
      if (link.isOpen) {
        try {
          await link.setAudioSubscribed(false);
        } catch (_) {}
      }
    }
    return recordingName != null;
  });

  Future<void> close() async {
    await _subscription.cancel();
    await link.close();
    _wake();
  }

  // ── Plumbing ───────────────────────────────────────────────────────────

  void _onReply(Uint8List data) {
    final messages = splitMessages(ascii.decode(data, allowInvalid: true));
    messages.forEach(Trace.got);
    for (final message in messages) {
      if (message.startsWith('MCU&RT&')) {
        // Sent on connecting while a recording is running: its name and
        // how many seconds it has run.
        recordingName = message.split('&')[2].trim();
        onRecordingChanged?.call();
      } else if (message.startsWith('MCU&STA&')) {
        recordingName = message.substring('MCU&STA&'.length).trim();
        onRecordingChanged?.call();
      } else if (message == 'MCU&STO') {
        recordingName = null;
        onRecordingChanged?.call();
      }
    }
    _messages.addAll(messages);
    _wake();
  }

  void _wake() {
    if (!_arrived.isClosed) _arrived.add(null);
  }

  Future<T> _exclusive<T>(Future<T> Function() action) {
    final result = _queue.then((_) => action());
    _queue = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  Future<void> _write(String command) {
    if (!link.isOpen) throw const PocketException('The Pocket disconnected.');
    Trace.sent(command);
    return link.write(ascii.encode('APP&$command'));
  }

  /// The value of the first `MCU&<name>` or `MCU&<name>&<value>` after
  /// [since] that passes [accept]; null on timeout or disconnect.
  Future<String?> _waitFor(
    String name,
    int since,
    Duration timeout, {
    bool Function(String value)? accept,
  }) async {
    final exact = 'MCU&$name';
    final prefix = '$exact&';
    final clock = Stopwatch()..start();
    var index = since;
    while (true) {
      for (; index < _messages.length; index++) {
        final text = _messages[index];
        final String value;
        if (text == exact) {
          value = '';
        } else if (text.startsWith(prefix)) {
          value = text.substring(prefix.length);
        } else {
          continue;
        }
        if (accept == null || accept(value)) return value;
      }
      final remaining = timeout - clock.elapsed;
      if (remaining <= Duration.zero || !link.isOpen) return null;
      try {
        await _arrived.stream.first.timeout(remaining);
      } on TimeoutException {
        return null;
      }
    }
  }

  Future<String?> _request(
    String command,
    String answer, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final since = _messages.length;
    await _write(command);
    return _waitFor(answer, since, timeout);
  }

  // ── Session ────────────────────────────────────────────────────────────

  /// Sends the session key. A Pocket that has just been hardware-reset takes
  /// the first key it is sent as its own; any other Pocket refuses every key
  /// but its own and then drops the connection.
  Future<AuthResult> authenticate(String sessionKey) => _exclusive(() async {
    final answer = await _request(
      'SK&$sessionKey',
      'SK',
      timeout: const Duration(seconds: 6),
    );
    return switch (answer) {
      'OK' => AuthResult.ok,
      'ERR' => AuthResult.refused,
      _ => AuthResult.noAnswer,
    };
  });

  Future<PocketStatus> status() => _exclusive(() async {
    const wait = Duration(seconds: 3);
    final battery = await _request('BAT', 'BAT', timeout: wait);
    final space = (await _request('SPACE', 'SPA', timeout: wait))?.split('&');
    final firmware = await _request('FW', 'FW', timeout: wait);
    return PocketStatus(
      battery: int.tryParse(battery?.trim() ?? ''),
      freeMb: space != null && space.length == 2
          ? int.tryParse(space[0].trim())
          : null,
      totalMb: space != null && space.length == 2
          ? int.tryParse(space[1].trim())
          : null,
      firmware: firmware?.trim(),
    );
  });

  /// Sets the device clock, in UTC as the vendor app does. Recordings are
  /// named after this clock.
  Future<bool> setClock([DateTime? when]) => _exclusive(() async {
    final t = (when ?? DateTime.now()).toUtc();
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp =
        '${t.year.toString().padLeft(4, '0')}${two(t.month)}${two(t.day)}'
        '${two(t.hour)}${two(t.minute)}${two(t.second)}';
    return await _request('T&$stamp', 'T') == 'OK';
  });

  // ── Listing ────────────────────────────────────────────────────────────

  /// All recordings on the device, oldest first. Throws if any part of the
  /// listing did not arrive complete, so a short answer is never mistaken
  /// for "nothing there".
  Future<List<Recording>> listAll() => _exclusive(() async {
    final all = <Recording>[];
    for (final date in await _listDates()) {
      await _pause();
      all.addAll(await _listDate(date));
    }
    return all..sort();
  });

  Future<List<Recording>> list(String date) =>
      _exclusive(() => _listDate(date));

  Future<void> _pause([int ms = 200]) =>
      Future<void>.delayed(Duration(milliseconds: ms));

  Future<List<String>> _listDates() async {
    for (var attempt = 0; attempt < 2; attempt++) {
      if (attempt > 0) await _pause(1000);
      final since = _messages.length;
      await _write('LIST_DIRS');
      final sum = await _waitFor('DIRS_SUM', since, const Duration(seconds: 8));
      if (sum == null) continue;
      // Linux can deliver a notification several times: count distinct lines.
      final seen = <String>{};
      for (final message in _messages.sublist(since)) {
        if (message.startsWith('MCU&DIRS&')) {
          seen.add(message.substring('MCU&DIRS&'.length).trim());
        }
      }
      if (seen.length == int.tryParse(sum.trim())) {
        return seen.where(isSafeId).toList()..sort();
      }
    }
    throw const PocketException(
      'The Pocket did not send a complete list of recordings. Try again.',
    );
  }

  Future<List<Recording>> _listDate(String date) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      if (attempt > 0) await _pause(1000);
      final since = _messages.length;
      await _write('LIST&$date');
      final count = await _waitFor('LIST', since, const Duration(seconds: 10));
      if (count == null) continue;
      final seen = <String>{};
      final recordings = <Recording>[];
      for (final message in _messages.sublist(since)) {
        final entry = parseListEntry(message);
        if (!entry.wellFormed || !seen.add(message)) continue;
        final recording = entry.recording;
        if (recording != null && recording.date == date) {
          recordings.add(recording);
        }
      }
      if (seen.length == int.tryParse(count.trim())) return recordings..sort();
    }
    throw const PocketException(
      'The Pocket did not send a complete list of recordings. Try again.',
    );
  }

  // ── Download ───────────────────────────────────────────────────────────

  /// Downloads one recording as MP3 bytes. The byte count is checked against
  /// the size the device announces; anything else throws, so a damaged
  /// download is never saved.
  Future<Uint8List> download(
    Recording recording, {
    void Function(int received, int total)? onProgress,
    Duration stallTimeout = const Duration(seconds: 15),
  }) => _exclusive(() async {
    Trace.note('download ${recording.date}/${recording.name}');
    final assembler = AudioAssembler();
    var total = 0;
    final audio = link.audio.listen((packet) {
      Trace.audio(packet);
      assembler.add(packet);
      if (total > 0 && assembler.received <= total) {
        onProgress?.call(assembler.received, total);
      }
      _wake();
    });
    try {
      await link.setAudioSubscribed(true);
      await _pause(_liveListen);
      _heardLive(assembler.received > 0);
      if (recordingName != null) throw const PocketBusy(_recordingNow);
      final since = _messages.length;
      await _write('U&${recording.date}&${recording.name}');
      final size = await _waitFor(
        'U',
        since,
        const Duration(seconds: 10),
        accept: (value) => int.tryParse(value.trim()) != null,
      );
      total = int.tryParse(size?.trim() ?? '') ?? 0;
      if (total <= 0) {
        throw const PocketException('The Pocket did not start the transfer.');
      }

      bool ended() => _messages.skip(since).contains('MCU&OFF');
      final quiet = Stopwatch()..start();
      var last = -1;
      while (assembler.received < total) {
        if (!link.isOpen) {
          throw const PocketException('Connection lost during the download.');
        }
        if (assembler.received != last) {
          last = assembler.received;
          quiet.reset();
        } else if (quiet.elapsed > stallTimeout) {
          throw const PocketException('The download stalled.');
        }
        if (ended()) {
          // Give data still in flight a moment to land.
          await _pause(300);
          if (assembler.received < total) {
            throw PocketException(
              'The transfer ended early '
              '(${assembler.received} of $total bytes).',
            );
          }
          break;
        }
        try {
          await _arrived.stream.first.timeout(const Duration(seconds: 1));
        } on TimeoutException {
          // Loop round to check for a stall or a disconnect.
        }
      }
      // Take whatever the Pocket still sends: wait for its end signal, and
      // while data keeps arriving, keep waiting.
      quiet.reset();
      last = assembler.received;
      final extra = Stopwatch()..start();
      while (!ended() && quiet.elapsed < const Duration(seconds: 2)) {
        if (!link.isOpen || extra.elapsed > const Duration(seconds: 20)) break;
        if (assembler.received != last) {
          last = assembler.received;
          quiet.reset();
        }
        try {
          await _arrived.stream.first.timeout(
            const Duration(milliseconds: 300),
          );
        } on TimeoutException {
          // Loop round.
        }
      }
      await _pause(200);
      // The audio is judged by its own structure. The byte count only
      // decides when that check cannot (a file that is not plain MP3).
      final mp3 = assembler.build();
      Trace.note(
        'announced $total, received ${assembler.received}, '
        'kept ${mp3.length}, ${assembler.verified ? 'audio checks out' : 'audio broken'}, '
        '${ended() ? 'end signal seen' : 'no end signal'}',
      );
      if (recordingName != null) throw const PocketBusy(_recordingNow);
      if (!assembler.verified && assembler.received > total) {
        // More than the file: almost certainly live audio from a recording
        // that was already running when the app connected.
        throw PocketBusy(
          'The Pocket sent more than the recording '
          '(${assembler.received} of $total bytes). It is probably '
          'recording: stop the recording, then try again.',
        );
      }
      if (!assembler.verified && assembler.received != total) {
        throw PocketException(
          'Received ${assembler.received} bytes but the Pocket announced '
          '$total (${assembler.describe()}).',
        );
      }
      return mp3;
    } catch (error) {
      Trace.note(
        'download failed: $error (${assembler.received} bytes so far)',
      );
      rethrow;
    } finally {
      await audio.cancel();
      if (link.isOpen) {
        try {
          await link.setAudioSubscribed(false);
        } catch (_) {}
      }
    }
  });

  // ── Download over Wi-Fi ────────────────────────────────────────────────

  /// Downloads one recording over the Pocket's own Wi-Fi network, about
  /// twenty times faster than Bluetooth once connected.
  ///
  /// The steps, as the vendor app does them on firmware 1.7 and 1.8:
  ///
  /// 1. Over Bluetooth, `WIFIO` raises a hidden access point and `WIFI`
  ///    returns its name and password. [joiner] moves this device onto it;
  ///    `WIFIS` reports 1 once the Pocket sees us.
  /// 2. Open a TCP connection to the Pocket and send nothing.
  /// 3. Ask for the file as a normal Bluetooth transfer, then switch it to
  ///    Wi-Fi with `U&WIFI`. The connection then carries the MP3, exactly the
  ///    announced number of bytes, followed by a fixed 10-byte marker.
  /// 4. `WIFIC` lowers the access point; [joiner] puts this device back.
  ///
  /// The Pocket serves as few as one file per access-point session, so each
  /// call is a session of its own. Any failure throws and leaves the device
  /// as it was; the caller can fetch the recording over Bluetooth instead.
  Future<Uint8List> downloadWifi(
    Recording recording,
    WifiJoiner joiner, {
    void Function(int received, int total)? onProgress,
    void Function(String stage)? onStage,
    String host = kTransferHost,
    int port = kTransferPort,
    Duration joinTimeout = const Duration(seconds: 75),
    Duration idleTimeout = const Duration(seconds: 15),
  }) => _exclusive(() async {
    Socket? socket;
    Timer? heartbeat;
    Timer? statusPoll;
    var raised = false;
    void send(String command) {
      if (link.isOpen) _write(command).catchError((_) {});
    }

    // A transfer needs a subscriber on the audio characteristic to start at
    // all; what arrives there before the switch is thrown away.
    var heard = 0;
    final sink = link.audio.listen((_) => heard++);
    try {
      await link.setAudioSubscribed(true);
      await _pause(_liveListen);
      _heardLive(heard > 0);
      if (recordingName != null) throw const PocketBusy(_recordingNow);

      onStage?.call('Starting the Pocket\'s Wi-Fi');
      final since = _messages.length;
      raised = true;
      var up = await _request('WIFIO', 'WIFIO') != null;
      for (final wait in const [2, 5]) {
        if (up) break;
        // Seen on 1.8: the device ignores WIFIO until it is lowered again.
        await _request('WIFIC', 'WIFIC');
        await _pause(wait * 1000);
        up = await _request('WIFIO', 'WIFIO') != null;
      }
      if (!up) {
        throw const PocketException('The Pocket did not start its Wi-Fi.');
      }
      // The vendor app keeps this heartbeat going while the network is up.
      heartbeat = Timer.periodic(
        const Duration(seconds: 5),
        (_) => send('WPING'),
      );

      final sinceWifi = _messages.length;
      await _write('WIFI');
      final credentials = (await _waitFor(
        'WIFI',
        sinceWifi,
        const Duration(seconds: 5),
        accept: (value) => value.contains('&'),
      ))?.split('&');
      if (credentials == null || credentials.length != 2) {
        throw const PocketException('The Pocket did not give its Wi-Fi name.');
      }

      onStage?.call('Joining the Pocket\'s Wi-Fi');
      statusPoll = Timer.periodic(
        const Duration(seconds: 1),
        (_) => send('WIFIS'),
      );
      final clock = Stopwatch()..start();
      if (!await joiner.join(credentials[0], credentials[1], joinTimeout)) {
        throw const PocketException('Could not join the Pocket\'s Wi-Fi.');
      }
      final seen = await _waitFor(
        'WIFIS',
        since,
        joinTimeout - clock.elapsed + const Duration(seconds: 15),
        accept: (value) => value.trim() == '1',
      );
      statusPoll.cancel();
      if (seen == null) {
        throw const PocketException('The Pocket never saw this device join.');
      }

      // The connection must be open BEFORE the switch: U&WIFI with nobody
      // connected hangs the device until it shuts its Wi-Fi down.
      socket = await _openTransfer(host, port);
      final chunks = StreamIterator<Uint8List>(socket);

      onStage?.call('Downloading over Wi-Fi');
      final sinceFile = _messages.length;
      await _write('U&${recording.date}&${recording.name}');
      final size = await _waitFor(
        'U',
        sinceFile,
        const Duration(seconds: 10),
        accept: (value) => int.tryParse(value.trim()) != null,
      );
      final total = int.tryParse(size?.trim() ?? '') ?? 0;
      if (total <= 0) {
        throw const PocketException('The Pocket did not start the transfer.');
      }
      await _pause(300);
      final sinceSwitch = _messages.length;
      await _write('U&WIFI');

      // Exactly `total` bytes of MP3 from byte 0, then the marker.
      final data = BytesBuilder(copy: false);
      while (data.length < total + kEndMarker.length) {
        final bool more;
        try {
          more = await chunks.moveNext().timeout(
            data.length < total ? idleTimeout : const Duration(seconds: 3),
          );
        } on TimeoutException {
          break;
        }
        if (!more) break;
        data.add(chunks.current);
        onProgress?.call(data.length < total ? data.length : total, total);
      }
      if (data.length < total) {
        throw PocketException(
          'The Wi-Fi transfer stopped at ${data.length} of $total bytes.',
        );
      }
      await _waitFor('OFF', sinceSwitch, const Duration(seconds: 5));
      return Uint8List.sublistView(data.takeBytes(), 0, total);
    } on SocketException catch (error) {
      throw PocketException('Wi-Fi connection failed: ${error.message}');
    } finally {
      heartbeat?.cancel();
      statusPoll?.cancel();
      socket?.destroy();
      await sink.cancel();
      if (link.isOpen) {
        try {
          if (raised) await _request('WIFIC', 'WIFIC');
          await link.setAudioSubscribed(false);
        } catch (_) {}
      }
      try {
        await joiner.restore();
      } catch (_) {}
    }
  });

  /// The Pocket starts listening a moment after it reports the client, and
  /// refuses connections for a few seconds after a previous transfer.
  Future<Socket> _openTransfer(String host, int port) async {
    final clock = Stopwatch()..start();
    while (true) {
      try {
        return await Socket.connect(
          host,
          port,
          timeout: const Duration(seconds: 5),
        );
      } on SocketException {
        if (clock.elapsed > const Duration(seconds: 15)) rethrow;
        await _pause(500);
      }
    }
  }

  // ── Delete ─────────────────────────────────────────────────────────────

  /// Deletes one recording from the Pocket. The reply carries no status, so
  /// the date is listed again: true once the recording is gone from a
  /// complete listing, false if it is still there.
  Future<bool> delete(Recording recording) => _exclusive(() async {
    await _request('D&${recording.date}&${recording.name}', 'D');
    await _pause(300);
    final remaining = await _listDate(recording.date);
    return !remaining.contains(recording);
  });
}
