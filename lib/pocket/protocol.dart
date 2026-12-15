/// The Pocket recorder's Bluetooth protocol: plain ASCII commands.
///
/// The app writes `APP&<command>`; the device answers `MCU&<reply>` as
/// notifications, and sends recordings as raw MP3 on a second characteristic.
/// Worked out by the pocket-libre project; see its PROTOCOL.md:
/// https://github.com/shahcolate/pocket-libre/blob/main/PROTOCOL.md
library;

import 'dart:math';
import 'dart:typed_data';

const String kService = '001120a0-2233-4455-6677-889912345678';

/// MP3 data arrives here as notifications.
const String kAudioChar = '001120a1-2233-4455-6677-889912345678';

/// Commands are written here, and replies arrive here as notifications.
const String kCommandChar = '001120a3-2233-4455-6677-889912345678';

const String kNamePrefix = 'PKT01';

/// Short service UUIDs the device advertises, in 128-bit form.
const List<String> kAdvertisedServices = [
  '00005536-0000-1000-8000-00805f9b34fb',
  '00002222-0000-1000-8000-00805f9b34fb',
];

/// Recordings are 32 kbps MP3: 4000 bytes for every second.
const int kBytesPerSecond = 4000;

/// A transfer sends the file in blocks of this size, each split into
/// notifications with a short one closing the block.
const int kBleBlockSize = 4096;

/// During a Wi-Fi transfer the Pocket is an access point at this address and
/// serves one recording per TCP connection on this port.
const String kTransferHost = '192.168.200.1';
const int kTransferPort = 8475;

/// Follows every file sent over Wi-Fi. The same for every file.
const List<int> kEndMarker = [
  0xba, 0x5a, 0x02, 0x8f, 0x04, 0xba, 0x5a, 0x02, 0x8f, 0x04, //
];

/// A recording stored on the Pocket.
class Recording implements Comparable<Recording> {
  const Recording(this.date, this.name, this.seconds);

  /// The folder it is listed under, e.g. `2026-03-28`.
  final String date;

  /// Usually the UTC start time as `YYYYMMDDHHmmss`; sometimes `PH` +
  /// `YYMMDDHHmmss`. Treated as an opaque name everywhere except [startedAt].
  final String name;

  final int seconds;

  String get id => '$date/$name';

  int get estimatedBytes => max(seconds, 0) * kBytesPerSecond;

  /// When the recording started, if the name carries a time. The device clock
  /// is kept in UTC by the vendor app and by this one.
  DateTime? get startedAt => parseRecordingTime(name);

  String get _sortKey =>
      '$date/${name.startsWith('PH') ? '20${name.substring(2)}' : name}';

  @override
  int compareTo(Recording other) => _sortKey.compareTo(other._sortKey);

  @override
  bool operator ==(Object other) => other is Recording && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'Recording($id, ${seconds}s)';
}

DateTime? parseRecordingTime(String name) {
  var digits = name;
  if (digits.startsWith('PH')) digits = '20${digits.substring(2)}';
  if (!RegExp(r'^\d{14}$').hasMatch(digits)) return null;
  int part(int from, int to) => int.parse(digits.substring(from, to));
  final month = part(4, 6), day = part(6, 8);
  final hour = part(8, 10), minute = part(10, 12), second = part(12, 14);
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  if (hour > 23 || minute > 59 || second > 59) return null;
  return DateTime.utc(part(0, 4), month, day, hour, minute, second);
}

final RegExp _safeId = RegExp(r'^[A-Za-z0-9._-]+$');

/// Dates and names from the device become file names, and the device is not
/// trusted input: this rejects anything that could leave its folder.
bool isSafeId(String value) =>
    value.isNotEmpty &&
    value != '.' &&
    value != '..' &&
    _safeId.hasMatch(value);

/// One notification can carry several messages back to back
/// (`MCU&WIFIOMCU&OFF`), padded with NULs.
List<String> splitMessages(String text) {
  final clean = text.replaceAll('\u0000', '').trim();
  return clean
      .split(RegExp(r'(?=MCU&)'))
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList();
}

/// A listing entry: `MCU&F&<date>&<name>&<seconds>`. Null if it isn't one.
/// [wellFormed] entries with an unsafe name return a recording of null but
/// still count towards the total the device announces.
({bool wellFormed, Recording? recording}) parseListEntry(String message) {
  final parts = message.split('&');
  if (parts.length < 5 || parts[0] != 'MCU' || parts[1] != 'F') {
    return (wellFormed: false, recording: null);
  }
  final date = parts[2], name = parts[3];
  if (!isSafeId(date) || !isSafeId(name)) {
    return (wellFormed: true, recording: null);
  }
  return (
    wellFormed: true,
    recording: Recording(date, name, int.tryParse(parts[4].trim()) ?? 0),
  );
}

const String _keyAlphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';

/// A new random session key, for pairing a Pocket that has been reset.
String generateSessionKey([Random? random]) {
  final source = random ?? Random.secure();
  return List.generate(
    16,
    (_) => _keyAlphabet[source.nextInt(_keyAlphabet.length)],
  ).join();
}

bool isValidSessionKey(String key) =>
    RegExp(r'^[A-Za-z0-9]{16}$').hasMatch(key);

/// Whether [data] is one unbroken run of MP3 frames from start to end: every
/// frame begins where the one before it stopped and has the same format. A
/// stray or missing piece anywhere shifts all later frames and fails this.
/// The last frame may be cut short. An ID3v2 tag at the start is skipped.
bool isUnbrokenMp3(List<int> data) {
  var at = 0;
  if (data.length > 10 &&
      data[0] == 0x49 &&
      data[1] == 0x44 &&
      data[2] == 0x33) {
    at =
        10 +
        ((data[6] & 0x7f) << 21 |
            (data[7] & 0x7f) << 14 |
            (data[8] & 0x7f) << 7 |
            (data[9] & 0x7f));
  }
  var frames = 0;
  int? format;
  while (at + 4 <= data.length) {
    final length = _mp3FrameLength(data, at);
    if (length == null) return false;
    // Version, layer and sample rate must not change inside a recording.
    final same = (data[at + 1] & 0x1e) << 8 | (data[at + 2] & 0x0c);
    if ((format ??= same) != same) return false;
    at += length;
    frames++;
  }
  return frames >= 2;
}

/// Length in bytes of the Layer III frame whose header is at [at], or null
/// if there is no valid header there.
int? _mp3FrameLength(List<int> d, int at) {
  if (d[at] != 0xff || (d[at + 1] & 0xe0) != 0xe0) return null;
  final version = (d[at + 1] >> 3) & 3; // 3 = MPEG-1, 2 = MPEG-2, 0 = 2.5
  final layer = (d[at + 1] >> 1) & 3; // 1 = Layer III
  final bitrateIndex = d[at + 2] >> 4;
  final rateIndex = (d[at + 2] >> 2) & 3;
  if (version == 1 || layer != 1) return null;
  if (bitrateIndex == 0 || bitrateIndex == 15 || rateIndex == 3) return null;
  const v1 = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320];
  const v2 = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160];
  const rates = [44100, 48000, 32000];
  final bitrate = (version == 3 ? v1 : v2)[bitrateIndex] * 1000;
  final rate = rates[rateIndex] ~/ (version == 3 ? 1 : (version == 2 ? 2 : 4));
  final padding = (d[at + 2] >> 1) & 1;
  return (version == 3 ? 144 : 72) * bitrate ~/ rate + padding;
}

/// Reassembles the MP3 from transfer notifications.
///
/// Firmware 1.8.9 sends the short notification that closes each 4096-byte
/// block twice, and the size it announces counts both copies. Other devices
/// have been seen to repeat more notifications than that, so the result is
/// judged by the audio itself: [build] tries the known ways of dropping
/// repeats and takes the first that leaves an unbroken run of MP3 frames.
class AudioAssembler {
  final List<List<int>> _packets = [];

  /// Every byte that arrived, duplicates included.
  int received = 0;

  /// Bytes left out of the last [build] as repeats.
  int duplicateBytes = 0;

  /// Whether the last [build] was an unbroken run of MP3 frames.
  bool verified = false;

  void add(List<int> packet) {
    received += packet.length;
    _packets.add(List<int>.of(packet));
  }

  /// The recording. [verified] says whether the audio checked out; if no
  /// way of dropping repeats did, this is the firmware 1.8.9 reading.
  Uint8List build() {
    final byBlock = _join(_dropBlockClosers());
    for (final candidate in [byBlock, _join(_dropRepeats()), _join(_packets)]) {
      if (isUnbrokenMp3(candidate)) {
        verified = true;
        duplicateBytes = received - candidate.length;
        return candidate;
      }
    }
    verified = false;
    duplicateBytes = received - byBlock.length;
    return byBlock;
  }

  /// What arrived, for an error message: how many notifications of each
  /// size, largest first.
  String describe() {
    final counts = <int, int>{};
    for (final packet in _packets) {
      counts[packet.length] = (counts[packet.length] ?? 0) + 1;
    }
    final sizes = counts.keys.toList()..sort((a, b) => b.compareTo(a));
    return sizes.take(4).map((size) => '${counts[size]}x$size').join(' ');
  }

  /// Drops a notification only when it directly follows a short one that
  /// closed a 4096-byte block exactly and is identical to it.
  List<List<int>> _dropBlockClosers() {
    final kept = <List<int>>[];
    var blockFill = 0, maxPacket = 0;
    List<int>? blockTail;
    for (final packet in _packets) {
      final tail = blockTail;
      blockTail = null;
      if (tail != null && _same(tail, packet)) continue;
      kept.add(packet);
      if (packet.length > maxPacket) maxPacket = packet.length;
      blockFill += packet.length;
      if (blockFill == kBleBlockSize && packet.length < maxPacket) {
        blockTail = packet;
      }
      blockFill %= kBleBlockSize;
    }
    return kept;
  }

  /// Drops every notification identical to the one kept before it.
  List<List<int>> _dropRepeats() {
    final kept = <List<int>>[];
    for (final packet in _packets) {
      if (kept.isNotEmpty && _same(kept.last, packet)) continue;
      kept.add(packet);
    }
    return kept;
  }

  static Uint8List _join(List<List<int>> packets) {
    final out = BytesBuilder(copy: false);
    for (final packet in packets) {
      out.add(packet);
    }
    return out.takeBytes();
  }

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
