import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pickpocket/export_html.dart';
import 'package:pickpocket/speech/planner.dart';
import 'package:pickpocket/speech/transcript.dart';

void main() {
  test('joins a speaker\'s fragments and numbers speakers in order', () {
    final chunks = planChunks(const [
      Span(5.0, 7.0, 3),
      Span(0.5, 2.0, 7),
      Span(2.4, 4.0, 7),
      Span(4.1, 4.2, 9), // too short to hold a word
      Span(7.5, 9.0, 3),
    ], 10);
    expect(chunks.map((c) => (c.start, c.end, c.speaker)), [
      (0.5, 4.0, 0),
      (5.0, 9.0, 1),
    ]);
  });

  test('cuts long stretches where it is quiet', () {
    const rate = 16000;
    final samples = Float32List(rate * 60)..fillRange(0, rate * 60, 0.5);
    // Half a second of silence at 20 s and at 41 s.
    samples.fillRange(rate * 20, (rate * 20.5).round(), 0);
    samples.fillRange(rate * 41, (rate * 41.5).round(), 0);
    final parts = splitLong(const [Span(0, 60, 0)], samples, rate);
    expect(parts.length, 3);
    expect(parts[0].end, closeTo(20.0, 0.1));
    expect(parts[1].end, closeTo(41.0, 0.1));
    expect(parts.every((p) => p.length <= kMaxChunk), isTrue);
  });

  test('turns drop sound notes and renumber the speakers left', () {
    final turns = joinTurns([
      Turn(start: 0, end: 2, speaker: 0, text: ' (audience applauding) '),
      Turn(start: 2, end: 5, speaker: 1, text: 'Hello there.'),
      Turn(start: 5.5, end: 8, speaker: 1, text: 'How are you?'),
      Turn(start: 8, end: 9, speaker: 2, text: 'Fine (I think).'),
    ]);
    expect(turns.map((t) => (t.speaker, t.text)), [
      (0, 'Hello there. How are you?'),
      (1, 'Fine (I think).'),
    ]);
  });

  test('transcripts survive saving and loading', () {
    final transcript = Transcript(
      seconds: 65,
      language: 'en',
      speakerNames: {1: 'Grace'},
      turns: [Turn(start: 1, end: 2, speaker: 1, text: 'Hi')],
    );
    final loaded = Transcript.fromJson(transcript.toJson());
    expect(loaded.nameOf(1), 'Grace');
    expect(loaded.nameOf(0), 'Speaker 1');
    expect(loaded.turns.single.text, 'Hi');
    expect(formatClock(3725), '1:02:05');
  });

  test('HTML export escapes everything that was said or typed', () {
    final html = transcriptToHtml(
      Transcript(
        seconds: 12,
        language: 'en',
        speakerNames: {0: '<b>Mallory</b>'},
        turns: [
          Turn(start: 0, end: 3, speaker: 0, text: 'x < y & <script>alert(1)</script>'),
          Turn(start: 3, end: 6, speaker: 1, text: 'Agreed.'),
        ],
      ),
      title: 'Recording <1>',
    );
    expect(html, isNot(contains('<script')));
    expect(html, isNot(contains('<b>Mallory')));
    expect(html, contains('&lt;b&gt;Mallory&lt;/b&gt;'));
    expect(html, contains('x &lt; y &amp; &lt;script&gt;'));
    expect(html, contains('<title>Recording &lt;1&gt;</title>'));
    expect(html, contains('Speaker 2'));
    expect(html, isNot(contains('http')), reason: 'no external resources');
  });
}
