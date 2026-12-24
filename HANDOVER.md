# pickpocket: handover

Written 15 December 2026 for a new session (Claude Code) picking this project
up. Read this first, then `README.md` for the user-facing description.

> **Scope change, 15 December 2026: Android only for now.** The owner asked
> for the Android app first. The `ios/`, `macos/`, `windows/` and `linux/`
> folders, the desktop Wi-Fi joiners (`nmcli`, `netsh`), the desktop Save
> dialog (`file_selector`), `tool/make_deb.sh` and the non-Android CI jobs
> were removed. They are all in this repository's first commit if the other
> platforms come back. Where the text below mentions those platforms, it
> describes that first commit, not the current tree. `flutter test` still
> runs on a Linux or macOS computer; only the app itself is Android-only.

**Staying awake, 15 December 2026.** While any item is busy or a model is
downloading (`AppState.working`), the app runs an Android foreground service
(`WorkService.kt`, type `dataSync`, with a partial wake lock and a
notification) so that a long transcription is not suspended with the screen
off. `AppState.notifyListeners` switches it on and off over the
`pickpocket/work` channel. Android 13+ asks for notification permission the
first time; the service runs either way. Android 15 allows `dataSync` six
hours a day. It compiles and the Dart side is tested; **whether it actually
keeps a long transcription going on a phone has not been checked.**

**Mac and Windows are back, 23 December 2026.** The owner asked for both.
`macos/` and `windows/` are the folders from the first commit; the Mac
entitlements gained `network.client` (model downloads) and
`files.downloads.read-write`. On both, `deliver` saves shared files in
Downloads, there is no Wi-Fi transfer (Bluetooth only) and no keep-awake
service. The workflow builds them after the APK (`macos` and `windows` jobs,
which take the version from the `android` job) and adds
`pickpocket-macos.zip` and `pickpocket-windows-x64.zip` to the release;
neither is signed. **Neither has ever been run**; whether they build is
recorded in the pull request that added them. Because a Pocket has one
session key, Settings has "Use this Pocket on another device" (shows the
key) and the setup sheet has "Use a key from another device"
(`AppState.useSessionKey`). The words "on the phone" in the app became "on
this device".

**New Android package name, 24 December 2026.** Google's developer
verification reaches all certified Android phones in 2027: an app installs
the normal way only if its package name is registered in the Android
Developer Console (otherwise the user needs the "advanced flow" in Developer
options, or `adb install`). The owner opened a free limited-distribution
account (no ID, up to 50 invited devices), which refused
`org.pickpocket.pickpocket` because it had already been installed
somewhere. The `applicationId` is therefore now
`io.github.gmiddleton.pickpocket`; the namespace and Kotlin package kept the
old name. The signing key is unchanged (SHA-256
`3C:D5:A5:E1:…:18:7A:59:3B`, readable from any released APK). Versions up to
1.2.0 do not update to this one: it installs beside them with empty storage.
Whether the registration went through is not recorded here; ask the owner.

**Home-screen widget, 23 December 2026.** The owner asked for a widget and
chose a record button. `RecordWidget.kt` is an Android widget with Record
and Stop; each opens `MainActivity` with an action, which reaches Dart over
the `pickpocket/widget` channel (`take` at start, `action` while open) and
ends in `AppState.fromWidget`: connect if need be, then start or stop.
Opening the app was chosen over Bluetooth in the background because it
reuses the connection code that works on the owner's phone and shows what
happens. The widget does not show the recording state. **Never run on a
phone.**

**Asking about a recording, 23 December 2026.** The owner asked for a local
chat; it was built as questions about one recording, not a general chatbot
(a 4B model is weak without a text in front of it, and good local chat apps
exist). A transcript page has "Ask a question", which opens `AskPage`
(`lib/ui/chat_page.dart`): the saved chats if there are any, otherwise a new
chat. Chats are saved in `recordings/<date>/<name>.chats.json`, apart from
the transcript so that transcribing again keeps them; each can be deleted,
and removing the recording from the phone removes them. `lib/speech/chat.dart`
gives the model the instructions and the whole transcript as the system
message, then the chat; because that beginning never changes, llama.cpp
reads the transcript once and each later question takes a second or two.
The model stays loaded while the page is open (`AppState.closeChat` frees
it, as does any other queued job) and questions run in the same queue as
everything else. Answers stream into `Chat.answering` and can be stopped.
A transcript of up to 4,000 characters gets a 4,096-token context (peak
3.3 GB measured); a longer one gets 8,192 (peak 4.1 GB), which holds a
transcript of up to 5,000 tokens: about 17,000 characters of English, less
of Swedish. Longer transcripts are refused (`ChatTooLong`), over 25,000
characters without loading the model. Measured on a 4-core x64 computer
with `test/real_chat_test.dart`: first answer after 6 s for a 40-second
conversation, 32 s for 3,800 characters, 170 s for 16,000 characters; later
answers 1 to 2 s; correct answers in English and Swedish, and "It does not
say" for something not in the transcript. **Never run on a phone.** The
obvious next step is long recordings: find the relevant parts of the
transcript for each question instead of giving the model all of it.

**Summaries, 15 December 2026.** The owner asked for summaries, written on
the phone, with a warning that a local model may not be great. A transcript
page has a Summarise button; the summary is saved in the transcript's JSON
(`summary`) and included in the HTML export, always with the warning
(`kSummaryWarning`). The model is Qwen3 4B Instruct 2507, Q4_K_M GGUF
(2.5 GB, Apache-2.0), run by llama.cpp through the `llamadart` package. It is
optional: described by `summary_model.json`, downloaded only when the user
asks (same `ModelStore` code, own folder `summary-model/`, same auto-update
rule as the speech models), removable in Settings. `lib/speech/summariser.dart`
first asks the model which language the transcript is in and then tells it
to answer in that language by name; without that it answered in English for
Swedish, and in Swedish for English once the instructions mentioned Swedish.
Long transcripts are cut into 6,000-character parts, notes are made on each,
and the notes are summarised. Summaries run in the same queue as downloads
and transcription. Measured on a 4-core x64 computer: a 43 s conversation
in about 30 to 60 s; an hour of Swedish in about 12 minutes (with
9,000-character parts); peak memory about 3 GB with `useMmap: false`
(memory-mapped, the weights were held twice: 5.5 GB). Qwen3 1.7B was too
weak and Gemma 3 4B made a factual slip and has a more restrictive licence.
**Never run on a phone**: speed, memory and whether Android kills the app
are unknown. The APK builds; `hooks.user_defines.llamadart` in
`pubspec.yaml` keeps it to llama.cpp on the processor, which adds about
25 MB instead of 100 MB. The Swedish it writes is understandable but clumsy.

**An hour-long recording, 15 December 2026.** A 3,600 s Swedish MP3 in the
Pocket's format (16 kHz mono, 32 kbit/s, 14.4 MB) was transcribed on a
4-core x64 computer in 777 s with a peak of about 1.8 GB of memory, complete
to the end. Not run on a phone, and a Wi-Fi transfer (recordings of 15
minutes or more) has still never run against a real Pocket.

**Recording blocks downloads, 15 December 2026.** A log from the owner's
Pocket (firmware 1.8) explained the failed downloads: the Pocket was still
recording, and while it records it streams the live audio on the same
characteristic a download uses (`MCU&STA&<name>` when a recording starts,
`MCU&STO` when it stops). The file packets themselves were exact (244s and
192 closers, no duplicates on 1.8). `PocketClient.recordingName` now tracks
this; downloads throw `PocketBusy` while recording and are not retried, and
the Pocket card says "Recording now". A recording already running when the
app connects is not announced, so a download that gets more than the file
is reported the same way. Settings has "Share a log of the Pocket
connection" (`lib/pocket/trace.dart`) for the next mystery.

**Public repository and releases, 15 December 2026.** The repository is
public. `main` is protected by a ruleset: changes arrive by pull request,
need the owner's review (CODEOWNERS) and a passing `test` check; the owner,
as admin, can bypass. Running the build workflow on `main` with a version
typed in (or pushing a tag `vX.Y.Z`) builds a signed APK and publishes it as
a release; the newest is always at
`releases/latest/download/pickpocket-android-arm64.apk`. The Android build
number is the workflow run number, so every build installs over the last.

**Starting and stopping a recording from the app, 15 December 2026.**
`APP&STA` starts a recording and `APP&STO` stops one (both confirmed by the
owner on firmware 1.8; pocket-libre lists them as unknown or untried). The Pocket card shows a stop button while the Pocket
records. On connecting, `MCU&RT&<name>&<seconds>` names a recording already
running; that item is shown as "Being recorded now". The Pocket starts a
recording by itself when powered on, and its blue light means switched on,
not recording.

**Signing, 15 December 2026.** APKs were signed with a debug key made fresh
on each GitHub run, so no build could update the one before. The workflow now
signs with a permanent key held in the repository secrets `KEYSTORE_BASE64`
and `KEYSTORE_PASSWORD` (key alias `pickpocket`) and fails without them. The
owner keeps the only backup of the key; if it is lost, a new key means one
more uninstall and reinstall.

**Speech model changed, 15 December 2026.** Whisper is gone. The app now
uses Parakeet TDT 0.6b v3 (int8, via sherpa-onnx `nemo_transducer`), which
was clearly better than Whisper base and small on Swedish and on mixed
Swedish and English, and several times faster. The models are no longer
bundled: the app downloads them on first launch (about 700 MB) into
`<app support>/models/v<version>/`, checks size and SHA-256, and looks at
`models.json` on the `main` branch for a newer set (`lib/speech/model_store.dart`,
tests in `test/model_store_test.dart`). A newer set downloads automatically
on an unmetered connection and waits for a tap otherwise; the old set stays
in use until the new one is complete, and is deleted at the next start. The
download runs in its own isolate because on the UI isolate it was about
eight times slower. There is no language setting any more. Sections below
that describe Whisper, bundled assets or `tool/fetch_models.dart --whisper`
predate this. Raw `models.json` only resolves once the repository is public;
until then the app quietly uses its built-in copy.

**First hardware run, 15 December 2026:** the owner installed the Android
APK and reported that it works with their real Pocket. They did not say which
steps they tried, so treat pairing as confirmed and the rest (Wi-Fi transfer,
delete) as still unverified. Two findings: the reset triple-click only worked
while the Pocket was recording (now a tip on the pairing screen), and the
owner found the transcription quality "really bad" with Whisper base.
Sections below that say nothing has run on hardware predate this.

## 1. Goal

The owner wants a simple open-source app, named **pickpocket**, for the
"Pocket" AI voice recorder (heypocket.com), as a simpler alternative to
[pocket-libre](https://github.com/shahcolate/pocket-libre) (a Python CLI).

Requirements, in the owner's words and order:

1. Android and iOS apps that download files from the Pocket and transcribe
   them, **with the speech model inside the app** (no cloud).
2. Distinguish the different people in a conversation.
3. Also Windows, Linux (Debian) and macOS apps.
4. The app should be simple.
5. Delete files on the Pocket.
6. Download and transcribe; save audio; save the transcript as an HTML file
   that can be shared.
7. The app is called pickpocket.
8. Added later: also use the Pocket's fast Wi-Fi transfer.

## 2. Tech stack

| Concern | Choice | Version |
|---|---|---|
| Framework | Flutter, one codebase for all five platforms | 3.50.3 stable, Dart SDK ^3.14.3 |
| UI | Material 3 via `package:material_ui` | ^1.1.0 |
| Bluetooth LE | `universal_ble` | ^3.4.2 |
| Speech (ASR, diarization, language ID) | `sherpa_onnx` | ^2.0.4 |
| MP3 decoding | minimp3 (C, CC0), built by a Dart build hook | `hooks` ^2.2.0, `native_toolchain_c` ^0.19.6, `code_assets` ^2.2.0, `ffi` ^2.2.0 |
| Sharing / saving | `share_plus` ^13.3.1 (mobile), `file_selector` ^1.1.0 (desktop) |
| Storage paths | `path_provider` ^2.1.6 |
| Android Wi-Fi join | Hand-written Kotlin in `MainActivity.kt` | no plugin |
| Licence | MIT |

Models (downloaded by `tool/fetch_models.dart`, not in git):

| File in `assets/models/` | Model | Source | Licence |
|---|---|---|---|
| `whisper-encoder.onnx`, `whisper-decoder.onnx`, `whisper-tokens.txt` | Whisper tiny/base/small, multilingual, int8. Default base | huggingface.co/csukuangfj/sherpa-onnx-whisper-{size} | MIT |
| `segmentation.onnx` | pyannote segmentation 3.0 | huggingface.co/csukuangfj/sherpa-onnx-pyannote-segmentation-3-0 | MIT |
| `embedding.onnx` | 3D-Speaker ERes2Net, English VoxCeleb, 16 kHz | github.com/k2-fsa/sherpa-onnx releases, tag `speaker-recongition-models` (sic) | Apache-2.0 |

## 3. Decisions and why

Keep these unless there is a reason not to; each was a deliberate choice.

**Platform and packaging**

- **Flutter** because it is the only mainstream toolkit covering all five
  targets where both BLE and sherpa-onnx have maintained packages.
- **`universal_ble` instead of `flutter_blue_plus`**: BSD licence (FBP moved
  to a non-OSI licence in 2.x), and one API on all five platforms including
  Linux (BlueZ over D-Bus, pure Dart).
- **`import 'package:material_ui/material_ui.dart'`**, not
  `package:flutter/material.dart`: this Flutter version ships Material as a
  separate package and `flutter create` generates that import.
- **Models are bundled as Flutter assets**, fetched at build time by a Dart
  script. Reading of "model within the app itself": works offline from first
  launch, no download screen. Cost: app is about 195 MB with Whisper base.
- **Model files have fixed names** regardless of Whisper size, so app code
  never knows which size was fetched. `manifest.json` records it.
- **Android copies models out of the APK** to app storage on first run
  (sherpa-onnx needs file paths). Desktop and iOS use the asset files in
  place. See `lib/speech/models.dart`. `PICKPOCKET_MODELS` env var overrides.
- **minimp3 through a build hook** (`hook/build.dart` + `src/pp_mp3.c`)
  rather than an FFI plugin: no per-platform build files. The decoder
  returns a malloc'd float buffer that Dart views without copying.

**Device protocol**

- Reimplemented in Dart from pocket-libre's `PROTOCOL.md` and Python source
  (MIT, credited). Reference commit: `2d2094e` (2026-12-01).
- `PocketLink` is an interface so tests can substitute `FakePocket`.
- `PocketClient` keeps an append-only message log; waiters scan from a mark.
  Commands are serialised with a future chain (`_exclusive`).
- **A Bluetooth download is judged by the audio itself.** Firmware 1.8.9
  duplicates the short packet that closes each 4096-byte block and counts
  both copies in the announced size; the owner's Pocket (15 December 2026)
  sent 9 x 192 bytes more than even that. `AudioAssembler.build` tries
  dropping block closers, then any repeated packet, then nothing, and takes
  the first result that is an unbroken run of MP3 frames (`isUnbrokenMp3`).
  The announced size decides only when none is. Not yet confirmed on the
  owner's device; the same session also showed "The Pocket did not start
  the transfer" for a second recording, cause unknown.
- **Listings must be complete** (count line matches entries) or they throw;
  an incomplete list is never treated as "no recordings".
- **Delete is confirmed by re-listing** the date, since `MCU&D` carries no
  status.
- Device-supplied dates and names become file paths, so `isSafeId` rejects
  anything outside `[A-Za-z0-9._-]`.
- **Pairing**: the user resets the Pocket and the app generates a key. The
  screen for typing an existing key was removed at the owner's request
  (`AppState.useSessionKey` remains for tests). (The device adopts the
  first key sent after a hardware reset, then drops the link about 1 s
  later; the app reconnects.)
- Session key is stored unencrypted in `settings.json` in the app's private
  folder. Judged acceptable because the key also travels unencrypted over
  BLE. `flutter_secure_storage` was avoided to keep Linux dependencies down.

**Wi-Fi transfer**

- **One recording per access-point session.** The device serves 1 (fw 1.7)
  or 2 (fw 1.8) transfer connections per AP session; 1 works everywhere.
- **Threshold 15 minutes** (`AppState.wifiMinSeconds`). Joining takes 15 to
  60 s, so Bluetooth wins for short files.
- **Any Wi-Fi failure falls back to Bluetooth** and disables Wi-Fi until app
  restart (`_wifiGaveUp`), so a broken join does not cost a long wait on
  every file.
- **The TCP socket is opened before `APP&U&WIFI` is sent.** Sending the
  switch with no client connected hangs the real device. A test asserts this.
- **Android uses hand-written Kotlin** (`WifiNetworkSpecifier`, hidden SSID,
  `bindProcessToNetwork`), not the `wifi_iot` plugin. Reasons: `wifi_iot`
  does not set `hidden = true` on iOS so it cannot join the Pocket there
  anyway, and on Android it adds `WRITE_SETTINGS` and unrestricted location
  permissions.
- **Linux (`nmcli`) and Windows (`netsh wlan`)** joiners are ports of
  pocket-libre's `hostwifi.py`. Rule carried over: never re-issue a connect
  while one is in progress, or the Pocket drops its client.
- **iOS and macOS Wi-Fi are not implemented.** Native Swift could not be
  compiled here and a mistake would break builds that are already
  unverified. They use Bluetooth.

**Transcription pipeline** (`lib/speech/transcriber.dart`)

1. Decode MP3 to 16 kHz mono float.
2. Diarize the whole recording (pyannote segmentation + speaker embeddings +
   clustering). Speaker count is automatic (threshold 0.5) or user-set.
3. `planChunks`: merge a speaker's adjacent segments (gap ≤ 1 s, up to 24 s),
   drop slivers < 0.35 s. `splitLong`: cut anything > 26 s at the quietest
   50 ms between 14 s and 24 s in. Whisper takes at most 30 s.
4. Detect the language once on the longest chunk
   (`SpokenLanguageIdentification`), then fix it for the whole recording.
   Per-chunk auto-detect misfires on short clips.
5. Whisper each chunk. `joinTurns` drops pure sound notes like
   `(applause)`, merges same-speaker chunks into paragraphs (≤ 60 s), and
   renumbers speakers by first appearance.
6. Runs in a background isolate; progress is sent as `(stage, fraction)`.

**App behaviour**

- One screen: a device card and a list. One primary button per recording
  ("Transcribe" downloads first if needed). Everything else is in a ⋮ menu.
- Jobs run one at a time through a future chain in `AppState`.
- Local library is plain files; the list is the union of what is on the
  Pocket and what is saved locally.
- HTML export is one self-contained file: no scripts, no external
  resources, dark mode, all text escaped.
- Mobile uses the share sheet for both exports; desktop uses a Save dialog.
- Deliberately left out: search. (Summaries and playback were added later;
  see the notes at the top.)

## 4. Current state

### Verified in the build sandbox (Ubuntu 24.04, x64, 2 cores)

- `flutter analyze`: clean.
- `flutter test`: 31 pass, 1 skipped (`real_speech_test.dart` needs env vars).
- **Linux release build** launched under Xvfb; clicked Transcribe on a real
  34 s two-speaker English sample; got a correct two-speaker transcript in
  about 14 s. This exercised bundled-model lookup, the isolate, the minimp3
  hook and sherpa-onnx in a release build.
- **`.deb`** built by `tool/make_deb.sh` (not installed anywhere).
- **Android arm64 release APK** builds (227 MB), including the Kotlin Wi-Fi
  code. Manifest permissions checked with `aapt2`. Never installed.
- `tool/fetch_models.dart` ran for `tiny` and `base`.

### Not verified

| Area | Status |
|---|---|
| BLE against a real Pocket (scan, connect, auth, list, download, delete, pair) | Never run |
| Wi-Fi join on Android, `nmcli`, `netsh` | Never run, not even simulated |
| Wi-Fi transfer against a real Pocket | Never run; passes against `FakePocket` over loopback TCP |
| Windows, macOS, iOS builds | Never built. Platform folders are `flutter create` output plus the edits in section 6 |
| GitHub Actions workflow | Never run |
| Android app on a phone (BLE permissions flow, model copy, share sheet) | Never run |
| Non-English audio | One Chinese sample downloaded but not run |
| Recordings longer than about a minute | Not run; see memory note below |

### Known issues and rough edges

- **Memory**: the whole recording is held as float PCM twice during
  diarization (about 8 MB per minute). Two hours needs about 1 GB.
- **Android APK ships sherpa-onnx libs for armeabi-v7a and x86_64** as well
  as arm64 (about 55 MB wasted). `ndk { abiFilters += listOf("arm64-v8a") }`
  in the release build type was tried and had no effect; reverted.
- **Release APK is signed with the debug key** (Flutter template default).
- **App icon is the default Flutter icon**; the `.deb` uses a theme icon.
- **Long transcriptions on phones**: now protected by a foreground service;
  see "Staying awake" at the top.
- **"Transcribe all N" bar** disappears once jobs start, shifting the list.
- `NetshJoiner` decodes `netsh` output as UTF-8; non-ASCII profile names may
  not round-trip, which only affects rejoining the original network.
- `onPocketNetwork()` treats any local `192.168.200.x` address as "on the
  Pocket"; a home LAN on that subnet would confuse it.
- Android's Wi-Fi join binds the **whole process** to the Pocket network
  while joined. Fine today since the app makes no other network calls.
- A harmless "No Visual Studio installation found" line prints from the
  build hook on Linux.
- macOS entitlements keep the app sandbox **on**, with Bluetooth and
  user-selected file access added.

## 5. Next steps, in priority order

1. **Put it in git and on GitHub**, then run the Actions workflow. This is
   the cheapest way to learn whether Windows, macOS and iOS build at all.
2. **First hardware test over Bluetooth** (Android APK or Linux build):
   pair, list, download a short recording, compare with the official app,
   delete one. Expect to fix things in `lib/pocket/link.dart` (scan filter,
   MTU, write type, notification subscription order) before
   `client.dart`. Add a debug log of raw `APP&`/`MCU&` traffic first; there
   is none today and it will be needed.
3. **Hardware test of Wi-Fi** on Android, then Linux, then Windows, with a
   recording over 15 minutes (or lower `wifiMinSeconds` temporarily).
4. **Fix whatever the three platform builds report.**
5. **Wi-Fi on iOS and macOS**: implement `WifiJoiner`
   (`lib/pocket/wifi_join.dart`). iOS: `NEHotspotConfiguration` with
   `hidden = true`, plus the Hotspot Configuration entitlement and
   `NSLocalNetworkUsageDescription`. macOS: CoreWLAN directed scan and
   associate, or `networksetup` from an unsandboxed app.
6. Quality: app icon; release signing; trim Android ABIs; wakelock or
   foreground service during transcription; chunked diarization or a memory
   guard for very long recordings; test more languages.
7. Possible features the owner has not asked for: audio playback with
   tap-to-seek, embedding audio in the HTML, several files per AP session.

Open question for the owner: whether Wi-Fi should stay **on by default on
desktop**, given it takes the computer off its network for about a minute.

## 6. Repository map

```
lib/
  main.dart                 app entry, theme
  app_state.dart            ChangeNotifier: connection, list, job queue, export
  store.dart                settings.json and recordings/<date>/<name>.{mp3,json}
  export_html.dart          transcript -> standalone HTML
  pocket/
    protocol.dart           UUIDs, constants, Recording, parsing, AudioAssembler
    link.dart               PocketLink interface; BleLink (universal_ble)
    client.dart             PocketClient: auth, status, list, download,
                            downloadWifi, delete
    wifi_join.dart          WifiJoiner: AndroidJoiner, NmcliJoiner, NetshJoiner
  speech/
    mp3.dart                FFI binding to src/pp_mp3.c
    models.dart             locating bundled models per platform
    planner.dart            pure logic: chunks, splits, turns
    transcriber.dart        isolate + sherpa-onnx pipeline
    transcript.dart         Transcript / Turn, JSON
    summariser.dart         on-device summaries (llamadart)
    chat.dart               questions about a recording, same model
  ui/
    home_page.dart          device card, list, row menu, settings sheet
    setup_sheet.dart        pairing
    transcript_page.dart    transcript view, speaker rename, redo
    chat_page.dart          saved chats and one chat about a recording
    deliver.dart            share sheet (mobile) / save dialog (desktop)
src/pp_mp3.c, src/minimp3.h  MP3 decoder (minimp3.h is vendored, unmodified)
hook/build.dart              compiles src/pp_mp3.c for the target platform
tool/fetch_models.dart       downloads models into assets/models/
tool/make_deb.sh             Linux bundle -> .deb
test/
  fake_pocket.dart           simulated device incl. fw 1.8.9 quirk and Wi-Fi AP
  pocket_test.dart           protocol, client, app flows over Bluetooth
  wifi_test.dart             Wi-Fi transfer, fallback, desktop joiner parsing
  transcript_test.dart       planner, JSON, HTML escaping
  real_speech_test.dart      real models on a real MP3 (env-gated)
.github/workflows/build.yml  test + build all five platforms
docs/                        two screenshots used by README
```

Edits made to `flutter create` output (everything else in the platform
folders is stock; project created with `--org org.pickpocket`):

- `android/app/src/main/AndroidManifest.xml`: Bluetooth permissions
  (`BLUETOOTH_SCAN` with `neverForLocation`, `BLUETOOTH_CONNECT`, legacy ones
  and fine location capped at SDK 30), `INTERNET`, `ACCESS_NETWORK_STATE`,
  `CHANGE_NETWORK_STATE`, `ACCESS_WIFI_STATE`, `CHANGE_WIFI_STATE`,
  `uses-feature bluetooth_le`.
- `android/app/src/main/kotlin/org/pickpocket/pickpocket/MainActivity.kt`:
  method channel `pickpocket/wifi` (`supported`, `join`, `leave`).
- `ios/Runner/Info.plist`, `macos/Runner/Info.plist`:
  `NSBluetoothAlwaysUsageDescription`; iOS display name set to `pickpocket`.
- `macos/Runner/DebugProfile.entitlements`, `Release.entitlements`:
  `com.apple.security.device.bluetooth`,
  `com.apple.security.files.user-selected.read-write`.
- `pubspec.yaml`: dependencies and `assets/models/`.
- `.gitignore`: ignores model files.

## 7. Working on it

```sh
flutter pub get
dart run tool/fetch_models.dart            # once; --whisper tiny|base|small
flutter analyze
flutter test
flutter run -d linux                       # or any device
flutter build apk --release --target-platform android-arm64
flutter build linux --release && bash tool/make_deb.sh
```

Linux build needs `clang cmake ninja-build pkg-config libgtk-3-dev`.

Real-model test on Linux (the speech library is not on the loader path
under `flutter test`):

```sh
export LD_LIBRARY_PATH=~/.pub-cache/hosted/pub.dev/sherpa_onnx_linux-2.0.4/linux/x64
PICKPOCKET_MODELS=$PWD/assets/models PICKPOCKET_SAMPLE=/path/to/file.mp3 \
  flutter test test/real_speech_test.dart
```

Test audio used so far: `1-two-speakers-en.wav`, `2-two-speakers-en.wav`,
`0-four-speakers-zh.wav` from the sherpa-onnx release tag
`speaker-segmentation-models`, converted to the Pocket's format with
`ffmpeg -i in.wav -ac 1 -ar 16000 -c:a libmp3lame -b:a 32k out.mp3`.

App data on Linux: `~/.local/share/org.pickpocket.pickpocket/`. Dropping an
MP3 into `recordings/<YYYY-MM-DD>/<YYYYMMDDHHmmss>.mp3` there makes it
appear in the list without a device, which is how the UI was exercised.

Conventions in the code: comments explain why, not what; user-facing
strings are plain and short; no state-management package; device input is
never trusted for file paths; a failed check throws rather than saving a
doubtful file.

## 8. Protocol quick reference

Full detail is in pocket-libre's `PROTOCOL.md`. What this app uses:

- BLE name prefix `PKT01`; service `001120a0-2233-4455-6677-889912345678`;
  commands written to and replies notified on `…a3…`; audio notified on
  `…a1…`. Commands are ASCII `APP&…`, replies `MCU&…`; several replies can
  arrive in one notification.
- `SK&<key>` → `SK&OK` / `SK&ERR`. `BAT`, `SPACE` (reply `SPA&free&total`
  MB), `FW`, `T&<UTC yyyymmddHHMMSS>`.
- `LIST_DIRS` → `DIRS&<date>`…, `DIRS_SUM&<n>`. `LIST&<date>` →
  `F&<date>&<name>&<seconds>`…, `LIST&<n>`.
- `U&<date>&<name>` → `U&<size>`, MP3 on the audio characteristic, `OFF`.
  Only streams while the audio characteristic is subscribed.
- `D&<date>&<name>` → `D`.
- Wi-Fi: `WIFIO` raises the AP; `WIFI` → `WIFI&<ssid>&<password>`; `WIFIS` →
  status (2 waiting, 1 client joined); `WPING` heartbeat every 5 s; hidden
  WPA2 network, device at `192.168.200.1`, TCP port `8475`. Connect, send
  `U&<date>&<name>`, wait 0.3 s, send `U&WIFI`; the socket carries exactly
  `<size>` bytes then the 10-byte marker `BA 5A 02 8F 04` twice. `WIFIC`
  lowers the AP.
- Audio is MPEG-2 Layer III, 16 kHz mono, 32 kbps: 4000 bytes per second.
