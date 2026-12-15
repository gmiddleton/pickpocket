import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'mp3.dart';
import 'planner.dart';
import 'transcript.dart';

/// What to transcribe and how. Everything runs on this device.
class TranscribeJob {
  const TranscribeJob({
    required this.mp3Path,
    required this.encoder,
    required this.decoder,
    required this.tokens,
    required this.segmentation,
    required this.embedding,
    this.speakers = 0,
    this.language = '',
  });

  final String mp3Path;
  final String encoder;
  final String decoder;
  final String tokens;
  final String segmentation;
  final String embedding;

  /// How many people are talking, or 0 to work it out.
  final int speakers;

  /// A Whisper language code such as `en`, or empty to detect it.
  final String language;
}

typedef Progress = void Function(String stage, double fraction);

/// Transcribes in a background isolate so the app stays responsive.
Future<Transcript> transcribe(TranscribeJob job, {Progress? onProgress}) async {
  final port = ReceivePort();
  final done = Completer<Transcript>();
  final isolate = await Isolate.spawn(
    _worker,
    (port.sendPort, job),
    onError: port.sendPort,
    onExit: port.sendPort,
    errorsAreFatal: true,
  );
  final subscription = port.listen((message) {
    if (done.isCompleted) return;
    switch (message) {
      case (String stage, double fraction):
        onProgress?.call(stage, fraction);
      case Map<String, Object?> json:
        done.complete(Transcript.fromJson(json));
      case [final Object error, ...]:
        done.completeError(StateError('$error'));
      case null:
        done.completeError(StateError('Transcription stopped unexpectedly.'));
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

void _worker((SendPort, TranscribeJob) args) {
  final (port, job) = args;
  final transcript = transcribeSync(
    job,
    onProgress: (stage, fraction) => port.send((stage, fraction)),
  );
  port.send(transcript.toJson());
}

bool _bindingsReady = false;

/// The whole pipeline, blocking: decode the MP3, find who spoke when, then
/// recognise each speaker's stretches.
Transcript transcribeSync(TranscribeJob job, {Progress? onProgress}) {
  void report(String stage, double fraction) =>
      onProgress?.call(stage, fraction.clamp(0.0, 1.0));

  if (!_bindingsReady) {
    sherpa.initBindings();
    _bindingsReady = true;
  }
  final threads = min(4, max(1, Platform.numberOfProcessors));

  report('Reading audio', 0);
  final audio = decodeMp3(File(job.mp3Path).readAsBytesSync());
  try {
    final samples = audio.samples;

    report('Telling speakers apart', 0.02);
    var chunks = planChunks(
      _diarize(job, samples, threads, (f) {
        report('Telling speakers apart', 0.02 + 0.38 * f);
      }),
      audio.seconds,
    );
    if (chunks.isEmpty && audio.seconds >= 1) {
      // Nothing was recognised as speech; still try the whole recording.
      chunks = [Span(0, audio.seconds, 0)];
    }
    chunks = splitLong(chunks, samples, kSampleRate);

    Float32List slice(Span span) => Float32List.sublistView(
      samples,
      (span.start * kSampleRate).floor().clamp(0, samples.length),
      (span.end * kSampleRate).ceil().clamp(0, samples.length),
    );

    var language = job.language;
    if (language.isEmpty && chunks.isNotEmpty) {
      report('Detecting language', 0.4);
      final longest = chunks.reduce((a, b) => a.length >= b.length ? a : b);
      language = _detectLanguage(job, slice(longest), threads);
    }

    final recognizer = sherpa.OfflineRecognizer(
      sherpa.OfflineRecognizerConfig(
        model: sherpa.OfflineModelConfig(
          whisper: sherpa.OfflineWhisperModelConfig(
            encoder: job.encoder,
            decoder: job.decoder,
            language: language,
            task: 'transcribe',
          ),
          tokens: job.tokens,
          numThreads: threads,
          debug: false,
        ),
      ),
    );
    final pieces = <Turn>[];
    try {
      final total = chunks.fold<double>(0, (sum, c) => sum + c.length);
      var finished = 0.0;
      for (final chunk in chunks) {
        report('Transcribing', 0.42 + 0.58 * (total == 0 ? 1 : finished / total));
        final stream = recognizer.createStream();
        try {
          stream.acceptWaveform(samples: slice(chunk), sampleRate: kSampleRate);
          recognizer.decode(stream);
          pieces.add(
            Turn(
              start: chunk.start,
              end: chunk.end,
              speaker: chunk.speaker,
              text: recognizer.getResult(stream).text,
            ),
          );
        } finally {
          stream.free();
        }
        finished += chunk.length;
      }
    } finally {
      recognizer.free();
    }
    report('Transcribing', 1);
    return Transcript(
      turns: joinTurns(pieces),
      seconds: audio.seconds,
      language: language,
    );
  } finally {
    audio.dispose();
  }
}

List<Span> _diarize(
  TranscribeJob job,
  Float32List samples,
  int threads,
  void Function(double fraction) onProgress,
) {
  // The segmentation model needs a little audio to work with.
  if (samples.length < kSampleRate) return const [];
  final diarizer = sherpa.OfflineSpeakerDiarization(
    sherpa.OfflineSpeakerDiarizationConfig(
      segmentation: sherpa.OfflineSpeakerSegmentationModelConfig(
        pyannote: sherpa.OfflineSpeakerSegmentationPyannoteModelConfig(
          model: job.segmentation,
        ),
        numThreads: threads,
        debug: false,
      ),
      embedding: sherpa.SpeakerEmbeddingExtractorConfig(
        model: job.embedding,
        numThreads: threads,
        debug: false,
      ),
      clustering: sherpa.FastClusteringConfig(
        numClusters: job.speakers > 0 ? job.speakers : -1,
        threshold: 0.5,
      ),
      minDurationOn: 0.3,
      minDurationOff: 0.5,
    ),
  );
  try {
    final segments = diarizer.processWithCallback(
      samples: samples,
      callback: (done, total) {
        onProgress(total == 0 ? 1 : done / total);
        return 0;
      },
    );
    return [for (final s in segments) Span(s.start, s.end, s.speaker)];
  } finally {
    diarizer.free();
  }
}

String _detectLanguage(TranscribeJob job, Float32List samples, int threads) {
  final identifier = sherpa.SpokenLanguageIdentification(
    sherpa.SpokenLanguageIdentificationConfig(
      whisper: sherpa.SpokenLanguageIdentificationWhisperConfig(
        encoder: job.encoder,
        decoder: job.decoder,
      ),
      numThreads: threads,
      debug: false,
    ),
  );
  try {
    final stream = identifier.createStream();
    try {
      stream.acceptWaveform(samples: samples, sampleRate: kSampleRate);
      return identifier.compute(stream).lang;
    } finally {
      stream.free();
    }
  } catch (_) {
    return '';
  } finally {
    identifier.free();
  }
}
