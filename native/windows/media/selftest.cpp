#include "inkbeat_media.h"

#include <windows.h>

#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <string>
#include <vector>

namespace {

constexpr double kPi = 3.14159265358979323846;

std::string ToUtf8(const wchar_t* w) {
  int n = WideCharToMultiByte(CP_UTF8, 0, w, -1, nullptr, 0, nullptr, nullptr);
  std::string out(static_cast<size_t>(n > 0 ? n : 1), '\0');
  if (n > 0) WideCharToMultiByte(CP_UTF8, 0, w, -1, &out[0], n, nullptr, nullptr);
  out.resize(n > 0 ? static_cast<size_t>(n - 1) : 0);
  return out;
}

int64_t FrameStart100ns(int64_t n, int32_t num, int32_t den) {
  if (n <= 0) return 0;
  return (n * den * 10000000 + num - 1) / num;
}

int64_t RoundDiv(int64_t a, int64_t b) { return (a * 2 + b) / (b * 2); }

int Encode(const std::string& out, int seconds, int w, int h, int hw) {
  const int32_t num = 30, den = 1, rate = 48000, ch = 2;
  const int64_t frames = static_cast<int64_t>(seconds) * num / den;
  void* enc = ib_encoder_open(out.c_str(), w, h, num, den, w * h >= 1920 * 1080 ? 8000 : 5000, rate, ch, 192, hw);
  if (enc == nullptr) {
    std::printf("{\"ok\":false,\"stage\":\"open\",\"error\":\"%s\"}\n", ib_last_error());
    return 2;
  }
  const int64_t total_samples = static_cast<int64_t>(seconds) * rate;
  std::vector<int16_t> audio(static_cast<size_t>(total_samples) * ch, 0);
  const int click = rate * 15 / 1000;
  for (int s = 1; s < seconds; ++s) {
    const int64_t start = static_cast<int64_t>(s) * rate;
    for (int i = 0; i < click && start + i < total_samples; ++i) {
      const double env = std::pow(std::sin(kPi * i / click), 0.25);
      const double v = 0.8 * env * std::sin(2.0 * kPi * 1000.0 * i / rate);
      const int16_t q = static_cast<int16_t>(std::lround(v * 32767.0));
      audio[static_cast<size_t>(start + i) * ch] = q;
      audio[static_cast<size_t>(start + i) * ch + 1] = q;
    }
  }
  std::vector<uint8_t> rgba(static_cast<size_t>(w) * h * 4);
  const auto t0 = std::chrono::steady_clock::now();
  for (int64_t n = 0; n < frames; ++n) {
    const bool flash = n >= num && (n % num) < 3;
    const uint8_t r = flash ? 255 : 40, g = flash ? 255 : 44, b = flash ? 255 : 52;
    for (size_t i = 0; i < rgba.size(); i += 4) {
      rgba[i] = r;
      rgba[i + 1] = g;
      rgba[i + 2] = b;
      rgba[i + 3] = 255;
    }
    const int bar = static_cast<int>((n * w) / frames);
    for (int y = h - 24; y < h; ++y) {
      for (int x = 0; x < bar; ++x) {
        uint8_t* p = &rgba[(static_cast<size_t>(y) * w + x) * 4];
        p[0] = 154; p[1] = 184; p[2] = 255;
      }
    }
    const int64_t pts = FrameStart100ns(n, num, den);
    const int64_t next = FrameStart100ns(n + 1, num, den);
    const int64_t s0 = RoundDiv(pts * rate, 10000000);
    const int64_t s1 = n + 1 == frames ? total_samples : RoundDiv(next * rate, 10000000);
    if (s1 > s0) {
      const int64_t apts = RoundDiv(s0 * 10000000, rate);
      if (ib_encoder_audio(enc, &audio[static_cast<size_t>(s0) * ch], static_cast<int32_t>(s1 - s0), apts) != 0) {
        std::printf("{\"ok\":false,\"stage\":\"audio\",\"frame\":%lld,\"error\":\"%s\"}\n", static_cast<long long>(n), ib_last_error());
        ib_encoder_abort(enc);
        return 3;
      }
    }
    if (ib_encoder_video(enc, rgba.data(), w * 4, pts, next - pts) != 0) {
      std::printf("{\"ok\":false,\"stage\":\"video\",\"frame\":%lld,\"error\":\"%s\"}\n", static_cast<long long>(n), ib_last_error());
      ib_encoder_abort(enc);
      return 3;
    }
  }
  const int hardware = ib_encoder_is_hardware(enc);
  if (ib_encoder_finish(enc) != 0) {
    std::printf("{\"ok\":false,\"stage\":\"finish\",\"error\":\"%s\"}\n", ib_last_error());
    return 4;
  }
  const double secs = std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count();
  std::printf("{\"ok\":true,\"frames\":%lld,\"seconds\":%.3f,\"realtime\":%.3f,\"hardwareRequested\":%d}\n",
              static_cast<long long>(frames), secs, seconds / (secs > 0 ? secs : 1), hardware);
  return 0;
}

int Decode(const std::string& in) {
  ib_audio_info info{};
  void* d = ib_audio_open(in.c_str(), &info);
  if (d == nullptr) {
    std::printf("{\"ok\":false,\"error\":\"%s\"}\n", ib_last_error());
    return 2;
  }
  std::vector<float> buf(static_cast<size_t>(4096) * info.channels);
  std::vector<float> mono;
  int64_t frames = 0;
  float peak = 0.0f;
  for (;;) {
    const int32_t got = ib_audio_read(d, buf.data(), 4096);
    if (got < 0) {
      std::printf("{\"ok\":false,\"error\":\"%s\"}\n", ib_last_error());
      ib_audio_close(d);
      return 3;
    }
    if (got == 0) break;
    for (int32_t i = 0; i < got; ++i) {
      float s = 0.0f;
      for (int c = 0; c < info.channels; ++c) s += buf[static_cast<size_t>(i) * info.channels + c];
      s /= static_cast<float>(info.channels);
      mono.push_back(s);
      if (std::fabs(s) > peak) peak = std::fabs(s);
    }
    frames += got;
  }
  std::vector<double> onsets;
  const float thr = peak * 0.3f;
  const int64_t gap = info.sample_rate / 4;
  int64_t last = -gap;
  for (int64_t i = 0; i < static_cast<int64_t>(mono.size()) && onsets.size() < 5; ++i) {
    if (std::fabs(mono[static_cast<size_t>(i)]) > thr) {
      if (i - last >= gap) onsets.push_back(1000.0 * i / info.sample_rate);
      last = i;
    }
  }
  int64_t seek_frames = -1;
  if (info.duration_us > 3000000) {
    if (ib_audio_seek(d, 2000000) == 0) {
      int32_t got = ib_audio_read(d, buf.data(), 4096);
      seek_frames = got;
      int64_t pos = 0;
      double seek_onset = -1;
      while (got > 0 && seek_onset < 0) {
        for (int32_t i = 0; i < got; ++i) {
          float s = 0.0f;
          for (int c = 0; c < info.channels; ++c) s += buf[static_cast<size_t>(i) * info.channels + c];
          if (std::fabs(s / info.channels) > thr) {
            seek_onset = 2000.0 + 1000.0 * (pos + i) / info.sample_rate;
            break;
          }
        }
        pos += got;
        if (seek_onset < 0) got = ib_audio_read(d, buf.data(), 4096);
      }
      std::printf("{\"seekOnsetMs\":%.3f}\n", seek_onset);
    }
  }
  ib_audio_close(d);
  std::printf("{\"ok\":true,\"sampleRate\":%d,\"channels\":%d,\"compressed\":%d,\"durationUs\":%lld,\"frames\":%lld,\"peak\":%.4f,\"onsetsMs\":[",
              info.sample_rate, info.channels, info.compressed, static_cast<long long>(info.duration_us), static_cast<long long>(frames), peak);
  for (size_t i = 0; i < onsets.size(); ++i) std::printf("%s%.3f", i ? "," : "", onsets[i]);
  std::printf("],\"seekProbeFrames\":%lld}\n", static_cast<long long>(seek_frames));
  return 0;
}

}

int wmain(int argc, wchar_t** argv) {
  SetConsoleOutputCP(CP_UTF8);
  if (argc >= 7 && std::wstring(argv[1]) == L"encode") {
    return Encode(ToUtf8(argv[2]), _wtoi(argv[3]), _wtoi(argv[4]), _wtoi(argv[5]), _wtoi(argv[6]));
  }
  if (argc >= 3 && std::wstring(argv[1]) == L"decode") {
    return Decode(ToUtf8(argv[2]));
  }
  if (argc >= 3 && std::wstring(argv[1]) == L"freespace") {
    const long long bytes = static_cast<long long>(ib_free_space(ToUtf8(argv[2]).c_str()));
    if (bytes < 0) {
      std::printf("{\"ok\":false,\"error\":\"%s\"}\n", ib_last_error());
      return 2;
    }
    std::printf("{\"ok\":true,\"version\":%d,\"bytes\":%lld}\n", ib_version(), bytes);
    return 0;
  }
  if (argc >= 2 && std::wstring(argv[1]) == L"player") {
    std::vector<int16_t> silence(static_cast<size_t>(48000) * 2 * 2, 0);
    void* p = ib_player_open(silence.data(), 96000, 48000, 2);
    if (p == nullptr) {
      std::printf("{\"ok\":false,\"error\":\"%s\"}\n", ib_last_error());
      return 2;
    }
    if (ib_player_play(p, 24000) != 0) {
      std::printf("{\"ok\":false,\"error\":\"%s\"}\n", ib_last_error());
      ib_player_close(p);
      return 3;
    }
    Sleep(500);
    const long long mid = static_cast<long long>(ib_player_position(p));
    const int playing = ib_player_is_playing(p);
    Sleep(1300);
    const long long end = static_cast<long long>(ib_player_position(p));
    const int done = ib_player_is_playing(p) == 0;
    ib_player_stop(p);
    ib_player_close(p);
    std::printf("{\"ok\":true,\"positionAfter500ms\":%lld,\"playingAt500ms\":%d,\"positionAtEnd\":%lld,\"finished\":%d}\n", mid, playing, end, done);
    return 0;
  }
  std::printf("usage: inkbeat_media_selftest encode <out.mp4> <seconds> <width> <height> <hardware 0|1>\n"
              "       inkbeat_media_selftest decode <audio file>\n");
  return 1;
}
