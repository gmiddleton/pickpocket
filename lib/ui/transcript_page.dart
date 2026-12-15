import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../export_html.dart';
import '../speech/transcript.dart';
import 'deliver.dart';
import 'home_page.dart';
import 'playback.dart';

Color _color(int speaker) =>
    Color(int.parse('ff${speakerColor(speaker).substring(1)}', radix: 16));

class TranscriptPage extends StatelessWidget {
  const TranscriptPage({super.key, required this.state, required this.item});
  final AppState state;
  final Item item;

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
              if (item.saved)
                PlayButton(file: state.store.audioFile(item.recording).path),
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
          if (index == 0) return _Speakers(state: state, item: item);
          final turn = transcript.turns[index - 1];
          final color = _color(turn.speaker);
          return Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.only(left: 12),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: color, width: 3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: transcript.nameOf(turn.speaker),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      TextSpan(
                        text: '   ${formatClock(turn.start)}',
                        style: TextStyle(color: scheme.outline),
                      ),
                    ],
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 2),
                Text(
                  turn.text,
                  style: Theme.of(context).textTheme.bodyLarge
                      ?.copyWith(height: 1.45),
                ),
              ],
            ),
          );
        },
      ),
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
