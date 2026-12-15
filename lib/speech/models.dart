import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Where the bundled speech models are on disk.
class ModelPaths {
  const ModelPaths(this.directory);
  final String directory;

  String _file(String name) => '$directory${Platform.pathSeparator}$name';
  String get encoder => _file('whisper-encoder.onnx');
  String get decoder => _file('whisper-decoder.onnx');
  String get tokens => _file('whisper-tokens.txt');
  String get segmentation => _file('segmentation.onnx');
  String get embedding => _file('embedding.onnx');

  static const List<String> files = [
    'whisper-encoder.onnx',
    'whisper-decoder.onnx',
    'whisper-tokens.txt',
    'segmentation.onnx',
    'embedding.onnx',
  ];

  bool get complete => files.every((name) => File(_file(name)).existsSync());
}

class ModelsMissing implements Exception {
  @override
  String toString() =>
      'The speech models are not in this build. Run '
      '"dart run tool/fetch_models.dart" and build the app again.';
}

const String _assetDir = 'assets/models';

/// Finds the models that ship inside the app.
///
/// On desktop and iOS, bundled assets are ordinary files and are used where
/// they are. On Android they are packed inside the APK, so they are copied to
/// app storage once (and again after an update that changes them).
Future<ModelPaths> locateModels() async {
  final override = Platform.environment['PICKPOCKET_MODELS'];
  if (override != null && ModelPaths(override).complete) {
    return ModelPaths(override);
  }

  final sep = Platform.pathSeparator;
  final exeDir = File(Platform.resolvedExecutable).parent.path;
  final assetRoot = switch (Platform.operatingSystem) {
    'linux' || 'windows' => '$exeDir${sep}data${sep}flutter_assets',
    'macos' =>
      '${File(Platform.resolvedExecutable).parent.parent.path}'
          '/Frameworks/App.framework/Resources/flutter_assets',
    'ios' => '$exeDir/Frameworks/App.framework/flutter_assets',
    _ => null,
  };
  if (assetRoot != null) {
    final bundled = ModelPaths('$assetRoot$sep${_assetDir.replaceAll('/', sep)}');
    if (bundled.complete) return bundled;
  }

  final String manifest;
  try {
    manifest = await rootBundle.loadString('$_assetDir/manifest.json');
  } catch (_) {
    throw ModelsMissing();
  }
  final support = await getApplicationSupportDirectory();
  final target = Directory('${support.path}${sep}models');
  final paths = ModelPaths(target.path);
  final marker = File('${target.path}${sep}manifest.json');
  if (paths.complete &&
      marker.existsSync() &&
      marker.readAsStringSync() == manifest) {
    return paths;
  }
  target.createSync(recursive: true);
  if (marker.existsSync()) marker.deleteSync();
  final names = (jsonDecode(manifest) as Map<String, Object?>)['files'] as Map;
  for (final name in ModelPaths.files) {
    if (!names.containsKey(name)) throw ModelsMissing();
    final ByteData data;
    try {
      data = await rootBundle.load('$_assetDir/$name');
    } catch (_) {
      throw ModelsMissing();
    }
    await File('${target.path}$sep$name').writeAsBytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      flush: true,
    );
    rootBundle.evict('$_assetDir/$name');
  }
  marker.writeAsStringSync(manifest, flush: true);
  return paths;
}
