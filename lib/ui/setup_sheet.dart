import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../pocket/protocol.dart';

/// First-run setup: reset the Pocket and let pickpocket give it a new key.
Future<void> showSetup(BuildContext context, AppState state) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _Setup(state: state),
    );

class _Setup extends StatefulWidget {
  const _Setup({required this.state});
  final AppState state;

  @override
  State<_Setup> createState() => _SetupState();
}

class _SetupState extends State<_Setup> {
  bool _pairing = false;

  Future<void> _pair() async {
    setState(() => _pairing = true);
    final ok = await widget.state.connect(pairNew: true);
    if (!mounted) return;
    setState(() => _pairing = false);
    if (ok) Navigator.pop(context);
  }

  /// For a Pocket already paired with pickpocket on another device: its key
  /// is typed in here, so that both devices keep working.
  Future<void> _useKey() async {
    final controller = TextEditingController();
    final key = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) {
          final typed = controller.text.trim();
          return AlertDialog(
            title: const Text('Use a key from another device'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'If the Pocket is paired with pickpocket on another '
                  'device, open Settings there, choose "Use this Pocket on '
                  'another device" and enter the key it shows. Do not '
                  'reset the Pocket.',
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: controller,
                  autofocus: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  maxLength: 16,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    hintText: '16 letters and digits',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: isValidSessionKey(typed)
                    ? () => Navigator.pop(context, typed)
                    : null,
                child: const Text('Use this key'),
              ),
            ],
          );
        },
      ),
    );
    if (key == null || !mounted) return;
    widget.state.useSessionKey(key);
    Navigator.pop(context);
    // Says so itself if the Pocket is not found or refuses the key.
    widget.state.connect();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Set up your Pocket', style: text.titleLarge),
            const SizedBox(height: 16),
            const Text(
              'Reset the Pocket, then pair it here. Recordings stay on it, '
              'but the official app will stop connecting until you reset the '
              'Pocket again and pair it there.\n\n'
              '1. Check the light is blue: the Pocket is on and not '
              'recording.\n'
              '2. Press the side button three times quickly: the light '
              'blinks red.\n'
              '3. Press and hold until the blinking stops: the light '
              'pulses blue.\n'
              '4. Tap Pair.',
            ),
            ListenableBuilder(
              listenable: widget.state,
              builder: (context, _) => widget.state.bluetoothOff
                  ? Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        'Bluetooth is off. Turn it on, then tap Pair.',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _pairing ? null : _pair,
              icon: _pairing
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.bluetooth_searching),
              label: Text(_pairing ? 'Pairing…' : 'Pair'),
            ),
            TextButton(
              onPressed: _pairing ? null : _useKey,
              child: const Text('Use a key from another device'),
            ),
          ],
        ),
      ),
    );
  }
}
