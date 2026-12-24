# pickpocket

Get recordings off a [Pocket](https://heypocket.com) recorder and turn them
into transcripts that say who said what. One small app for Android, with untested Mac and Windows versions. Everything
runs on your own device: no account, no cloud, no subscription.

<p>
  <img src="docs/demo.gif" width="260" alt="Tapping Transcribe, watching progress, opening the transcript, tapping Summarise and reading the summary">
</p>

Transcribing a 43-second recording of two butchers arguing over British and
Swedish sausages, opening the result, then asking for a summary. The two
waits are shortened to about five seconds each; the fast-forward icon in the
corner shows when. On the computer this was recorded on, transcribing took
14 seconds and the summary about a minute.

| The list | A transcript | A summary | Per-recording menu | Pairing |
|---|---|---|---|---|
| <img src="docs/home.png" width="160" alt="Recording list, one being transcribed"> | <img src="docs/transcript.png" width="160" alt="Transcript of two butchers, Arthur and Sven, debating sausages, with a player at the bottom"> | <img src="docs/summary.png" width="160" alt="A summary above the transcript, with a note that a small AI model wrote it"> | <img src="docs/menu.png" width="160" alt="Menu with open, share, transcribe again and remove"> | <img src="docs/setup.png" width="160" alt="Set up your Pocket sheet"> |

The pictures were captured from the app's own code running in a phone-sized
window on a computer, not from a phone, and no Pocket was connected. The
butchers are two computer-generated voices reading a script; the transcript
is what the app's speech models made of it, mistakes included ("Fallakorf"
is falukorv, "Cumalin" is Cumberland, "banker" is banger). The names Arthur and Sven were typed
in with the app's rename feature.

## Built on pocket-libre

pickpocket exists because of
[pocket-libre](https://github.com/shahcolate/pocket-libre) by Shah Baig and
its contributors. They worked out how the Pocket talks over Bluetooth and
Wi-Fi, documented it carefully, and published it under the MIT licence.
Everything this app does with the recorder follows their notes. If you
want a command-line tool for a computer rather than a phone app, use theirs.

## What it does

- **Download** recordings from the Pocket over Bluetooth, and long ones
  over the Pocket's much faster Wi-Fi.
- **Transcribe** them on the phone, in English, Swedish and 23 other
  European languages, mixed freely in one recording, and
  **tell speakers apart** (Speaker 1, Speaker 2, … which you can rename).
- **Summarise** a transcript, also on the phone (optional, and only as
  good as a small model can manage; see below).
- **Ask questions** about a recording and get answers from its transcript,
  also on the phone, in chats that are saved until you delete them
  (optional, for recordings of up to about a quarter of an hour of talk).
- **Play** a saved recording on the phone.
- **Start and stop** a recording on the Pocket from the phone, also from
  a home-screen widget.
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
| Pairing and Bluetooth on a real Pocket | Works on the author's Pocket and Android phone |
| Transcription and speaker labels | Run end to end on real English, Swedish and mixed audio on a computer. The current speech model has not yet been tried on a phone |
| Downloading and updating the speech model | Run against the real download servers on a computer, not yet on a phone |
| Summaries and asking questions | Run with the real model on a computer, in English and Swedish. **Not yet tried on a phone**: speed and memory there are unknown |
| The Mac and Windows apps | **Never run.** They build on GitHub's machines, and nobody has yet opened them or connected a Pocket to them |
| Wi-Fi transfer, deleting from the Pocket | **Not yet confirmed on hardware.** They pass against a simulated Pocket in the tests |

If something fails for you, please open an issue with what the app showed.

## Install

[![Latest release](https://img.shields.io/github/v/release/gmiddleton/pickpocket?label=latest%20release)](https://github.com/gmiddleton/pickpocket/releases/latest)

Download the latest APK on your Android phone. This link always fetches the
newest release:

**<https://github.com/gmiddleton/pickpocket/releases/latest/download/pickpocket-android-arm64.apk>**

Open the downloaded file and allow your browser or file manager to install
apps when Android asks. Later versions install over the top and keep your
recordings, the speech model and the pairing. All versions are on the
[releases page](https://github.com/gmiddleton/pickpocket/releases).

It needs a 64-bit Android phone; Wi-Fi transfer needs Android 10 or newer.

**Coming from version 1.2.0 or older?** The app's Android name changed (to
`io.github.gmiddleton.pickpocket`), so the new version installs as a second
app next to the old one and starts empty: the models download again, and
recordings and transcripts saved in the old app stay there. Recordings still
on the Pocket can be fetched again. To keep the pairing, open the new app's
Set up and choose **Use a key from another device**; the old app cannot show
its key, so if that is not possible, reset the Pocket and pair it in the new
app. Then uninstall the old app.

### On a Mac (untested)

There is a Mac build of the same app. **It has never been run on a Mac**,
so expect rough edges and please report what happens.

1. Download
   <https://github.com/gmiddleton/pickpocket/releases/latest/download/pickpocket-macos.zip>
   and open it; move `pickpocket` to Applications.
2. The app is not signed with an Apple developer identity, so macOS refuses
   it the first time. Try to open it, then go to System Settings, Privacy &
   Security, and choose **Open Anyway** next to the message about
   pickpocket.
3. Allow Bluetooth when macOS asks.

It needs macOS 12 or newer. Differences from the phone: recordings come
over Bluetooth only (no Wi-Fi transfer), and shared files are saved in your
Downloads folder.

### On Windows (untested)

There is a Windows build too, and **it has never been run** either.

1. Download
   <https://github.com/gmiddleton/pickpocket/releases/latest/download/pickpocket-windows-x64.zip>
   and unzip it to a folder of its own.
2. Run `pickpocket.exe` in that folder. The app is not signed, so Windows
   warns the first time: choose **More info**, then **Run anyway**.

It needs 64-bit Windows 10 or 11 and a computer with Bluetooth. As on the
Mac, recordings come over Bluetooth only and shared files are saved in your
Downloads folder.

### One Pocket, a phone and a computer

A Pocket has a single session key, and pairing gives it a new one, so
pairing on a second device locks the first one out. To use both:

1. On the device that is already paired, open Settings and choose **Use
   this Pocket on another device**. It shows the key.
2. On the other device, tap **Set up**, then **Use a key from another
   device**, and enter the key. Do not reset the Pocket.

The Pocket talks to one device at a time: disconnect on one before
connecting on the other. Recordings and transcripts are kept separately on
each device.

The app was first written for iOS and Linux as well. Those were
set aside to get Android right first; their code is in this repository's
first commit.

## Using it

### 1. Pair your Pocket

A Pocket only talks to an app that knows its *session key*. Tap **Set up**,
reset the Pocket, and pickpocket gives it a new key. Recordings stay on the
device.

1. Check the light is blue: the Pocket is on and not recording.
2. Press the side button three times quickly: the light blinks red.
3. Press and hold until the blinking stops: the light pulses blue.
4. Tap **Pair**.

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

Swipe down on the list to fetch everything new from the Pocket without
transcribing it. Recordings saved on the phone have a play button.

While the Pocket is recording it cannot hand over files, so the app shows
**Recording now** with a stop button; when it is idle there is a record
button in the same place. The Pocket's blue light means it is on and not
recording.

### Record from the home screen

The app has a home-screen widget with **Record** and **Stop** buttons. Add
it the usual Android way: press and hold an empty part of the home screen,
choose Widgets and find pickpocket. A tap opens the app, which connects to
the Pocket and then starts or stops the recording, so it takes several
seconds and the Pocket has to be awake and in range. The widget does not
show whether the Pocket is recording; the app does once it has connected.

### 4. Summarise (optional)

Open a transcript and tap **Summarise**. The summary is written on the phone
by a small language model, so nothing is uploaded, and it is kept with the
transcript and included when you share it.

- **It may not be great.** A model small enough for a phone can miss things
  or get them wrong. Treat the summary as a rough guide and check the
  transcript.
- **A large download.** The first time, the app asks before downloading the
  model: 2.5 GB, so use Wi-Fi. You can remove it again in Settings.
- **It needs a capable phone**: about 3 GB of free memory, so a phone with
  8 GB or more. On a smaller phone it may fail or be closed by Android.
- **It is slow.** A short conversation takes a minute or so. An hour-long
  recording is read in parts and can take a quarter of an hour or more.

### 5. Ask (optional)

Open a transcript and tap **Ask a question**. The same model that writes
summaries answers from the transcript, on the phone. Ask follow-up
questions in the same chat; it answers in the language you ask in.

- **Chats are saved** with the recording. The button shows how many there
  are; tap it to go back into one or start a new one. Delete a chat with
  the bin icon. Removing the recording from the phone removes its chats.
- **It may not be great**, like the summaries. The model is told to use only
  what the transcript says, but check anything that matters.
- **Short recordings only, for now.** The model has to read the whole
  transcript at once, which works up to about a quarter of an hour of talk.
  A longer recording can be summarised but not asked about.
- **The first answer is slow, the rest are quick.** The model reads the
  transcript before the first answer. On a four-core computer that took
  half a minute for four minutes of talk and three minutes for the longest
  transcript it accepts; later answers in the same chat took a second or
  two. Phones have not been measured.
- **Memory.** About 3 GB for up to four minutes or so of talk, like a
  summary, and about 4 GB for longer recordings. The model is freed when
  you leave the chat.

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
- **The speech model is downloaded once.** The first time you open the app
  it offers to download the model (about 700 MB; use Wi-Fi). After that
  transcription works with no connection, and recordings never leave the
  phone. When a better model is published the app fetches it by itself on
  Wi-Fi, or asks first on mobile data, and keeps using the old one until
  the new one has arrived and been checked.
- **Long jobs carry on in the background.** While the app downloads,
  transcribes, summarises or answers, Android shows a "pickpocket is working"
  notification and lets it continue with the screen off or another app
  open. Swiping the app away from the recent apps list still stops it.
- **Transcription speed.** On a four-core computer a minute of audio takes
  about 13 seconds. Phones vary.
- **Long recordings need memory**: about 8 MB per minute of audio while
  transcribing, so a two-hour recording wants roughly 1 GB free.
- **Speakers.** The app works out how many people are talking. If it gets it
  wrong, use the ↻ button in a transcript and tell it the number.
- **Language** needs no setting. The model follows the speech, including
  conversations that switch between languages.
- Automatic transcripts contain mistakes. Check anything that matters
  against the audio.

## Build it yourself

You need [Flutter](https://docs.flutter.dev/get-started/install) (stable,
3.38 or newer) and Android Studio or the Android SDK; for the Mac app, a
Mac with Xcode; for the Windows app, Windows with Visual Studio's C++
tools.

```sh
flutter pub get
flutter run                          # on a connected phone
flutter build apk --release --target-platform android-arm64
flutter build macos --release        # on a Mac
flutter build windows --release      # on Windows
```

### The speech model

The app does not contain the model. `models.json` lists the files it
downloads, with the size and SHA-256 of each; a copy is built into the app
and the app also checks this repository for a newer one. To publish a better
model, add the new files' links, sizes and hashes to `models.json` and raise
`version`. Apps pick it up the next time they start. A list that needs a
newer app (`format` or `engine` it does not know) is ignored by older apps.

To run on a computer without a phone, fetch the same files with
`dart run tool/fetch_models.dart` and set `PICKPOCKET_MODELS` to the folder
it prints.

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
lib/speech/      MP3 decoding, speaker separation, speech to text, model download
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
  then transcribed by NVIDIA's Parakeet v3. All three run through
  [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx).
- **Storage.** Audio and transcripts are plain files in the app's private
  folder. The session key is kept there too, unencrypted (it also travels
  unencrypted over Bluetooth, which is how the device works).

- **Summaries.** Qwen3 4B, run by llama.cpp through
  [llamadart](https://github.com/leehack/llamadart). A long transcript is
  cut into parts, notes are made on each, and the notes become the summary.
- **Questions.** The same model is given the whole transcript, then the
  chat. The transcript comes first and does not change, so the engine reads
  it once per chat. Chats are saved beside the transcript as
  `<name>.chats.json`.

Not included, to keep the app simple: search.

## Credits

- [pocket-libre](https://github.com/shahcolate/pocket-libre) by Shah Baig
  and contributors (MIT): the device protocol, and the approach to its
  quirks. See [Built on pocket-libre](#built-on-pocket-libre).
- [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) (Apache-2.0),
  [Parakeet TDT 0.6b v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3)
  by NVIDIA (CC-BY-4.0),
  [pyannote segmentation 3.0](https://huggingface.co/pyannote/segmentation-3.0) (MIT),
  [3D-Speaker ERes2Net](https://github.com/modelscope/3D-Speaker) (Apache-2.0).
- [llamadart](https://github.com/leehack/llamadart) (MIT),
  [llama.cpp](https://github.com/ggml-org/llama.cpp) (MIT) and
  [Qwen3 4B](https://huggingface.co/Qwen/Qwen3-4B-Instruct-2507) by Alibaba
  Cloud (Apache-2.0), for summaries and answers.
- [minimp3](https://github.com/lieff/minimp3) (CC0),
  [universal_ble](https://github.com/Navideck/universal_ble) (BSD-3-Clause),
  [audioplayers](https://github.com/bluefireteam/audioplayers) (MIT).

Licence texts and details are in
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md), and in the app under
Settings, "About and credits".

## Licence

MIT. See [LICENSE](LICENSE). To report a security problem see
[SECURITY.md](SECURITY.md); to contribute see
[CONTRIBUTING.md](CONTRIBUTING.md).
