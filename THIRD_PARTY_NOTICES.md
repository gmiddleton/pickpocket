# Third-party notices

pickpocket is released under the MIT licence (see `LICENSE`). It builds on
the work listed here.

## pocket-libre

<https://github.com/shahcolate/pocket-libre>

The Pocket's Bluetooth and Wi-Fi protocol was worked out and documented by
the pocket-libre project. pickpocket's device code (`lib/pocket/`) is a Dart
reimplementation written from pocket-libre's `PROTOCOL.md` and Python
source, and its handling of repeated audio packets follows pocket-libre's.
Without that project this app would not exist.

pocket-libre is used under the MIT licence:

```
MIT License

Copyright (c) 2026 Shah Baig

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Speech models (downloaded by the app, not part of this repository)

| Model | By | Licence |
|---|---|---|
| [Parakeet TDT 0.6b v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3), converted for sherpa-onnx | NVIDIA | CC-BY-4.0 |
| [pyannote segmentation 3.0](https://huggingface.co/pyannote/segmentation-3.0) | pyannote | MIT |
| [3D-Speaker ERes2Net](https://github.com/modelscope/3D-Speaker) | Alibaba DAMO Academy | Apache-2.0 |

## Summary model (optional; downloaded by the app when the user asks)

| Model | By | Licence |
|---|---|---|
| [Qwen3 4B Instruct 2507](https://huggingface.co/Qwen/Qwen3-4B-Instruct-2507), as a [GGUF file from Unsloth](https://huggingface.co/unsloth/Qwen3-4B-Instruct-2507-GGUF) | Alibaba Cloud | Apache-2.0 |

## Libraries

| Library | Licence |
|---|---|
| [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) | Apache-2.0 |
| [llamadart](https://github.com/leehack/llamadart) | MIT |
| [llama.cpp](https://github.com/ggml-org/llama.cpp) | MIT |
| [minimp3](https://github.com/lieff/minimp3) | CC0-1.0 |
| [universal_ble](https://github.com/Navideck/universal_ble) | BSD-3-Clause |
| [audioplayers](https://github.com/bluefireteam/audioplayers) | MIT |
| [share_plus](https://github.com/fluttercommunity/plus_plugins), [path_provider](https://github.com/flutter/packages), [crypto](https://github.com/dart-lang/core) | BSD-3-Clause |
| [Flutter](https://flutter.dev) | BSD-3-Clause |

The full licence text of every library built into the app is shown in the
app itself: Settings, "About and credits", "View licenses".
