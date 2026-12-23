import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../export_html.dart';
import '../speech/transcript.dart';
import 'chat_page.dart';
import 'deliver.dart';
import 'home_page.dart';
import 'playback.dart';

Color _color(int speaker) =>
    Color(int.parse('ff${speakerColor(speaker).substring(1)}', radix: 16));

class TranscriptPage extends StatelessWidget {
  const TranscriptPage({super.key, required this.state, required this.item});
  final AppState state;
  final Item item;

  String get _file => state.store.audioFile(item.recording).path;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final transcript = item.transcript;
        final scheme = Theme.of(context).colorScheme;
        return Scaffold(
          appBar: AppBar(
            title: Text(rowTitle(item.recording)),
            actions: [
              Builder(
                builder: (context) => IconButton(
                  tooltip: 'Share audio',
                  icon: const Icon(Icons.audio_file_outlined),
                  onPressed: () => deliver(
                    context,
                    () => state.exportAudio(item),
                    mimeType: 'audio/mpeg',
                  ),
                ),
              ),
              if (transcript != null)
                Builder(
                  builder: (context) => IconButton(
                    tooltip: 'Share transcript',
                    icon: const Icon(Icons.share),
                    onPressed: () => deliver(
                      context,
                      () => state.exportHtml(item),
                      mimeType: 'text/html',
                    ),
                  ),
                ),
              PopupMenuButton<int>(
                tooltip: 'Transcribe again',
                icon: const Icon(Icons.replay),
                enabled: !item.busy,
                onSelected: (speakers) =>
                    state.process(item, speakers: speakers),
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    enabled: false,
                    child: Text('Transcribe again with…'),
                  ),
                  const PopupMenuItem(
                    value: 0,
                    child: Text('Speakers worked out'),
                  ),
                  for (var n = 1; n <= 6; n++)
                    PopupMenuItem(
                      value: n,
                      child: Text(n == 1 ? '1 speaker' : '$n speakers'),
                    ),
                ],
              ),
            ],
          ),
          // The player: play or pause, and a slider to move through it.
          bottomNavigationBar: item.saved
              ? Material(
                  elevation: 3,
                  color: scheme.surfaceContainer,
                  child: SafeArea(
                    top: false,
                    child: SizedBox(
                      height: 56,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(4, 0, 16, 0),
                        child: Row(
                          children: [
                            PlayButton(file: _file),
                            Expanded(
                              child: SeekBar(
                                file: _file,
                                seconds: item.recording.seconds,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                )
              : null,
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  children: [
                    if (item.busy) ...[
                      LinearProgressIndicator(value: item.progress),
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text('${item.activity}…'),
                      ),
                    ],
                    if (item.error != null)
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          item.error!,
                          style: TextStyle(color: scheme.error),
                        ),
                      ),
                    if (transcript != null)
                      Expanded(
                        child: _Body(state: state, item: item),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.state, required this.item});
  final AppState state;
  final Item item;

  @override
  Widget build(BuildContext context) {
    final transcript = item.transcript!;
    final scheme = Theme.of(context).colorScheme;
    if (transcript.turns.isEmpty) {
      return Center(
        child: Text(
          'No speech was found in this recording.',
          style: TextStyle(color: scheme.outline),
        ),
      );
    }
    return SelectionArea(
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        itemCount: transcript.turns.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Speakers(state: state, item: item),
                _Summary(state: state, item: item),
                _Ask(state: state, item: item),
              ],
            );
          }
          final turn = transcript.turns[index - 1];
          return _TurnView(
            turn: turn,
            name: transcript.nameOf(turn.speaker),
            file: item.saved
                ? state.store.audioFile(item.recording).path
                : null,
          );
        },
      ),
    );
  }
}

/// One thing one person said. Tapping its heading plays the recording from
/// there; while that part is playing it is tinted.
class _TurnView extends StatelessWidget {
  const _TurnView({required this.turn, required this.name, this.file});
  final Turn turn;
  final String name;
  final String? file;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = _color(turn.speaker);
    final playback = Playback.instance;
    final file = this.file;
    return ListenableBuilder(
      listenable: playback,
      builder: (context, _) {
        final at = playback.position.inMilliseconds / 1000;
        final current =
            file != null &&
            playback.path == file &&
            at >= turn.start &&
            at < turn.end;
        return Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
          decoration: BoxDecoration(
            color: current ? color.withValues(alpha: 0.10) : null,
            border: Border(left: BorderSide(color: color, width: 3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                onTap: file == null
                    ? null
                    : () => playback.playFrom(
                        file,
                        Duration(milliseconds: (turn.start * 1000).round()),
                      ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        TextSpan(
                          text: '   ${formatClock(turn.start)}',
                          style: TextStyle(color: scheme.outline),
                        ),
                        if (file != null)
                          WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Padding(
                              padding: const EdgeInsets.only(left: 6),
                              child: Icon(
                                Icons.play_arrow,
                                size: 14,
                                color: scheme.outline,
                              ),
                            ),
                          ),
                      ],
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ),
              Text(
                turn.text,
                style: Theme.of(context).textTheme.bodyLarge
                    ?.copyWith(height: 1.45),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The people in the conversation; tap one to give them a name.
class _Speakers extends StatelessWidget {
  const _Speakers({required this.state, required this.item});
  final AppState state;
  final Item item;

  @override
  Widget build(BuildContext context) {
    final transcript = item.transcript!;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final speaker in transcript.speakers)
            ActionChip(
              avatar: CircleAvatar(backgroundColor: _color(speaker), radius: 6),
              label: Text(transcript.nameOf(speaker)),
              tooltip: 'Rename',
              onPressed: () => _rename(context, speaker),
            ),
        ],
      ),
    );
  }

  Future<void> _rename(BuildContext context, int speaker) async {
    final transcript = item.transcript!;
    final controller = TextEditingController(
      text: transcript.speakerNames[speaker] ?? '',
    );
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Who is Speaker ${speaker + 1}?'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(hintText: 'Name'),
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (name != null) state.renameSpeaker(item, speaker, name);
  }
}

/// The summary, or the way to get one. Summaries come from a language model
/// that runs on the phone: a large download the first time, and never as
/// good as a person's notes, which the card says.
class _Summary extends StatelessWidget {
  const _Summary({required this.state, required this.item});
  final AppState state;
  final Item item;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final summary = item.transcript?.summary;
    final wanted = state.summaryWanted;
    final Widget child;
    if (state.summaryDownloading && wanted != null) {
      final megabytes = (wanted.bytes / 1000000).round();
      child = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Downloading the summary model: '
            '${(state.summaryProgress * megabytes).round()} of '
            '$megabytes MB. Keep the app open.',
            style: text.bodySmall,
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(value: state.summaryProgress),
        ],
      );
    } else if (summary == null) {
      child = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (state.summaryError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                state.summaryError!,
                style: TextStyle(color: scheme.error),
              ),
            ),
          OutlinedButton.icon(
            icon: const Icon(Icons.summarize_outlined),
            label: const Text('Summarise'),
            onPressed: item.busy ? null : () => _summarise(context),
          ),
        ],
      );
    } else {
      child = Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 4, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text('Summary', style: text.titleSmall)),
                  IconButton(
                    tooltip: 'Summarise again',
                    icon: const Icon(Icons.replay, size: 20),
                    onPressed: item.busy ? null : () => _summarise(context),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Text(
                  summary,
                  style: text.bodyMedium?.copyWith(height: 1.45),
                ),
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Text(
                  kSummaryWarning,
                  style: text.bodySmall?.copyWith(color: scheme.outline),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Padding(padding: const EdgeInsets.only(bottom: 20), child: child);
  }

  Future<void> _summarise(BuildContext context) async {
    if (state.hasSummaryModel) {
      state.summarise(item);
      return;
    }
    if (await confirmModelDownload(context, state)) {
      state.downloadSummaryModel(then: item);
    }
  }
}

/// Asks before the large download of the model that writes summaries and
/// answers. False if the user says no or there is nothing to download.
Future<bool> confirmModelDownload(BuildContext context, AppState state) async {
  final wanted = state.summaryWanted;
  if (wanted == null) return false;
  final gigabytes = (wanted.bytes / 1e9).toStringAsFixed(1);
  final go = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Download the summary model?'),
      content: Text(
        'Summaries and answers to your questions are written on this phone '
        'by a small AI model (${wanted.name}), so nothing leaves the phone. '
        'Because the model is small, what it writes may not be great: it '
        'can miss things or get them wrong.\n\n'
        'The model is a one-time download of $gigabytes GB; use Wi-Fi. It '
        'needs a phone with 8 GB of memory or more. A short conversation '
        'takes a minute or so; an hour-long recording can take a quarter '
        'of an hour or more.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Not now'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Download'),
        ),
      ],
    ),
  );
  return go == true;
}

/// The way into questions about the recording, answered by the same model
/// that writes summaries. Chats are saved, so the button counts them.
class _Ask extends StatelessWidget {
  const _Ask({required this.state, required this.item});
  final AppState state;
  final Item item;

  @override
  Widget build(BuildContext context) {
    final chats = state.chatsOf(item).length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          icon: const Icon(Icons.forum_outlined),
          label: Text(
            chats == 0
                ? 'Ask a question'
                : 'Ask a question · $chats ${chats == 1 ? 'chat' : 'chats'}',
          ),
          onPressed: item.busy || state.summaryDownloading
              ? null
              : () => _open(context),
        ),
      ),
    );
  }

  Future<void> _open(BuildContext context) async {
    final saved = state.chatsOf(item).isNotEmpty;
    final why = state.cannotAsk(item);
    if (why != null && !saved) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          content: Text(why),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }
    if (!state.hasSummaryModel) {
      if (await confirmModelDownload(context, state)) {
        // Its progress shows where the summary would be.
        state.downloadSummaryModel();
        return;
      }
      // Saved chats can still be read without the model.
      if (!saved) return;
    }
    if (!context.mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => AskPage(state: state, item: item),
      ),
    );
  }
}
