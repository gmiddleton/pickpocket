import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

@Native<Pointer<Float> Function(Pointer<Uint8>, Int64, Pointer<Int64>)>(
  symbol: 'pp_mp3_decode',
)
external Pointer<Float> _decode(
  Pointer<Uint8> data,
  int length,
  Pointer<Int64> outSamples,
);

@Native<Void Function(Pointer<Float>)>(symbol: 'pp_mp3_free')
external void _free(Pointer<Float> samples);

/// The sample rate [DecodedAudio] is always in.
const int kSampleRate = 16000;

/// Mono 16 kHz audio held in native memory. [samples] is a view of that
/// memory, not a copy, so it must not be used after [dispose].
class DecodedAudio {
  DecodedAudio._(this._pointer, this.samples);

  final Pointer<Float> _pointer;
  final Float32List samples;
  bool _disposed = false;

  double get seconds => samples.length / kSampleRate;

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _free(_pointer);
  }
}

/// Decodes an MP3 file's bytes. Throws [FormatException] if no audio is found.
DecodedAudio decodeMp3(Uint8List mp3) {
  final data = malloc<Uint8>(mp3.isEmpty ? 1 : mp3.length);
  final count = malloc<Int64>();
  try {
    data.asTypedList(mp3.length).setAll(0, mp3);
    final pointer = _decode(data, mp3.length, count);
    if (pointer == nullptr || count.value <= 0) {
      throw const FormatException('No MP3 audio could be decoded.');
    }
    return DecodedAudio._(pointer, pointer.asTypedList(count.value));
  } finally {
    malloc.free(data);
    malloc.free(count);
  }
}
