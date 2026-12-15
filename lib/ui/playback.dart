import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:material_ui/material_ui.dart';

import '../speech/transcript.dart';

/// Plays one saved recording at a time through the phone's speaker.
class Playback extends ChangeNotifier {
  Playback._();
  static final Playback instance = Playback._();

  AudioPlayer? _player;

  /// The file being played or paused, if any.
  String? path;
  bool playing = false;
  Duration position = Duration.zero;

  /// The length of the current file, once the player knows it.
  Duration duration = Duration.zero;

  AudioPlayer _open() {
    final player = AudioPlayer();
    player.onPlayerComplete.listen((_) => _finished());
    player.onPositionChanged.listen((value) {
      position = value;
      notifyListeners();
    });
    player.onDurationChanged.listen((value) {
      duration = value;
      notifyListeners();
    });
    return player;
  }

  void _finished() {
    path = null;
    playing = false;
    position = Duration.zero;
    duration = Duration.zero;
    notifyListeners();
  }

  /// Plays [file]; pauses or resumes if it is already the current one.
  Future<void> toggle(String file) async {
    if (path != file) return playFrom(file, Duration.zero);
    final player = _player ??= _open();
    try {
      playing ? await player.pause() : await player.resume();
      playing = !playing;
    } catch (_) {
      _finished();
    }
    notifyListeners();
  }

  /// Plays [file] starting at [start], whatever was playing before.
  Future<void> playFrom(String file, Duration start) async {
    final player = _player ??= _open();
    try {
      if (path != file) {
        await player.stop();
        path = file;
        duration = Duration.zero;
      }
      position = start;
      playing = true;
      notifyListeners();
      await player.play(
        DeviceFileSource(file, mimeType: 'audio/mpeg'),
        position: start,
      );
    } catch (_) {
      _finished();
    }
  }

  /// Moves to [to] in the current file, playing or paused.
  Future<void> seek(Duration to) async {
    if (path == null) return;
    position = to;
    notifyListeners();
    try {
      await _player?.seek(to);
    } catch (_) {}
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

/// A slider for moving through one recording, with the time on each side.
/// Dragging it before the recording has been played starts it from there.
class SeekBar extends StatefulWidget {
  const SeekBar({super.key, required this.file, required this.seconds});
  final String file;

  /// The recording's length as the Pocket reported it, used until the
  /// player has worked out its own.
  final int seconds;

  @override
  State<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<SeekBar> {
  double? _dragging;

  @override
  Widget build(BuildContext context) {
    final playback = Playback.instance;
    return ListenableBuilder(
      listenable: playback,
      builder: (context, _) {
        final mine = playback.path == widget.file;
        final known = mine && playback.duration > Duration.zero;
        final total = known
            ? playback.duration.inMilliseconds / 1000
            : widget.seconds.toDouble();
        final max = total <= 0 ? 1.0 : total;
        final at =
            (_dragging ??
                    (mine ? playback.position.inMilliseconds / 1000 : 0.0))
                .clamp(0.0, max);
        final small = Theme.of(context).textTheme.bodySmall;
        return Row(
          children: [
            Text(formatClock(at), style: small),
            Expanded(
              child: Slider(
                value: at,
                max: max,
                onChanged: (value) => setState(() => _dragging = value),
                onChangeEnd: (value) {
                  setState(() => _dragging = null);
                  final to = Duration(milliseconds: (value * 1000).round());
                  mine ? playback.seek(to) : playback.playFrom(widget.file, to);
                },
              ),
            ),
            Text(formatClock(max), style: small),
          ],
        );
      },
    );
  }
}
