// Downloads the speech models that get bundled into the app.
//
//   dart run tool/fetch_models.dart                 (Whisper "base", ~190 MB)
//   dart run tool/fetch_models.dart --whisper tiny  (~135 MB, faster, rougher)
//   dart run tool/fetch_models.dart --whisper small (~405 MB, slower, better)
//
// Files land in assets/models/ under fixed names, so the app does not care
// which Whisper size was chosen. Run this once before building.
import 'dart:convert';
import 'dart:io';

const _hf = 'https://huggingface.co/csukuangfj';
const _gh = 'https://github.com/k2-fsa/sherpa-onnx/releases/download';

Map<String, String> sources(String whisper) => {
  // Speech to text: OpenAI Whisper (MIT), multilingual, 8-bit quantised.
  'whisper-encoder.onnx':
      '$_hf/sherpa-onnx-whisper-$whisper/resolve/main/$whisper-encoder.int8.onnx',
  'whisper-decoder.onnx':
      '$_hf/sherpa-onnx-whisper-$whisper/resolve/main/$whisper-decoder.int8.onnx',
  'whisper-tokens.txt':
      '$_hf/sherpa-onnx-whisper-$whisper/resolve/main/$whisper-tokens.txt',
  // Who is speaking when: pyannote segmentation 3.0 (MIT).
  'segmentation.onnx':
      '$_hf/sherpa-onnx-pyannote-segmentation-3-0/resolve/main/model.onnx',
  // Telling voices apart: 3D-Speaker ERes2Net (Apache-2.0).
  'embedding.onnx':
      '$_gh/speaker-recongition-models/'
      '3dspeaker_speech_eres2net_sv_en_voxceleb_16k.onnx',
};

Future<void> main(List<String> args) async {
  var whisper = 'base';
  final at = args.indexOf('--whisper');
  if (at >= 0 && at + 1 < args.length) whisper = args[at + 1];
  if (!const ['tiny', 'base', 'small'].contains(whisper)) {
    stderr.writeln('--whisper must be tiny, base or small.');
    exit(64);
  }

  final dir = Directory('assets/models')..createSync(recursive: true);
  final manifestFile = File('${dir.path}/manifest.json');
  Map<String, Object?> previous = {};
  if (manifestFile.existsSync()) {
    try {
      previous = jsonDecode(manifestFile.readAsStringSync());
    } catch (_) {}
  }
  final sameWhisper = previous['whisper'] == whisper;

  final client = HttpClient()..findProxy = HttpClient.findProxyFromEnvironment;
  final sizes = <String, int>{};
  try {
    for (final entry in sources(whisper).entries) {
      final file = File('${dir.path}/${entry.key}');
      final reusable = !entry.key.startsWith('whisper-') || sameWhisper;
      if (reusable && file.existsSync() && file.lengthSync() > 0) {
        stdout.writeln('have  ${entry.key}');
        sizes[entry.key] = file.lengthSync();
        continue;
      }
      stdout.write('fetch ${entry.key} ... ');
      final request = await client.getUrl(Uri.parse(entry.value));
      final response = await request.close();
      if (response.statusCode != 200) {
        stdout.writeln('failed');
        stderr.writeln('HTTP ${response.statusCode} for ${entry.value}');
        exit(1);
      }
      final partial = File('${file.path}.part');
      await response.pipe(partial.openWrite());
      partial.renameSync(file.path);
      sizes[entry.key] = file.lengthSync();
      stdout.writeln('${(sizes[entry.key]! / 1e6).toStringAsFixed(1)} MB');
    }
  } finally {
    client.close();
  }
  manifestFile.writeAsStringSync(
    const JsonEncoder.withIndent('  ').convert({
      'whisper': whisper,
      'files': sizes,
    }),
  );
  final total = sizes.values.fold<int>(0, (a, b) => a + b);
  stdout.writeln('Models ready: ${(total / 1e6).round()} MB in ${dir.path}');
}
