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
          if (index == 0) return _Speakers(state: state, item: item);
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
