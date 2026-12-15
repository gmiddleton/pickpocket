/// Turns "who spoke when" into pieces small enough for the speech model, and
/// the recognised pieces back into readable turns. No native code here.
library;

import 'dart:math';
import 'dart:typed_data';

import 'transcript.dart';

/// A stretch of audio, in seconds, attributed to one speaker.
class Span {
  const Span(this.start, this.end, this.speaker);
  final double start;
  final double end;
  final int speaker;
  double get length => end - start;
}

/// Whisper takes at most 30 s at a time.
const double kMaxChunk = 26;
const double _mergeUpTo = 24;
const double _mergeGap = 1.0;
const double _minChunk = 0.35;

/// Joins a speaker's consecutive segments into longer pieces (the speech
/// model does better with whole sentences than with fragments), drops slivers
/// too short to hold a word, and numbers speakers in order of appearance.
List<Span> planChunks(List<Span> segments, double audioSeconds) {
  final sorted =
      [
        for (final s in segments)
          Span(max(0, s.start), min(audioSeconds, s.end), s.speaker),
      ].where((s) => s.length > 0).toList()..sort((a, b) {
        final byStart = a.start.compareTo(b.start);
        return byStart != 0 ? byStart : a.end.compareTo(b.end);
      });

  final merged = <Span>[];
  for (final span in sorted) {
    final last = merged.isEmpty ? null : merged.last;
    if (last != null &&
        last.speaker == span.speaker &&
        span.start - last.end <= _mergeGap &&
        max(span.end, last.end) - last.start <= _mergeUpTo) {
      merged[merged.length - 1] = Span(
        last.start,
        max(span.end, last.end),
        last.speaker,
      );
    } else {
      merged.add(span);
    }
  }

  final order = <int, int>{};
  return [
    for (final span in merged)
      if (span.length >= _minChunk)
        Span(
          span.start,
          span.end,
          order.putIfAbsent(span.speaker, () => order.length),
        ),
  ];
}

/// Cuts pieces longer than [kMaxChunk] at the quietest moment in the second
/// half of each stretch, so a cut rarely lands inside a word.
List<Span> splitLong(List<Span> chunks, Float32List samples, int sampleRate) {
  final out = <Span>[];
  for (final chunk in chunks) {
    var start = chunk.start;
    while (chunk.end - start > kMaxChunk) {
      final cut = _quietest(samples, sampleRate, start + 14, start + 24);
      out.add(Span(start, cut, chunk.speaker));
      start = cut;
    }
    out.add(Span(start, chunk.end, chunk.speaker));
  }
  return out;
}

double _quietest(Float32List samples, int rate, double from, double to) {
  final frame = (rate * 0.05).round();
  var bestAt = from;
  var bestEnergy = double.infinity;
  for (
    var i = (from * rate).round();
    i + frame <= samples.length && i < to * rate;
    i += frame
  ) {
    var energy = 0.0;
    for (var j = i; j < i + frame; j++) {
      energy += samples[j] * samples[j];
    }
    if (energy < bestEnergy) {
      bestEnergy = energy;
      bestAt = (i + frame / 2) / rate;
    }
  }
  return bestAt;
}

/// Whisper describes non-speech as "(applause)" or "[MUSIC]"; that is not
/// something anyone said.
bool _isSoundNote(String text) =>
    RegExp(r'^(\s*[\(\[][^\)\]]*[\)\]]\s*)+$').hasMatch(text);

/// Joins consecutive pieces by the same speaker into one paragraph, up to
/// about a minute, so the transcript reads as turns rather than fragments.
List<Turn> joinTurns(List<Turn> pieces) {
  final turns = <Turn>[];
  for (final piece in pieces) {
    final text = piece.text.trim();
    if (text.isEmpty || _isSoundNote(text)) continue;
    final last = turns.isEmpty ? null : turns.last;
    if (last != null &&
        last.speaker == piece.speaker &&
        piece.start - last.end <= 2.0 &&
        piece.end - last.start <= 60) {
      turns[turns.length - 1] = Turn(
        start: last.start,
        end: piece.end,
        speaker: last.speaker,
        text: '${last.text} $text',
      );
    } else {
      turns.add(
        Turn(
          start: piece.start,
          end: piece.end,
          speaker: piece.speaker,
          text: text,
        ),
      );
    }
  }
  // Number speakers by first appearance among the turns that are left.
  final order = <int, int>{};
  return [
    for (final turn in turns)
      Turn(
        start: turn.start,
        end: turn.end,
        speaker: order.putIfAbsent(turn.speaker, () => order.length),
        text: turn.text,
      ),
  ];
}
