import 'dart:convert';

import 'speech/transcript.dart';

const List<String> kSpeakerColors = [
  '#2563eb',
  '#c2410c',
  '#15803d',
  '#9333ea',
  '#be123c',
  '#0e7490',
  '#a16207',
  '#4b5563',
];

String speakerColor(int speaker) =>
    kSpeakerColors[speaker % kSpeakerColors.length];

final HtmlEscape _escape = const HtmlEscape(HtmlEscapeMode.element);
String _e(String text) => _escape.convert(text);

/// A transcript as one self-contained HTML file: no scripts, no external
/// resources, readable on any device and in dark mode, and fine to print.
String transcriptToHtml(
  Transcript transcript, {
  required String title,
  String? subtitle,
}) {
  final out = StringBuffer();
  out.write('''
<!DOCTYPE html>
<html lang="${_e(transcript.language.isEmpty ? 'en' : transcript.language)}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${_e(title)}</title>
<style>
  :root { color-scheme: light dark; --fg: #1a1a1a; --muted: #6b7280; --bg: #ffffff; --line: #e5e7eb; }
  @media (prefers-color-scheme: dark) { :root { --fg: #ececec; --muted: #9ca3af; --bg: #151515; --line: #2e2e2e; } }
  body { margin: 0; background: var(--bg); color: var(--fg); font: 17px/1.55 system-ui, -apple-system, "Segoe UI", Roboto, sans-serif; }
  main { max-width: 44rem; margin: 0 auto; padding: 1.5rem 1.1rem 4rem; }
  h1 { font-size: 1.5rem; line-height: 1.25; margin: 0 0 .25rem; }
  .meta { color: var(--muted); font-size: .9rem; margin: 0 0 1rem; }
  .who { display: flex; flex-wrap: wrap; gap: .4rem 1rem; padding: .7rem 0; margin: 0 0 1rem; border-block: 1px solid var(--line); font-size: .9rem; }
  .dot { display: inline-block; width: .65em; height: .65em; border-radius: 50%; margin-right: .4em; background: var(--c); }
  .turn { margin: 0 0 1.1rem; padding-left: .8rem; border-left: 3px solid var(--c); break-inside: avoid; }
  .head { font-size: .85rem; margin-bottom: .1rem; }
  .name { font-weight: 650; }
  .time { color: var(--muted); margin-left: .5em; font-variant-numeric: tabular-nums; }
  .turn p { margin: 0; overflow-wrap: anywhere; }
  .summary { margin: 0 0 1.5rem; padding: .8rem 1rem; border: 1px solid var(--line); border-radius: .6rem; break-inside: avoid; }
  .summary h2 { font-size: 1rem; margin: 0 0 .4rem; }
  .summary p { margin: 0; white-space: pre-wrap; overflow-wrap: anywhere; }
  .summary small { display: block; color: var(--muted); margin-top: .6rem; }
  footer { color: var(--muted); font-size: .8rem; margin-top: 2.5rem; }
</style>
</head>
<body>
<main>
<h1>${_e(title)}</h1>
''');

  final details = [
    ?subtitle,
    formatClock(transcript.seconds),
    '${transcript.speakers.length} '
        '${transcript.speakers.length == 1 ? 'speaker' : 'speakers'}',
  ];
  out.writeln('<p class="meta">${_e(details.join(' · '))}</p>');

  if (transcript.speakers.length > 1) {
    out.writeln('<div class="who">');
    for (final speaker in transcript.speakers) {
      out.writeln(
        '<span style="--c: ${speakerColor(speaker)}"><span class="dot"></span>'
        '${_e(transcript.nameOf(speaker))}</span>',
      );
    }
    out.writeln('</div>');
  }

  final summary = transcript.summary;
  if (summary != null && summary.isNotEmpty) {
    out.writeln(
      '<section class="summary"><h2>Summary</h2><p>${_e(summary)}</p>'
      '<small>${_e(kSummaryWarning)}</small></section>',
    );
  }

  if (transcript.turns.isEmpty) {
    out.writeln('<p class="meta">No speech was found in this recording.</p>');
  }
  for (final turn in transcript.turns) {
    out.writeln(
      '<section class="turn" style="--c: ${speakerColor(turn.speaker)}">'
      '<div class="head"><span class="name">'
      '${_e(transcript.nameOf(turn.speaker))}</span>'
      '<span class="time">${formatClock(turn.start)}</span></div>'
      '<p>${_e(turn.text)}</p></section>',
    );
  }

  out.write('''
<footer>Transcribed on-device with pickpocket. Automatic transcripts contain mistakes; check anything important against the audio.</footer>
</main>
</body>
</html>
''');
  return out.toString();
}
