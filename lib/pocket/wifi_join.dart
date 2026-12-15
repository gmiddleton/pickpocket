/// Moving this device onto the Pocket's own Wi-Fi network and back.
///
/// The Pocket's network is hidden (it does not broadcast its name) and has no
/// internet. How a device joins it depends on the operating system:
///
/// * Android 10+: the system asks the user to approve the network, then
///   routes only this app's traffic over it (see MainActivity.kt).
/// * Linux: NetworkManager, through `nmcli`.
/// * Windows: `netsh wlan`.
/// * iOS and macOS: not implemented; recordings come over Bluetooth.
///
/// The Linux and Windows steps follow pocket-libre's `hostwifi.py`.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

/// The /24 the Pocket hands out addresses from.
const String kPocketSubnet = '192.168.200.';

abstract class WifiJoiner {
  /// The way to join on this platform, or null if there is none.
  static Future<WifiJoiner?> forThisDevice() async {
    if (Platform.isAndroid) {
      return await AndroidJoiner.supported() ? AndroidJoiner() : null;
    }
    if (Platform.isLinux) {
      return await _works('nmcli', ['--version']) ? NmcliJoiner() : null;
    }
    if (Platform.isWindows) return NetshJoiner();
    return null;
  }

  /// Joins the Pocket's network; false if that didn't happen within
  /// [timeout]. May be called once per [restore].
  Future<bool> join(String ssid, String password, Duration timeout);

  /// Leaves the Pocket's network, returns to the one in use before, and
  /// removes anything [join] set up. Safe to call when nothing was joined.
  Future<void> restore();
}

// ── Android ──────────────────────────────────────────────────────────────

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

// ── Shared by the desktop joiners ────────────────────────────────────────

const String _profile = 'pickpocket';

class _Result {
  _Result(this.code, this.out, this.err);
  final int code;
  final String out;
  final String err;
  bool get ok => code == 0;
}

/// Runs a program; a missing or stuck program is a failed result, not an
/// exception.
Future<_Result> _run(
  String program,
  List<String> args, {
  Duration timeout = const Duration(seconds: 30),
}) async {
  try {
    final process = await Process.start(program, args);
    unawaited(process.stdin.close());
    final out = process.stdout.transform(_lenient).join();
    final err = process.stderr.transform(_lenient).join();
    final code = await process.exitCode.timeout(
      timeout,
      onTimeout: () {
        process.kill();
        return 124;
      },
    );
    return _Result(code, await out, await err);
  } on ProcessException catch (error) {
    return _Result(127, '', error.message);
  }
}

const _lenient = Utf8Decoder(allowMalformed: true);

Future<bool> _works(String program, List<String> args) async =>
    (await _run(program, args, timeout: const Duration(seconds: 5))).ok;

/// Whether this machine has an address on the Pocket's network.
Future<bool> onPocketNetwork() async {
  try {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    return interfaces.any(
      (i) => i.addresses.any((a) => a.address.startsWith(kPocketSubnet)),
    );
  } catch (_) {
    return false;
  }
}

Future<bool> _waitForAddress(Duration wait) async {
  final clock = Stopwatch()..start();
  while (true) {
    if (await onPocketNetwork()) return true;
    if (clock.elapsed >= wait) return false;
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
}

// ── Linux ────────────────────────────────────────────────────────────────

/// Splits a line of `nmcli -t` output, which escapes ':' in fields as '\:'.
List<String> splitTerse(String line) {
  final fields = <String>[];
  final current = StringBuffer();
  var escaped = false;
  for (final char in line.split('')) {
    if (escaped) {
      current.write(char);
      escaped = false;
    } else if (char == r'\') {
      escaped = true;
    } else if (char == ':') {
      fields.add(current.toString());
      current.clear();
    } else {
      current.write(char);
    }
  }
  return fields..add(current.toString());
}

class NmcliJoiner implements WifiJoiner {
  String? _device;
  String? _original;
  bool _prepared = false;

  @override
  Future<bool> join(String ssid, String password, Duration timeout) async {
    final clock = Stopwatch()..start();
    final devices = await _run('nmcli', ['-t', '-f', 'DEVICE,TYPE', 'device']);
    for (final line in const LineSplitter().convert(devices.out)) {
      final fields = splitTerse(line);
      if (fields.length >= 2 && fields[1] == 'wifi') {
        _device = fields[0];
        break;
      }
    }
    final device = _device;
    if (device == null) return false;

    // Remember the network in use, to go back to it afterwards.
    final active = await _run('nmcli', [
      '-t', '-f', 'UUID,DEVICE', 'connection', 'show', '--active', //
    ]);
    for (final line in const LineSplitter().convert(active.out)) {
      final fields = splitTerse(line);
      if (fields.length >= 2 && fields[1] == device) _original = fields[0];
    }

    // A temporary profile marked hidden, so the SSID is probed for directly.
    // never-default keeps the rest of the machine's traffic off it.
    await _run('nmcli', ['connection', 'delete', _profile]);
    final added = await _run('nmcli', [
      'connection', 'add', 'type', 'wifi', 'ifname', device, //
      'con-name', _profile, 'ssid', ssid, 'autoconnect', 'no',
      '802-11-wireless.hidden', 'yes',
      'wifi-sec.key-mgmt', 'wpa-psk', 'wifi-sec.psk', password,
      'ipv4.method', 'auto', 'ipv4.never-default', 'yes',
      'ipv6.method', 'disabled',
    ]);
    if (!added.ok) return false;
    _prepared = true;

    // Never issue "connection up" again while one is in progress: that
    // disconnects and reconnects, and the Pocket then drops its client.
    while (clock.elapsed < timeout) {
      if (const ['activating', 'activated'].contains(await _state())) {
        if (await _waitForAddress(const Duration(seconds: 1))) return true;
        continue;
      }
      final left = (timeout - clock.elapsed).inSeconds.clamp(3, 600);
      final up = await _run('nmcli', [
        '--wait', '$left', 'connection', 'up', _profile, 'ifname', device, //
      ], timeout: Duration(seconds: left + 5));
      if (await _waitForAddress(
        up.ok ? const Duration(seconds: 5) : const Duration(milliseconds: 500),
      )) {
        return true;
      }
      if (!const ['activating', 'activated'].contains(await _state())) {
        await _run('nmcli', [
          'device', 'wifi', 'rescan', 'ifname', device, 'ssid', ssid, //
        ], timeout: const Duration(seconds: 5));
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
    return false;
  }

  Future<String> _state() async {
    final result = await _run('nmcli', [
      '-t', '-f', 'GENERAL.STATE', 'connection', 'show', _profile, //
    ], timeout: const Duration(seconds: 5));
    return result.ok ? result.out.trim().split(':').last : '';
  }

  @override
  Future<void> restore() async {
    if (!_prepared) return;
    _prepared = false;
    final original = _original;
    if (original != null) {
      await _run('nmcli', [
        '--wait', '30', 'connection', 'up', 'uuid', original, //
      ], timeout: const Duration(seconds: 40));
    } else {
      await _run('nmcli', ['connection', 'down', _profile]);
    }
    await _run('nmcli', ['connection', 'delete', _profile]);
  }
}

// ── Windows ──────────────────────────────────────────────────────────────

// netsh translates its labels; these cover English and German.
const Map<String, String> _netshKeys = {
  'name': 'name',
  'profile': 'profile',
  'profil': 'profile',
  'state': 'state',
  'status': 'state',
};

/// The interfaces in `netsh wlan show interfaces`, as name/profile/state.
List<Map<String, String>> parseNetshInterfaces(String text) {
  final out = <Map<String, String>>[];
  final pattern = RegExp(r'^\s*([^:]+?)\s*:\s(.*)$');
  for (final line in const LineSplitter().convert(text)) {
    final match = pattern.firstMatch(line);
    if (match == null) continue;
    final key = _netshKeys[match.group(1)!.trim().toLowerCase()];
    if (key == null) continue;
    if (key == 'name') out.add({});
    if (out.isNotEmpty) out.last.putIfAbsent(key, () => match.group(2)!.trim());
  }
  return out;
}

String windowsProfile(String ssid, String password) {
  const escape = HtmlEscape(HtmlEscapeMode.element);
  return '''<?xml version="1.0"?>
<WLANProfile xmlns="http://www.microsoft.com/networking/WLAN/profile/v1">
  <name>$_profile</name>
  <SSIDConfig>
    <SSID><name>${escape.convert(ssid)}</name></SSID>
    <nonBroadcast>true</nonBroadcast>
  </SSIDConfig>
  <connectionType>ESS</connectionType>
  <connectionMode>manual</connectionMode>
  <MSM>
    <security>
      <authEncryption>
        <authentication>WPA2PSK</authentication>
        <encryption>AES</encryption>
        <useOneX>false</useOneX>
      </authEncryption>
      <sharedKey>
        <keyType>passPhrase</keyType>
        <protected>false</protected>
        <keyMaterial>${escape.convert(password)}</keyMaterial>
      </sharedKey>
    </security>
  </MSM>
</WLANProfile>
''';
}

class NetshJoiner implements WifiJoiner {
  String? _interface;
  String? _original;
  bool _prepared = false;

  Future<Map<String, String>?> _me() async {
    final shown = await _run('netsh', ['wlan', 'show', 'interfaces']);
    if (!shown.ok) return null;
    final all = parseNetshInterfaces(shown.out);
    if (all.isEmpty) return null;
    return all.firstWhere(
      (i) => _interface == null || i['name'] == _interface,
      orElse: () => all.first,
    );
  }

  @override
  Future<bool> join(String ssid, String password, Duration timeout) async {
    final clock = Stopwatch()..start();
    final me = await _me();
    final interface = me?['name'];
    if (interface == null) return false;
    _interface = interface;
    _original = me?['profile'];

    await _run('netsh', [
      'wlan', 'delete', 'profile', 'name=$_profile', 'interface=$interface', //
    ]);
    final temp = await Directory.systemTemp.createTemp('pickpocket');
    final xml = File('${temp.path}\\profile.xml');
    try {
      await xml.writeAsString(windowsProfile(ssid, password));
      final added = await _run('netsh', [
        'wlan', 'add', 'profile', 'filename=${xml.path}', //
        'interface=$interface', 'user=current',
      ]);
      if (!added.ok) return false;
    } finally {
      await temp.delete(recursive: true);
    }
    _prepared = true;

    // Only ask again once Windows has given up: a second connect while it is
    // still associating restarts it.
    while (clock.elapsed < timeout) {
      final asked = await _run('netsh', [
        'wlan', 'connect', 'name=$_profile', 'ssid=$ssid', //
        'interface=$interface',
      ]);
      if (!asked.ok) {
        await Future<void>.delayed(const Duration(seconds: 1));
        continue;
      }
      while (clock.elapsed < timeout) {
        if (await _waitForAddress(const Duration(seconds: 1))) return true;
        final state = (await _me())?['state']?.toLowerCase();
        if (state == 'disconnected' || state == 'getrennt') break;
      }
    }
    return false;
  }

  @override
  Future<void> restore() async {
    if (!_prepared) return;
    _prepared = false;
    final interface = _interface;
    final original = _original;
    if (original != null && original != _profile) {
      await _run('netsh', [
        'wlan', 'connect', 'name=$original', 'interface=$interface', //
      ]);
    } else {
      await _run('netsh', ['wlan', 'disconnect', 'interface=$interface']);
    }
    await _run('netsh', [
      'wlan', 'delete', 'profile', 'name=$_profile', 'interface=$interface', //
    ]);
  }
}
