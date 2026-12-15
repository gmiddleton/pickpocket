/// Writes a short summary of a transcript with a language model that runs
/// on this device.
///
/// The model is small, so a long transcript is summarised in parts: notes
/// are made on each part, then the notes are turned into one summary. The
/// splitting is plain Dart and is tested without a model.
library;

import 'dart:io';

import 'package:llamadart/llamadart.dart';

import 'transcript.dart';

/// How much text the model is given at once, in characters. With the
/// instructions and the answer this stays inside [_contextTokens] for
/// English and Swedish.
const int kSummaryChunk = 6000;
const int _contextTokens = 4096;

const String _system =
    'You summarise transcripts of recordings. Use only what the transcript '
    'says; never add facts. Be brief. Never translate: answer in the '
    'language you are told to.';

/// A phone has a few fast cores and several slow ones; the model runs best
/// on the fast ones only, with one core always left for the screen.
int get _threads {
  final cores = Platform.numberOfProcessors;
  return cores >= 8 ? 4 : (cores > 1 ? cores - 1 : 1);
}

/// Asks the model one question; [maxTokens] caps the answer.
typedef Ask = Future<String> Function(String prompt, int maxTokens);

/// The transcript as the model reads it: one line per turn, with names.
String transcriptForSummary(Transcript transcript) {
  final many = transcript.speakers.length > 1;
  final out = StringBuffer();
  for (final turn in transcript.turns) {
    final text = turn.text.trim();
    if (text.isEmpty) continue;
    out.writeln(many ? '${transcript.nameOf(turn.speaker)}: $text' : text);
  }
  return '$out';
}

/// Cuts [text] into pieces of at most [size] characters, at line ends where
/// it can, then at spaces.
List<String> splitForSummary(String text, {int size = kSummaryChunk}) {
  final parts = <String>[];
  var current = StringBuffer();
  void close() {
    if (current.isNotEmpty) parts.add('$current'.trim());
    current = StringBuffer();
  }

  for (var line in text.split('\n')) {
    line = line.trim();
    if (line.isEmpty) continue;
    while (line.length > size) {
      close();
      var cut = line.lastIndexOf(' ', size);
      if (cut <= 0) cut = size;
      parts.add(line.substring(0, cut).trim());
      line = line.substring(cut).trim();
    }
    if (current.length + line.length + 1 > size) close();
    current.writeln(line);
  }
  close();
  return parts;
}

/// Asks the model which language [text] is in. Small models drift into
/// English, or into whatever language the instructions mention, unless they
/// are told the language by name, last, after the text.
Future<String> _languageRule(String text, Ask ask) async {
  // A piece from the middle: openings are often small talk.
  final from = text.length > 1500 ? (text.length - 1500) ~/ 2 : 0;
  final sample = text.substring(
    from,
    text.length > from + 1500 ? from + 1500 : text.length,
  );
  final answer = await ask(
    'Which language is most of this text written in? Answer with the '
    'English name of the language only, one word.\n\n$sample',
    8,
  );
  final name = RegExp(r'[A-Za-z]{3,20}').firstMatch(answer)?.group(0);
  return name == null
      ? '\n\nAnswer in the same language as the text above.'
      : '\n\nWrite your answer in $name.';
}

/// Summarises [text] by asking [ask]. [onProgress] gets a fraction as the
/// parts of a long text are worked through.
Future<String> summariseText(
  String text,
  Ask ask, {
  int size = kSummaryChunk,
  void Function(double fraction)? onProgress,
}) async {
  var parts = splitForSummary(text, size: size);
  if (parts.isEmpty) return '';
  final language = await _languageRule(text, ask);
  // Notes on each part, and notes on the notes while they are still too
  // long to read in one go. Each round is much shorter than the last.
  var first = true;
  while (parts.length > 1) {
    final notes = <String>[];
    for (var i = 0; i < parts.length; i++) {
      if (first) onProgress?.call(i / (parts.length + 1));
      notes.add(
        await ask(
          first
              ? 'This is part ${i + 1} of ${parts.length} of a long '
                    'transcript. List its main points as 3 to 5 short bullet '
                    'points.\n\n${parts[i]}$language'
              : 'These are notes on part of a long transcript. Shorten them '
                    'to the 5 most important bullet points.\n\n${parts[i]}'
                    '$language',
          300,
        ),
      );
    }
    if (first) onProgress?.call(parts.length / (parts.length + 1));
    final joined = notes.join('\n\n');
    final next = splitForSummary(joined, size: size);
    if (next.length == 1) {
      return ask(
        'These are notes on consecutive parts of one long transcript. Write '
        'a summary of the whole: a one-sentence overview, then 5 to 8 bullet '
        'points with the main points, decisions and actions.\n\n$joined'
        '$language',
        500,
      );
    }
    if (next.length >= parts.length) {
      // Not getting shorter; stop rather than loop for ever.
      throw StateError('The recording is too long to summarise.');
    }
    parts = next;
    first = false;
  }
  return ask(
    'Summarise this transcript: a one-sentence overview, then 3 to 6 bullet '
    'points with the main points, decisions and actions.\n\n${parts.single}'
    '$language',
    400,
  );
}

/// Tidies what the model wrote: no thinking-aloud block, no Markdown bold.
String cleanSummary(String raw) => raw
    .replaceAll(RegExp(r'<think>.*?</think>', dotAll: true), '')
    .replaceAll('**', '')
    .replaceAll(RegExp(r'^\s*[-*]\s+', multiLine: true), '• ')
    .replaceAll(RegExp(r'^#+\s*', multiLine: true), '')
    .trim();

/// Loads the model at [modelPath], summarises [text] and frees the model
/// again; it is large, and nothing else needs it in between.
Future<String> summariseWithModel(
  String modelPath,
  String text, {
  void Function(double fraction)? onProgress,
}) async {
  final engine = await LlamaEngine.load(
    LlamaModel(ModelSource.path(modelPath)),
    // On the processor: graphics-chip support on phones is too uneven. Not
    // memory-mapped: mapped, the weights were held twice (5.5 GB at the
    // peak instead of 3 GB when this was measured).
    params: ModelParams(
      contextSize: _contextTokens,
      device: ComputeDevice.cpu,
      gpuLayers: 0,
      useMmap: false,
      numberOfThreads: _threads,
      numberOfThreadsBatch: _threads,
    ),
  );
  try {
    Future<String> ask(String prompt, int maxTokens) async {
      final answer = await engine.create([
        const LlamaChatMessage.fromText(
          role: LlamaChatRole.system,
          text: _system,
        ),
        LlamaChatMessage.fromText(role: LlamaChatRole.user, text: prompt),
      ], params: GenerationParams(maxTokens: maxTokens, temp: 0.2)).text();
      return cleanSummary(answer);
    }

    return await summariseText(text, ask, onProgress: onProgress);
  } finally {
    await engine.dispose();
  }
}
