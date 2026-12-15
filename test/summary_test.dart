import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pickpocket/app_state.dart';
import 'package:pickpocket/export_html.dart';
import 'package:pickpocket/pocket/protocol.dart';
import 'package:pickpocket/speech/model_store.dart';
import 'package:pickpocket/speech/summariser.dart';
import 'package:pickpocket/speech/transcript.dart';
import 'package:pickpocket/store.dart';

Transcript _talk() => Transcript(
  seconds: 20,
  language: 'en',
  speakerNames: {0: 'Sven'},
  turns: [
    Turn(start: 0, end: 5, speaker: 0, text: 'Falukorv is the best.'),
    Turn(start: 5, end: 9, speaker: 1, text: 'A Cumberland beats it.'),
  ],
);

void main() {
  test('the model reads the transcript with names', () {
    expect(
      transcriptForSummary(_talk()),
      'Sven: Falukorv is the best.\nSpeaker 2: A Cumberland beats it.\n',
    );
  });

  test('long text is cut at line ends, and inside a line that is too long', () {
    final lines = [for (var i = 0; i < 10; i++) 'line $i ${'x' * 30}'];
    final parts = splitForSummary(lines.join('\n'), size: 100);
    expect(parts.every((p) => p.length <= 100), isTrue);
    expect(parts.join('\n').split('\n'), lines);

    final long = List.filled(50, 'word').join(' ');
    final cut = splitForSummary(long, size: 40);
    expect(cut.every((p) => p.length <= 40), isTrue);
    expect(cut.join(' '), long);
    expect(splitForSummary('  \n '), isEmpty);
  });

  test('a short transcript is summarised in one question', () async {
    final asked = <String>[];
    final summary = await summariseText('Hello there.', (prompt, max) async {
      asked.add(prompt);
      return prompt.startsWith('Which language') ? ' Swedish.' : 'A greeting.';
    });
    expect(summary, 'A greeting.');
    expect(asked.length, 2);
    expect(asked.first, contains('Hello there.'));
    expect(asked.last, contains('Hello there.'));
    expect(asked.last, endsWith('Write your answer in Swedish.'));
  });

  test(
    'a long transcript is summarised part by part, then as a whole',
    () async {
      final text = [for (var i = 0; i < 30; i++) 'Sentence number $i.']
          .join('\n');
      final asked = <String>[];
      final progress = <double>[];
      final summary = await summariseText(
        text,
        (prompt, max) async {
          asked.add(prompt);
          return prompt.startsWith('This is part') ? '- a point' : 'The whole.';
        },
        size: 100,
        onProgress: progress.add,
      );
      expect(summary, 'The whole.');
      final parts = asked.where((p) => p.startsWith('This is part')).length;
      expect(parts, greaterThan(3));
      expect(asked.last, contains('- a point\n\n- a point'));
      expect(asked.length, parts + 2, reason: 'language, parts, the whole');
      expect(progress.first, 0);
      expect(progress.last, lessThan(1));
      for (var i = 0; i < 30; i++) {
        expect(asked.take(parts).join(), contains('Sentence number $i.'));
      }
    },
  );

  test('notes too long for one question are shortened first', () async {
    final text = [for (var i = 0; i < 40; i++) 'Sentence number $i.']
        .join('\n');
    var rounds = 0;
    final summary = await summariseText(text, (prompt, max) async {
      if (prompt.startsWith('This is part')) return 'n' * 30;
      if (prompt.startsWith('These are notes on part')) {
        rounds++;
        return 'short';
      }
      return 'The whole.';
    }, size: 100);
    expect(summary, 'The whole.');
    expect(rounds, greaterThan(0));
  });

  test('what the model wrote is tidied', () {
    expect(
      cleanSummary(
        '<think>hm</think>\n## Summary\n**Two** butchers.\n- One\n* Two',
      ),
      'Summary\nTwo butchers.\n• One\n• Two',
    );
  });

  test('a summary is saved with the transcript and exported', () {
    final transcript = _talk()..summary = 'Two butchers <argue>.';
    final loaded = Transcript.fromJson(transcript.toJson());
    expect(loaded.summary, 'Two butchers <argue>.');
    expect(Transcript.fromJson(_talk().toJson()).summary, isNull);
    final html = transcriptToHtml(loaded, title: 'Talk');
    expect(html, contains('Two butchers &lt;argue&gt;.'));
    expect(html, contains('small AI model'));
    expect(
      transcriptToHtml(_talk(), title: 'Talk'),
      isNot(contains('Summary')),
    );
  });

  group('app', () {
    late Directory temp;
    const recording = Recording('2026-03-28', '20260328101500', 20);
    setUp(() => temp = Directory.systemTemp.createTempSync('pp-summary'));
    tearDown(() => temp.deleteSync(recursive: true));

    ModelSet builtIn() => ModelSet.parse(
      File('summary_model.json').readAsStringSync(),
      engines: kSummaryEngines,
      names: kSummaryFiles,
    )!;

    void installModel() {
      final dir = Directory('${temp.path}/summary-model/v1')
        ..createSync(recursive: true);
      File('${dir.path}/summary.gguf').writeAsStringSync('model');
      File('${dir.path}/ready.json').writeAsStringSync('{}');
    }

    final awake = <(bool, String?)>[];
    setUp(awake.clear);

    AppState app({String? answer}) {
      final store = Store(temp)
        ..saveAudio(recording, Uint8List(10))
        ..saveTranscript(recording, _talk());
      return AppState(
        store,
        builtInSummaryModel: builtIn(),
        summaryListUrl: Uri.parse('http://127.0.0.1:1/none'),
        unmetered: () async => true,
        modelsInBackground: false,
        keepAwake: (on, what) => awake.add((on, what)),
        summariser: (path, text, {onProgress}) async {
          expect(path, endsWith('summary.gguf'));
          expect(text, contains('Sven: Falukorv'));
          onProgress?.call(0.5);
          if (answer == null) throw StateError('out of memory');
          return answer;
        },
      );
    }

    Future<void> idle(AppState state) async {
      while (state.items.any((i) => i.busy)) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }

    test('the published list is one the app accepts', () {
      final set = builtIn();
      expect(set.files.single.name, 'summary.gguf');
      expect(ModelSet.parse(set.json), isNull, reason: 'not a speech model');
    });

    test(
      'without the model nothing is summarised, and it is offered',
      () async {
        final state = app(answer: 'x');
        await state.loadSummaryModel();
        expect(state.hasSummaryModel, isFalse);
        expect(state.summaryWanted!.version, 1);
        state.summarise(state.items.single);
        expect(state.items.single.busy, isFalse);
        expect(state.notices.single, contains('summary model'));
      },
    );

    test('a summary is written, shown and kept', () async {
      installModel();
      final state = app(answer: ' Two butchers disagree. ');
      await state.loadSummaryModel();
      expect(state.hasSummaryModel, isTrue);
      expect(state.summaryWanted, isNull);
      final item = state.items.single;
      state.summarise(item);
      expect(item.busy, isTrue);
      await idle(state);
      expect(item.error, isNull);
      expect(item.transcript!.summary, 'Two butchers disagree.');
      // The phone was kept awake for the work and released after it.
      expect(awake.first, (true, 'Waiting'));
      expect(awake, contains((true, 'Summarising')));
      expect(awake.last, (false, null));
      expect(awake.where((call) => !call.$1).length, 1);
      expect(
        Store(temp).loadTranscript(recording)!.summary,
        'Two butchers disagree.',
      );
    });

    test('a failure is reported and leaves the transcript alone', () async {
      installModel();
      final state = app();
      await state.loadSummaryModel();
      final item = state.items.single;
      state.summarise(item);
      await idle(state);
      expect(item.error, contains('out of memory'));
      expect(item.transcript!.summary, isNull);
    });

    test('the model can be removed', () async {
      installModel();
      final state = app(answer: 'x');
      await state.loadSummaryModel();
      state.removeSummaryModel();
      expect(state.hasSummaryModel, isFalse);
      expect(state.summaryWanted, isNotNull);
      expect(Directory('${temp.path}/summary-model').existsSync(), isFalse);
    });
  });
}
