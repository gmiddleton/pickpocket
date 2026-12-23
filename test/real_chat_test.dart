// Asks the real model about a transcript. Skipped unless it is given:
//   PICKPOCKET_SUMMARY_MODEL=<the .gguf file>
// PICKPOCKET_CHAT_REPEAT=<n> repeats the conversation to make a longer
// transcript, to see how long the model takes to read one.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pickpocket/speech/chat.dart';

const _english = '''
Arthur: Right, the Cumberland is the king of sausages. Coarse pork, black pepper, sold in a coil.
Sven: A coil. In Sweden we have falukorv, and it has been made since the sixteen hundreds in Falun.
Arthur: Falukorv is a big pink tube, Sven. You slice it and fry it.
Sven: Yes, with macaroni. Children love it. What do you eat with yours?
Arthur: Mash and onion gravy. Bangers and mash.
Sven: Fine. We order forty kilos of Cumberland and twenty of falukorv for Saturday, and see which sells out.
Arthur: Deal. The loser buys lunch on Monday.
''';

const _swedish = '''
Anna: Vi måste bestämma när vi flyttar kontoret. Hyresavtalet går ut den sista mars.
Erik: Då föreslår jag att vi flyttar helgen den fjortonde mars, så har vi två veckors marginal.
Anna: Bra. Flyttfirman kostar tjugotvå tusen kronor, jag har fått offerten.
Erik: Jag tar hand om nätverket och ringer bredbandsbolaget på måndag.
Anna: Och jag beställer nya skrivbord, tolv stycken.
''';

void main() {
  final path = Platform.environment['PICKPOCKET_SUMMARY_MODEL'];
  final repeat = int.tryParse(
    Platform.environment['PICKPOCKET_CHAT_REPEAT'] ?? '',
  );

  test(
    'answers questions about a transcript',
    () async {
      final clock = Stopwatch()..start();
      final english = _english * (repeat ?? 1);
      final context = chatContextFor(english);
      final model = await LlamaChatModel.open(path!, context);
      stdout.writeln('loaded in ${clock.elapsed.inSeconds} s');

      Future<String> ask(String transcript, List<ChatMessage> chat) async {
        clock.reset();
        int? first;
        final out = StringBuffer();
        await for (final piece in model.answer(transcript, chat)) {
          first ??= clock.elapsedMilliseconds;
          out.write(piece);
        }
        stdout.writeln(
          '> ${chat.last.text}\n$out\n'
          '(first word after ${first! / 1000} s, done after '
          '${clock.elapsedMilliseconds / 1000} s)\n',
        );
        chat.add(ChatMessage(mine: false, text: '$out'));
        return '$out';
      }

      ChatMessage q(String text) => ChatMessage(mine: true, text: text);
      stdout.writeln(
        'transcript: ${english.length} characters, context $context',
      );
      final chat = [q('How much falukorv did they order?')];
      expect(
        await ask(english, chat),
        anyOf(contains('20'), contains('wenty')),
      );
      chat.add(q('And who pays for lunch?'));
      expect((await ask(english, chat)).toLowerCase(), contains('los'));
      chat.add(q('What is the weather like?'));
      await ask(english, chat);

      final other = [q('När flyttar de och vad kostar det?')];
      final answer = await ask(_swedish, other);
      expect(answer, anyOf(contains('14'), contains('fjortonde')));
      await model.close();
    },
    skip: path == null ? 'no model given' : false,
    timeout: const Timeout(Duration(minutes: 30)),
  );
}
