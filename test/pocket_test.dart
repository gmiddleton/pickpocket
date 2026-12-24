import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pickpocket/app_state.dart';
import 'package:pickpocket/pocket/client.dart';
import 'package:pickpocket/pocket/link.dart';
import 'package:pickpocket/pocket/protocol.dart';
import 'package:pickpocket/store.dart';

import 'fake_pocket.dart';

const key = 'ABCDEFGH12345678';

Future<PocketClient> connected(FakePocket pocket) async {
  final client = PocketClient(pocket);
  expect(await client.authenticate(key), AuthResult.ok);
  return client;
}

void main() {
  group('protocol', () {
    test('splits messages that arrive back to back', () {
      expect(splitMessages('MCU&WIFIOMCU&OFF\u0000\u0000'), [
        'MCU&WIFIO',
        'MCU&OFF',
      ]);
    });

    test('reads listing entries and rejects unsafe names', () {
      final good = parseListEntry('MCU&F&2026-03-28&20260328001919&6222');
      expect(
        good.recording,
        const Recording('2026-03-28', '20260328001919', 0),
      );
      expect(good.recording!.seconds, 6222);
      final bad = parseListEntry('MCU&F&2026-03-28&../../etc/passwd&5');
      expect(bad.wellFormed, isTrue);
      expect(bad.recording, isNull);
      expect(parseListEntry('MCU&LIST&020').wellFormed, isFalse);
    });

    test('reads start times from both name forms', () {
      expect(
        parseRecordingTime('20261009032636'),
        DateTime.utc(2026, 10, 9, 3, 26, 36),
      );
      expect(
        parseRecordingTime('PH261002211958'),
        DateTime.utc(2026, 10, 2, 21, 19, 58),
      );
      expect(parseRecordingTime('something-else'), isNull);
    });

    test('session keys are 16 letters and digits', () {
      expect(isValidSessionKey(generateSessionKey()), isTrue);
      expect(isValidSessionKey('short'), isFalse);
      expect(isValidSessionKey('ABCDEFGH1234567&'), isFalse);
    });
  });

  group('client', () {
    test('a wrong key is refused', () async {
      final client = PocketClient(FakePocket(key: 'ZZZZZZZZZZZZZZZZ'));
      expect(await client.authenticate(key), AuthResult.refused);
    });

    test('reports battery, storage and firmware', () async {
      final client = await connected(FakePocket(key: key));
      final status = await client.status();
      expect(status.battery, 58);
      expect(status.freeMb, 60846);
      expect(status.totalMb, 61032);
      expect(status.firmware, '1.8');
      expect(await client.setClock(DateTime.utc(2026, 1, 2, 3, 4, 5)), isTrue);
      expect((client.link as FakePocket).received.last, 'APP&T&20260102030405');
    });

    test('lists recordings oldest first, PH names by their time', () async {
      final pocket = FakePocket(key: key)
        ..add('2026-10-03', '20261003081846', fakeMp3(8000))
        ..add('2026-10-02', 'PH261002211958', fakeMp3(4000))
        ..add('2026-10-02', '20261002101010', fakeMp3(12000));
      final client = await connected(pocket);
      final all = await client.listAll();
      expect(all.map((r) => r.name), [
        '20261002101010',
        'PH261002211958',
        '20261003081846',
      ]);
      expect(all.first.seconds, 3);
    });

    test('copes with replies delivered four times (Linux)', () async {
      final pocket = FakePocket(key: key)
        ..repeatReplies = 4
        ..add('2026-10-02', '20261002101010', fakeMp3(4000))
        ..add('2026-10-02', '20261002111111', fakeMp3(4000));
      final client = await connected(pocket);
      expect((await client.listAll()).length, 2);
    });

    test('skips hostile names without losing the listing', () async {
      final pocket = FakePocket(key: key)
        ..add('2026-10-02', '20261002101010', fakeMp3(4000))
        ..extraListLines.add('MCU&F&2026-10-02&../../evil&9');
      final client = await connected(pocket);
      expect((await client.listAll()).map((r) => r.name), ['20261002101010']);
    });

    test('downloads a recording byte for byte', () async {
      final mp3 = fakeMp3(101996);
      final pocket = FakePocket(key: key)
        ..add('2026-10-02', '20261002101010', mp3);
      final client = await connected(pocket);
      var last = 0;
      final got = await client.download(
        const Recording('2026-10-02', '20261002101010', 25),
        onProgress: (received, total) {
          expect(total, mp3.length);
          last = received;
        },
      );
      expect(got, mp3);
      expect(last, mp3.length);
    });

    test('drops the block tails firmware 1.8.9 sends twice', () async {
      final mp3 = fakeMp3(4096 * 5 + 1000);
      final pocket = FakePocket(key: key)
        ..duplicateBlockTails = true
        ..add('2026-10-02', '20261002101010', mp3);
      final client = await connected(pocket);
      final got = await client.download(
        const Recording('2026-10-02', '20261002101010', 5),
      );
      expect(got, mp3);
    });

    test('keeps identical packets inside silence', () async {
      // All zeros: packets repeat, but none is a duplicated block tail.
      final mp3 = Uint8List(4096 * 3 + 500);
      final pocket = FakePocket(key: key)
        ..add('2026-10-02', '20261002101010', mp3);
      final client = await connected(pocket);
      final got = await client.download(
        const Recording('2026-10-02', '20261002101010', 3),
      );
      expect(got, mp3);
    });

    test('a transfer that ends early is an error, not a file', () async {
      final pocket = FakePocket(key: key)
        ..cutTransferAt = 20000
        ..add('2026-10-02', '20261002101010', fakeMp3(60000));
      final client = await connected(pocket);
      expect(
        client.download(const Recording('2026-10-02', '20261002101010', 15)),
        throwsA(isA<PocketException>()),
      );
    });

    test('deletes one recording and confirms by listing', () async {
      final pocket = FakePocket(key: key)
        ..add('2026-10-03', '20261003081846', fakeMp3(4000))
        ..add('2026-10-03', '20261003090000', fakeMp3(4000));
      final client = await connected(pocket);
      const target = Recording('2026-10-03', '20261003081846', 1);
      expect(await client.delete(target), isTrue);
      expect(pocket.received, contains('APP&D&2026-10-03&20261003081846'));
      expect((await client.list('2026-10-03')).map((r) => r.name), [
        '20261003090000',
      ]);
    });
  });

  group('app', () {
    late Directory temp;
    setUp(() => temp = Directory.systemTemp.createTempSync('pickpocket'));
    tearDown(() => temp.deleteSync(recursive: true));

    AppState app(FakePocket Function() pocket) => AppState(
      Store(temp),
      findPocket: (_) async => const FoundPocket('aa:bb', 'PKT01_GREY_TEST'),
      openLink: (_) async => pocket(),
    );

    test('says so when Bluetooth is off, and connects once it is on', () async {
      final state = app(
        () => FakePocket()..add('2026-10-02', '20261002101010', fakeMp3(8000)),
      );
      final bluetooth = StreamController<bool>();
      state.watchBluetooth(bluetooth.stream);
      bluetooth.add(true);
      await pumpEventQueue();
      expect(state.bluetoothOff, isTrue);
      expect(await state.connect(pairNew: true), isFalse);
      expect(state.notices.single, contains('Bluetooth is off'));

      state.notices.clear();
      bluetooth.add(false);
      await pumpEventQueue();
      expect(state.bluetoothOff, isFalse);
      expect(await state.connect(pairNew: true), isTrue);
    });

    test(
      'a Bluetooth problem found while searching is shown plainly',
      () async {
        final state = AppState(
          Store(temp),
          findPocket: (_) async =>
              throw const BluetoothUnavailable(kBluetoothOff),
        );
        expect(await state.connect(pairNew: true), isFalse);
        expect(state.notices.single, kBluetoothOff);
      },
    );

    test('a swipe down connects and downloads what is new', () async {
      late FakePocket pocket;
      final state = app(
        () =>
            pocket = FakePocket(key: key)
              ..add('2026-10-02', '20261002101010', fakeMp3(8000)),
      )..useSessionKey(key);
      await state.sync();
      expect(state.isConnected, isTrue);
      await Future<void>.delayed(const Duration(seconds: 2));
      expect(state.items.single.saved, isTrue);
      expect(state.items.single.transcript, isNull);

      pocket.add('2026-10-02', '20261002121212', fakeMp3(6000));
      await state.sync();
      await Future<void>.delayed(const Duration(seconds: 2));
      expect(state.items.every((i) => i.saved), isTrue);

      // A recording in progress is listed but left alone.
      pocket.say('MCU&STA&20261002131313');
      pocket.recordingLive = true;
      pocket.add('2026-10-02', '20261002131313', fakeMp3(100));
      await pumpEventQueue();
      await state.sync();
      expect(state.items.length, 3);
      await Future<void>.delayed(const Duration(seconds: 1));
      final unsaved = state.items.where((i) => !i.saved).toList();
      expect(unsaved.single.recording.name, '20261002131313');
      expect(unsaved.single.error, isNull, reason: 'left alone, not failed');
    });

    test('will not download while the Pocket is recording', () async {
      late FakePocket pocket;
      final state = app(
        () =>
            pocket = FakePocket(key: key)
              ..add('2026-10-02', '20261002101010', fakeMp3(8000)),
      )..useSessionKey(key);
      expect(await state.connect(), isTrue);
      final item = state.items.single;

      pocket.say('MCU&STA&20261002111111');
      pocket.recordingLive = true;
      await pumpEventQueue();
      expect(state.pocketRecording, isTrue);
      state.process(item, transcribeIt: false);
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(item.error, contains('The Pocket is recording'));
      expect(item.saved, isFalse);

      pocket.say('MCU&STO');
      pocket.recordingLive = false;
      await pumpEventQueue();
      expect(state.pocketRecording, isFalse);
      state.process(item, transcribeIt: false);
      await Future<void>.delayed(const Duration(seconds: 2));
      expect(item.error, isNull);
      expect(item.saved, isTrue);
    });

    test('a recording running at connect is marked, not offered', () async {
      late FakePocket pocket;
      final state = app(
        () => pocket = FakePocket(key: key)
          ..recordingLive = true
          ..add('2026-10-02', '20261002101010', fakeMp3(8000))
          ..add('2026-10-02', '20261002111111', fakeMp3(100)),
      )..useSessionKey(key);
      expect(await state.connect(), isTrue);
      pocket.say('MCU&RT&20261002111111&00042');
      await pumpEventQueue();
      expect(state.pocketRecording, isTrue);
      final running = state.items.firstWhere(
        (i) => i.recording.name == '20261002111111',
      );
      expect(state.beingRecorded(running), isTrue);
      expect(state.items.where(state.beingRecorded).length, 1);
    });

    test(
      'the record button starts a recording, or says it could not',
      () async {
        late FakePocket pocket;
        final state = app(
          () =>
              pocket = FakePocket(key: key)
                ..add('2026-10-02', '20261002101010', fakeMp3(8000)),
        )..useSessionKey(key);
        expect(await state.connect(), isTrue);
        await state.startRecording();
        expect(state.pocketRecording, isTrue);
        expect(state.notices, isEmpty);
        await state.stopRecording();
        expect(state.pocketRecording, isFalse);

        pocket.startOnCommand = false;
        await state.startRecording();
        expect(state.pocketRecording, isFalse);
        expect(state.notices.single, contains('did not start recording'));
      },
    );

    test('the widget connects first, then starts or stops', () async {
      final state = app(
        () =>
            FakePocket(key: key)
              ..add('2026-10-02', '20261002101010', fakeMp3(8000)),
      );
      await state.fromWidget(start: true);
      expect(state.isConnected, isFalse);
      expect(state.notices.single, contains('Set up'));
      state.notices.clear();

      state.useSessionKey(key);
      await state.fromWidget(start: true);
      expect(state.isConnected, isTrue);
      expect(state.pocketRecording, isTrue);
      expect(state.notices.single, 'The Pocket is recording.');
      state.notices.clear();

      // Already connected: the second tap goes straight to the Pocket.
      await state.fromWidget(start: false);
      expect(state.pocketRecording, isFalse);
      expect(state.notices.single, 'The Pocket has stopped recording.');
    });

    test('the stop button stops a recording, or says it could not', () async {
      late FakePocket pocket;
      final state = app(
        () =>
            pocket = FakePocket(key: key)
              ..add('2026-10-02', '20261002101010', fakeMp3(8000)),
      )..useSessionKey(key);
      expect(await state.connect(), isTrue);
      pocket.say('MCU&STA&20261002111111');
      pocket.recordingLive = true;
      await pumpEventQueue();
      await state.stopRecording();
      expect(state.pocketRecording, isFalse);
      expect(state.notices, isEmpty);

      pocket.say('MCU&STA&20261002121212');
      pocket
        ..recordingLive = true
        ..stopOnCommand = false;
      await pumpEventQueue();
      await state.stopRecording();
      expect(state.pocketRecording, isTrue);
      expect(state.notices.single, contains('still recording'));
    });

    test('a missed stop message does not block downloads', () async {
      late FakePocket pocket;
      final state = app(
        () =>
            pocket = FakePocket(key: key)
              ..add('2026-10-02', '20261002101010', fakeMp3(8000)),
      )..useSessionKey(key);
      expect(await state.connect(), isTrue);
      pocket.say('MCU&STA&20261002111111');
      await pumpEventQueue();
      expect(state.pocketRecording, isTrue);
      // The recording stops, but the Pocket never says so.
      state.process(state.items.single, transcribeIt: false);
      await Future<void>.delayed(const Duration(seconds: 2));
      expect(state.items.single.saved, isTrue);
      expect(state.pocketRecording, isFalse);
    });

    test('a recording already running at connect is noticed', () async {
      late FakePocket pocket;
      final state = app(
        () => pocket = FakePocket(key: key)
          ..recordingLive = true
          ..add('2026-10-02', '20261002101010', fakeMp3(8000)),
      )..useSessionKey(key);
      expect(await state.connect(), isTrue);
      expect(state.pocketRecording, isFalse, reason: 'nothing said so yet');
      state.process(state.items.single, transcribeIt: false);
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(state.items.single.error, contains('The Pocket is recording'));
      expect(state.pocketRecording, isTrue);

      pocket.recordingLive = false;
      await state.refresh();
      expect(state.pocketRecording, isFalse);
    });

    test('pairs a reset Pocket, reconnects, and remembers the key', () async {
      String? adopted;
      FakePocket make() =>
          FakePocket(key: adopted)
            ..add('2026-10-02', '20261002101010', fakeMp3(8000));
      final links = <FakePocket>[];
      final state = app(() {
        final link = make();
        links.add(link);
        link.closed.then((_) => adopted = link.key);
        return link;
      });
      expect(await state.connect(pairNew: true), isTrue);
      expect(links.length, 2, reason: 'reconnects after the pairing drop');
      expect(isValidSessionKey(state.settings.sessionKey!), isTrue);
      expect(Store(temp)..load(), isA<Store>());
      expect((Store(temp)..load()).settings.sessionKey, adopted);
      expect(state.isConnected, isTrue);
      expect(state.status!.battery, 58);
      expect(state.items.single.onPocket, isTrue);
    });

    test('downloads to disk, then deletes from the Pocket', () async {
      final mp3 = fakeMp3(40000);
      final pocket = FakePocket(key: key)
        ..add('2026-10-02', '20261002101010', mp3);
      final state = app(() => pocket)..useSessionKey(key);
      expect(await state.connect(), isTrue);
      final item = state.items.single;

      state.process(item, transcribeIt: false);
      while (item.busy) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(item.error, isNull);
      expect(item.saved, isTrue);
      expect(state.store.audioFile(item.recording).readAsBytesSync(), mp3);

      await state.deleteFromPocket(item);
      expect(pocket.files['2026-10-02'], isEmpty);
      expect(state.items.single.onPocket, isFalse);
      expect(state.items.single.saved, isTrue, reason: 'local copy is kept');
    });

    test('a refused key leaves the app disconnected', () async {
      final state = app(() => FakePocket(key: 'ZZZZZZZZZZZZZZZZ'))
        ..useSessionKey(key);
      expect(await state.connect(), isFalse);
      expect(state.isConnected, isFalse);
      expect(state.notices.single, contains('refused'));
    });
  });
}
