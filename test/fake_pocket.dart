import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pickpocket/pocket/link.dart';
import 'package:pickpocket/pocket/protocol.dart';

/// A Pocket that behaves as PROTOCOL.md describes, for tests.
class FakePocket implements PocketLink {
  FakePocket({this.key});

  /// Null means freshly hardware-reset: it adopts the first key it is sent.
  String? key;

  /// date -> name -> MP3 bytes.
  final Map<String, Map<String, Uint8List>> files = {};

  /// Firmware 1.8.9 sends the notification closing each block twice.
  bool duplicateBlockTails = false;

  /// BlueZ can deliver each reply several times.
  int repeatReplies = 1;

  /// Stop a transfer after this many bytes, then say it is over.
  int? cutTransferAt;

  /// Extra listing lines to send, e.g. entries with hostile names.
  final List<String> extraListLines = [];

  // ── Wi-Fi access point ──
  /// 0 off, 2 waiting for a client, 1 a client has joined.
  int wifiStatus = 0;

  /// Ignore this many WIFIO commands, as firmware 1.8 sometimes does.
  int ignoreWifio = 0;

  /// Stop sending over Wi-Fi after this many bytes.
  int? cutWifiAt;

  /// True if U&WIFI ever arrived with no transfer connection open, which
  /// hangs a real device.
  bool switchedWithoutClient = false;
  ServerSocket? _server;
  Socket? _wifiClient;
  Uint8List? _staged;
  int get transferPort => _server!.port;

  /// Opens the transfer port (on loopback). Connections are only accepted
  /// while the access point is up.
  Future<void> prepareWifi() async {
    final server = _server = await ServerSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    server.listen((socket) {
      if (wifiStatus == 0) {
        socket.destroy();
        return;
      }
      _wifiClient = socket;
      socket.listen((_) {}, onError: (_) {}, onDone: () => _wifiClient = null);
    });
  }

  /// What joining the network does on the device's side.
  void clientJoined() {
    if (wifiStatus != 0) wifiStatus = 1;
  }

  Future<void> shutDownWifi() async {
    _wifiClient?.destroy();
    await _server?.close();
  }

  final List<String> received = [];
  bool _authed = false;
  bool _audioSubscribed = false;
  final _closed = Completer<void>();
  final _replies = StreamController<Uint8List>.broadcast();
  final _audio = StreamController<Uint8List>.broadcast();

  void add(String date, String name, Uint8List mp3) =>
      (files[date] ??= {})[name] = mp3;

  @override
  Stream<Uint8List> get replies => _replies.stream;
  @override
  Stream<Uint8List> get audio => _audio.stream;
  @override
  Future<void> get closed => _closed.future;
  @override
  bool get isOpen => !_closed.isCompleted;

  @override
  Future<void> close() async {
    _live?.cancel();
    if (!_closed.isCompleted) _closed.complete();
  }

  /// Whether the Pocket is recording: it then streams the recording live
  /// to whoever is subscribed to the audio characteristic.
  bool recordingLive = false;

  /// Whether `APP&STO` stops a recording (not known for the real device).
  bool stopOnCommand = true;

  /// Whether `APP&STA` starts a recording (not known for the real device).
  bool startOnCommand = true;
  Timer? _live;

  @override
  Future<void> setAudioSubscribed(bool subscribed) async {
    _audioSubscribed = subscribed;
    _live?.cancel();
    if (!subscribed) return;
    _live = Timer.periodic(const Duration(milliseconds: 36), (_) {
      if (recordingLive && isOpen) _audio.add(Uint8List(144));
    });
  }

  /// Something the Pocket says by itself, such as a recording starting.
  void say(String message) => _say(message);

  void _say(String message) {
    if (!isOpen) return;
    for (var i = 0; i < repeatReplies; i++) {
      _replies.add(ascii.encode(message));
    }
  }

  @override
  Future<void> write(Uint8List data) async {
    final text = ascii.decode(data);
    received.add(text);
    if (!text.startsWith('APP&')) return;
    // Answer after the write returns, as a real device does.
    unawaited(
      Future<void>.delayed(Duration.zero, () => _handle(text.substring(4))),
    );
  }

  Future<void> _handle(String command) async {
    if (command.startsWith('SK&')) {
      final sent = command.substring(3);
      if (key == null) {
        key = sent;
        _authed = true;
        _say('MCU&SK&OK');
        _say('MCU&WIFIO');
        // A newly paired device drops the connection about a second later.
        unawaited(
          Future<void>.delayed(const Duration(milliseconds: 50), close),
        );
      } else if (sent == key) {
        _authed = true;
        _say('MCU&SK&OK');
      } else {
        _say('MCU&SK&ERR');
        await close();
      }
      return;
    }
    if (!_authed) return;
    final parts = command.split('&');
    switch (parts[0]) {
      case 'STA':
        if (startOnCommand && !recordingLive) {
          recordingLive = true;
          _say('MCU&REC&CON');
          _say('MCU&STA&20261002141414');
        }
      case 'STO':
        if (stopOnCommand && recordingLive) {
          recordingLive = false;
          _say('MCU&STO');
        }
      case 'BAT':
        _say('MCU&BAT&58');
      case 'SPACE':
        _say('MCU&SPA&060846&061032');
      case 'FW':
        _say('MCU&FW&1.8');
      case 'T':
        _say('MCU&T&OK');
      case 'LIST_DIRS':
        for (final date in files.keys) {
          _say('MCU&DIRS&$date');
        }
        _say('MCU&DIRS_SUM&${files.length.toString().padLeft(3, '0')}');
      case 'LIST':
        final entries = files[parts[1]] ?? {};
        for (final entry in entries.entries) {
          _say(
            'MCU&F&${parts[1]}&${entry.key}&'
            '${entry.value.length ~/ kBytesPerSecond}',
          );
        }
        extraListLines.forEach(_say);
        final count = entries.length + extraListLines.length;
        _say('MCU&LIST&${count.toString().padLeft(3, '0')}');
      case 'D':
        files[parts[1]]?.remove(parts[2]);
        _say('MCU&D');
      case 'WIFIO':
        if (ignoreWifio > 0) {
          ignoreWifio--;
          return;
        }
        wifiStatus = 2;
        _say('MCU&WIFIO');
      case 'WIFI':
        _say('MCU&WIFI&PKT01_GREY_TEST&${key!.substring(0, 8)}');
      case 'WIFIS':
        _say('MCU&WIFIS&$wifiStatus');
      case 'WPING':
        _say('MCU&WPING');
      case 'WIFIC':
        wifiStatus = 0;
        _staged = null;
        _wifiClient?.destroy();
        _wifiClient = null;
        _say('MCU&WIFIC');
      case 'U' when parts.length == 2 && parts[1] == 'WIFI':
        final client = _wifiClient;
        final mp3 = _staged;
        _say('MCU&U&WIFI');
        if (client == null || mp3 == null) {
          switchedWithoutClient = true;
          return;
        }
        _say('MCU&U&${mp3.length}');
        final cut = cutWifiAt;
        if (cut != null && cut < mp3.length) {
          client.add(Uint8List.sublistView(mp3, 0, cut));
          await client.flush();
          return;
        }
        client.add(mp3);
        client.add(kEndMarker);
        await client.flush();
        _say('MCU&OFF');
      case 'U' when _wifiClient != null:
        // A Bluetooth transfer starts, and is about to be switched.
        final mp3 = _staged = files[parts[1]]?[parts[2]];
        if (mp3 != null) _say('MCU&U&${mp3.length}');
      case 'U':
        await _send(files[parts[1]]?[parts[2]]);
    }
  }

  Future<void> _send(Uint8List? mp3) async {
    if (mp3 == null) return;
    final packets = <Uint8List>[];
    for (var block = 0; block < mp3.length; block += kBleBlockSize) {
      final end = block + kBleBlockSize < mp3.length
          ? block + kBleBlockSize
          : mp3.length;
      for (var at = block; at < end; at += 244) {
        final packet = Uint8List.sublistView(
          mp3,
          at,
          at + 244 < end ? at + 244 : end,
        );
        packets.add(packet);
        final closesFullBlock = at + 244 >= end && end - block == kBleBlockSize;
        if (duplicateBlockTails && closesFullBlock) packets.add(packet);
      }
    }
    final announced = packets.fold<int>(0, (sum, p) => sum + p.length);
    _say('MCU&U&$announced');
    if (!_audioSubscribed) {
      _say('MCU&OFF');
      return;
    }
    var sent = 0;
    for (final packet in packets) {
      if (cutTransferAt != null && sent >= cutTransferAt!) break;
      _audio.add(packet);
      sent += packet.length;
      if (sent % (kBleBlockSize * 8) < 244) {
        await Future<void>.delayed(Duration.zero);
      }
    }
    _say('MCU&OFF');
  }
}

/// Bytes that look like the Pocket's MP3: 144-byte frames with its header.
Uint8List fakeMp3(int bytes, {int seed = 1}) {
  final data = Uint8List(bytes);
  var x = seed;
  for (var i = 0; i < bytes; i++) {
    x = (x * 1103515245 + 12345) & 0x7fffffff;
    data[i] = x >> 16;
  }
  for (var i = 0; i + 4 <= bytes; i += 144) {
    data.setAll(i, [0xff, 0xf3, 0x48, 0xc4]);
  }
  return data;
}
