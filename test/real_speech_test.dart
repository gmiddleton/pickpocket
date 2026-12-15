// Runs the real models on a real recording. Skipped unless both are given:
//   PICKPOCKET_MODELS=<the folder tool/fetch_models.dart printed>
//   PICKPOCKET_SAMPLE=<an mp3 file>
// On Linux, LD_LIBRARY_PATH must also point at the sherpa-onnx libraries.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pickpocket/speech/model_store.dart';
import 'package:pickpocket/speech/transcriber.dart';
import 'package:pickpocket/speech/transcript.dart';

void main() {
  final models = Platform.environment['PICKPOCKET_MODELS'];
  final sample = Platform.environment['PICKPOCKET_SAMPLE'];
  final speakers = int.tryParse(
    Platform.environment['PICKPOCKET_SPEAKERS'] ?? '',
  );

  test(
    'transcribes a recording with speaker labels',
    () async {
      final paths = ModelPaths(models!);
      final stages = <String>{};
      final clock = Stopwatch()..start();
      final transcript = await transcribe(
        TranscribeJob(
          mp3Path: sample!,
          encoder: paths.encoder,
          decoder: paths.decoder,
          joiner: paths.joiner,
          tokens: paths.tokens,
          segmentation: paths.segmentation,
          embedding: paths.embedding,
          speakers: speakers ?? 0,
        ),
        onProgress: (stage, fraction) => stages.add(stage),
      );
      // ignore: avoid_print
      print(
        '${transcript.seconds.toStringAsFixed(1)} s of audio in '
        '${(clock.elapsedMilliseconds / 1000).toStringAsFixed(1)} s, '
        '${transcript.speakers.length} speakers',
      );
      for (final turn in transcript.turns) {
        // ignore: avoid_print
        print(
          '[${formatClock(turn.start)}] ${transcript.nameOf(turn.speaker)}: '
          '${turn.text}',
        );
      }
      expect(transcript.turns, isNotEmpty);
      expect(stages, contains('Transcribing'));
    },
    skip: models == null || sample == null ? 'no models or sample given' : null,
    timeout: const Timeout(Duration(minutes: 20)),
  );
}
