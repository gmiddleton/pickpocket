import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../pocket/protocol.dart';

/// First-run setup: either type the session key the Pocket already has, or
/// reset the Pocket and let pickpocket give it a new one.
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
  final _key = TextEditingController();
  bool _pairing = false;

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _pair() async {
    setState(() => _pairing = true);
    final ok = await widget.state.connect(pairNew: true);
    if (!mounted) return;
    setState(() => _pairing = false);
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final valid = isValidSessionKey(_key.text.trim());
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
            Text('Start fresh', style: text.titleMedium),
            const SizedBox(height: 4),
            const Text(
              'Reset the Pocket, then pair it here. Recordings stay on it, '
              'but the official app will stop connecting until you reset the '
              'Pocket again and pair it there.\n\n'
              '1. Triple-click the side button: the light blinks red.\n'
              '2. Press and hold until the blinking stops: the light '
              'pulses blue.\n'
              '3. Tap Pair.',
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
            const Divider(height: 40),
            Text('Or use your existing key', style: text.titleMedium),
            const SizedBox(height: 4),
            const Text(
              'To keep using the official app as well, enter the '
              '16-character session key it paired your Pocket with. '
              'The README explains how to find it.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _key,
              maxLength: 16,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: 'Session key',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
            FilledButton.tonal(
              onPressed: valid && !_pairing
                  ? () {
                      widget.state.useSessionKey(_key.text.trim());
                      Navigator.pop(context);
                      widget.state.connect();
                    }
                  : null,
              child: const Text('Save and connect'),
            ),
          ],
        ),
      ),
    );
  }
}
