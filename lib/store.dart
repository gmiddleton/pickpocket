import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'pocket/protocol.dart';
import 'speech/chat.dart';
import 'speech/transcript.dart';

class Settings {
  String? deviceId;
  String? deviceName;
  String? sessionKey;

  /// 0 = work out the number of speakers.
  int speakers = 0;

  /// Fetch long recordings over the Pocket's own Wi-Fi where the platform
  /// can join it; Bluetooth is used otherwise and as the fallback.
  bool wifi = true;

  Map<String, Object?> toJson() => {
    'deviceId': deviceId,
    'deviceName': deviceName,
    'sessionKey': sessionKey,
    'speakers': speakers,
    'wifi': wifi,
  };

  static Settings fromJson(Map<String, Object?> json) => Settings()
    ..deviceId = json['deviceId'] as String?
    ..deviceName = json['deviceName'] as String?
    ..sessionKey = json['sessionKey'] as String?
    ..speakers = (json['speakers'] as num?)?.toInt() ?? 0
    ..wifi = json['wifi'] as bool? ?? true;
}

/// Everything pickpocket keeps on this device: settings, downloaded audio and
/// transcripts, as plain files in the app's own folder.
///
///     settings.json
///     recordings/<date>/<name>.mp3
///     recordings/<date>/<name>.json   (the transcript)
///     recordings/<date>/<name>.chats.json   (questions and answers)
class Store {
  Store(this.root);

  final Directory root;
  Settings settings = Settings();

  static Future<Store> open() async {
    final support = await getApplicationSupportDirectory();
    return Store(support)..load();
  }

  String get _sep => Platform.pathSeparator;
  File get _settingsFile => File('${root.path}${_sep}settings.json');
  Directory get _recordings => Directory('${root.path}${_sep}recordings');

  void load() {
    try {
      settings = Settings.fromJson(
        jsonDecode(_settingsFile.readAsStringSync()) as Map<String, Object?>,
      );
    } catch (_) {
      settings = Settings();
    }
  }

  void saveSettings() {
    root.createSync(recursive: true);
    _settingsFile.writeAsStringSync(jsonEncode(settings.toJson()), flush: true);
  }

  File audioFile(Recording r) =>
      File('${_recordings.path}$_sep${r.date}$_sep${r.name}.mp3');

  File transcriptFile(Recording r) =>
      File('${_recordings.path}$_sep${r.date}$_sep${r.name}.json');

  File chatsFile(Recording r) =>
      File('${_recordings.path}$_sep${r.date}$_sep${r.name}.chats.json');

  bool hasAudio(Recording r) => audioFile(r).existsSync();

  /// Written to a temporary name first, so a half-written file is never
  /// mistaken for a finished download.
  void saveAudio(Recording r, Uint8List mp3) {
    final file = audioFile(r);
    file.parent.createSync(recursive: true);
    final partial = File('${file.path}.part');
    partial.writeAsBytesSync(mp3, flush: true);
    partial.renameSync(file.path);
  }

  Transcript? loadTranscript(Recording r) {
    try {
      return Transcript.fromJson(
        jsonDecode(transcriptFile(r).readAsStringSync())
            as Map<String, Object?>,
      );
    } catch (_) {
      return null;
    }
  }

  void saveTranscript(Recording r, Transcript transcript) {
    final file = transcriptFile(r);
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(jsonEncode(transcript.toJson()), flush: true);
  }

  /// The saved chats about [r], newest first. They are kept apart from the
  /// transcript so that transcribing again does not lose them.
  List<Chat> loadChats(Recording r) {
    try {
      final json =
          jsonDecode(chatsFile(r).readAsStringSync()) as Map<String, Object?>;
      return [
        for (final chat in json['chats'] as List<Object?>)
          Chat.fromJson(chat as Map<String, Object?>),
      ];
    } catch (_) {
      return [];
    }
  }

  void saveChats(Recording r, List<Chat> chats) {
    final file = chatsFile(r);
    if (chats.isEmpty) {
      if (file.existsSync()) file.deleteSync();
      return;
    }
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(
      jsonEncode({
        'version': 1,
        'chats': [for (final chat in chats) chat.toJson()],
      }),
      flush: true,
    );
  }

  void deleteLocal(Recording r) {
    for (final file in [audioFile(r), transcriptFile(r), chatsFile(r)]) {
      if (file.existsSync()) file.deleteSync();
    }
    final folder = audioFile(r).parent;
    if (folder.existsSync() && folder.listSync().isEmpty) folder.deleteSync();
  }

  /// Recordings with audio saved here, whether or not the Pocket still has
  /// them. Their length comes from the file size (4000 bytes per second).
  List<Recording> localRecordings() {
    final found = <Recording>[];
    if (!_recordings.existsSync()) return found;
    for (final folder in _recordings.listSync().whereType<Directory>()) {
      final date = folder.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      for (final file in folder.listSync().whereType<File>()) {
        final fileName = file.uri.pathSegments.last;
        if (!fileName.endsWith('.mp3')) continue;
        final name = fileName.substring(0, fileName.length - 4);
        if (!isSafeId(date) || !isSafeId(name)) continue;
        found.add(Recording(date, name, file.lengthSync() ~/ kBytesPerSecond));
      }
    }
    return found;
  }
}
