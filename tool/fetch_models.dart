// Downloads the speech models to this computer, for running the app or the
// real-speech test without a phone. The app itself downloads them on first
// launch; nothing here ends up inside the APK.
//
//   dart run tool/fetch_models.dart [folder]     (default: models)
//
// Prints the folder to give to PICKPOCKET_MODELS.
import 'dart:io';

import 'package:pickpocket/speech/model_store.dart';

Future<void> main(List<String> args) async {
  final set = ModelSet.parse(File('models.json').readAsStringSync());
  if (set == null) {
    stderr.writeln('models.json is for a different version of the app.');
    exit(1);
  }
  final store = ModelStore(Directory(args.isEmpty ? 'models' : args.first));
  stdout.writeln('${set.name}: ${(set.bytes / 1e6).round()} MB');
  var shown = -1;
  try {
    final paths = await store.download(
      set,
      onProgress: (fraction) {
        final tenth = (fraction * 10).floor();
        if (tenth != shown) stdout.writeln('  ${tenth * 10}%');
        shown = tenth;
      },
    );
    final folder = Directory(paths.directory).absolute.path;
    stdout.writeln('Ready. PICKPOCKET_MODELS=$folder');
  } on ModelDownloadFailed catch (error) {
    stderr.writeln('$error Run this again to resume.');
    exitCode = 1;
  } finally {
    store.close();
  }
}
