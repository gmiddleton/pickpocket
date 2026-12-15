import 'package:material_ui/material_ui.dart';

import '../app_state.dart';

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
              '1. Triple-click the side button: the light blinks red.\n'
              '2. Press and hold until the blinking stops: the light '
              'pulses blue.\n'
              '3. Tap Pair.',
            ),
            const SizedBox(height: 12),
            Text(
              'If the triple-click does nothing, start a recording first so '
              'the light is blue, then triple-click.',
              style: text.bodySmall,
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
          ],
        ),
      ),
    );
  }
}
