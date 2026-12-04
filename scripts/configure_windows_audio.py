#!/usr/bin/env python3
"""
Configures generated Windows runner scaffolding (`flutter create --platforms=windows`)
with a native Win32 C++17 WASAPI + Microsoft Media Foundation real-time PCM DSP engine:
  1. `windows/runner/muxis_windows_dsp.h` & `muxis_windows_dsp.cpp`:
     - Opens local files & progressive HTTP/HTTPS audio streams via `IMFSourceReader`
       decoded & resampled natively to stereo 32-bit float PCM (`MFAudioFormat_Float`)
       at the WASAPI output device mix sample rate.
     - Executes a zero-allocation stereo real-time DSP pipeline:
       * Pre-Amp (-12..+12 dB) & Master Output Gain (-12..+6 dB)
       * Sub-Bass (80 Hz lowShelf) & Treble Air (10 kHz highShelf)
       * 10-Band Parametric EQ (32 Hz..16 kHz) using double-precision TDF-II biquads
       * WSOLA time-stretching (Speed 0.5x..2.0x) + Dual-Hann granular Pitch Shift (-12..+12 st)
       * Stereo M/S Spatial Width + 160 Hz sub-preserving Center-Channel Karaoke Vocal Cut
       * Stereo Jezar Freeverb Spatial Reverb (Room Size, Decay, Wet/Dry Mix, Slowed + Reverb)
       * Real Input RMS, Left/Right Output RMS & Peak dB, Clipping detection,
         and 256-point Radix-2 Hann-windowed FFT spectrum (32 log-spaced bins)
     - Exposes `app.muxis/windows_dsp` MethodChannel (all calls on Flutter UI thread).
  2. `windows/runner/flutter_window.cpp` & `windows/runner/CMakeLists.txt`:
     - Compiles `muxis_windows_dsp.cpp`, links `mfplat.lib`, `mfreadwrite.lib`,
       `mfuuid.lib`, `propsys.lib`, `ole32.lib`, and hooks `RegisterChannel` / `Shutdown`.
"""

from pathlib import Path
import re


MUXIS_WINDOWS_DSP_H = r"""#pragma once

namespace flutter {
class BinaryMessenger;
}

namespace muxis_dsp {

void RegisterChannel(flutter::BinaryMessenger* messenger);
void Shutdown();

}  // namespace muxis_dsp
"""


MUXIS_WINDOWS_DSP_CPP = r"""#include "muxis_windows_dsp.h"

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif

#include <windows.h>
#include <objbase.h>
#include <audioclient.h>
#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <mmdeviceapi.h>
#include <mmreg.h>
#include <propvarutil.h>

#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <cmath>
#include <condition_variable>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

namespace muxis_dsp {

namespace {

constexpr double kPi = 3.14159265358979323846;
constexpr int kNumEqBands = 10;
constexpr std::array<double, kNumEqBands> kEqFreqs = {
    32.0, 64.0, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0, 16000.0,
};
constexpr int kNumFftBins = 32;
constexpr int kFftSize = 256;

template <typename T>
struct ComRef {
  T* ptr = nullptr;
  ComRef() = default;
  ~ComRef() { Reset(); }
  ComRef(const ComRef&) = delete;
  ComRef& operator=(const ComRef&) = delete;
  void Reset() {
    if (ptr) {
      ptr->Release();
      ptr = nullptr;
    }
  }
  T** Put() {
    Reset();
    return &ptr;
  }
  T* Get() const { return ptr; }
  T* operator->() const { return ptr; }
  explicit operator bool() const { return ptr != nullptr; }
};

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return L"";
  const int needed = MultiByteToWideChar(
      CP_UTF8, 0, utf8.c_str(), static_cast<int>(utf8.size()), nullptr, 0);
  if (needed <= 0) return L"";
  std::wstring wide(static_cast<size_t>(needed), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), static_cast<int>(utf8.size()),
                      wide.data(), needed);
  return wide;
}

float SoftLimit(float x) {
  constexpr float kThresh = 0.96f;
  constexpr float kHead = 0.04f;
  if (x > kThresh) {
    return kThresh + kHead * std::tanh((x - kThresh) / kHead);
  }
  if (x < -kThresh) {
    return -kThresh - kHead * std::tanh((-x - kThresh) / kHead);
  }
  return x;
}

float RmsToDb(double sum_sq, size_t count) {
  if (count == 0) return -60.0f;
  const double rms = std::sqrt(sum_sq / static_cast<double>(count));
  if (rms <= 1e-5) return -60.0f;
  const double db = 20.0 * std::log10(rms);
  return static_cast<float>(std::clamp(db, -60.0, 3.0));
}

float PeakToDb(float peak) {
  if (peak <= 1e-5f) return -60.0f;
  const double db = 20.0 * std::log10(static_cast<double>(peak));
  return static_cast<float>(std::clamp(db, -60.0, 3.0));
}

// Double-precision Transposed Direct Form II Biquad (stable down to 20 Hz).
struct StereoBiquad {
  double b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0;
  double z1L = 0.0, z2L = 0.0;
  double z1R = 0.0, z2R = 0.0;

  void ResetState() {
    z1L = z2L = 0.0;
    z1R = z2R = 0.0;
  }

  void SetPeaking(double sr, double freq, double q, double gain_db) {
    if (std::abs(gain_db) < 0.01) {
      SetIdentity();
      return;
    }
    const double clamped_f = std::clamp(freq, 20.0, sr * 0.45);
    const double A = std::pow(10.0, gain_db / 40.0);
    const double w0 = 2.0 * kPi * clamped_f / sr;
    const double cs = std::cos(w0);
    const double sn = std::sin(w0);
    const double alpha = sn / (2.0 * q);
    const double a0 = 1.0 + alpha / A;
    b0 = (1.0 + alpha * A) / a0;
    b1 = (-2.0 * cs) / a0;
    b2 = (1.0 - alpha * A) / a0;
    a1 = (-2.0 * cs) / a0;
    a2 = (1.0 - alpha / A) / a0;
  }

  void SetLowShelf(double sr, double freq, double slope, double gain_db) {
    if (std::abs(gain_db) < 0.01) {
      SetIdentity();
      return;
    }
    const double clamped_f = std::clamp(freq, 20.0, sr * 0.45);
    const double A = std::pow(10.0, gain_db / 40.0);
    const double w0 = 2.0 * kPi * clamped_f / sr;
    const double cs = std::cos(w0);
    const double sn = std::sin(w0);
    const double alpha =
        sn / 2.0 * std::sqrt((A + 1.0 / A) * (1.0 / slope - 1.0) + 2.0);
    const double two_sqrt_a_alpha = 2.0 * std::sqrt(A) * alpha;
    const double a0 = (A + 1.0) + (A - 1.0) * cs + two_sqrt_a_alpha;
    b0 = (A * ((A + 1.0) - (A - 1.0) * cs + two_sqrt_a_alpha)) / a0;
    b1 = (2.0 * A * ((A - 1.0) - (A + 1.0) * cs)) / a0;
    b2 = (A * ((A + 1.0) - (A - 1.0) * cs - two_sqrt_a_alpha)) / a0;
    a1 = (-2.0 * ((A - 1.0) + (A + 1.0) * cs)) / a0;
    a2 = ((A + 1.0) + (A - 1.0) * cs - two_sqrt_a_alpha) / a0;
  }

  void SetHighShelf(double sr, double freq, double slope, double gain_db) {
    if (std::abs(gain_db) < 0.01) {
      SetIdentity();
      return;
    }
    const double clamped_f = std::clamp(freq, 20.0, sr * 0.45);
    const double A = std::pow(10.0, gain_db / 40.0);
    const double w0 = 2.0 * kPi * clamped_f / sr;
    const double cs = std::cos(w0);
    const double sn = std::sin(w0);
    const double alpha =
        sn / 2.0 * std::sqrt((A + 1.0 / A) * (1.0 / slope - 1.0) + 2.0);
    const double two_sqrt_a_alpha = 2.0 * std::sqrt(A) * alpha;
    const double a0 = (A + 1.0) - (A - 1.0) * cs + two_sqrt_a_alpha;
    b0 = (A * ((A + 1.0) + (A - 1.0) * cs + two_sqrt_a_alpha)) / a0;
    b1 = (-2.0 * A * ((A - 1.0) + (A + 1.0) * cs)) / a0;
    b2 = (A * ((A + 1.0) + (A - 1.0) * cs - two_sqrt_a_alpha)) / a0;
    a1 = (2.0 * ((A - 1.0) - (A + 1.0) * cs)) / a0;
    a2 = ((A + 1.0) - (A - 1.0) * cs - two_sqrt_a_alpha) / a0;
  }

  void SetIdentity() {
    b0 = 1.0;
    b1 = b2 = a1 = a2 = 0.0;
  }

  void Process(float& l, float& r) {
    const double inL = static_cast<double>(l);
    const double yL = b0 * inL + z1L;
    z1L = b1 * inL - a1 * yL + z2L;
    z2L = b2 * inL - a2 * yL;
    l = static_cast<float>(yL);

    const double inR = static_cast<double>(r);
    const double yR = b0 * inR + z1R;
    z1R = b1 * inR - a1 * yR + z2R;
    z2R = b2 * inR - a2 * yR;
    r = static_cast<float>(yR);
  }
};

// Jezar Freeverb tuned stereo Lowpass-Feedback Comb & Allpass building blocks.
struct FreeverbComb {
  std::vector<float> buf;
  size_t idx = 0;
  float filter_store = 0.0f;

  void Init(size_t len) {
    buf.assign((std::max)(size_t{8}, len), 0.0f);
    idx = 0;
    filter_store = 0.0f;
  }

  void Clear() {
    std::fill(buf.begin(), buf.end(), 0.0f);
    idx = 0;
    filter_store = 0.0f;
  }

  float Process(float input, float feedback, float damp1, float damp2) {
    const float out = buf[idx];
    filter_store = out * damp2 + filter_store * damp1;
    buf[idx] = input + filter_store * feedback;
    if (++idx >= buf.size()) idx = 0;
    return out;
  }
};

struct FreeverbAllpass {
  std::vector<float> buf;
  size_t idx = 0;

  void Init(size_t len) {
    buf.assign((std::max)(size_t{8}, len), 0.0f);
    idx = 0;
  }

  void Clear() {
    std::fill(buf.begin(), buf.end(), 0.0f);
    idx = 0;
  }

  float Process(float input) {
    const float bufout = buf[idx];
    const float out = -input + bufout;
    buf[idx] = input + bufout * 0.5f;
    if (++idx >= buf.size()) idx = 0;
    return out;
  }
};

class StereoFreeverb {
 public:
  void Init(uint32_t sample_rate) {
    constexpr std::array<int, 8> kCombTuning = {1116, 1188, 1277, 1356,
                                                1422, 1491, 1557, 1617};
    constexpr std::array<int, 4> kAllpassTuning = {556, 441, 341, 225};
    constexpr int kStereoSpread = 23;
    const double scale = static_cast<double>(sample_rate) / 44100.0;
    for (size_t i = 0; i < 8; ++i) {
      const size_t base =
          static_cast<size_t>(std::round(kCombTuning[i] * scale));
      const size_t spread =
          static_cast<size_t>(std::round(kStereoSpread * scale));
      combL_[i].Init(base);
      combR_[i].Init(base + spread);
    }
    for (size_t i = 0; i < 4; ++i) {
      const size_t base =
          static_cast<size_t>(std::round(kAllpassTuning[i] * scale));
      const size_t spread =
          static_cast<size_t>(std::round(kStereoSpread * scale));
      allpassL_[i].Init(base);
      allpassR_[i].Init(base + spread);
    }
  }

  void Clear() {
    for (auto& c : combL_) c.Clear();
    for (auto& c : combR_) c.Clear();
    for (auto& a : allpassL_) a.Clear();
    for (auto& a : allpassR_) a.Clear();
  }

  void ProcessSample(float in_l, float in_r, float decay_sec, float room_size,
                     float& wet_l, float& wet_r) {
    const float mono_in = (in_l + in_r) * 0.015f;
    const float decay_norm = std::clamp((decay_sec - 0.5f) / 7.5f, 0.0f, 1.0f);
    const float room_norm = std::clamp((room_size - 0.2f) / 0.8f, 0.0f, 1.0f);
    const float feedback = std::clamp(
        0.64f + decay_norm * 0.23f + room_norm * 0.095f, 0.55f, 0.965f);
    const float damp1 = std::clamp(0.46f - room_norm * 0.24f, 0.14f, 0.55f);
    const float damp2 = 1.0f - damp1;

    float out_l = 0.0f;
    float out_r = 0.0f;
    for (size_t i = 0; i < 8; ++i) {
      out_l += combL_[i].Process(mono_in, feedback, damp1, damp2);
      out_r += combR_[i].Process(mono_in, feedback, damp1, damp2);
    }
    for (size_t i = 0; i < 4; ++i) {
      out_l = allpassL_[i].Process(out_l);
      out_r = allpassR_[i].Process(out_r);
    }
    wet_l = out_l;
    wet_r = out_r;
  }

 private:
  std::array<FreeverbComb, 8> combL_;
  std::array<FreeverbComb, 8> combR_;
  std::array<FreeverbAllpass, 4> allpassL_;
  std::array<FreeverbAllpass, 4> allpassR_;
};

// Dual-Hann granular stereo pitch shifter (bit-exact bypass at ~0 semitones).
class StereoPitchShifter {
 public:
  void Init() {
    buf_l_.fill(0.0f);
    buf_r_.fill(0.0f);
    write_pos_ = 0;
    phase0_ = 0.0;
    phase1_ = 0.5;
  }

  void Process(float& l, float& r, double pitch_semitones, bool enabled) {
    buf_l_[write_pos_] = l;
    buf_r_[write_pos_] = r;

    if (!enabled || std::abs(pitch_semitones) < 0.05) {
      write_pos_ = (write_pos_ + 1) & kMask;
      return;
    }

    const double ratio =
        std::clamp(std::pow(2.0, pitch_semitones / 12.0), 0.5, 2.0);
    const double step = (1.0 - ratio) / static_cast<double>(kGrainSize);
    const double w0 = 0.5 - 0.5 * std::cos(2.0 * kPi * phase0_);
    const double w1 = 0.5 - 0.5 * std::cos(2.0 * kPi * phase1_);
    const double d0 = 32.0 + phase0_ * static_cast<double>(kGrainSize);
    const double d1 = 32.0 + phase1_ * static_cast<double>(kGrainSize);

    const double out_l = ReadInterp(buf_l_, d0) * w0 + ReadInterp(buf_l_, d1) * w1;
    const double out_r = ReadInterp(buf_r_, d0) * w0 + ReadInterp(buf_r_, d1) * w1;

    l = static_cast<float>(out_l);
    r = static_cast<float>(out_r);

    phase0_ = std::fmod(phase0_ + step + 10.0, 1.0);
    phase1_ = std::fmod(phase1_ + step + 10.0, 1.0);
    write_pos_ = (write_pos_ + 1) & kMask;
  }

 private:
  static constexpr size_t kBufSize = 8192;
  static constexpr size_t kMask = kBufSize - 1;
  static constexpr size_t kGrainSize = 2048;

  double ReadInterp(const std::array<float, kBufSize>& buf, double delay) const {
    const double pos = std::fmod(
        static_cast<double>(write_pos_) - delay + static_cast<double>(kBufSize) * 2.0,
        static_cast<double>(kBufSize));
    const size_t i0 = static_cast<size_t>(pos) & kMask;
    const size_t i1 = (i0 + 1) & kMask;
    const double frac = pos - std::floor(pos);
    return static_cast<double>(buf[i0]) * (1.0 - frac) +
           static_cast<double>(buf[i1]) * frac;
  }

  std::array<float, kBufSize> buf_l_{};
  std::array<float, kBufSize> buf_r_{};
  size_t write_pos_ = 0;
  double phase0_ = 0.0;
  double phase1_ = 0.5;
};

// In-place 256-point Radix-2 Hann-windowed Real FFT -> 32 log-spaced bins.
void ComputeSpectrum32(const std::array<float, kFftSize>& ring, size_t write_idx,
                       uint32_t sample_rate, std::array<double, kNumFftBins>& out_bins) {
  std::array<double, kFftSize> re{};
  std::array<double, kFftSize> im{};
  for (int i = 0; i < kFftSize; ++i) {
    const size_t src = (write_idx + static_cast<size_t>(i)) % static_cast<size_t>(kFftSize);
    const double win = 0.5 - 0.5 * std::cos(2.0 * kPi * i / static_cast<double>(kFftSize - 1));
    re[static_cast<size_t>(i)] = static_cast<double>(ring[src]) * win;
  }

  // Bit reversal
  int j = 0;
  for (int i = 1; i < kFftSize; ++i) {
    int bit = kFftSize >> 1;
    while (j & bit) {
      j ^= bit;
      bit >>= 1;
    }
    j ^= bit;
    if (i < j) {
      std::swap(re[static_cast<size_t>(i)], re[static_cast<size_t>(j)]);
      std::swap(im[static_cast<size_t>(i)], im[static_cast<size_t>(j)]);
    }
  }

  // Butterfly stages
  for (int len = 2; len <= kFftSize; len <<= 1) {
    const double ang = -2.0 * kPi / static_cast<double>(len);
    const double wlen_re = std::cos(ang);
    const double wlen_im = std::sin(ang);
    for (int i = 0; i < kFftSize; i += len) {
      double w_re = 1.0;
      double w_im = 0.0;
      for (int k = 0; k < len / 2; ++k) {
        const size_t u = static_cast<size_t>(i + k);
        const size_t v = static_cast<size_t>(i + k + len / 2);
        const double t_re = re[v] * w_re - im[v] * w_im;
        const double t_im = re[v] * w_im + im[v] * w_re;
        re[v] = re[u] - t_re;
        im[v] = im[u] - t_im;
        re[u] += t_re;
        im[u] += t_im;
        const double next_re = w_re * wlen_re - w_im * wlen_im;
        w_im = w_re * wlen_im + w_im * wlen_re;
        w_re = next_re;
      }
    }
  }

  const double hz_per_bin = static_cast<double>(sample_rate) / static_cast<double>(kFftSize);
  const double f_min = std::log2(32.0);
  const double f_max = std::log2(16000.0);
  for (int b = 0; b < kNumFftBins; ++b) {
    const double f0 = std::pow(2.0, f_min + (static_cast<double>(b) / kNumFftBins) * (f_max - f_min));
    const double f1 = std::pow(2.0, f_min + (static_cast<double>(b + 1) / kNumFftBins) * (f_max - f_min));
    const int k0 = std::clamp(static_cast<int>(std::floor(f0 / hz_per_bin)), 1, kFftSize / 2 - 1);
    const int k1 = std::clamp(static_cast<int>(std::ceil(f1 / hz_per_bin)), k0, kFftSize / 2 - 1);
    double peak_mag = 0.0;
    for (int k = k0; k <= k1; ++k) {
      const size_t idx = static_cast<size_t>(k);
      const double mag = std::sqrt(re[idx] * re[idx] + im[idx] * im[idx]) / (kFftSize * 0.5);
      peak_mag = (std::max)(peak_mag, mag);
    }
    const double db = peak_mag > 1e-5 ? 20.0 * std::log10(peak_mag) : -60.0;
    const double norm = std::clamp((db + 54.0) / 54.0, 0.0, 1.0);
    out_bins[static_cast<size_t>(b)] =
        out_bins[static_cast<size_t>(b)] * 0.45 + norm * 0.55;
  }
}

struct DspConfig {
  bool enabled = true;
  std::array<double, kNumEqBands> bands{};
  double preamp_db = 0.0;
  double master_gain_db = 0.0;
  double bass_boost = 0.35;
  double treble_boost = 0.25;
  double virtualizer = 0.30;
  double speed = 1.0;
  double pitch_semitones = 0.0;
  bool is_slowed_reverb = false;
  double slowed_intensity = 0.65;
  bool is_reverb = false;
  double reverb_decay = 2.5;
  double reverb_mix = 0.35;
  double reverb_room_size = 0.62;
  bool is_karaoke = false;
  double vocal_attenuation = 0.85;
  double output_volume = 1.0;
};

class WindowsAudioDspEngine {
 public:
  WindowsAudioDspEngine() {
    MFStartup(MF_VERSION);
    InitializeWasapiSampleRate();
  }

  ~WindowsAudioDspEngine() {
    Shutdown();
    MFShutdown();
  }

  void OpenAndPlay(const std::string& uri) {
    Stop();
    {
      std::lock_guard<std::mutex> lk(state_mu_);
      current_uri_ = uri;
      open_state_ = "loading";
      error_message_.clear();
      duration_ms_ = 0;
      position_ms_ = 0;
      is_playing_ = true;
      is_completed_ = false;
      seek_target_ms_ = -1;
      eof_reached_ = false;
      raw_read_pos_ = raw_write_pos_ = raw_count_ = 0;
      consumed_frames_ = 0;
      wsola_out_frames_.clear();
      wsola_out_read_ = 0;
      wsola_prev_tail_valid_ = false;
      fft_ring_.fill(0.0f);
      fft_write_ = 0;
      fft_bins_.fill(0.0);
      pitch_shifter_.Init();
      freeverb_.Init(sample_rate_);
      freeverb_.Clear();
      mid_sub_lp_ = 0.0;
      input_db_ = -60.0;
      left_db_ = -60.0;
      right_db_ = -60.0;
      left_peak_db_ = -60.0;
      right_peak_db_ = -60.0;
    }

    stop_requested_.store(false);
    const uint64_t my_seq = ++session_seq_;
    decode_thread_ = std::thread(&WindowsAudioDspEngine::DecodeLoop, this, uri, my_seq);
    render_thread_ = std::thread(&WindowsAudioDspEngine::RenderLoop, this, my_seq);
  }

  void Play() {
    std::lock_guard<std::mutex> lk(state_mu_);
    if (open_state_ == "ready") {
      if (is_completed_) {
        seek_target_ms_ = 0;
        position_ms_ = 0;
        is_completed_ = false;
        eof_reached_ = false;
      }
      is_playing_ = true;
      ring_cv_.notify_all();
    }
  }

  void Pause() {
    std::lock_guard<std::mutex> lk(state_mu_);
    is_playing_ = false;
  }

  void Seek(int64_t ms) {
    std::lock_guard<std::mutex> lk(state_mu_);
    if (open_state_ != "ready") return;
    int64_t clamped = (std::max)(int64_t{0}, ms);
    if (duration_ms_ > 0 && clamped > duration_ms_) clamped = duration_ms_;
    seek_target_ms_ = clamped;
    position_ms_ = clamped;
    is_completed_ = false;
    eof_reached_ = false;
    ring_cv_.notify_all();
  }

  void Stop() {
    stop_requested_.store(true);
    ++session_seq_;
    {
      std::lock_guard<std::mutex> lk(state_mu_);
      is_playing_ = false;
    }
    ring_cv_.notify_all();
    if (decode_thread_.joinable()) decode_thread_.join();
    if (render_thread_.joinable()) render_thread_.join();
    std::lock_guard<std::mutex> lk(state_mu_);
    open_state_ = "idle";
    is_playing_ = false;
    is_completed_ = false;
    position_ms_ = 0;
    input_db_ = -60.0;
    left_db_ = -60.0;
    right_db_ = -60.0;
    left_peak_db_ = -60.0;
    right_peak_db_ = -60.0;
  }

  void Shutdown() { Stop(); }

  void UpdateDsp(const DspConfig& cfg) {
    std::lock_guard<std::mutex> lk(dsp_mu_);
    dsp_cfg_ = cfg;
    dsp_dirty_.store(true);
  }

  flutter::EncodableMap PollState() {
    std::lock_guard<std::mutex> lk(state_mu_);
    flutter::EncodableMap m;
    m[flutter::EncodableValue("openState")] = flutter::EncodableValue(open_state_);
    m[flutter::EncodableValue("playing")] = flutter::EncodableValue(is_playing_);
    m[flutter::EncodableValue("completed")] = flutter::EncodableValue(is_completed_);
    m[flutter::EncodableValue("positionMs")] = flutter::EncodableValue(position_ms_);
    m[flutter::EncodableValue("durationMs")] = flutter::EncodableValue(duration_ms_);
    m[flutter::EncodableValue("bufferedMs")] =
        flutter::EncodableValue(position_ms_ + static_cast<int64_t>((raw_count_ * 1000ULL) / (std::max)(uint32_t{1}, sample_rate_)));
    m[flutter::EncodableValue("error")] = flutter::EncodableValue(error_message_);
    m[flutter::EncodableValue("sampleRate")] = flutter::EncodableValue(static_cast<int64_t>(sample_rate_));
    m[flutter::EncodableValue("inputDb")] = flutter::EncodableValue(input_db_);
    m[flutter::EncodableValue("leftDb")] = flutter::EncodableValue(left_db_);
    m[flutter::EncodableValue("rightDb")] = flutter::EncodableValue(right_db_);
    m[flutter::EncodableValue("leftPeakDb")] = flutter::EncodableValue(left_peak_db_);
    m[flutter::EncodableValue("rightPeakDb")] = flutter::EncodableValue(right_peak_db_);
    flutter::EncodableList bins;
    bins.reserve(kNumFftBins);
    for (double v : fft_bins_) {
      bins.push_back(flutter::EncodableValue(v));
    }
    m[flutter::EncodableValue("bins")] = flutter::EncodableValue(bins);
    return m;
  }

 private:
  static constexpr size_t kRingCapFrames = 262144;  // ~5.4s stereo at 48 kHz

  void InitializeWasapiSampleRate() {
    HRESULT co = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    const bool need_uninit = SUCCEEDED(co);
    ComRef<IMMDeviceEnumerator> enumerator;
    if (SUCCEEDED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                                   __uuidof(IMMDeviceEnumerator),
                                   reinterpret_cast<void**>(enumerator.Put())))) {
      ComRef<IMMDevice> device;
      if (SUCCEEDED(enumerator->GetDefaultAudioEndpoint(eRender, eConsole, device.Put()))) {
        ComRef<IAudioClient> client;
        if (SUCCEEDED(device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr,
                                       reinterpret_cast<void**>(client.Put())))) {
          WAVEFORMATEX* mix = nullptr;
          if (SUCCEEDED(client->GetMixFormat(&mix)) && mix != nullptr) {
            sample_rate_ = std::clamp<uint32_t>(mix->nSamplesPerSec, 22050U, 192000U);
            CoTaskMemFree(mix);
          }
        }
      }
    }
    if (need_uninit) CoUninitialize();
  }

  void RebuildFilterBankLocked(uint32_t sr) {
    const double dsr = static_cast<double>(sr);
    sub_bass_filter_.SetLowShelf(dsr, 80.0, 0.707, dsp_cfg_.bass_boost * 9.0);
    treble_air_filter_.SetHighShelf(dsr, 10000.0, 0.707, dsp_cfg_.treble_boost * 9.0);
    for (int i = 0; i < kNumEqBands; ++i) {
      const size_t idx = static_cast<size_t>(i);
      if (i == 0) {
        eq_filters_[idx].SetLowShelf(dsr, kEqFreqs[idx], 0.9, dsp_cfg_.bands[idx]);
      } else if (i == kNumEqBands - 1) {
        eq_filters_[idx].SetHighShelf(dsr, kEqFreqs[idx], 0.9, dsp_cfg_.bands[idx]);
      } else {
        eq_filters_[idx].SetPeaking(dsr, kEqFreqs[idx], 1.25, dsp_cfg_.bands[idx]);
      }
    }
    dsp_dirty_.store(false);
  }

  void DecodeLoop(std::string uri, uint64_t seq) {
    HRESULT co = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    const bool need_uninit = SUCCEEDED(co);

    ComRef<IMFSourceReader> reader;
    const std::wstring wurl = Utf8ToWide(uri);
    HRESULT hr = MFCreateSourceReaderFromURL(wurl.c_str(), nullptr, reader.Put());
    if (FAILED(hr) || !reader) {
      std::lock_guard<std::mutex> lk(state_mu_);
      if (session_seq_.load() == seq) {
        open_state_ = "error";
        is_playing_ = false;
        error_message_ = "MFCreateSourceReaderFromURL failed";
      }
      if (need_uninit) CoUninitialize();
      return;
    }

    reader->SetStreamSelection(static_cast<DWORD>(MF_SOURCE_READER_ALL_STREAMS), FALSE);
    reader->SetStreamSelection(static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM), TRUE);

    {
      ComRef<IMFMediaType> target_type;
      hr = MFCreateMediaType(target_type.Put());
      if (SUCCEEDED(hr)) {
        target_type->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
        target_type->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_Float);
        target_type->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS, 2U);
        target_type->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, sample_rate_);
        target_type->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 32U);
        constexpr UINT32 block_align = 8U;
        target_type->SetUINT32(MF_MT_AUDIO_BLOCK_ALIGNMENT, block_align);
        target_type->SetUINT32(MF_MT_AUDIO_AVG_BYTES_PER_SECOND, sample_rate_ * block_align);
        hr = reader->SetCurrentMediaType(
            static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM),
            nullptr, target_type.Get());
      }
      if (FAILED(hr)) {
        std::lock_guard<std::mutex> lk(state_mu_);
        if (session_seq_.load() == seq) {
          open_state_ = "error";
          is_playing_ = false;
          error_message_ = "SetCurrentMediaType MFAudioFormat_Float failed";
        }
        if (need_uninit) CoUninitialize();
        return;
      }
    }

    int64_t dur_ms = 0;
    {
      PROPVARIANT var;
      PropVariantInit(&var);
      if (SUCCEEDED(reader->GetPresentationAttribute(
              static_cast<DWORD>(MF_SOURCE_READER_MEDIASOURCE),
              MF_PD_DURATION, &var))) {
        if (var.vt == VT_UI8) {
          dur_ms = static_cast<int64_t>(var.uhVal.QuadPart / 10000ULL);
        }
      }
      PropVariantClear(&var);
    }

    // Pre-decode up to a few initial samples before reporting "ready" so URL/TLS/codec
    // errors fail fast into caller fallback rather than hanging in a buffered-empty state.
    bool ready_announced = false;
    int prebuffer_attempts = 0;

    while (!stop_requested_.load() && session_seq_.load() == seq) {
      int64_t pending_seek = -1;
      {
        std::unique_lock<std::mutex> lk(state_mu_);
        ring_cv_.wait(lk, [&]() {
          return stop_requested_.load() || session_seq_.load() != seq ||
                 seek_target_ms_ >= 0 ||
                 (!eof_reached_ && raw_count_ < kRingCapFrames - 8192);
        });
        if (stop_requested_.load() || session_seq_.load() != seq) break;
        if (seek_target_ms_ >= 0) {
          pending_seek = seek_target_ms_;
          seek_target_ms_ = -1;
          raw_read_pos_ = raw_write_pos_ = raw_count_ = 0;
          eof_reached_ = false;
          consumed_frames_ =
              (pending_seek * static_cast<int64_t>(sample_rate_)) / 1000LL;
          wsola_out_frames_.clear();
          wsola_out_read_ = 0;
          wsola_prev_tail_valid_ = false;
        }
      }

      if (pending_seek >= 0) {
        reader->Flush(static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM));
        PROPVARIANT var;
        PropVariantInit(&var);
        var.vt = VT_I8;
        var.hVal.QuadPart = pending_seek * 10000LL;
        reader->SetCurrentPosition(GUID_NULL, var);
        PropVariantClear(&var);
        continue;
      }

      if (eof_reached_) {
        std::this_thread::sleep_for(std::chrono::milliseconds(15));
        continue;
      }

      ComRef<IMFSample> sample;
      DWORD stream_index = 0;
      DWORD flags = 0;
      LONGLONG ts = 0;
      hr = reader->ReadSample(
          static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM), 0,
          &stream_index, &flags, &ts, sample.Put());

      if (FAILED(hr)) {
        if (!ready_announced) {
          std::lock_guard<std::mutex> lk(state_mu_);
          if (session_seq_.load() == seq) {
            open_state_ = "error";
            is_playing_ = false;
            error_message_ = "Initial MediaFoundation ReadSample failed";
          }
          break;
        }
        std::lock_guard<std::mutex> lk(state_mu_);
        if (session_seq_.load() == seq && raw_count_ == 0) {
          eof_reached_ = true;
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(15));
        continue;
      }

      if (flags & MF_SOURCE_READERF_ENDOFSTREAM) {
        std::lock_guard<std::mutex> lk(state_mu_);
        if (!ready_announced && raw_count_ == 0 && session_seq_.load() == seq) {
          open_state_ = "error";
          is_playing_ = false;
          error_message_ = "Empty audio stream";
          break;
        }
        eof_reached_ = true;
        continue;
      }

      if (!sample) {
        if (!ready_announced && ++prebuffer_attempts > 16) {
          std::lock_guard<std::mutex> lk(state_mu_);
          if (session_seq_.load() == seq) {
            open_state_ = "ready";
            duration_ms_ = dur_ms;
            ready_announced = true;
          }
          ring_cv_.notify_all();
        }
        continue;
      }

      ComRef<IMFMediaBuffer> buffer;
      hr = sample->ConvertToContiguousBuffer(buffer.Put());
      if (FAILED(hr) || !buffer) continue;

      BYTE* audio_bytes = nullptr;
      DWORD byte_len = 0;
      hr = buffer->Lock(&audio_bytes, nullptr, &byte_len);
      if (SUCCEEDED(hr) && audio_bytes != nullptr && byte_len >= 8) {
        const size_t frames = static_cast<size_t>(byte_len) / 8U;
        const float* floats = reinterpret_cast<const float*>(audio_bytes);

        size_t offset = 0;
        while (offset < frames && !stop_requested_.load() &&
               session_seq_.load() == seq) {
          std::unique_lock<std::mutex> lk(state_mu_);
          if (seek_target_ms_ >= 0) break;
          const size_t space = kRingCapFrames - raw_count_;
          if (space == 0) {
            ring_cv_.wait_for(lk, std::chrono::milliseconds(15));
            continue;
          }
          const size_t to_copy = (std::min)(space, frames - offset);
          for (size_t i = 0; i < to_copy; ++i) {
            const size_t w = raw_write_pos_ * 2U;
            const size_t s = (offset + i) * 2U;
            raw_ring_[w] = floats[s];
            raw_ring_[w + 1] = floats[s + 1];
            raw_write_pos_ = (raw_write_pos_ + 1) % kRingCapFrames;
          }
          raw_count_ += to_copy;
          offset += to_copy;
          if (!ready_announced) {
            duration_ms_ = dur_ms;
            open_state_ = "ready";
            ready_announced = true;
          }
          ring_cv_.notify_all();
        }
        buffer->Unlock();
      }
    }

    if (need_uninit) CoUninitialize();
  }

  // Pull stereo frames from raw_ring_ with WSOLA time-scaling (1:1 at ~1.0x speed).
  size_t PullTimeStretchedFramesLocked(size_t needed_frames, double speed,
                                       std::vector<float>& out_stereo) {
    out_stereo.clear();
    out_stereo.reserve(needed_frames * 2U);

    if (std::abs(speed - 1.0) < 0.015) {
      wsola_out_frames_.clear();
      wsola_out_read_ = 0;
      wsola_prev_tail_valid_ = false;
      const size_t avail = (std::min)(needed_frames, raw_count_);
      for (size_t i = 0; i < avail; ++i) {
        const size_t r = raw_read_pos_ * 2U;
        out_stereo.push_back(raw_ring_[r]);
        out_stereo.push_back(raw_ring_[r + 1]);
        raw_read_pos_ = (raw_read_pos_ + 1) % kRingCapFrames;
      }
      raw_count_ -= avail;
      consumed_frames_ += static_cast<int64_t>(avail);
      ring_cv_.notify_all();
      return avail;
    }

    // WSOLA synthesis loop (512-sample hop, 1024-sample Hann window)
    constexpr size_t kSynHop = 512;
    constexpr size_t kWinLen = 1024;
    const size_t ana_hop = static_cast<size_t>(
        std::clamp(std::round(static_cast<double>(kSynHop) * speed), 128.0, 2048.0));

    while (out_stereo.size() / 2U < needed_frames) {
      if (wsola_out_read_ < wsola_out_frames_.size() / 2U) {
        const size_t rem = wsola_out_frames_.size() / 2U - wsola_out_read_;
        const size_t take = (std::min)(rem, needed_frames - out_stereo.size() / 2U);
        const size_t start = wsola_out_read_ * 2U;
        out_stereo.insert(out_stereo.end(),
                          wsola_out_frames_.begin() + static_cast<std::ptrdiff_t>(start),
                          wsola_out_frames_.begin() + static_cast<std::ptrdiff_t>(start + take * 2U));
        wsola_out_read_ += take;
        continue;
      }

      if (raw_count_ < kWinLen + ana_hop) {
        if (!eof_reached_ || raw_count_ == 0) break;
        // Flush remaining short tail linearly at EOF
        const size_t avail = (std::min)(needed_frames - out_stereo.size() / 2U, raw_count_);
        for (size_t i = 0; i < avail; ++i) {
          const size_t r = raw_read_pos_ * 2U;
          out_stereo.push_back(raw_ring_[r]);
          out_stereo.push_back(raw_ring_[r + 1]);
          raw_read_pos_ = (raw_read_pos_ + 1) % kRingCapFrames;
        }
        raw_count_ -= avail;
        consumed_frames_ += static_cast<int64_t>(avail);
        ring_cv_.notify_all();
        break;
      }

      // Compute normalized cross-correlation offset (±64 samples) for crisp transient alignment
      constexpr int kSearchMax = 64;
      size_t best_shift = 0;
      if (wsola_prev_tail_valid_ && raw_count_ >= kWinLen + ana_hop + kSearchMax) {
        double best_score = -1e12;
        for (int off = -kSearchMax; off <= kSearchMax; off += 4) {
          const size_t base = static_cast<size_t>((std::max)(0, off));
          double corr = 0.0;
          for (size_t k = 0; k < kSynHop; k += 4) {
            const size_t r = ((raw_read_pos_ + base + k) % kRingCapFrames) * 2U;
            const size_t t = k * 2U;
            corr += static_cast<double>(raw_ring_[r]) * wsola_prev_tail_[t] +
                    static_cast<double>(raw_ring_[r + 1]) * wsola_prev_tail_[t + 1];
          }
          if (corr > best_score) {
            best_score = corr;
            best_shift = base;
          }
        }
      }

      wsola_out_frames_.resize(kSynHop * 2U);
      wsola_out_read_ = 0;

      for (size_t k = 0; k < kSynHop; ++k) {
        const double w = 0.5 - 0.5 * std::cos(2.0 * kPi * k / static_cast<double>(kWinLen));
        const double w_tail = 1.0 - w;
        const size_t r = ((raw_read_pos_ + best_shift + k) % kRingCapFrames) * 2U;
        const float in_l = raw_ring_[r];
        const float in_r = raw_ring_[r + 1];
        if (wsola_prev_tail_valid_) {
          wsola_out_frames_[k * 2U] =
              static_cast<float>(w * in_l + w_tail * wsola_prev_tail_[k * 2U]);
          wsola_out_frames_[k * 2U + 1] =
              static_cast<float>(w * in_r + w_tail * wsola_prev_tail_[k * 2U + 1]);
        } else {
          wsola_out_frames_[k * 2U] = in_l;
          wsola_out_frames_[k * 2U + 1] = in_r;
        }
      }

      wsola_prev_tail_.resize(kSynHop * 2U);
      for (size_t k = 0; k < kSynHop; ++k) {
        const size_t r =
            ((raw_read_pos_ + best_shift + kSynHop + k) % kRingCapFrames) * 2U;
        wsola_prev_tail_[k * 2U] = raw_ring_[r];
        wsola_prev_tail_[k * 2U + 1] = raw_ring_[r + 1];
      }
      wsola_prev_tail_valid_ = true;

      const size_t advance = (std::min)(raw_count_, ana_hop);
      raw_read_pos_ = (raw_read_pos_ + advance) % kRingCapFrames;
      raw_count_ -= advance;
      consumed_frames_ += static_cast<int64_t>(advance);
      ring_cv_.notify_all();
    }

    return out_stereo.size() / 2U;
  }

  void RenderLoop(uint64_t seq) {
    HRESULT co = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    const bool need_uninit = SUCCEEDED(co);

    SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_TIME_CRITICAL);

    ComRef<IMMDeviceEnumerator> enumerator;
    ComRef<IMMDevice> device;
    ComRef<IAudioClient> audio_client;
    ComRef<IAudioRenderClient> render_client;
    UINT32 buffer_frames = 0;

    auto init_wasapi = [&]() -> bool {
      render_client.Reset();
      audio_client.Reset();
      device.Reset();
      enumerator.Reset();
      if (FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                                  __uuidof(IMMDeviceEnumerator),
                                  reinterpret_cast<void**>(enumerator.Put())))) {
        return false;
      }
      if (FAILED(enumerator->GetDefaultAudioEndpoint(eRender, eConsole, device.Put()))) {
        return false;
      }
      if (FAILED(device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr,
                                  reinterpret_cast<void**>(audio_client.Put())))) {
        return false;
      }

      WAVEFORMATEX wf{};
      wf.wFormatTag = WAVE_FORMAT_IEEE_FLOAT;
      wf.nChannels = 2;
      wf.nSamplesPerSec = sample_rate_;
      wf.wBitsPerSample = 32;
      wf.nBlockAlign = 8;
      wf.nAvgBytesPerSec = sample_rate_ * 8U;
      wf.cbSize = 0;

      constexpr DWORD kFlags =
          AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM | AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY;
      // 45ms shared mode buffer
      if (FAILED(audio_client->Initialize(AUDCLNT_SHAREMODE_SHARED, kFlags, 450000, 0,
                                          &wf, nullptr))) {
        return false;
      }
      if (FAILED(audio_client->GetBufferSize(&buffer_frames))) return false;
      if (FAILED(audio_client->GetService(
              __uuidof(IAudioRenderClient),
              reinterpret_cast<void**>(render_client.Put())))) {
        return false;
      }
      return SUCCEEDED(audio_client->Start());
    };

    if (!init_wasapi()) {
      std::lock_guard<std::mutex> lk(state_mu_);
      if (session_seq_.load() == seq) {
        open_state_ = "error";
        is_playing_ = false;
        error_message_ = "WASAPI audio output initialization failed";
      }
      if (need_uninit) CoUninitialize();
      return;
    }

    std::vector<float> block_stereo;
    float smoothed_wet = 0.0f;
    const float sr_f = static_cast<float>(sample_rate_);
    const float lp_alpha = 1.0f - std::exp(-2.0f * static_cast<float>(kPi) * 160.0f / sr_f);

    while (!stop_requested_.load() && session_seq_.load() == seq) {
      UINT32 padding = 0;
      HRESULT hr = audio_client->GetCurrentPadding(&padding);
      if (hr == AUDCLNT_E_DEVICE_INVALIDATED) {
        if (!init_wasapi()) {
          std::this_thread::sleep_for(std::chrono::milliseconds(50));
          continue;
        }
        audio_client->GetCurrentPadding(&padding);
      } else if (FAILED(hr)) {
        std::this_thread::sleep_for(std::chrono::milliseconds(10));
        continue;
      }

      const UINT32 avail = buffer_frames > padding ? buffer_frames - padding : 0;
      if (avail < 128) {
        std::this_thread::sleep_for(std::chrono::milliseconds(5));
        continue;
      }

      DspConfig cfg;
      {
        std::lock_guard<std::mutex> lk(dsp_mu_);
        if (dsp_dirty_.load()) {
          RebuildFilterBankLocked(sample_rate_);
        }
        cfg = dsp_cfg_;
      }

      bool playing_now = false;
      bool finished_now = false;
      size_t pulled = 0;
      const size_t wanted = avail < 1024U ? static_cast<size_t>(avail) : size_t{1024};
      const double eff_slow_factor =
          cfg.is_slowed_reverb ? (1.0 - cfg.slowed_intensity * 0.22) : 1.0;
      const double eff_speed =
          cfg.enabled ? std::clamp(cfg.speed * eff_slow_factor, 0.4, 2.2) : 1.0;

      {
        std::lock_guard<std::mutex> lk(state_mu_);
        if (open_state_ == "error") break;
        playing_now = is_playing_ && open_state_ == "ready" && !is_completed_;
        if (playing_now) {
          pulled = PullTimeStretchedFramesLocked(wanted, eff_speed, block_stereo);
          if (pulled > 0) {
            position_ms_ = (consumed_frames_ * 1000LL) /
                           (std::max)(int64_t{1}, static_cast<int64_t>(sample_rate_));
          } else if (eof_reached_ && raw_count_ == 0) {
            is_completed_ = true;
            is_playing_ = false;
            finished_now = true;
          }
        }
      }

      if (finished_now || !playing_now || pulled == 0) {
        BYTE* out_ptr = nullptr;
        if (SUCCEEDED(render_client->GetBuffer(avail, &out_ptr)) && out_ptr) {
          std::memset(out_ptr, 0, static_cast<size_t>(avail) * 8U);
          render_client->ReleaseBuffer(avail, AUDCLNT_BUFFERFLAGS_SILENT);
        }
        if (!playing_now || finished_now) {
          std::lock_guard<std::mutex> lk(state_mu_);
          input_db_ = -60.0;
          left_db_ = -60.0;
          right_db_ = -60.0;
          left_peak_db_ = -60.0;
          right_peak_db_ = -60.0;
          fft_bins_.fill(0.0);
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(8));
        continue;
      }

      BYTE* out_bytes = nullptr;
      const UINT32 render_frames = static_cast<UINT32>(pulled);
      if (FAILED(render_client->GetBuffer(render_frames, &out_bytes)) || !out_bytes) {
        std::this_thread::sleep_for(std::chrono::milliseconds(5));
        continue;
      }

      float* out = reinterpret_cast<float*>(out_bytes);
      const float pre_lin =
          cfg.enabled ? std::pow(10.0f, static_cast<float>(cfg.preamp_db) / 20.0f) : 1.0f;
      const float master_lin =
          cfg.enabled ? std::pow(10.0f, static_cast<float>(cfg.master_gain_db) / 20.0f)
                      : 1.0f;
      const float vol = std::clamp(static_cast<float>(cfg.output_volume), 0.0f, 1.0f);
      const float side_scale =
          cfg.enabled ? (1.0f + static_cast<float>(cfg.virtualizer) * 0.72f) : 1.0f;
      const bool karaoke_on = cfg.enabled && cfg.is_karaoke;
      const float vocal_atten =
          std::clamp(static_cast<float>(cfg.vocal_attenuation), 0.0f, 1.0f);
      const bool reverb_on = cfg.enabled && (cfg.is_reverb || cfg.is_slowed_reverb);
      const float wet_target = reverb_on
          ? std::clamp(static_cast<float>(
                           cfg.is_slowed_reverb
                               ? (std::max)(cfg.reverb_mix,
                                            0.35 + cfg.slowed_intensity * 0.25)
                               : cfg.reverb_mix),
                       0.0f, 1.0f)
          : 0.0f;
      const double eff_pitch =
          cfg.enabled
              ? (cfg.pitch_semitones +
                 (cfg.is_slowed_reverb && std::abs(cfg.pitch_semitones) < 0.1
                      ? (-2.0 * cfg.slowed_intensity)
                      : 0.0))
              : 0.0;

      double sum_in_sq = 0.0;
      double sum_out_l_sq = 0.0;
      double sum_out_r_sq = 0.0;
      float peak_l = 0.0f;
      float peak_r = 0.0f;

      for (size_t i = 0; i < pulled; ++i) {
        float l = block_stereo[i * 2U];
        float r = block_stereo[i * 2U + 1U];

        sum_in_sq += 0.5 * (static_cast<double>(l) * l + static_cast<double>(r) * r);
        const float raw_l = l;
        const float raw_r = r;

        pitch_shifter_.Process(l, r, eff_pitch, cfg.enabled);

        if (cfg.enabled) {
          l *= pre_lin;
          r *= pre_lin;

          sub_bass_filter_.Process(l, r);
          treble_air_filter_.Process(l, r);
          for (int b = 0; b < kNumEqBands; ++b) {
            eq_filters_[static_cast<size_t>(b)].Process(l, r);
          }

          // M-S Matrix: Karaoke 160 Hz+ Vocal Cut + Spatial Width
          float mid = 0.5f * (l + r);
          float side = 0.5f * (l - r);
          if (karaoke_on) {
            mid_sub_lp_ += lp_alpha * (mid - mid_sub_lp_);
            const float mid_voice = mid - mid_sub_lp_;
            mid = mid_sub_lp_ + mid_voice * (1.0f - vocal_atten * 0.96f);
          } else {
            mid_sub_lp_ += lp_alpha * (mid - mid_sub_lp_);
          }
          side *= side_scale;
          l = mid + side;
          r = mid - side;

          // Stereo Freeverb Spatial Reverb (smoothly blended to avoid zipper clicks)
          smoothed_wet += 0.0025f * (wet_target - smoothed_wet);
          if (smoothed_wet > 0.0005f || wet_target > 0.0005f) {
            float wl = 0.0f;
            float wr = 0.0f;
            freeverb_.ProcessSample(
                l, r, static_cast<float>(cfg.reverb_decay),
                static_cast<float>(cfg.reverb_room_size), wl, wr);
            const float dry = (std::max)(0.35f, 1.0f - smoothed_wet * 0.45f);
            l = l * dry + wl * (smoothed_wet * 1.45f);
            r = r * dry + wr * (smoothed_wet * 1.45f);
          }

          l *= master_lin;
          r *= master_lin;
        } else {
          smoothed_wet = 0.0f;
          l = raw_l;
          r = raw_r;
        }

        // Pre-volume studio console metering & soft safety limiter
        const float al = std::abs(l);
        const float ar = std::abs(r);
        peak_l = (std::max)(peak_l, al);
        peak_r = (std::max)(peak_r, ar);
        sum_out_l_sq += static_cast<double>(l) * l;
        sum_out_r_sq += static_cast<double>(r) * r;

        fft_ring_[fft_write_] = 0.5f * (l + r);
        fft_write_ = (fft_write_ + 1U) % static_cast<size_t>(kFftSize);

        out[i * 2U] = SoftLimit(l * vol);
        out[i * 2U + 1U] = SoftLimit(r * vol);
      }

      render_client->ReleaseBuffer(render_frames, 0);

      std::array<double, kNumFftBins> next_bins;
      {
        std::lock_guard<std::mutex> lk(state_mu_);
        next_bins = fft_bins_;
      }
      ComputeSpectrum32(fft_ring_, fft_write_, sample_rate_, next_bins);

      {
        std::lock_guard<std::mutex> lk(state_mu_);
        if (session_seq_.load() == seq) {
          input_db_ = static_cast<double>(RmsToDb(sum_in_sq, pulled));
          left_db_ = static_cast<double>(RmsToDb(sum_out_l_sq, pulled));
          right_db_ = static_cast<double>(RmsToDb(sum_out_r_sq, pulled));
          left_peak_db_ = static_cast<double>(PeakToDb(peak_l));
          right_peak_db_ = static_cast<double>(PeakToDb(peak_r));
          fft_bins_ = next_bins;
        }
      }
    }

    audio_client->Stop();
    if (need_uninit) CoUninitialize();
  }

  std::mutex state_mu_;
  std::condition_variable ring_cv_;
  std::thread decode_thread_;
  std::thread render_thread_;
  std::atomic<bool> stop_requested_{false};
  std::atomic<uint64_t> session_seq_{0};

  uint32_t sample_rate_ = 48000;
  std::string current_uri_;
  std::string open_state_ = "idle";
  std::string error_message_;
  bool is_playing_ = false;
  bool is_completed_ = false;
  bool eof_reached_ = false;
  int64_t duration_ms_ = 0;
  int64_t position_ms_ = 0;
  int64_t seek_target_ms_ = -1;
  int64_t consumed_frames_ = 0;

  std::array<float, kRingCapFrames * 2U> raw_ring_{};
  size_t raw_read_pos_ = 0;
  size_t raw_write_pos_ = 0;
  size_t raw_count_ = 0;

  std::vector<float> wsola_out_frames_;
  size_t wsola_out_read_ = 0;
  std::vector<float> wsola_prev_tail_;
  bool wsola_prev_tail_valid_ = false;

  std::mutex dsp_mu_;
  std::atomic<bool> dsp_dirty_{true};
  DspConfig dsp_cfg_;
  StereoBiquad sub_bass_filter_;
  StereoBiquad treble_air_filter_;
  std::array<StereoBiquad, kNumEqBands> eq_filters_{};
  StereoFreeverb freeverb_;
  StereoPitchShifter pitch_shifter_;
  float mid_sub_lp_ = 0.0f;

  std::array<float, kFftSize> fft_ring_{};
  size_t fft_write_ = 0;
  std::array<double, kNumFftBins> fft_bins_{};
  double input_db_ = -60.0;
  double left_db_ = -60.0;
  double right_db_ = -60.0;
  double left_peak_db_ = -60.0;
  double right_peak_db_ = -60.0;
};

std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> g_channel;
std::unique_ptr<WindowsAudioDspEngine> g_engine;

double ReadDouble(const flutter::EncodableMap* m, const char* key, double fallback) {
  if (!m) return fallback;
  const auto it = m->find(flutter::EncodableValue(key));
  if (it == m->end()) return fallback;
  if (const auto* d = std::get_if<double>(&it->second)) return *d;
  if (const auto* i32 = std::get_if<int32_t>(&it->second)) return static_cast<double>(*i32);
  if (const auto* i64 = std::get_if<int64_t>(&it->second)) return static_cast<double>(*i64);
  return fallback;
}

bool ReadBool(const flutter::EncodableMap* m, const char* key, bool fallback) {
  if (!m) return fallback;
  const auto it = m->find(flutter::EncodableValue(key));
  if (it == m->end()) return fallback;
  if (const auto* b = std::get_if<bool>(&it->second)) return *b;
  return fallback;
}

int64_t ReadInt64(const flutter::EncodableMap* m, const char* key, int64_t fallback) {
  if (!m) return fallback;
  const auto it = m->find(flutter::EncodableValue(key));
  if (it == m->end()) return fallback;
  if (const auto* i64 = std::get_if<int64_t>(&it->second)) return *i64;
  if (const auto* i32 = std::get_if<int32_t>(&it->second)) return static_cast<int64_t>(*i32);
  if (const auto* d = std::get_if<double>(&it->second)) return static_cast<int64_t>(*d);
  return fallback;
}

std::string ReadString(const flutter::EncodableMap* m, const char* key) {
  if (!m) return "";
  const auto it = m->find(flutter::EncodableValue(key));
  if (it == m->end()) return "";
  if (const auto* s = std::get_if<std::string>(&it->second)) return *s;
  return "";
}

}  // namespace

void RegisterChannel(flutter::BinaryMessenger* messenger) {
  if (!messenger) return;
  if (!g_engine) {
    g_engine = std::make_unique<WindowsAudioDspEngine>();
  }

  g_channel = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "app.muxis/windows_dsp",
      &flutter::StandardMethodCodec::GetInstance());

  g_channel->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        if (!g_engine) {
          result->Error("UNAVAILABLE", "Windows DSP engine not initialized");
          return;
        }

        const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
        const std::string& method = call.method_name();

        if (method == "openAndPlay") {
          const std::string uri = ReadString(args, "uri");
          if (uri.empty()) {
            result->Error("INVALID_ARGS", "Missing uri");
            return;
          }
          g_engine->OpenAndPlay(uri);
          result->Success(flutter::EncodableValue(true));
        } else if (method == "play") {
          g_engine->Play();
          result->Success(flutter::EncodableValue(true));
        } else if (method == "pause") {
          g_engine->Pause();
          result->Success(flutter::EncodableValue(true));
        } else if (method == "stop") {
          g_engine->Stop();
          result->Success(flutter::EncodableValue(true));
        } else if (method == "seek") {
          const int64_t ms = ReadInt64(args, "positionMs", 0);
          g_engine->Seek(ms);
          result->Success(flutter::EncodableValue(true));
        } else if (method == "updateDsp") {
          DspConfig cfg;
          cfg.enabled = ReadBool(args, "enabled", true);
          cfg.preamp_db = ReadDouble(args, "preampDb", 0.0);
          cfg.master_gain_db = ReadDouble(args, "masterGainDb", 0.0);
          cfg.bass_boost = ReadDouble(args, "bassBoost", 0.35);
          cfg.treble_boost = ReadDouble(args, "trebleBoost", 0.25);
          cfg.virtualizer = ReadDouble(args, "virtualizer", 0.30);
          cfg.speed = ReadDouble(args, "speed", 1.0);
          cfg.pitch_semitones = ReadDouble(args, "pitchSemitones", 0.0);
          cfg.is_slowed_reverb = ReadBool(args, "isSlowedAndReverb", false);
          cfg.slowed_intensity = ReadDouble(args, "slowedIntensity", 0.65);
          cfg.is_reverb = ReadBool(args, "isReverbEnabled", false);
          cfg.reverb_decay = ReadDouble(args, "reverbDecay", 2.5);
          cfg.reverb_mix = ReadDouble(args, "reverbMix", 0.35);
          cfg.reverb_room_size = ReadDouble(args, "reverbRoomSize", 0.62);
          cfg.is_karaoke = ReadBool(args, "isKaraokeEnabled", false);
          cfg.vocal_attenuation = ReadDouble(args, "vocalAttenuation", 0.85);
          cfg.output_volume = ReadDouble(args, "volume", 1.0);
          if (args) {
            const auto bit = args->find(flutter::EncodableValue("bands"));
            if (bit != args->end()) {
              if (const auto* lst = std::get_if<flutter::EncodableList>(&bit->second)) {
                for (size_t i = 0; i < (std::min)(lst->size(), static_cast<size_t>(kNumEqBands)); ++i) {
                  const auto& item = (*lst)[i];
                  if (const auto* d = std::get_if<double>(&item)) {
                    cfg.bands[i] = *d;
                  } else if (const auto* iv = std::get_if<int32_t>(&item)) {
                    cfg.bands[i] = static_cast<double>(*iv);
                  }
                }
              }
            }
          }
          g_engine->UpdateDsp(cfg);
          result->Success(flutter::EncodableValue(true));
        } else if (method == "pollState") {
          result->Success(flutter::EncodableValue(g_engine->PollState()));
        } else {
          result->NotImplemented();
        }
      });
}

void Shutdown() {
  if (g_engine) {
    g_engine->Shutdown();
    g_engine.reset();
  }
  g_channel.reset();
}

}  // namespace muxis_dsp
"""


def configure_cmake(cmake_path: Path) -> None:
    text = cmake_path.read_text(encoding="utf-8")
    updated = text

    if "muxis_windows_dsp.cpp" not in updated:
        updated = re.sub(
            r'("flutter_window\.cpp")',
            r'\1\n  "muxis_windows_dsp.cpp"\n  "muxis_windows_dsp.h"',
            updated,
            count=1,
        )

    if "mfreadwrite.lib" not in updated:
        anchor = "target_link_libraries(${BINARY_NAME} PRIVATE flutter flutter_wrapper_app)"
        if anchor in updated:
            updated = updated.replace(
                anchor,
                (
                    f"{anchor}\n"
                    'target_link_libraries(${BINARY_NAME} PRIVATE "mfplat.lib" "mfreadwrite.lib" "mfuuid.lib" "propsys.lib" "ole32.lib")'
                ),
                1,
            )
        else:
            updated += (
                '\ntarget_link_libraries(${BINARY_NAME} PRIVATE "mfplat.lib" "mfreadwrite.lib" "mfuuid.lib" "propsys.lib" "ole32.lib")\n'
            )

    if updated != text:
        cmake_path.write_text(updated, encoding="utf-8")


def configure_flutter_window(fw_path: Path) -> None:
    text = fw_path.read_text(encoding="utf-8")
    updated = text

    if '#include "muxis_windows_dsp.h"' not in updated:
        if '#include "flutter/generated_plugin_registrant.h"' in updated:
            updated = updated.replace(
                '#include "flutter/generated_plugin_registrant.h"',
                '#include "flutter/generated_plugin_registrant.h"\n#include "muxis_windows_dsp.h"',
                1,
            )
        else:
            updated = '#include "muxis_windows_dsp.h"\n' + updated

    if "muxis_dsp::RegisterChannel(" not in updated:
        updated = re.sub(
            r"(RegisterPlugins\(flutter_controller_->engine\(\)\);)",
            r"\1\n  muxis_dsp::RegisterChannel(flutter_controller_->engine()->messenger());",
            updated,
            count=1,
        )

    if "muxis_dsp::Shutdown();" not in updated:
        updated = re.sub(
            r"(void FlutterWindow::OnDestroy\(\)\s*\{)",
            r"\1\n  muxis_dsp::Shutdown();",
            updated,
            count=1,
        )

    if updated != text:
        fw_path.write_text(updated, encoding="utf-8")


def main() -> None:
    runner_dir = Path.cwd() / "windows" / "runner"
    if not runner_dir.exists():
        print("No windows/runner directory found; skipping Windows DSP configuration.")
        return

    (runner_dir / "muxis_windows_dsp.h").write_text(
        MUXIS_WINDOWS_DSP_H, encoding="utf-8"
    )
    (runner_dir / "muxis_windows_dsp.cpp").write_text(
        MUXIS_WINDOWS_DSP_CPP, encoding="utf-8"
    )

    cmake = runner_dir / "CMakeLists.txt"
    if cmake.exists():
        configure_cmake(cmake)
    else:
        print("Warning: windows/runner/CMakeLists.txt not found.")

    fw = runner_dir / "flutter_window.cpp"
    if fw.exists():
        configure_flutter_window(fw)
    else:
        print("Warning: windows/runner/flutter_window.cpp not found.")

    print("Configured native Windows WASAPI + MediaFoundation PCM DSP engine.")


if __name__ == "__main__":
    main()
