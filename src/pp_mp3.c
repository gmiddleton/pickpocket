// MP3 -> 16 kHz mono float PCM, using minimp3 (CC0, see minimp3.h).
// Built for every platform by hook/build.dart; called from lib/speech/mp3.dart.
#define MINIMP3_IMPLEMENTATION
#define MINIMP3_FLOAT_OUTPUT
#define MINIMP3_NO_STDIO
#include "minimp3.h"

#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#if defined(_WIN32)
#define PP_EXPORT __declspec(dllexport)
#else
#define PP_EXPORT __attribute__((visibility("default"))) __attribute__((used))
#endif

#define PP_TARGET_RATE 16000

// Decodes a whole MP3 file held in memory. Returns a malloc'd buffer of
// *out_samples mono samples at 16 kHz in [-1, 1], or NULL if nothing could be
// decoded or memory ran out. Free it with pp_mp3_free.
PP_EXPORT float *pp_mp3_decode(const uint8_t *data, int64_t len,
                               int64_t *out_samples) {
  *out_samples = 0;
  if (data == NULL || len <= 0) return NULL;

  mp3dec_t dec;
  mp3dec_init(&dec);
  mp3dec_frame_info_t info;
  float frame[MINIMP3_MAX_SAMPLES_PER_FRAME];

  size_t cap = 1 << 16, n = 0;
  float *mono = (float *)malloc(cap * sizeof(float));
  if (mono == NULL) return NULL;
  int rate = 0;

  int64_t pos = 0;
  while (pos < len) {
    int64_t left = len - pos;
    int chunk = left > (1 << 20) ? (1 << 20) : (int)left;
    int samples = mp3dec_decode_frame(&dec, data + pos, chunk, frame, &info);
    if (info.frame_bytes <= 0) break;  // no more frames
    pos += info.frame_bytes;
    if (samples <= 0) continue;        // skipped junk or a header-only frame
    if (rate == 0) rate = info.hz;
    if (info.hz != rate) continue;     // a stray frame from damaged data

    if (n + (size_t)samples > cap) {
      while (n + (size_t)samples > cap) cap *= 2;
      float *bigger = (float *)realloc(mono, cap * sizeof(float));
      if (bigger == NULL) { free(mono); return NULL; }
      mono = bigger;
    }
    if (info.channels == 2) {
      for (int i = 0; i < samples; i++)
        mono[n + i] = 0.5f * (frame[2 * i] + frame[2 * i + 1]);
    } else {
      memcpy(mono + n, frame, (size_t)samples * sizeof(float));
    }
    n += (size_t)samples;
  }

  if (n == 0 || rate <= 0) { free(mono); return NULL; }
  if (rate == PP_TARGET_RATE) {
    *out_samples = (int64_t)n;
    return mono;
  }

  // The Pocket records at 16 kHz, so this path is only for other files:
  // plain linear resampling, good enough for speech recognition.
  size_t m = (size_t)((double)n * PP_TARGET_RATE / rate);
  if (m == 0) { free(mono); return NULL; }
  float *out = (float *)malloc(m * sizeof(float));
  if (out == NULL) { free(mono); return NULL; }
  double step = (double)rate / PP_TARGET_RATE;
  for (size_t i = 0; i < m; i++) {
    double x = i * step;
    size_t a = (size_t)x;
    size_t b = a + 1 < n ? a + 1 : n - 1;
    float t = (float)(x - (double)a);
    out[i] = mono[a] * (1.0f - t) + mono[b] * t;
  }
  free(mono);
  *out_samples = (int64_t)m;
  return out;
}

PP_EXPORT void pp_mp3_free(float *samples) { free(samples); }
