import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../pocket/protocol.dart';
import '../pocket/trace.dart';
import 'deliver.dart';
import 'playback.dart';
import 'setup_sheet.dart';
import 'transcript_page.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        if (state.notices.isNotEmpty) {
          final pending = List.of(state.notices);
          state.notices.clear();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final messenger = ScaffoldMessenger.maybeOf(context);
            for (final notice in pending) {
              messenger?.showSnackBar(
                SnackBar(
                  content: Text(notice),
                  duration: const Duration(seconds: 6),
                ),
              );
            }
          });
        }
        final waiting = state.items
            .where((i) => i.transcript == null && !i.busy)
            .length;
        return Scaffold(
          appBar: AppBar(
            title: const Text('pickpocket'),
            actions: [
              IconButton(
                tooltip: 'Settings',
                icon: const Icon(Icons.tune),
                onPressed: () => _showSettings(context),
              ),
            ],
          ),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  children: [
                    _PocketCard(state: state),
                    _ModelCard(state: state),
                    if (waiting > 1)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: state.processAllNew,
                            icon: const Icon(Icons.playlist_play),
                            label: Text('Transcribe all $waiting'),
                          ),
                        ),
                      ),
                    Expanded(
                      // Swipe down: fetch what is new on the Pocket.
                      child: RefreshIndicator(
                        onRefresh: state.sync,
                        child: state.items.isEmpty
                            ? LayoutBuilder(
                                builder: (context, box) =>
                                    SingleChildScrollView(
                                      physics:
                                          const AlwaysScrollableScrollPhysics(),
                                      child: SizedBox(
                                        height: box.maxHeight,
                                        child: _Empty(state: state),
                                      ),
                                    ),
                              )
                            : ListView.builder(
                                physics: const AlwaysScrollableScrollPhysics(),
                                padding: const EdgeInsets.only(bottom: 24),
                                itemCount: state.items.length,
                                itemBuilder: (context, index) => _Row(
                                  state: state,
                                  item: state.items[index],
                                ),
                              ),
                      ),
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

  void _showSettings(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => _SettingsSheet(state: state),
    );
  }
}

class _PocketCard extends StatelessWidget {
  const _PocketCard({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final status = state.status;
    final String title;
    final String detail;
    final Widget action;
    switch (state.connection) {
      case Connection.on:
        title = state.settings.deviceName ?? 'Pocket';
        final used = status?.totalMb != null && status?.freeMb != null
            ? '${((status!.totalMb! - status.freeMb!) / 1024).toStringAsFixed(1)}'
                  ' of ${(status.totalMb! / 1024).toStringAsFixed(0)} GB used'
            : null;
        detail = state.pocketRecording
            ? 'Recording now. Stop it to download.'
            : [
                if (status?.battery != null) 'Battery ${status!.battery}%',
                ?used,
              ].join(' · ');
        action = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (state.pocketRecording)
              IconButton(
                tooltip: 'Stop recording',
                icon: Icon(Icons.stop_circle_outlined, color: scheme.error),
                onPressed: state.stopRecording,
              )
            else
              IconButton(
                tooltip: 'Start recording',
                // A ring with a red centre, as on any recorder.
                icon: Stack(
                  alignment: Alignment.center,
                  children: [
                    const Icon(Icons.circle_outlined),
                    Icon(Icons.circle, size: 12, color: scheme.error),
                  ],
                ),
                onPressed: state.startRecording,
              ),
            IconButton(
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh),
              onPressed: state.refresh,
            ),
            IconButton(
              tooltip: 'Disconnect',
              icon: const Icon(Icons.link_off),
              onPressed: state.disconnect,
            ),
          ],
        );
      case Connection.searching || Connection.connecting:
        title = state.connection == Connection.searching
            ? 'Looking for your Pocket…'
            : 'Connecting…';
        detail = 'Press the Pocket\'s button if it is asleep.';
        action = const Padding(
          padding: EdgeInsets.all(12),
          child: SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
        );
      case Connection.off:
        if (state.isSetUp) {
          title = state.settings.deviceName ?? 'Pocket';
          detail = state.bluetoothOff
              ? 'Bluetooth is off. Turn it on to connect.'
              : 'Not connected';
          action = FilledButton(
            onPressed: state.connect,
            child: const Text('Connect'),
          );
        } else {
          title = 'No Pocket yet';
          detail = state.bluetoothOff
              ? 'Bluetooth is off. Turn it on to pair your recorder.'
              : 'Pair your recorder to get started.';
          action = FilledButton(
            onPressed: () => showSetup(context, state),
            child: const Text('Set up'),
          );
        }
    }
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Row(
          children: [
            Icon(
              state.isConnected
                  ? Icons.bluetooth_connected
                  : Icons.bluetooth_disabled,
              color: state.isConnected ? scheme.primary : scheme.outline,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleMedium),
                  if (detail.isNotEmpty)
                    Text(
                      detail,
                      style: TextStyle(
                        color: state.bluetoothOff && !state.isConnected
                            ? scheme.error
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            action,
          ],
        ),
      ),
    );
  }
}

/// Shown only when there is something to say about the speech model: it is
/// needed, on its way, failed, or a newer one is waiting for a go-ahead.
class _ModelCard extends StatelessWidget {
  const _ModelCard({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final wanted = state.modelWanted;
    if (wanted == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final megabytes = (wanted.bytes / 1e6).round();
    final update = state.hasModels;

    final String title;
    final String detail;
    if (state.modelDownloading) {
      title = update
          ? 'Updating the speech model'
          : 'Downloading the speech model';
      detail =
          '${(state.modelProgress * megabytes).round()} of $megabytes MB. '
          '${update ? 'The current one keeps working meanwhile.' : 'Keep the app open.'}';
    } else if (update) {
      title = 'A newer speech model is available';
      detail = '${wanted.name}, $megabytes MB. Wi-Fi is best.';
    } else {
      title = 'Speech model needed';
      detail =
          '${wanted.name}, $megabytes MB, downloaded once. Wi-Fi is best. '
          'After that, transcription works offline and your recordings '
          'never leave this device.';
    }

    return Card(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(detail),
            if (state.modelError != null) ...[
              const SizedBox(height: 4),
              Text(state.modelError!, style: TextStyle(color: scheme.error)),
            ],
            const SizedBox(height: 12),
            if (state.modelDownloading)
              LinearProgressIndicator(value: state.modelProgress)
            else
              FilledButton.icon(
                onPressed: state.downloadModels,
                icon: const Icon(Icons.download),
                label: Text(
                  state.modelError == null ? 'Download' : 'Try again',
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final message = !state.isSetUp
        ? 'Recordings from your Pocket will appear here.'
        : state.isConnected
        ? 'No recordings on the Pocket.'
        : 'Connect to see the recordings on your Pocket.';
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(color: Theme.of(context).colorScheme.outline),
        ),
      ),
    );
  }
}

String describeLength(int seconds) {
  if (seconds < 60) return '$seconds s';
  final minutes = (seconds / 60).round();
  if (minutes < 60) return '$minutes min';
  return '${minutes ~/ 60} h ${minutes % 60} min';
}

String rowTitle(Recording r) =>
    AppState.titleOf(r).replaceFirst('Recording ', '');

enum _Action {
  open,
  transcribe,
  download,
  html,
  audio,
  deletePocket,
  deleteLocal,
}

class _Row extends StatelessWidget {
  const _Row({required this.state, required this.item});
  final AppState state;
  final Item item;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final done = item.transcript != null;
    final recordingNow = state.beingRecorded(item);
    final where = [
      describeLength(item.recording.seconds),
      if (done) 'Transcribed',
      if (item.onPocket) 'On Pocket',
      if (item.saved) 'Saved here',
    ].join(' · ');

    Widget subtitle;
    if (item.busy) {
      subtitle = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            item.progress == null
                ? '${item.activity}…'
                : '${item.activity}… ${(item.progress! * 100).round()}%',
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(value: item.progress),
        ],
      );
    } else if (recordingNow) {
      subtitle = Text(
        'Being recorded now',
        style: TextStyle(color: scheme.primary),
      );
    } else if (item.error != null) {
      subtitle = Text(item.error!, style: TextStyle(color: scheme.error));
    } else if (item.saved) {
      // The recording being played gets a slider to move through it.
      final file = state.store.audioFile(item.recording).path;
      subtitle = ListenableBuilder(
        listenable: Playback.instance,
        builder: (context, _) => Playback.instance.path != file
            ? Text(where)
            : SeekBar(file: file, seconds: item.recording.seconds),
      );
    } else {
      subtitle = Text(where);
    }

    final canFetch =
        !recordingNow && (item.saved || (item.onPocket && state.isConnected));
    return ListTile(
      contentPadding: const EdgeInsets.fromLTRB(20, 4, 4, 4),
      leading: item.saved
          ? PlayButton(file: state.store.audioFile(item.recording).path)
          : Icon(Icons.graphic_eq, color: scheme.outline),
      horizontalTitleGap: 8,
      title: Text(rowTitle(item.recording)),
      subtitle: subtitle,
      onTap: done ? () => _open(context) : null,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!done && !item.busy)
            FilledButton.tonal(
              onPressed: canFetch ? () => state.process(item) : null,
              child: const Text('Transcribe'),
            ),
          PopupMenuButton<_Action>(
            enabled: !item.busy,
            onSelected: (action) => _run(context, action),
            itemBuilder: (context) => [
              if (done)
                const PopupMenuItem(
                  value: _Action.open,
                  child: Text('Open transcript'),
                ),
              if (done)
                PopupMenuItem(
                  value: _Action.html,
                  child: Text('Share transcript (HTML)'),
                ),
              if (item.saved)
                const PopupMenuItem(
                  value: _Action.audio,
                  child: Text('Share audio (MP3)'),
                ),
              if (!item.saved && canFetch)
                const PopupMenuItem(
                  value: _Action.download,
                  child: Text('Download audio only'),
                ),
              if (done)
                const PopupMenuItem(
                  value: _Action.transcribe,
                  child: Text('Transcribe again'),
                ),
              if (item.saved)
                const PopupMenuItem(
                  value: _Action.deleteLocal,
                  child: Text('Remove from this device'),
                ),
              if (item.onPocket && state.isConnected)
                const PopupMenuItem(
                  value: _Action.deletePocket,
                  child: Text('Delete from Pocket'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  void _open(BuildContext context) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => TranscriptPage(state: state, item: item),
    ),
  );

  Future<void> _run(BuildContext context, _Action action) async {
    switch (action) {
      case _Action.open:
        _open(context);
      case _Action.transcribe:
        state.process(item);
      case _Action.download:
        state.process(item, transcribeIt: false);
      case _Action.html:
        await deliver(
          context,
          () => state.exportHtml(item),
          mimeType: 'text/html',
        );
      case _Action.audio:
        await deliver(
          context,
          () => state.exportAudio(item),
          mimeType: 'audio/mpeg',
        );
      case _Action.deleteLocal:
        if (await _confirm(
          context,
          'Remove from this device?',
          'The saved audio and transcript are deleted from this device.'
              '${item.onPocket ? ' The recording stays on the Pocket.' : ' The Pocket no longer has this recording, so it will be gone for good.'}',
          'Remove',
        )) {
          await Playback.instance.stop(
            state.store.audioFile(item.recording).path,
          );
          state.deleteLocal(item);
        }
      case _Action.deletePocket:
        if (await _confirm(
          context,
          'Delete from Pocket?',
          'This permanently deletes the recording from the Pocket.'
              '${item.saved ? ' The copy saved on this device is kept.' : ' It has not been downloaded, so it will be gone for good.'}',
          'Delete',
        )) {
          await state.deleteFromPocket(item);
        }
    }
  }
}

/// Shows the Pocket's session key, to type into pickpocket on another
/// device. Pairing there instead would lock this device out.
Future<void> _showKey(BuildContext context, String key) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text('Use this Pocket on another device'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'In pickpocket on the other device, choose Set up, then "Use a '
          'key from another device", and enter this key. Do not pair the '
          'Pocket there: that would stop it working here.\n\n'
          'The Pocket talks to one device at a time, so disconnect here '
          'before connecting there. Anyone with this key and the Pocket '
          'nearby can read its recordings.',
        ),
        const SizedBox(height: 16),
        SelectableText(
          key,
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontFamily: 'monospace', letterSpacing: 1.5),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () {
          Clipboard.setData(ClipboardData(text: key));
          Navigator.pop(context);
        },
        child: const Text('Copy'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Done'),
      ),
    ],
  ),
);

Future<bool> _confirm(
  BuildContext context,
  String title,
  String body,
  String confirm,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(confirm),
          ),
        ],
      ),
    ) ??
    false;

class _SettingsSheet extends StatelessWidget {
  const _SettingsSheet({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final settings = state.settings;
        void save() {
          state.saveSettings();
        }

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Settings', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 16),
                DropdownButtonFormField<int>(
                  initialValue: settings.speakers,
                  decoration: const InputDecoration(
                    labelText: 'People in a conversation',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: 0,
                      child: Text('Work it out'),
                    ),
                    for (var n = 1; n <= 8; n++)
                      DropdownMenuItem(value: n, child: Text('$n')),
                  ],
                  onChanged: (value) {
                    settings.speakers = value ?? 0;
                    save();
                  },
                ),
                const SizedBox(height: 8),
                if (AppState.wifiPossible)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Use Wi-Fi for long recordings'),
                    subtitle: const Text(
                      'Much faster for recordings over 15 minutes. '
                      'Android asks you to allow the Pocket\'s network.',
                    ),
                    value: settings.wifi,
                    onChanged: (value) {
                      settings.wifi = value;
                      save();
                    },
                  ),
                if (state.isSetUp)
                  TextButton.icon(
                    onPressed: () async {
                      final navigator = Navigator.of(context);
                      if (await _confirm(
                        context,
                        'Forget this Pocket?',
                        'The saved session key is erased from this device. '
                            'Recordings and transcripts already saved here '
                            'are kept.',
                        'Forget',
                      )) {
                        state.forgetPocket();
                        navigator.pop();
                      }
                    },
                    icon: const Icon(Icons.bluetooth_disabled),
                    label: const Text('Forget this Pocket'),
                  ),
                if (state.isSetUp)
                  TextButton.icon(
                    onPressed: () => _showKey(context, settings.sessionKey!),
                    icon: const Icon(Icons.key_outlined),
                    label: const Text('Use this Pocket on another device'),
                  ),
                TextButton.icon(
                  onPressed: () => deliver(context, () async {
                    final file = File(
                      '${Directory.systemTemp.path}/pickpocket-log.txt',
                    );
                    return file.writeAsString(
                      'pickpocket log, ${DateTime.now()}\n'
                      'Pocket firmware: ${state.status?.firmware ?? 'unknown'}\n'
                      '${Trace.text()}\n',
                    );
                  }, mimeType: 'text/plain'),
                  icon: const Icon(Icons.bug_report_outlined),
                  label: const Text('Share a log of the Pocket connection'),
                ),
                if (state.hasSummaryModel)
                  TextButton.icon(
                    onPressed: () async {
                      if (await _confirm(
                        context,
                        'Remove the summary model?',
                        'This frees about 2.5 GB. Summaries and chats already '
                            'written are kept, and the model can be '
                            'downloaded again.',
                        'Remove',
                      )) {
                        state.removeSummaryModel();
                      }
                    },
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Remove the summary model'),
                  ),
                TextButton.icon(
                  onPressed: () => showAboutDialog(
                    context: context,
                    applicationName: 'pickpocket',
                    applicationVersion: const String.fromEnvironment(
                      'APP_VERSION',
                      defaultValue: 'development build',
                    ),
                    applicationLegalese:
                        'An unofficial, open-source app. Not made or '
                        'endorsed by the makers of Pocket.',
                    children: const [
                      SizedBox(height: 16),
                      Text(
                        'Built on pocket-libre by Shah Baig and '
                        'contributors, who worked out and documented how '
                        'the Pocket talks to an app '
                        '(github.com/shahcolate/pocket-libre, MIT).\n\n'
                        'Speech recognition: NVIDIA Parakeet TDT 0.6b v3 '
                        '(CC-BY-4.0), run by sherpa-onnx. Telling speakers '
                        'apart: pyannote segmentation 3.0 and 3D-Speaker '
                        'ERes2Net. Summaries: Qwen3 4B (Apache-2.0), run by '
                        'llamadart and llama.cpp.',
                      ),
                    ],
                  ),
                  icon: const Icon(Icons.info_outline),
                  label: const Text('About and credits'),
                ),
                const SizedBox(height: 4),
                Text(
                  'Everything happens on this device. Audio and transcripts '
                  'are never uploaded.'
                  '${state.modelVersion == null || state.modelVersion == 0 ? '' : '\nSpeech model version ${state.modelVersion}.'}',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.outline,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
