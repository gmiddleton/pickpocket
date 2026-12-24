/// One stretch of speech by one speaker.
class Turn {
  Turn({
    required this.start,
    required this.end,
    required this.speaker,
    required this.text,
  });

  /// Seconds from the start of the recording.
  final double start;
  final double end;

  /// 0 for the first person to speak, 1 for the second, and so on.
  final int speaker;
  final String text;

  Map<String, Object?> toJson() => {
    'start': start,
    'end': end,
    'speaker': speaker,
    'text': text,
  };

  factory Turn.fromJson(Map<String, Object?> json) => Turn(
    start: (json['start'] as num).toDouble(),
    end: (json['end'] as num).toDouble(),
    speaker: (json['speaker'] as num).toInt(),
    text: json['text'] as String,
  );
}

/// Shown wherever a summary is shown.
const String kSummaryWarning =
    'Written by a small AI model on this device, not by a person. It can miss '
    'things or get them wrong; check the transcript.';

class Transcript {
  Transcript({
    required this.turns,
    required this.seconds,
    required this.language,
    Map<int, String>? speakerNames,
    this.summary,
  }) : speakerNames = speakerNames ?? {};

  final List<Turn> turns;
  final double seconds;

  /// The language code the speech was transcribed as, e.g. `en`.
  final String language;

  /// Names the user has given to speakers; others show as "Speaker N".
  final Map<int, String> speakerNames;

  /// A summary written by the on-device model, if the user asked for one.
  String? summary;

  List<int> get speakers =>
      {for (final turn in turns) turn.speaker}.toList()..sort();

  String nameOf(int speaker) =>
      speakerNames[speaker] ?? 'Speaker ${speaker + 1}';

  Map<String, Object?> toJson() => {
    'version': 1,
    'seconds': seconds,
    'language': language,
    'speakerNames': {
      for (final entry in speakerNames.entries) '${entry.key}': entry.value,
    },
    'summary': ?summary,
    'turns': [for (final turn in turns) turn.toJson()],
  };

  factory Transcript.fromJson(Map<String, Object?> json) => Transcript(
    seconds: (json['seconds'] as num).toDouble(),
    language: json['language'] as String? ?? '',
    summary: json['summary'] as String?,
    speakerNames: {
      for (final entry
          in (json['speakerNames'] as Map<String, Object?>? ?? {}).entries)
        int.parse(entry.key): entry.value as String,
    },
    turns: [
      for (final turn in json['turns'] as List<Object?>)
        Turn.fromJson(turn as Map<String, Object?>),
    ],
  );
}

/// `1:02:03` or `2:03`.
String formatClock(double seconds) {
  final total = seconds.floor();
  final h = total ~/ 3600, m = (total % 3600) ~/ 60, s = total % 60;
  final ss = s.toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$ss' : '$m:$ss';
}
