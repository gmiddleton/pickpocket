import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pickpocket/app_state.dart';
import 'package:pickpocket/pocket/protocol.dart';
import 'package:pickpocket/speech/chat.dart';
import 'package:pickpocket/speech/transcript.dart';
import 'package:pickpocket/store.dart';

Transcript _talk({int turns = 2}) => Transcript(
  seconds: 20,
  language: 'en',
  speakerNames: {0: 'Sven'},
  turns: [
    for (var i = 0; i < turns; i += 2) ...[
      Turn(start: 0, end: 5, speaker: 0, text: 'Falukorv is the best.'),
      Turn(start: 5, end: 9, speaker: 1, text: 'A Cumberland beats it.'),
    ],
  ],
);

/// Stands in for the model: answers with [pieces], or fails with [fails].
class _FakeModel implements ChatModel {
  _FakeModel(this.pieces, {this.fails, this.hold});
  final List<String> pieces;
  final Object? fails;

  /// If given, the answer pauses after its first piece until this completes.
  final Completer<void>? hold;
  final asked = <(String, List<String>)>[];
  var closed = 0;

  @override
  Stream<String> answer(String transcript, List<ChatMessage> messages) async* {
    asked.add((transcript, [for (final m in messages) m.text]));
    if (fails != null) throw fails!;
    for (final piece in pieces) {
      yield piece;
      if (piece == pieces.first) await hold?.future;
    }
  }

  @override
  Future<void> close() async => closed++;
}

void main() {
  test('a chat is saved and read back', () {
    final chat = Chat(id: '7', started: DateTime.utc(2026, 12, 23, 9, 30))
      ..messages.addAll(const [
        ChatMessage(mine: true, text: 'Who likes falukorv?'),
        ChatMessage(mine: false, text: 'Sven <does>.'),
      ])
      ..answering = 'half'
      ..error = 'gone';
    final back = Chat.fromJson(chat.toJson());
    expect(back.id, '7');
    expect(back.started.toUtc(), DateTime.utc(2026, 12, 23, 9, 30));
    expect(back.title, 'Who likes falukorv?');
    expect(back.messages.map((m) => (m.mine, m.text)), [
      (true, 'Who likes falukorv?'),
      (false, 'Sven <does>.'),
    ]);
    // What was only on screen is not kept.
    expect(back.answering, isNull);
    expect(back.error, isNull);
  });

  test('the model is shown the newest messages that fit', () {
    ChatMessage q(String text) => ChatMessage(mine: true, text: text);
    ChatMessage a(String text) => ChatMessage(mine: false, text: text);
    final all = [q('one'), a('x' * 50), q('two'), a('y' * 50), q('three')];
    List<String> shown(int chars) => [
      for (final m in recentMessages(all, chars: chars)) m.text,
    ];
    expect(shown(1000).length, 5);
    // Room for the last answer but not the question before the one before.
    expect(shown(60), ['two', 'y' * 50, 'three']);
    // An answer is never shown without its question.
    expect(shown(56), ['three']);
    // The question being asked is always shown.
    expect(shown(1), ['three']);
    expect(recentMessages(const [], chars: 10), isEmpty);
  });

  test('the transcript comes before anything that changes', () {
    final text = chatInstructions('Sven: Falukorv.');
    expect(text, endsWith('Transcript:\nSven: Falukorv.'));
    // A short transcript takes no more memory than a summary does.
    expect(chatContextFor('x' * kChatSmallChars), kChatContextSmall);
    expect(chatContextFor('x' * (kChatSmallChars + 1)), kChatContextLarge);
  });

  group('app', () {
    late Directory temp;
    late _FakeModel model;
    var opened = 0;
    const recording = Recording('2026-03-28', '20260328101500', 20);
    setUp(() {
      temp = Directory.systemTemp.createTempSync('pp-chat');
      opened = 0;
    });
    tearDown(() => temp.deleteSync(recursive: true));

    AppState app({
      List<String> pieces = const ['Sven ', '**does**.'],
      Object? fails,
      Completer<void>? hold,
      bool withModel = true,
      Transcript? transcript,
    }) {
      if (withModel) {
        final dir = Directory('${temp.path}/summary-model/v1')
          ..createSync(recursive: true);
        File('${dir.path}/summary.gguf').writeAsStringSync('model');
        File('${dir.path}/ready.json').writeAsStringSync('{}');
      }
      model = _FakeModel(pieces, fails: fails, hold: hold);
      final store = Store(temp)
        ..saveAudio(recording, Uint8List(10))
        ..saveTranscript(recording, transcript ?? _talk());
      return AppState(
        store,
        summaryListUrl: Uri.parse('http://127.0.0.1:1/none'),
        unmetered: () async => true,
        modelsInBackground: false,
        keepAwake: (on, what) {},
        openChatModel: (path, context) async {
          expect(context, kChatContextSmall);
          expect(path, endsWith('summary.gguf'));
          opened++;
          return model;
        },
      );
    }

    test('a question is answered, shown as it is written, and kept', () async {
      final hold = Completer<void>();
      final state = app(hold: hold);
      await state.loadSummaryModel();
      final item = state.items.single;
      expect(state.chatsOf(item), isEmpty);
      expect(state.cannotAsk(item), isNull);

      final chat = Chat();
      final answered = state.ask(item, chat, '  Who likes falukorv? ');
      expect(item.busy, isTrue);
      expect(chat.answering, '');
      // Saved from the first question on, before any answer.
      expect(Store(temp).loadChats(recording).single.title, chat.title);
      while (chat.answering == '') {
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
      expect(chat.answering, 'Sven');
      hold.complete();
      expect(await answered, isTrue);

      expect(item.busy, isFalse);
      expect(chat.answering, isNull);
      expect(chat.error, isNull);
      expect(chat.messages.map((m) => m.text), [
        'Who likes falukorv?',
        'Sven does.',
      ]);
      expect(model.asked.single.$1, contains('Sven: Falukorv is the best.'));
      expect(model.asked.single.$2, ['Who likes falukorv?']);

      // A second question uses the model already open and sees the first.
      expect(await state.ask(item, chat, 'And Cumberland?'), isTrue);
      expect(opened, 1);
      expect(model.asked.last.$2, [
        'Who likes falukorv?',
        'Sven does.',
        'And Cumberland?',
      ]);

      // Leaving the chat frees the model.
      state.closeChat();
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(model.closed, 1);

      // It is all there the next time the app starts.
      final again = Store(temp).loadChats(recording);
      expect(again.single.id, chat.id);
      expect(again.single.messages.length, 4);
      expect(
        File('${temp.path}/recordings/2026-03-28/20260328101500.json')
            .existsSync(),
        isTrue,
      );
    });

    test('a chat can be deleted, and the newest is listed first', () async {
      final state = app();
      await state.loadSummaryModel();
      final item = state.items.single;
      final first = Chat(), second = Chat();
      await state.ask(item, first, 'One?');
      await state.ask(item, second, 'Two?');
      expect(state.chatsOf(item), [second, first]);
      final file = Store(temp).chatsFile(recording);
      expect(file.existsSync(), isTrue);

      state.deleteChat(item, first);
      expect(Store(temp).loadChats(recording).single.title, 'Two?');
      state.deleteChat(item, second);
      expect(state.chatsOf(item), isEmpty);
      expect(file.existsSync(), isFalse);
    });

    test('an answer can be stopped, and what was written is kept', () async {
      final hold = Completer<void>();
      final state = app(pieces: ['Sven ', 'does ', 'not.'], hold: hold);
      await state.loadSummaryModel();
      final item = state.items.single;
      final chat = Chat();
      final answered = state.ask(item, chat, 'Who?');
      while (chat.answering == '') {
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
      state.stopAnswer();
      hold.complete();
      expect(await answered, isTrue);
      expect(chat.messages.last.text, 'Sven');
      expect(chat.error, isNull);
    });

    test('a failure is reported and the question is not kept', () async {
      final state = app(fails: StateError('out of memory'));
      await state.loadSummaryModel();
      final item = state.items.single;
      final chat = Chat();
      expect(await state.ask(item, chat, 'Who?'), isFalse);
      expect(chat.error, contains('out of memory'));
      expect(chat.messages, isEmpty);
      expect(item.busy, isFalse);
      expect(state.chatsOf(item), isEmpty);
      expect(Store(temp).loadChats(recording), isEmpty);
      // The model is closed, so the next question starts afresh.
      expect(model.closed, 1);
    });

    test(
      'nothing is asked without the model or of too long a recording',
      () async {
        final state = app(withModel: false);
        await state.loadSummaryModel();
        final item = state.items.single;
        expect(await state.ask(item, Chat(), 'Who?'), isFalse);
        expect(state.notices.single, contains('summary model'));
        expect(opened, 0);

        final long = app(transcript: _talk(turns: 1200));
        expect(long.cannotAsk(long.items.single), contains('too long'));
      },
    );

    test('chats go when the recording is removed from the phone', () async {
      final state = app();
      await state.loadSummaryModel();
      final item = state.items.single;
      await state.ask(item, Chat(), 'Who?');
      state.deleteLocal(item);
      expect(Store(temp).chatsFile(recording).existsSync(), isFalse);
      expect(
        Directory('${temp.path}/recordings/2026-03-28').existsSync(),
        isFalse,
      );
    });
  });
}
