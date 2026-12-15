/// Moving this device onto the Pocket's own Wi-Fi network and back.
///
/// The Pocket's network is hidden (it does not broadcast its name) and has no
/// internet. On Android 10+ the system asks the user to approve the network,
/// then routes only this app's traffic over it (see MainActivity.kt).
library;

import 'dart:io';

import 'package:flutter/services.dart';

abstract class WifiJoiner {
  /// The way to join on this device, or null if there is none.
  static Future<WifiJoiner?> forThisDevice() async {
    if (!Platform.isAndroid) return null;
    return await AndroidJoiner.supported() ? AndroidJoiner() : null;
  }

  /// Joins the Pocket's network; false if that didn't happen within
  /// [timeout]. May be called once per [restore].
  Future<bool> join(String ssid, String password, Duration timeout);

  /// Leaves the Pocket's network, returns to the one in use before, and
  /// removes anything [join] set up. Safe to call when nothing was joined.
  Future<void> restore();
}

class AndroidJoiner implements WifiJoiner {
  static const _channel = MethodChannel('pickpocket/wifi');

  static Future<bool> supported() async {
    try {
      return await _channel.invokeMethod<bool>('supported') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> join(String ssid, String password, Duration timeout) async =>
      await _channel.invokeMethod<bool>('join', {
        'ssid': ssid,
        'password': password,
        'timeoutMs': timeout.inMilliseconds,
      }) ??
      false;

  @override
  Future<void> restore() => _channel.invokeMethod<void>('leave');
}
