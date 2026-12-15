import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:material_ui/material_ui.dart';

/// Plays one saved recording at a time through the phone's speaker.
class Playback extends ChangeNotifier {
  Playback._();
  static final Playback instance = Playback._();

  AudioPlayer? _player;

  /// The file being played or paused, if any.
  String? path;
  bool playing = false;

  AudioPlayer _open() {
    final player = AudioPlayer();
    player.onPlayerComplete.listen((_) => _finished());
    return player;
  }

  void _finished() {
    path = null;
    playing = false;
    notifyListeners();
  }

  /// Plays [file]; pauses or resumes if it is already the current one.
  Future<void> toggle(String file) async {
    final player = _player ??= _open();
    try {
      if (path == file) {
        playing ? await player.pause() : await player.resume();
        playing = !playing;
      } else {
        await player.stop();
        path = file;
        playing = true;
        notifyListeners();
        await player.play(DeviceFileSource(file, mimeType: 'audio/mpeg'));
      }
    } catch (_) {
      path = null;
      playing = false;
    }
    notifyListeners();
  }

  /// Stops if [file] is the current one (it is about to be deleted), or
  /// whatever is playing if no file is given.
  Future<void> stop([String? file]) async {
    if (path == null || (file != null && file != path)) return;
    try {
      await _player?.stop();
    } catch (_) {}
    _finished();
  }
}

/// A play or pause button for one saved recording.
class PlayButton extends StatelessWidget {
  const PlayButton({super.key, required this.file});
  final String file;

  @override
  Widget build(BuildContext context) {
    final playback = Playback.instance;
    return ListenableBuilder(
      listenable: playback,
      builder: (context, _) {
        final mine = playback.path == file && playback.playing;
        return IconButton(
          tooltip: mine ? 'Pause' : 'Play recording',
          icon: Icon(
            mine ? Icons.pause_circle_outline : Icons.play_circle_outline,
          ),
          color: Theme.of(context).colorScheme.primary,
          onPressed: () => playback.toggle(file),
        );
      },
    );
  }
}
