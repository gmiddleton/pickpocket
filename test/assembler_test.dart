import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pickpocket/pocket/protocol.dart';

/// A recording as the Pocket makes them: 144-byte MPEG-2 Layer III frames,
/// 16 kHz mono at 32 kbps, with noise for the audio.
Uint8List recording(int frames, [int seed = 1]) {
  final random = Random(seed);
  final out = BytesBuilder();
  for (var i = 0; i < frames; i++) {
    out.add([0xff, 0xf3, 0x48, 0xc4]);
    out.add(List.generate(140, (_) => random.nextInt(256)));
  }
  return out.takeBytes();
}

/// Cuts [data] the way the Pocket does: 4096-byte blocks, each sent as
/// 244-byte notifications and a short closing one.
List<List<int>> notifications(Uint8List data) {
  final out = <List<int>>[];
  for (var block = 0; block < data.length; block += 4096) {
    final end = min(block + 4096, data.length);
    for (var at = block; at < end; at += 244) {
      out.add(data.sublist(at, min(at + 244, end)));
    }
  }
  return out;
}

void main() {
  final mp3 = recording(205); // 29520 bytes: seven full blocks and a bit
  final packets = notifications(mp3);
  bool closesBlock(int i) => packets[i].length == 192;

  test('a clean recording is an unbroken run of frames', () {
    expect(isUnbrokenMp3(mp3), isTrue);
    expect(isUnbrokenMp3(mp3.sublist(0, mp3.length - 50)), isTrue);
  });

  test('a stray or missing piece breaks the run', () {
    final extra = [...mp3.sublist(0, 4096), ...mp3.sublist(3904)];
    expect(isUnbrokenMp3(extra), isFalse);
    expect(
      isUnbrokenMp3([...mp3.sublist(0, 1000), ...mp3.sublist(1244)]),
      isFalse,
    );
    expect(isUnbrokenMp3(List.filled(5000, 7)), isFalse);
  });

  test('no repeats: everything is kept', () {
    final assembler = AudioAssembler();
    packets.forEach(assembler.add);
    expect(assembler.build(), mp3);
    expect(assembler.verified, isTrue);
    expect(assembler.duplicateBytes, 0);
  });

  test('firmware 1.8.9: each block closer sent twice', () {
    final assembler = AudioAssembler();
    for (var i = 0; i < packets.length; i++) {
      assembler.add(packets[i]);
      if (closesBlock(i)) assembler.add(packets[i]);
    }
    expect(assembler.build(), mp3);
    expect(assembler.verified, isTrue);
    expect(assembler.duplicateBytes, 7 * 192);
  });

  test('more repeats than the announced size allows for', () {
    // Seen on a real Pocket: 9 x 192 bytes more than announced.
    final assembler = AudioAssembler();
    var closers = 0;
    for (var i = 0; i < packets.length; i++) {
      assembler.add(packets[i]);
      if (!closesBlock(i)) continue;
      assembler.add(packets[i]);
      if (closers++ < 2) assembler.add(packets[i]);
    }
    expect(assembler.build(), mp3);
    expect(assembler.verified, isTrue);
    expect(assembler.duplicateBytes, 9 * 192);
  });

  test('a long notification delivered twice is dropped too', () {
    final assembler = AudioAssembler();
    for (var i = 0; i < packets.length; i++) {
      assembler.add(packets[i]);
      if (i == 5 || i == 40) assembler.add(packets[i]);
    }
    expect(assembler.build(), mp3);
    expect(assembler.verified, isTrue);
  });

  test('a recording with a hole is not passed as good', () {
    final assembler = AudioAssembler();
    for (var i = 0; i < packets.length; i++) {
      if (i != 30) assembler.add(packets[i]);
    }
    assembler.build();
    expect(assembler.verified, isFalse);
  });
}
