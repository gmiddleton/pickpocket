# pickpocket

Get recordings off a [Pocket](https://heypocket.com) recorder and turn them
into transcripts that say who said what. One small Android app. Everything
runs on your phone: no account, no cloud, no subscription.

<p>
  <img src="docs/demo.gif" width="260" alt="Tapping Transcribe, watching progress, then opening the transcript">
</p>

Transcribing a 43-second recording of two butchers arguing over British and
Swedish sausages, then opening the result, in real time.

| The list | A transcript | Per-recording menu | Pairing |
|---|---|---|---|
| <img src="docs/home.png" width="200" alt="Recording list, one being transcribed"> | <img src="docs/transcript.png" width="200" alt="Transcript of two butchers, Arthur and Sven, debating sausages"> | <img src="docs/menu.png" width="200" alt="Menu with open, share, transcribe again and remove"> | <img src="docs/setup.png" width="200" alt="Set up your Pocket sheet"> |

The pictures were captured from the app's own code running in a phone-sized
window on a computer, not from a phone, and no Pocket was connected. The
butchers are two computer-generated voices reading a script; the transcript
is what the app's speech models made of it, mistakes included ("Falakorff"
is falukorv, "cumulant" is Cumberland). The names Arthur and Sven were typed
in with the app's rename feature.

## What it does

- **Download** recordings from the Pocket over Bluetooth, and long ones
  over the Pocket's much faster Wi-Fi.
- **Transcribe** them inside the app with a bundled Whisper model, and
  **tell speakers apart** (Speaker 1, Speaker 2, … which you can rename).
- **Save the audio** as MP3.
- **Save or share the transcript** as a single self-contained HTML file.
- **Delete** recordings from the Pocket.

That is the whole app: one list, one button per recording.

## Disclaimer

pickpocket is an unofficial, independent, open-source project. It is not
made, endorsed or supported by the makers of Pocket, and "Pocket" is their
name, used here only to say which recorder the app works with.

- **It does not use an official interface.** The app talks to the recorder
  using a protocol worked out by the community
  ([pocket-libre](https://github.com/shahcolate/pocket-libre)), not one the
  manufacturer has published. A firmware update could stop it working at any
  time.
- **Pairing replaces the official app's connection.** Once paired with
  pickpocket, the official app cannot connect until you reset the Pocket and
  pair it there again. Your recordings stay on the device either way.
- **Use it at your own risk.** The software comes with no warranty (see the
  [licence](LICENSE)). Nobody involved in this project is responsible for
  lost recordings or for any effect on your device, your warranty or your
  agreement with the manufacturer. Check their terms yourself if that
  matters to you.
- **Deleting is permanent.** "Delete from Pocket" removes the recording from
  the device for good.
- **Recording people has rules.** Only record people who know they are being
  recorded, and check the law where you live.
- **Transcripts contain mistakes.** Check anything important against the
  audio.

## Status

Read this before relying on it.

| Part | State |
|---|---|
| Transcription and speaker labels | Run end to end on real two-speaker audio on a Linux computer, not yet on a phone |
| Android build | Builds to an APK; **not yet installed on a phone** |
| Bluetooth link to a real Pocket | **Not yet tried on hardware.** Written from pocket-libre's protocol notes and exercised against a simulated Pocket in the tests |
| Wi-Fi transfer | **Not yet tried on hardware.** The transfer itself runs against the simulated Pocket over a real TCP connection; joining the Pocket's network has not been run at all |

The first run against a real device is the thing most likely to need a fix.
If it fails for you, please open an issue with what the app showed.

## Install

The APK comes from the GitHub Actions workflow in this repository
(`.github/workflows/build.yml`): run it from the **Actions** tab and download
`pickpocket-android-arm64.apk` from the run, or push a tag such as `v1.0.0`
and it is attached to a release. On the phone, allow installing from your
browser or file manager. It needs Android 10 or newer for Wi-Fi transfer.

The app was first written for iOS, Windows, macOS and Linux as well. Those
were set aside to get Android right first; their code is in this
repository's first commit.

## Using it

### 1. Pair your Pocket

A Pocket only talks to an app that knows its *session key*. Tap **Set up**,
reset the Pocket, and pickpocket gives it a new key. Recordings stay on the
device.

1. Triple-click the side button: the light blinks red.
2. Press and hold until the blinking stops: the light pulses blue.
3. Tap **Pair**.

If the triple-click does nothing, start a recording first so the light is
blue, then triple-click.

After this the official app can no longer connect until you reset the Pocket
again and pair it there (which in turn locks pickpocket out).

### 2. Connect

Tap **Connect**. Press the Pocket's button if it is asleep, and close the
official app first: the Pocket talks to one app at a time and is invisible to
everyone else while it does.

### 3. Transcribe

Tap **Transcribe** on a recording. It downloads, then transcribes. Open it to
read, rename speakers, and use the buttons at the top to share or save the
HTML transcript and the MP3. The **⋮** menu has the rest, including **Delete
from Pocket**.

Good to know:

- **Download speed.** Bluetooth carries roughly 15 to 60 KB/s depending on
  the device, so an hour of audio (about 14 MB) takes a few minutes. Wi-Fi
  carries about 1 MB/s.
- **Wi-Fi for long recordings.** Recordings of 15 minutes or more are fetched
  over the Pocket's own Wi-Fi network; shorter ones are quicker over
  Bluetooth, because joining that network takes 15 to 60 seconds. If Wi-Fi
  fails for any reason the app says so and uses Bluetooth instead. You can
  switch it off in Settings.
  On Android 10 or newer the system asks you to allow the Pocket's network;
  your normal connection is left alone.
- **Transcription speed.** On a two-core laptop the default model handles
  about 2.5 minutes of audio per minute. Phones vary.
- **Long recordings need memory**: about 8 MB per minute of audio while
  transcribing, so a two-hour recording wants roughly 1 GB free.
- **Speakers.** The app works out how many people are talking. If it gets it
  wrong, use the ↻ button in a transcript and tell it the number.
- **Language** is detected automatically; you can fix it in Settings.
- Automatic transcripts contain mistakes. Check anything that matters
  against the audio.

## Build it yourself

You need [Flutter](https://docs.flutter.dev/get-started/install) (stable,
3.38 or newer) and Android Studio or the Android SDK.

```sh
flutter pub get
dart run tool/fetch_models.dart      # downloads the speech models once
flutter run                          # on a connected phone
flutter build apk --release --target-platform android-arm64
```

### Choosing the speech model

The models are bundled into the app, so it is large. Pick the trade-off when
fetching:

| `--whisper` | App size | Speed | Accuracy |
|---|---|---|---|
| `tiny` | about 140 MB | fastest | rough |
| `base` (default) | about 195 MB | fast | good for clear speech |
| `small` | about 410 MB | 3 to 4 times slower | noticeably better |

```sh
dart run tool/fetch_models.dart --whisper small
```

### Tests

```sh
flutter test
```

The tests run the protocol code against `test/fake_pocket.dart`, a simulated
device that follows pocket-libre's protocol notes, including the firmware
1.8.9 quirk of sending some packets twice. `test/real_speech_test.dart` runs
the real models on an MP3 you give it (see the top of that file).

## How it works

```
lib/pocket/      the device protocol: list, download (Bluetooth and Wi-Fi), delete, pair
lib/speech/      MP3 decoding, speaker separation, Whisper
lib/ui/          three screens' worth of interface
lib/export_html.dart   the HTML transcript
src/pp_mp3.c     MP3 decoder (minimp3), compiled by hook/build.dart
```

- **Device protocol.** Plain-text commands over Bluetooth LE (`APP&LIST…`,
  `APP&U&…`, `APP&D&…`); recordings arrive as ordinary 16 kHz MP3. A download
  is only saved if its size matches what the device announced. A deletion is
  confirmed by listing the device again.
- **Wi-Fi transfer.** Over Bluetooth the app asks the Pocket to raise a
  hidden Wi-Fi access point and joins it (`lib/pocket/wifi_join.dart` and
  `MainActivity.kt`). It opens a TCP connection to the Pocket, asks
  for the recording as a normal Bluetooth transfer, then tells the Pocket to
  switch that transfer to Wi-Fi. Each recording gets an access-point session
  of its own, which works on every firmware pocket-libre has tested.
- **Who spoke when.** pyannote segmentation finds speech and speaker changes,
  a voice-embedding model groups the stretches by voice, and each stretch is
  then transcribed by Whisper. All three run through
  [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx).
- **Storage.** Audio and transcripts are plain files in the app's private
  folder. The session key is kept there too, unencrypted (it also travels
  unencrypted over Bluetooth, which is how the device works).

Not included, to keep the app simple: summaries, search, and audio playback.

## Credits

- [pocket-libre](https://github.com/shahcolate/pocket-libre) by Shah Baig
  (MIT) worked out and documented the device protocol this app implements.
- [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) (Apache-2.0),
  [Whisper](https://github.com/openai/whisper) (MIT),
  [pyannote segmentation 3.0](https://huggingface.co/pyannote/segmentation-3.0) (MIT),
  [3D-Speaker ERes2Net](https://github.com/modelscope/3D-Speaker) (Apache-2.0).
- [minimp3](https://github.com/lieff/minimp3) (CC0),
  [universal_ble](https://github.com/Navideck/universal_ble) (BSD-3-Clause).

## Licence

MIT. See [LICENSE](LICENSE).
