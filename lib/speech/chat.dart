/// Questions about one recording, answered from its transcript by the same
/// on-device model that writes summaries.
///
/// The model reads the whole transcript before every answer, so only a
/// transcript that fits in what it can read at once can be asked about. The
/// transcript is given first and stays the same for the whole chat, so the
/// engine reads it once and only the new question after that.
library;

import 'dart:io';

import 'package:llamadart/llamadart.dart';

/// Shown wherever an answer is shown.
const String kChatWarning =
    'Answers are written by a small AI model on this device. It can miss '
    'things or get them wrong; check the transcript.';

/// How much the model can hold at once, in tokens: the transcript, the chat
/// so far and the answer. A short transcript gets the same as a summary,
/// which takes about 3 GB of memory; a longer one gets twice that, which
/// took about 4 GB when it was measured.
const int kChatContextSmall = 4096;
const int kChatContextLarge = 8192;

/// A transcript of at most this many characters gets [kChatContextSmall].
const int kChatSmallChars = 4000;

int chatContextFor(String transcript) => transcript.length <= kChatSmallChars
    ? kChatContextSmall
    : kChatContextLarge;

/// The longest transcript that can be asked about, in tokens. The rest of
/// what the model can hold is for the instructions, the answer and some of
/// the chat so far ([chatHistoryChars]).
int chatTranscriptTokens(int context) =>
    context <= kChatContextSmall ? 2200 : 5000;

/// How much of the chat so far the model is shown, in characters. Older
/// questions and answers stay on screen and saved, but are no longer read.
int chatHistoryChars(int context) => context <= kChatContextSmall ? 2500 : 4000;

/// A transcript with more characters than this is too long in any
/// language, so it is turned down without loading the model to count.
const int kChatMaxChars = 25000;

/// The longest question, in characters.
const int kChatQuestionChars = 500;

const int _answerTokens = 400;

class ChatMessage {
  const ChatMessage({required this.mine, required this.text});

  /// True for a question, false for the model's answer.
  final bool mine;
  final String text;

  Map<String, Object?> toJson() => {'mine': mine, 'text': text};

  factory ChatMessage.fromJson(Map<String, Object?> json) => ChatMessage(
    mine: json['mine'] as bool? ?? false,
    text: json['text'] as String? ?? '',
  );
}

/// One conversation about one recording.
class Chat {
  Chat({String? id, DateTime? started, List<ChatMessage>? messages})
    : id = id ?? '${DateTime.now().microsecondsSinceEpoch}',
      started = started ?? DateTime.now(),
      messages = messages ?? [];

  final String id;
  final DateTime started;
  final List<ChatMessage> messages;

  /// While the model is answering: what it has written so far. Not saved.
  String? answering;

  /// Why the last question got no answer. Not saved.
  String? error;

  /// What the chat is called in a list: its first question.
  String get title => messages.isEmpty ? 'New chat' : messages.first.text;

  Map<String, Object?> toJson() => {
    'id': id,
    'started': started.toUtc().toIso8601String(),
    'messages': [for (final message in messages) message.toJson()],
  };

  factory Chat.fromJson(Map<String, Object?> json) => Chat(
    id: json['id'] as String?,
    started: DateTime.tryParse(json['started'] as String? ?? '')?.toLocal(),
    messages: [
      for (final message in json['messages'] as List<Object?>? ?? const [])
        ChatMessage.fromJson(message as Map<String, Object?>),
    ],
  );
}

/// The end of [all] that the model is shown: always the newest question,
/// then as many earlier messages as fit in [chars], starting at a question.
List<ChatMessage> recentMessages(List<ChatMessage> all, {required int chars}) {
  if (all.isEmpty) return const [];
  var from = all.length - 1;
  var used = all.last.text.length;
  while (from > 0 && used + all[from - 1].text.length <= chars) {
    from--;
    used += all[from].text.length;
  }
  while (from < all.length - 1 && !all[from].mine) {
    from++;
  }
  return all.sublist(from);
}

/// The instructions and the transcript, as the model is given them.
String chatInstructions(String transcript) =>
    'You answer questions about the transcript of a recording, which is '
    'given below. Use only what the transcript says; never add facts. If '
    'the transcript does not say, answer that it does not say. Be brief. '
    'Answer in the language the question is asked in.\n\n'
    'Transcript:\n$transcript';

/// Thrown when a transcript is longer than the model can read at once.
class ChatTooLong implements Exception {
  const ChatTooLong();
  @override
  String toString() =>
      'This recording is too long to ask about: the model cannot read all '
      'of its transcript at once.';
}

/// The model, loaded and ready to answer. It is large, so it is opened for
/// the first question and closed when the chat is left.
abstract class ChatModel {
  /// Answers the last of [messages], a question, piece by piece as the
  /// model writes. Stops writing when the listener cancels.
  Stream<String> answer(String transcript, List<ChatMessage> messages);

  Future<void> close();
}

class LlamaChatModel implements ChatModel {
  LlamaChatModel._(this._engine, this._context);
  final LlamaEngine _engine;
  final int _context;

  /// The transcript already counted and found to fit.
  String? _fits;

  /// Loads the model with room for [context] tokens; see [chatContextFor].
  static Future<ChatModel> open(String modelPath, int context) async {
    final cores = Platform.numberOfProcessors;
    final threads = cores >= 8 ? 4 : (cores > 1 ? cores - 1 : 1);
    return LlamaChatModel._(
      await LlamaEngine.load(
        LlamaModel(ModelSource.path(modelPath)),
        // The same choices as for summaries; see summariser.dart.
        params: ModelParams(
          contextSize: context,
          device: ComputeDevice.cpu,
          gpuLayers: 0,
          useMmap: false,
          numberOfThreads: threads,
          numberOfThreadsBatch: threads,
        ),
      ),
      context,
    );
  }

  @override
  Stream<String> answer(String transcript, List<ChatMessage> messages) async* {
    if (_fits != transcript) {
      if (await _engine.getTokenCount(transcript) >
          chatTranscriptTokens(_context)) {
        throw const ChatTooLong();
      }
      _fits = transcript;
    }
    final chunks = _engine.create([
      LlamaChatMessage.fromText(
        role: LlamaChatRole.system,
        text: chatInstructions(transcript),
      ),
      for (final message in recentMessages(
        messages,
        chars: chatHistoryChars(_context),
      ))
        LlamaChatMessage.fromText(
          role: message.mine ? LlamaChatRole.user : LlamaChatRole.assistant,
          text: message.text,
        ),
    ], params: const GenerationParams(maxTokens: _answerTokens, temp: 0.2));
    await for (final chunk in chunks) {
      if (chunk.text.isNotEmpty) yield chunk.text;
    }
  }

  @override
  Future<void> close() => _engine.dispose();
}
