/// The speech models: which ones the app wants, fetching them, checking
/// them, and noticing when a newer set has been published.
///
/// Models are not shipped inside the app. A model set is described by a
/// small JSON file (`models.json` in the repository); the app carries a copy
/// of version 1 and looks online for a newer one. Publishing a better model
/// is an edit to that file.
///
/// This file is plain Dart (no Flutter) so `tool/fetch_models.dart` and the
/// tests can use it.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';

/// Where a newer model list is looked for.
const String kModelListUrl =
    'https://raw.githubusercontent.com/gmiddleton/pickpocket/main/models.json';

/// The list format and speech engines this build of the app understands. A
/// published list with anything else is ignored, so an old app is never
/// handed a model it cannot run.
const int kModelListFormat = 1;
const Set<String> kEngines = {'nemo_transducer'};

/// The same for the optional model that writes summaries: its list is
/// `summary_model.json`, and it is one file.
const String kSummaryListUrl =
    'https://raw.githubusercontent.com/gmiddleton/pickpocket/main/summary_model.json';
const Set<String> kSummaryEngines = {'gguf'};
const List<String> kSummaryFiles = ['summary.gguf'];

/// The files every model set must have, under these exact names.
const List<String> kModelFiles = [
  'encoder.onnx',
  'decoder.onnx',
  'joiner.onnx',
  'tokens.txt',
  'segmentation.onnx',
  'embedding.onnx',
];

class ModelFile {
  const ModelFile(this.name, this.url, this.size, this.sha256);
  final String name;
  final Uri url;
  final int size;
  final String sha256;
}

class ModelSet {
  const ModelSet(this.version, this.name, this.engine, this.files, this.json);
  final int version;
  final String name;
  final String engine;
  final List<ModelFile> files;

  /// The list exactly as published, kept beside the downloaded files.
  final String json;

  int get bytes => files.fold(0, (sum, f) => sum + f.size);

  /// Reads a model list. Returns null for one this app cannot use, and
  /// throws [FormatException] for one that is malformed.
  static ModelSet? parse(
    String text, {
    Set<String> engines = kEngines,
    List<String> names = kModelFiles,
  }) {
    final Object? decoded = jsonDecode(text);
    if (decoded is! Map<String, Object?>) {
      throw const FormatException('The model list is not an object.');
    }
    if (decoded['format'] != kModelListFormat) return null;
    final engine = decoded['engine'];
    if (engine is! String || !engines.contains(engine)) return null;
    final version = decoded['version'];
    final listed = decoded['files'];
    if (version is! int || version < 1 || listed is! Map<String, Object?>) {
      throw const FormatException('The model list is missing fields.');
    }
    final files = <ModelFile>[];
    for (final name in names) {
      final entry = listed[name];
      if (entry is! Map<String, Object?>) {
        throw FormatException('The model list has no $name.');
      }
      final url = Uri.tryParse(entry['url'] as String? ?? '');
      final size = entry['size'];
      final hash = entry['sha256'];
      if (url == null ||
          url.scheme != 'https' ||
          size is! int ||
          size <= 0 ||
          hash is! String ||
          !RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) {
        throw FormatException('The model list entry for $name is not valid.');
      }
      files.add(ModelFile(name, url, size, hash));
    }
    return ModelSet(
      version,
      decoded['name'] as String? ?? 'Speech model',
      engine,
      files,
      text,
    );
  }
}

/// Where a ready model set is on disk.
class ModelPaths {
  const ModelPaths(
    this.directory, {
    this.version = 0,
    this.names = kModelFiles,
  });
  final String directory;
  final int version;
  final List<String> names;

  String _file(String name) => '$directory${Platform.pathSeparator}$name';
  String get encoder => _file('encoder.onnx');
  String get decoder => _file('decoder.onnx');
  String get joiner => _file('joiner.onnx');
  String get tokens => _file('tokens.txt');
  String get segmentation => _file('segmentation.onnx');
  String get embedding => _file('embedding.onnx');
  String get summary => _file('summary.gguf');

  bool get complete => names.every((n) => File(_file(n)).existsSync());
}

class ModelDownloadFailed implements Exception {
  const ModelDownloadFailed(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Keeps model sets under [root], one folder per version (`v1`, `v2`, …). A
/// folder counts only once it holds `ready.json`, which is written after
/// every file has been checked.
class ModelStore {
  ModelStore(
    this.root, {
    HttpClient? client,
    this.engines = kEngines,
    this.names = kModelFiles,
    this.listUrl = kModelListUrl,
  }) : _client =
           client ??
           (HttpClient()..findProxy = HttpClient.findProxyFromEnvironment);

  /// A store for the summary model, which lives apart from the speech
  /// models and is updated on its own.
  ModelStore.summary(Directory root, {HttpClient? client})
    : this(
        root,
        client: client,
        engines: kSummaryEngines,
        names: kSummaryFiles,
        listUrl: kSummaryListUrl,
      );

  final Directory root;
  final HttpClient _client;
  final Set<String> engines;
  final List<String> names;
  final String listUrl;

  ModelPaths _paths(int version) =>
      ModelPaths(_dir(version).path, version: version, names: names);

  String get _sep => Platform.pathSeparator;
  Directory _dir(int version) => Directory('${root.path}${_sep}v$version');
  File _ready(int version) => File('${_dir(version).path}${_sep}ready.json');

  List<int> _readyVersions() {
    if (!root.existsSync()) return const [];
    final versions = <int>[];
    for (final entry in root.listSync().whereType<Directory>()) {
      final name = entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      final version = name.startsWith('v')
          ? int.tryParse(name.substring(1))
          : null;
      if (version != null && _ready(version).existsSync()) {
        versions.add(version);
      }
    }
    return versions..sort();
  }

  /// The newest model set that is fully downloaded, or null.
  ModelPaths? current() {
    for (final version in _readyVersions().reversed) {
      final paths = _paths(version);
      if (paths.complete) return paths;
    }
    return null;
  }

  /// Removes everything except the newest ready set and any download still
  /// in progress for a newer one. Called at startup, never while a
  /// transcription could be reading the files.
  void tidy() {
    final keep = current()?.version;
    if (keep == null || !root.existsSync()) return;
    for (final entry in root.listSync().whereType<Directory>()) {
      final name = entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      final version = name.startsWith('v')
          ? int.tryParse(name.substring(1))
          : null;
      if (version != null && version < keep) {
        try {
          entry.deleteSync(recursive: true);
        } on FileSystemException {
          // Try again next time.
        }
      }
    }
  }

  /// Deletes every set here, downloaded or half downloaded.
  void removeAll() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  }

  /// Fetches the published model list. Returns it only if this app can use
  /// it and it is newer than [than]; any failure is "nothing new".
  Future<ModelSet?> newer(int than, {Uri? listUrl}) async {
    try {
      final request = await _client
          .getUrl(listUrl ?? Uri.parse(this.listUrl))
          .timeout(const Duration(seconds: 15));
      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );
      if (response.statusCode != 200) {
        await response.drain<void>();
        return null;
      }
      final text = await utf8
          .decodeStream(response)
          .timeout(const Duration(seconds: 15));
      if (text.length > 100000) return null;
      final set = ModelSet.parse(text, engines: engines, names: names);
      return set != null && set.version > than ? set : null;
    } catch (_) {
      return null;
    }
  }

  /// Downloads [set], resuming any earlier attempt, and checks every file's
  /// size and SHA-256 before the set counts as ready. [onProgress] gets the
  /// fraction of all bytes that are in place.
  Future<ModelPaths> download(
    ModelSet set, {
    void Function(double fraction)? onProgress,
  }) async {
    final dir = _dir(set.version)..createSync(recursive: true);
    var before = 0;
    for (final file in set.files) {
      final target = File('${dir.path}$_sep${file.name}');
      if (!(target.existsSync() && target.lengthSync() == file.size)) {
        await _fetch(file, target, (got) {
          onProgress?.call((before + got) / set.bytes);
        });
      }
      before += file.size;
      onProgress?.call(before / set.bytes);
    }
    _ready(set.version).writeAsStringSync(set.json, flush: true);
    return _paths(set.version);
  }

  /// [download] on a thread of its own. On the app's main thread the
  /// download shares time with drawing the screen and runs several times
  /// slower.
  Future<ModelPaths> downloadInBackground(
    ModelSet set, {
    void Function(double fraction)? onProgress,
  }) async {
    final port = ReceivePort();
    final done = Completer<ModelPaths>();
    final isolate = await Isolate.spawn(
      _backgroundDownload,
      (port.sendPort, root.path, set),
      onError: port.sendPort,
      onExit: port.sendPort,
    );
    final subscription = port.listen((message) {
      if (done.isCompleted) return;
      switch (message) {
        case final double fraction:
          onProgress?.call(fraction);
        case ('ready', String _):
          done.complete(_paths(set.version));
        case ('failed', final String reason):
          done.completeError(ModelDownloadFailed(reason));
        case [final Object error, ...]:
          done.completeError(ModelDownloadFailed('$error'));
        case null:
          done.completeError(
            const ModelDownloadFailed('The download stopped unexpectedly.'),
          );
      }
    });
    try {
      return await done.future;
    } finally {
      await subscription.cancel();
      port.close();
      isolate.kill();
    }
  }

  static Future<void> _backgroundDownload(
    (SendPort, String, ModelSet) args,
  ) async {
    final (port, root, set) = args;
    final store = ModelStore(Directory(root));
    try {
      var sent = -1;
      final paths = await store.download(
        set,
        onProgress: (fraction) {
          // A message per half percent is plenty for a progress bar.
          final step = (fraction * 200).floor();
          if (step != sent) {
            sent = step;
            port.send(fraction);
          }
        },
      );
      port.send(('ready', paths.directory));
    } on ModelDownloadFailed catch (error) {
      port.send(('failed', error.message));
    } on FileSystemException catch (error) {
      port.send(('failed', 'Could not save the model (${error.message}).'));
    } finally {
      store.close();
    }
  }

  Future<void> _fetch(
    ModelFile file,
    File target,
    void Function(int) onBytes,
  ) async {
    final part = File('${target.path}.part');
    var have = part.existsSync() ? part.lengthSync() : 0;
    if (have > file.size) {
      part.deleteSync();
      have = 0;
    }
    if (have < file.size) {
      final HttpClientResponse response;
      try {
        final request = await _client
            .getUrl(file.url)
            .timeout(const Duration(seconds: 30));
        if (have > 0) {
          request.headers.set(HttpHeaders.rangeHeader, 'bytes=$have-');
        }
        response = await request.close().timeout(const Duration(seconds: 30));
      } on Exception catch (error) {
        throw ModelDownloadFailed(
          'Could not reach the download server ($error).',
        );
      }
      if (response.statusCode == 200) {
        // The server ignored the range: start again.
        have = 0;
      } else if (response.statusCode != 206) {
        await response.drain<void>();
        throw ModelDownloadFailed(
          'The download server answered ${response.statusCode} for ${file.name}.',
        );
      }
      final sink = part.openWrite(
        mode: have > 0 ? FileMode.append : FileMode.write,
      );
      try {
        await for (final chunk in response.timeout(
          const Duration(seconds: 60),
        )) {
          sink.add(chunk);
          have += chunk.length;
          onBytes(have);
        }
      } on Exception catch (error) {
        throw ModelDownloadFailed('The download was interrupted ($error).');
      } finally {
        await sink.flush();
        await sink.close();
      }
    }
    if (part.lengthSync() != file.size) {
      // Short: keep the part so the next attempt resumes.
      if (part.lengthSync() > file.size) part.deleteSync();
      throw const ModelDownloadFailed('The download was cut short.');
    }
    final digest = await sha256.bind(part.openRead()).first;
    if (digest.toString() != file.sha256) {
      part.deleteSync();
      throw ModelDownloadFailed('${file.name} arrived damaged. Try again.');
    }
    part.renameSync(target.path);
  }

  void close() => _client.close(force: true);
}
