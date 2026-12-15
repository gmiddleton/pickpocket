// Compiles the small MP3 decoder (src/pp_mp3.c) for whatever platform is being
// built. Flutter runs this automatically; there is nothing to set up per OS.
import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final builder = CBuilder.library(
      name: 'pp_mp3',
      assetName: 'speech/mp3.dart',
      sources: ['src/pp_mp3.c'],
    );
    await builder.run(input: input, output: output);
  });
}
