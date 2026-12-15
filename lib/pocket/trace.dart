/// A short record of what passed between the app and the Pocket, kept in
/// memory so the user can share it when a download misbehaves. It holds
/// commands, replies and the size of each audio notification, never audio
/// itself; the session key and Wi-Fi password are left out.
class Trace {
  Trace._();

  static const _limit = 6000;
  static final List<String> _lines = [];
  static final Stopwatch _clock = Stopwatch()..start();
  static final List<String> _run = [];
  static int _last = -1;

  static void note(String text) {
    _flush();
    _add(text);
  }

  /// A command sent to the Pocket.
  static void sent(String command) {
    final shown = command.startsWith('SK&') ? 'SK&(key)' : command;
    note('> $shown');
  }

  /// A reply from the Pocket.
  static void got(String message) {
    final wifi = RegExp(r'^MCU&WIFI&.+&').hasMatch(message);
    note('< ${wifi ? 'MCU&WIFI&(name)&(password)' : message}');
  }

  /// One audio notification: its size, and `=` if it repeats the one before.
  static void audio(List<int> packet) {
    var hash = packet.length;
    for (final byte in packet) {
      hash = (hash * 31 + byte) & 0x3fffffff;
    }
    _run.add('${packet.length}${hash == _last ? '=' : ''}');
    _last = hash;
    if (_run.length >= 17) _flush();
  }

  static void _flush() {
    if (_run.isEmpty) return;
    final text = _run.join(' ');
    _run.clear();
    _add('  $text');
  }

  static void _add(String text) {
    final ms = _clock.elapsedMilliseconds;
    _lines.add('${(ms / 1000).toStringAsFixed(2).padLeft(8)} $text');
    if (_lines.length > _limit) _lines.removeRange(0, _lines.length - _limit);
  }

  static String text() {
    _flush();
    return _lines.join('\n');
  }
}
