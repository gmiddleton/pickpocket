import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:universal_ble/universal_ble.dart';

import 'protocol.dart';
import 'trace.dart';

/// The connection to a Pocket, reduced to what the protocol needs. The app
/// uses [BleLink]; tests use a fake device.
abstract class PocketLink {
  /// Notifications from the command characteristic (`MCU&...`).
  Stream<Uint8List> get replies;

  /// Notifications from the audio characteristic (MP3 data).
  Stream<Uint8List> get audio;

  /// Completes when the connection is lost or closed.
  Future<void> get closed;

  bool get isOpen;

  Future<void> write(Uint8List data);

  /// A transfer only runs while the audio characteristic is subscribed.
  Future<void> setAudioSubscribed(bool subscribed);

  Future<void> close();
}

class FoundPocket {
  const FoundPocket(this.id, this.name);
  final String id;
  final String name;
}

const kBluetoothOff = 'Bluetooth is off. Turn it on and try again.';

/// Bluetooth cannot be used at all right now; the message says why.
class BluetoothUnavailable implements Exception {
  const BluetoothUnavailable(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Bluetooth LE, through universal_ble.
class BleLink implements PocketLink {
  BleLink._(this.deviceId);

  final String deviceId;
  final _closed = Completer<void>();
  final _subscriptions = <StreamSubscription<dynamic>>[];
  final _replies = StreamController<Uint8List>.broadcast();
  final _audio = StreamController<Uint8List>.broadcast();

  /// Looks for Pockets for up to [timeout]. Stops at the first match, or at
  /// [preferredId] if one is given and seen. A Pocket connected to another
  /// phone or app does not advertise, so it won't be found.
  static Future<FoundPocket?> find({
    String? preferredId,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    try {
      await UniversalBle.requestPermissions();
    } catch (_) {
      throw BluetoothUnavailable(
        Platform.isMacOS
            ? 'pickpocket needs Bluetooth to reach the Pocket. Allow it in '
                  'System Settings, Privacy & Security, Bluetooth.'
            : Platform.isWindows
            ? 'pickpocket needs Bluetooth to reach the Pocket. Check that '
                  'this computer has Bluetooth and that it is on.'
            : 'pickpocket needs the Nearby devices permission to reach the '
                  'Pocket. Allow it in the phone\'s app settings.',
      );
    }
    final state = await UniversalBle.getBluetoothAvailabilityState();
    if (state == AvailabilityState.poweredOff) {
      throw const BluetoothUnavailable(kBluetoothOff);
    }
    if (state == AvailabilityState.unsupported) {
      throw const BluetoothUnavailable('This device has no Bluetooth LE.');
    }

    FoundPocket? first;
    final done = Completer<FoundPocket?>();
    final subscription = UniversalBle.scanStream.listen((device) {
      final name = device.name ?? device.rawName ?? '';
      final isPocket =
          name.startsWith(kNamePrefix) ||
          device.services.any(kAdvertisedServices.contains);
      if (!isPocket) return;
      final found = FoundPocket(
        device.deviceId,
        name.isEmpty ? 'Pocket' : name,
      );
      first ??= found;
      if (done.isCompleted) return;
      if (preferredId == null || preferredId == device.deviceId) {
        done.complete(found);
      }
    });
    try {
      await UniversalBle.startScan();
      // With a preferred device, give it most of the time before settling for
      // another Pocket.
      return await done.future.timeout(timeout, onTimeout: () => first);
    } finally {
      await subscription.cancel();
      try {
        await UniversalBle.stopScan();
      } catch (_) {}
    }
  }

  /// Whether Bluetooth is switched off: the value now, then every change.
  static Stream<bool> get switchedOff async* {
    bool off(AvailabilityState state) => state == AvailabilityState.poweredOff;
    try {
      yield off(await UniversalBle.getBluetoothAvailabilityState());
    } catch (_) {}
    yield* UniversalBle.availabilityStream.map(off);
  }

  static Future<BleLink> connect(String deviceId) async {
    final link = BleLink._(deviceId);
    try {
      await UniversalBle.connect(
        deviceId,
        timeout: const Duration(seconds: 20),
      );
      link._subscriptions.add(
        UniversalBle.connectionStream(deviceId).listen((connected) {
          if (!connected) link._markClosed();
        }),
      );
      await UniversalBle.discoverServices(deviceId);
      try {
        // Android starts at 23 bytes; the others negotiate by themselves.
        final mtu = await UniversalBle.requestMtu(deviceId, 247);
        Trace.note('connected, packet size limit (MTU) $mtu');
      } catch (error) {
        Trace.note('connected, MTU request failed: $error');
      }
      link._subscriptions.add(
        UniversalBle.characteristicValueStream(
          deviceId,
          kCommandChar,
        ).listen(link._replies.add),
      );
      link._subscriptions.add(
        UniversalBle.characteristicValueStream(
          deviceId,
          kAudioChar,
        ).listen(link._audio.add),
      );
      await UniversalBle.subscribeNotifications(
        deviceId,
        kService,
        kCommandChar,
      );
      return link;
    } catch (_) {
      await link.close();
      rethrow;
    }
  }

  void _markClosed() {
    if (!_closed.isCompleted) _closed.complete();
  }

  @override
  Stream<Uint8List> get replies => _replies.stream;

  @override
  Stream<Uint8List> get audio => _audio.stream;

  @override
  Future<void> get closed => _closed.future;

  @override
  bool get isOpen => !_closed.isCompleted;

  @override
  Future<void> write(Uint8List data) => UniversalBle.write(
    deviceId,
    kService,
    kCommandChar,
    data,
    withoutResponse: true,
  );

  @override
  Future<void> setAudioSubscribed(bool subscribed) {
    Trace.note(subscribed ? 'audio on' : 'audio off');
    return subscribed
        ? UniversalBle.subscribeNotifications(deviceId, kService, kAudioChar)
        : UniversalBle.unsubscribe(deviceId, kService, kAudioChar);
  }

  @override
  Future<void> close() async {
    _markClosed();
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    try {
      await UniversalBle.disconnect(deviceId);
    } catch (_) {}
  }
}
