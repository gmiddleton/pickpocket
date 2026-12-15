import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pickpocket/app_state.dart';
import 'package:pickpocket/speech/model_store.dart';
import 'package:pickpocket/store.dart';

/// A tiny download server holding one made-up model set per version.
class FakeHost {
  late HttpServer server;
  final Map<String, List<int>> files = {};
  String? list;
  int requests = 0;

  /// Bytes to send before dropping the connection, once.
  int? cutAfter;
  bool honourRanges = true;

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      requests++;
      final name = request.uri.pathSegments.last;
      final response = request.response;
      if (name == 'models.json') {
        if (list == null) {
          response.statusCode = 404;
        } else {
          response.write(list);
        }
        return response.close();
      }
      final body = files[name];
      if (body == null) {
        response.statusCode = 404;
        return response.close();
      }
      var from = 0;
      final range = request.headers.value(HttpHeaders.rangeHeader);
      if (range != null && honourRanges) {
        from = int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)!.group(1)!);
        response.statusCode = 206;
      }
      final cut = cutAfter;
      if (cut != null) {
        cutAfter = null;
        // Promise the whole file, send part of it, then hang up.
        final status = response.statusCode == 206
            ? '206 Partial Content'
            : '200 OK';
        final socket = await response.detachSocket(writeHeaders: false);
        socket.write(
          'HTTP/1.1 $status\r\nContent-Length: ${body.length - from}\r\n\r\n',
        );
        socket.add(body.sublist(from, from + cut));
        await socket.flush();
        socket.destroy();
        return;
      }
      response.add(body.sublist(from));
      return response.close();
    });
  }

  Uri url(String name) => Uri.parse('http://127.0.0.1:${server.port}/$name');

  /// Makes a model set whose files are served from here.
  ModelSet publish(
    int version, {
    String engine = 'nemo_transducer',
    int format = 1,
  }) {
    final entries = <String, Object?>{};
    for (final name in kModelFiles) {
      final body = utf8.encode('$name v$version ' * 2000);
      files['v$version-$name'] = body;
      entries[name] = {
        // parse() insists on https; the tests swap the scheme back below.
        'url': 'https://127.0.0.1:${server.port}/v$version-$name',
        'size': body.length,
        'sha256': sha256.convert(body).toString(),
      };
    }
    final text = jsonEncode({
      'format': format,
      'version': version,
      'name': 'Test model $version',
      'engine': engine,
      'files': entries,
    });
    final parsed = ModelSet.parse(text);
    if (parsed == null) return ModelSet(version, '', engine, const [], text);
    return ModelSet(parsed.version, parsed.name, parsed.engine, [
      for (final f in parsed.files)
        ModelFile(f.name, f.url.replace(scheme: 'http'), f.size, f.sha256),
    ], text);
  }

  Future<void> stop() => server.close(force: true);
}

void main() {
  late FakeHost host;
  late Directory temp;
  late ModelStore store;

  setUp(() async {
    host = FakeHost();
    await host.start();
    temp = Directory.systemTemp.createTempSync('pickpocket-models');
    store = ModelStore(Directory('${temp.path}/models'), client: HttpClient());
  });
  tearDown(() async {
    store.close();
    await host.stop();
    temp.deleteSync(recursive: true);
  });

  test('the list shipped in the app is valid and uses https', () {
    final set = ModelSet.parse(File('models.json').readAsStringSync())!;
    expect(set.version, greaterThanOrEqualTo(1));
    expect(set.files.map((f) => f.name), kModelFiles);
    expect(set.files.every((f) => f.url.scheme == 'https'), isTrue);
  });

  test('a list for a newer app is ignored, a broken one is an error', () {
    expect(host.publish(2, engine: 'something_new').files, isEmpty);
    expect(host.publish(2, format: 2).files, isEmpty);
    expect(
      () => ModelSet.parse('{"format":1,"engine":"nemo_transducer"}'),
      throwsFormatException,
    );
    expect(
      () => ModelSet.parse(
        jsonEncode({
          'format': 1,
          'version': 1,
          'engine': 'nemo_transducer',
          'files': {
            for (final n in kModelFiles)
              n: {'url': 'http://x/$n', 'size': 1, 'sha256': 'a' * 64},
          },
        }),
      ),
      throwsFormatException,
      reason: 'plain http is refused',
    );
  });

  test('downloads, checks and reports a model set', () async {
    final set = host.publish(1);
    expect(store.current(), isNull);
    final seen = <double>[];
    final paths = await store.download(set, onProgress: seen.add);
    expect(paths.complete, isTrue);
    expect(seen.last, 1.0);
    expect(store.current()!.version, 1);
    expect(File(paths.tokens).readAsBytesSync(), host.files['v1-tokens.txt']);
  });

  test('an interrupted download resumes where it stopped', () async {
    final set = host.publish(1);
    host.cutAfter = 5000;
    await expectLater(store.download(set), throwsA(isA<ModelDownloadFailed>()));
    expect(store.current(), isNull, reason: 'half a set is not a set');
    final part = File('${temp.path}/models/v1/encoder.onnx.part');
    expect(part.lengthSync(), 5000);
    final paths = await store.download(set);
    expect(
      File(paths.encoder).readAsBytesSync(),
      host.files['v1-encoder.onnx'],
    );
  });

  test('copes with a server that ignores resume requests', () async {
    final set = host.publish(1);
    host.cutAfter = 5000;
    await expectLater(store.download(set), throwsA(isA<ModelDownloadFailed>()));
    host.honourRanges = false;
    final paths = await store.download(set);
    expect(
      File(paths.encoder).readAsBytesSync(),
      host.files['v1-encoder.onnx'],
    );
  });

  test('a damaged file is rejected and never becomes ready', () async {
    final set = host.publish(1);
    host.files['v1-joiner.onnx'] = List.of(host.files['v1-joiner.onnx']!)
      ..[10] ^= 1;
    await expectLater(store.download(set), throwsA(isA<ModelDownloadFailed>()));
    expect(store.current(), isNull);
  });

  test('downloads on a background thread too', () async {
    final set = host.publish(1);
    final seen = <double>[];
    final paths = await store.downloadInBackground(set, onProgress: seen.add);
    expect(paths.complete, isTrue);
    expect(paths.version, 1);
    expect(seen, isNotEmpty);
    host.files['v1-joiner.onnx'] = [1, 2, 3];
    File(paths.joiner).deleteSync();
    await expectLater(
      store.downloadInBackground(set),
      throwsA(isA<ModelDownloadFailed>()),
    );
  });

  test('finds a newer published list, and only a newer one', () async {
    host.list = host.publish(2).json;
    final listUrl = host.url('models.json');
    expect((await store.newer(1, listUrl: listUrl))!.version, 2);
    expect(await store.newer(2, listUrl: listUrl), isNull);
    host.list = null;
    expect(
      await store.newer(1, listUrl: listUrl),
      isNull,
      reason: 'unreachable is not an error',
    );
  });

  group('app', () {
    AppState app(ModelSet builtIn, {required bool unmetered}) => AppState(
      Store(temp),
      builtInModels: builtIn,
      modelStore: store,
      modelListUrl: host.url('models.json'),
      unmetered: () async => unmetered,
      modelsInBackground: false,
    );

    test('first launch asks before downloading, even on Wi-Fi', () async {
      final state = app(host.publish(1), unmetered: true);
      await state.loadModels();
      expect(state.hasModels, isFalse);
      expect(state.modelWanted!.version, 1);
      expect(host.files.keys.where((k) => k.startsWith('v1')), isNotEmpty);
      await state.downloadModels();
      expect(state.hasModels, isTrue);
      expect(state.modelWanted, isNull);
    });

    test('a newer model is fetched by itself on Wi-Fi', () async {
      final v1 = host.publish(1);
      await store.download(v1);
      final v2 = host.publish(2);
      host.list = v2.json.replaceAll('https://', 'http://');
      // The published list must be https; serve one the app will accept.
      host.list = v2.json;
      final state = AppState(
        Store(temp),
        builtInModels: v1,
        modelStore: _Rewriting(store),
        modelListUrl: host.url('models.json'),
        unmetered: () async => true,
        modelsInBackground: false,
      );
      await state.loadModels();
      expect(state.modelVersion, 2);
      expect(state.modelWanted, isNull);
    });

    test(
      'on mobile data a newer model waits for a tap, the old one stays',
      () async {
        final v1 = host.publish(1);
        await store.download(v1);
        host.list = host.publish(2).json;
        final state = AppState(
          Store(temp),
          builtInModels: v1,
          modelStore: _Rewriting(store),
          modelListUrl: host.url('models.json'),
          unmetered: () async => false,
          modelsInBackground: false,
        );
        await state.loadModels();
        expect(state.modelVersion, 1);
        expect(state.modelWanted!.version, 2);
        await state.downloadModels();
        expect(state.modelVersion, 2);
      },
    );

    test(
      'a failed update keeps the working model and can be retried',
      () async {
        final v1 = host.publish(1);
        await store.download(v1);
        host.list = host.publish(2).json;
        host.cutAfter = 100;
        final state = AppState(
          Store(temp),
          builtInModels: v1,
          modelStore: _Rewriting(store),
          modelListUrl: host.url('models.json'),
          unmetered: () async => true,
          modelsInBackground: false,
        );
        await state.loadModels();
        expect(state.modelVersion, 1);
        expect(state.modelError, isNotNull);
        await state.downloadModels();
        expect(state.modelVersion, 2);
        expect(state.modelError, isNull);
      },
    );

    test('old sets are removed at the next start', () async {
      await store.download(host.publish(1));
      await store.download(host.publish(2));
      expect(Directory('${temp.path}/models/v1').existsSync(), isTrue);
      store.tidy();
      expect(Directory('${temp.path}/models/v1').existsSync(), isFalse);
      expect(store.current()!.version, 2);
    });
  });
}

/// The published list has https links; the test server speaks plain http.
class _Rewriting extends ModelStore {
  _Rewriting(this.inner) : super(inner.root, client: HttpClient());
  final ModelStore inner;

  @override
  Future<ModelPaths> download(
    ModelSet set, {
    void Function(double)? onProgress,
  }) => inner.download(
    ModelSet(set.version, set.name, set.engine, [
      for (final f in set.files)
        ModelFile(f.name, f.url.replace(scheme: 'http'), f.size, f.sha256),
    ], set.json),
    onProgress: onProgress,
  );
}
