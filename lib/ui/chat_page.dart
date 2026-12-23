import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../speech/chat.dart';

/// Questions about one recording: the saved chats, and one chat open.
/// A recording with no chats yet opens straight into a new one.
class AskPage extends StatefulWidget {
  const AskPage({super.key, required this.state, required this.item});
  final AppState state;
  final Item item;

  @override
  State<AskPage> createState() => _AskPageState();
}

class _AskPageState extends State<AskPage> {
  /// The chat on screen, or null while the list of chats is.
  Chat? _chat;
  final _input = TextEditingController();

  AppState get _state => widget.state;
  Item get _item => widget.item;

  @override
  void initState() {
    super.initState();
    if (_state.chatsOf(_item).isEmpty) _chat = Chat();
  }

  @override
  void dispose() {
    // The model takes about 3 GB while it is loaded.
    _state.closeChat();
    _input.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final chat = _chat;
    final question = _input.text.trim();
    if (chat == null || question.isEmpty || _item.busy) return;
    _input.clear();
    final answered = await _state.ask(_item, chat, question);
    // A question that got no answer goes back in the box to try again.
    if (!answered && mounted && _input.text.isEmpty) _input.text = question;
  }

  Future<void> _delete(Chat chat) async {
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this chat?'),
        content: Text(chat.title, maxLines: 3, overflow: TextOverflow.ellipsis),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (go != true || !mounted) return;
    _state.deleteChat(_item, chat);
    if (_state.chatsOf(_item).isEmpty) {
      Navigator.pop(context);
    } else if (chat == _chat) {
      setState(() => _chat = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _state,
      builder: (context, _) {
        final chats = _state.chatsOf(_item);
        final chat = _chat;
        return PopScope(
          // Back from a chat goes to the list of chats, if there is one.
          canPop: chat == null || chats.isEmpty,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) setState(() => _chat = null);
          },
          child: Scaffold(
            appBar: AppBar(
              title: Text(chat == null ? 'Chats' : 'Ask'),
              actions: [
                if (chat != null && chats.contains(chat))
                  IconButton(
                    tooltip: 'Delete this chat',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: _item.busy ? null : () => _delete(chat),
                  ),
              ],
            ),
            floatingActionButton: chat == null
                ? FloatingActionButton.extended(
                    icon: const Icon(Icons.add),
                    label: const Text('New chat'),
                    onPressed: () => setState(() => _chat = Chat()),
                  )
                : null,
            body: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: chat == null ? _list(chats) : _conversation(chat),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _list(List<Chat> chats) {
    final words = MaterialLocalizations.of(context);
    return ListView(
      padding: const EdgeInsets.only(bottom: 88),
      children: [
        for (final chat in chats)
          ListTile(
            leading: const Icon(Icons.forum_outlined),
            title: Text(
              chat.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              '${words.formatMediumDate(chat.started)}, '
              '${TimeOfDay.fromDateTime(chat.started).format(context)}',
            ),
            trailing: IconButton(
              tooltip: 'Delete this chat',
              icon: const Icon(Icons.delete_outline),
              onPressed: _item.busy ? null : () => _delete(chat),
            ),
            onTap: () => setState(() => _chat = chat),
          ),
      ],
    );
  }

  Widget _conversation(Chat chat) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final answering = chat.answering;
    final note = text.bodySmall?.copyWith(color: scheme.outline);
    // Newest at the bottom, and the bottom stays in view as an answer grows.
    final rows = <Widget>[
      Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Text(
          chat.messages.isEmpty
              ? 'Ask anything about this recording. The first answer takes '
                    'longest, because the model reads the whole transcript '
                    'first: up to a few minutes for a long one.'
                    '\n\n$kChatWarning'
              : kChatWarning,
          style: note,
        ),
      ),
      for (final message in chat.messages)
        _Bubble(mine: message.mine, text: message.text),
      if (answering != null && answering.isNotEmpty)
        _Bubble(mine: false, text: answering),
      if (answering != null && answering.isEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            children: [
              const SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  _item.activity == 'Waiting'
                      ? 'Waiting for other work to finish…'
                      : 'Reading the transcript…',
                  style: note,
                ),
              ),
            ],
          ),
        ),
      if (chat.error != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(chat.error!, style: TextStyle(color: scheme.error)),
        ),
    ];
    return Column(
      children: [
        Expanded(
          child: SelectionArea(
            child: ListView(
              reverse: true,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              children: rows.reversed.toList(),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
          child: !_state.hasSummaryModel
              ? Text(
                  'The AI model is not on this device, so nothing more can '
                  'be asked here. Tap Ask on the transcript to download it.',
                  style: note,
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _input,
                        minLines: 1,
                        maxLines: 4,
                        maxLength: kChatQuestionChars,
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _send(),
                        decoration: const InputDecoration(
                          hintText: 'Ask about this recording',
                          counterText: '',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    if (answering != null)
                      IconButton.filledTonal(
                        tooltip: 'Stop',
                        icon: const Icon(Icons.stop),
                        onPressed: _state.stopAnswer,
                      )
                    else
                      IconButton.filled(
                        tooltip: 'Ask',
                        icon: const Icon(Icons.arrow_upward),
                        onPressed: _item.busy ? null : _send,
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

/// One question (on the right) or one answer (on the left).
class _Bubble extends StatelessWidget {
  const _Bubble({required this.mine, required this.text});
  final bool mine;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: EdgeInsets.only(
          bottom: 12,
          left: mine ? 40 : 0,
          right: mine ? 0 : 40,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: mine
              ? scheme.primaryContainer
              : scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          text,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
            height: 1.4,
            color: mine ? scheme.onPrimaryContainer : scheme.onSurface,
          ),
        ),
      ),
    );
  }
}
