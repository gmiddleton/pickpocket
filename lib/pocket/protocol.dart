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

bool isValidSessionKey(String key) => RegExp(r'^[A-Za-z0-9]{16}$').hasMatch(key);

/// Reassembles the MP3 from transfer notifications.
///
/// Firmware 1.8.9 sends the short notification that closes each 4096-byte
/// block twice, and the size it announces counts both copies. A notification
/// is dropped only when it directly follows a short one that closed a block
/// exactly and is identical to it, so repeated packets inside quiet passages
/// are never touched.
class AudioAssembler {
  final BytesBuilder _data = BytesBuilder(copy: false);

  /// Every byte that arrived, duplicates included. This is what the size
  /// announced by the device is checked against.
  int received = 0;
  int duplicateBytes = 0;

  int _blockFill = 0;
  int _maxPacket = 0;
  List<int>? _blockTail;

  void add(List<int> packet) {
    received += packet.length;
    final tail = _blockTail;
    _blockTail = null;
    if (tail != null && _same(tail, packet)) {
      duplicateBytes += packet.length;
      return;
    }
    _data.add(packet);
    if (packet.length > _maxPacket) _maxPacket = packet.length;
    _blockFill += packet.length;
    if (_blockFill == kBleBlockSize && packet.length < _maxPacket) {
      _blockTail = List<int>.of(packet);
    }
    _blockFill %= kBleBlockSize;
  }

  List<int> takeBytes() => _data.takeBytes();

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
