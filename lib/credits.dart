import 'package:flutter/foundation.dart';

/// Adds the projects pickpocket is built on, but which are not Dart
/// packages, to the app's licence page.
void registerCredits() {
  LicenseRegistry.addLicense(() async* {
    yield const LicenseEntryWithLineBreaks(['pocket-libre'], _pocketLibre);
    yield const LicenseEntryWithLineBreaks(
      ['Parakeet TDT 0.6b v3 (speech model)'],
      'Copyright NVIDIA. Licensed under Creative Commons Attribution 4.0 '
      'International (CC-BY-4.0).\n'
      'https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3',
    );
    yield const LicenseEntryWithLineBreaks(
      ['Qwen3 4B (summary model)'],
      'Copyright Alibaba Cloud. Licensed under the Apache License, '
      'Version 2.0.\n'
      'https://huggingface.co/Qwen/Qwen3-4B-Instruct-2507',
    );
  });
}

/// pocket-libre worked out the Pocket's protocol; this app's device code
/// is written from its notes and source. https://github.com/shahcolate/pocket-libre
const _pocketLibre = '''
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
''';
