import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pickpocket/app_state.dart';
import 'package:pickpocket/pocket/client.dart';
import 'package:pickpocket/pocket/link.dart';
import 'package:pickpocket/pocket/protocol.dart';
import 'package:pickpocket/pocket/wifi_join.dart';
import 'package:pickpocket/store.dart';

import 'fake_pocket.dart';

const key = 'ABCDEFGH12345678';
const recording = Recording('2026-10-02', '20261002101010', 1800);

/// Stands in for the operating system joining the Pocket's network.
class FakeJoiner implements WifiJoiner {
  FakeJoiner(this.pocket, {this.succeeds = true});
  final FakePocket pocket;
  final bool succeeds;
  String? ssid;
  String? password;
  int restored = 0;

  @override
  Future<bool> join(String ssid, String password, Duration timeout) async {
    this.ssid = ssid;
    this.password = password;
    if (succeeds) pocket.clientJoined();
    return succeeds;
  }

  @override
  Future<void> restore() async => restored++;
}

Future<(FakePocket, PocketClient)> setUpPocket(List<int> mp3) async {
  final pocket = FakePocket(key: key)
    ..add(recording.date, recording.name, fakeMp3(mp3.length));
  await pocket.prepareWifi();
  addTearDown(pocket.shutDownWifi);
  final client = PocketClient(pocket);
  expect(await client.authenticate(key), AuthResult.ok);
  return (pocket, client);
}

void main() {
  const loopback = '127.0.0.1';

  test('downloads over Wi-Fi byte for byte, then puts everything back', () async {
    final mp3 = fakeMp3(900000);
    final (pocket, client) = await setUpPocket(mp3);
    final joiner = FakeJoiner(pocket);
    final stages = <String>[];
    var last = 0;
    final got = await client.downloadWifi(
      recording,
      joiner,
      host: loopback,
      port: pocket.transferPort,
      onStage: stages.add,
      onProgress: (received, total) {
        expect(total, mp3.length);
        last = received;
      },
    );
    expect(got, mp3, reason: 'the end marker is not part of the file');
    expect(last, mp3.length);
    expect(stages.last, 'Downloading over Wi-Fi');
    expect(joiner.ssid, 'PKT01_GREY_TEST');
    expect(joiner.password, 'ABCDEFGH', reason: 'first 8 of the session key');
    expect(joiner.restored, 1);

    // The order the device needs: file request, then the switch, then the
    // access point is lowered.
    final sent = pocket.received;
    final request = sent.indexOf('APP&U&2026-10-02&20261002101010');
    final change = sent.indexOf('APP&U&WIFI');
    expect(sent.indexOf('APP&WIFIO') < request, isTrue);
    expect(request < change, isTrue);
    expect(change < sent.lastIndexOf('APP&WIFIC'), isTrue);
    expect(pocket.switchedWithoutClient, isFalse);
    expect(pocket.wifiStatus, 0);

    // Bluetooth still works afterwards.
    expect(await client.download(recording), mp3);
  });

  test('raises the access point again if the first try is ignored', () async {
    final mp3 = fakeMp3(50000);
    final (pocket, client) = await setUpPocket(mp3);
    pocket.ignoreWifio = 1;
    final got = await client.downloadWifi(
      recording,
      FakeJoiner(pocket),
      host: loopback,
      port: pocket.transferPort,
    );
    expect(got, mp3);
  }, timeout: const Timeout(Duration(seconds: 40)));

  test('never switches to Wi-Fi when the network could not be joined', () async {
    final (pocket, client) = await setUpPocket(fakeMp3(50000));
    final joiner = FakeJoiner(pocket, succeeds: false);
    await expectLater(
      client.downloadWifi(
        recording,
        joiner,
        host: loopback,
        port: pocket.transferPort,
      ),
      throwsA(isA<PocketException>()),
    );
    expect(pocket.received, isNot(contains('APP&U&WIFI')));
    expect(pocket.received.last, 'APP&WIFIC', reason: 'Wi-Fi is switched off');
    expect(joiner.restored, 1);
  });

  test('a transfer cut short is an error, and still cleans up', () async {
    final (pocket, client) = await setUpPocket(fakeMp3(200000));
    pocket.cutWifiAt = 70000;
    final joiner = FakeJoiner(pocket);
    await expectLater(
      client.downloadWifi(
        recording,
        joiner,
        host: loopback,
        port: pocket.transferPort,
        idleTimeout: const Duration(milliseconds: 500),
      ),
      throwsA(
        isA<PocketException>().having(
          (e) => e.message,
          'message',
          contains('70000 of 200000'),
        ),
      ),
    );
    expect(pocket.received, contains('APP&WIFIC'));
    expect(joiner.restored, 1);
  });

  group('app', () {
    late Directory temp;
    setUp(() => temp = Directory.systemTemp.createTempSync('pickpocket'));
    tearDown(() => temp.deleteSync(recursive: true));

    Future<void> finish(Item item) async {
      while (item.busy) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }

    test('falls back to Bluetooth when Wi-Fi fails, and says so', () async {
      final mp3 = fakeMp3(60000);
      final (pocket, _) = await setUpPocket(mp3);
      final joiner = FakeJoiner(pocket, succeeds: false);
      final state = AppState(
        Store(temp),
        findPocket: (_) async => const FoundPocket('aa:bb', 'PKT01_GREY_TEST'),
        openLink: (_) async => pocket,
        wifiJoiner: () async => joiner,
        wifiMinSeconds: 10,
      )..useSessionKey(key);
      expect(await state.connect(), isTrue);
      final item = state.items.single;
      state.process(item, transcribeIt: false);
      await finish(item);

      expect(item.error, isNull);
      expect(state.store.audioFile(item.recording).readAsBytesSync(), mp3);
      expect(state.notices.join(), contains('Using Bluetooth'));
      expect(joiner.restored, 1);
    });

    test('short recordings stay on Bluetooth', () async {
      final mp3 = fakeMp3(60000); // 15 seconds
      final (pocket, _) = await setUpPocket(mp3);
      var asked = 0;
      final state = AppState(
        Store(temp),
        findPocket: (_) async => const FoundPocket('aa:bb', 'PKT01_GREY_TEST'),
        openLink: (_) async => pocket,
        wifiJoiner: () async {
          asked++;
          return FakeJoiner(pocket);
        },
      )..useSessionKey(key);
      expect(await state.connect(), isTrue);
      final item = state.items.single;
      state.process(item, transcribeIt: false);
      await finish(item);
      expect(item.saved, isTrue);
      expect(asked, 0, reason: '15 s is under the 15-minute threshold');
      expect(pocket.received, isNot(contains('APP&WIFIO')));
    });
  });

  group('desktop joiners', () {
    test('reads nmcli terse output with escaped colons', () {
      expect(splitTerse(r'My\:Net:abc-123:wifi:wlan0'), [
        'My:Net',
        'abc-123',
        'wifi',
        'wlan0',
      ]);
    });

    test('reads netsh interfaces in English and German', () {
      const english = '''
There is 1 interface on the system:

    Name                   : Wi-Fi
    Description            : Intel(R) Wi-Fi 6 AX201
    State                  : connected
    SSID                   : HomeNet
    Profile                : HomeNet
''';
      expect(parseNetshInterfaces(english).single, {
        'name': 'Wi-Fi',
        'state': 'connected',
        'profile': 'HomeNet',
      });
      const german = '''
    Name                   : WLAN
    Status                 : Getrennt
''';
      expect(parseNetshInterfaces(german).single['state'], 'Getrennt');
    });

    test('the Windows profile is hidden, WPA2, and escaped', () {
      final xml = windowsProfile('PKT01_<A&B>', 'pass<1>');
      expect(xml, contains('<nonBroadcast>true</nonBroadcast>'));
      expect(xml, contains('<authentication>WPA2PSK</authentication>'));
      expect(xml, contains('PKT01_&lt;A&amp;B&gt;'));
      expect(xml, contains('<keyMaterial>pass&lt;1&gt;</keyMaterial>'));
    });
  });
}
