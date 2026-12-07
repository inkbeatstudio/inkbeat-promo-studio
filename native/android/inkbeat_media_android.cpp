#include "inkbeat_media.h"

#include <aaudio/AAudio.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <media/NdkMediaCodec.h>
#include <media/NdkMediaExtractor.h>
#include <media/NdkMediaFormat.h>
#include <media/NdkMediaMuxer.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <time.h>
#include <unistd.h>

#include <algorithm>
#include <atomic>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <string>
#include <vector>

namespace {

std::mutex g_mutex;
std::string g_error;
thread_local std::string t_error_copy;

constexpr int64_t kTimeoutUs = 10000;
constexpr int32_t kColorNv12 = 21;
constexpr int32_t kColorI420 = 19;
constexpr int32_t kPcm16 = 2;
constexpr int32_t kPcm8 = 3;
constexpr int32_t kPcmFloat = 4;

void SetErrorText(const std::string& text) {
  std::lock_guard<std::mutex> lock(g_mutex);
  g_error = text;
}

void SetErrorCode(const char* what, long code) { SetErrorText(std::string(what) + " (" + std::to_string(code) + ")"); }

using GetFormatFn = AMediaFormat* (*)(AMediaCodec*);
using GetNameFn = media_status_t (*)(AMediaCodec*, char**);
using ReleaseNameFn = void (*)(AMediaCodec*, char*);

void* MediaNdk() {
  static void* lib = dlopen("libmediandk.so", RTLD_NOW);
  return lib;
}

AMediaFormat* InputFormatOf(AMediaCodec* codec) {
  void* lib = MediaNdk();
  if (lib == nullptr) return nullptr;
  auto fn = reinterpret_cast<GetFormatFn>(dlsym(lib, "AMediaCodec_getInputFormat"));
  return fn == nullptr ? nullptr : fn(codec);
}

bool IsSoftwareCodec(AMediaCodec* codec) {
  void* lib = MediaNdk();
  if (lib == nullptr) return false;
  auto get = reinterpret_cast<GetNameFn>(dlsym(lib, "AMediaCodec_getName"));
  auto rel = reinterpret_cast<ReleaseNameFn>(dlsym(lib, "AMediaCodec_releaseName"));
  if (get == nullptr) return false;
  char* name = nullptr;
  if (get(codec, &name) != AMEDIA_OK || name == nullptr) return false;
  const std::string n(name);
  if (rel != nullptr) rel(codec, name);
  return n.rfind("c2.android.", 0) == 0 || n.rfind("OMX.google.", 0) == 0;
}

struct AudioDecoder {
  int fd = -1;
  AMediaExtractor* extractor = nullptr;
  AMediaCodec* codec = nullptr;
  int32_t sample_rate = 0;
  int32_t channels = 0;
  int32_t out_channels = 0;
  int32_t encoding = kPcm16;
  bool compressed = true;
  bool input_done = false;
  bool output_done = false;
  int64_t discard_until_us = -1;
  std::vector<float> pending;
  size_t pending_pos = 0;
};

void ReadOutputFormat(AudioDecoder* d, AMediaFormat* f) {
  int32_t v = 0;
  if (AMediaFormat_getInt32(f, AMEDIAFORMAT_KEY_SAMPLE_RATE, &v) && v > 0) d->sample_rate = v;
  if (AMediaFormat_getInt32(f, AMEDIAFORMAT_KEY_CHANNEL_COUNT, &v) && v > 0) d->out_channels = v;
  d->encoding = AMediaFormat_getInt32(f, "pcm-encoding", &v) ? v : kPcm16;
}

void AppendFrames(AudioDecoder* d, const uint8_t* data, size_t bytes, int64_t pts_us) {
  const int32_t src_ch = d->out_channels > 0 ? d->out_channels : d->channels;
  if (src_ch <= 0 || d->channels <= 0 || d->sample_rate <= 0) return;
  const size_t bytes_per_sample = d->encoding == kPcmFloat ? 4 : (d->encoding == kPcm8 ? 1 : 2);
  const size_t frames = bytes / (bytes_per_sample * static_cast<size_t>(src_ch));
  if (frames == 0) return;
  size_t skip = 0;
  if (d->discard_until_us >= 0) {
    const int64_t target = d->discard_until_us;
    const int64_t end_us = pts_us + static_cast<int64_t>(frames) * 1000000 / d->sample_rate;
    if (end_us <= target) {
      skip = frames;
    } else {
      if (pts_us < target) skip = static_cast<size_t>((target - pts_us) * d->sample_rate / 1000000);
      d->discard_until_us = -1;
    }
  }
  if (skip >= frames) return;
  if (d->pending_pos > 0 && d->pending_pos * 2 > d->pending.size()) {
    d->pending.erase(d->pending.begin(), d->pending.begin() + static_cast<std::ptrdiff_t>(d->pending_pos));
    d->pending_pos = 0;
  }
  const size_t keep = frames - skip;
  const size_t base = d->pending.size();
  d->pending.resize(base + keep * static_cast<size_t>(d->channels));
  float* out = d->pending.data() + base;
  for (size_t i = 0; i < keep; ++i) {
    const size_t frame = skip + i;
    for (int32_t c = 0; c < d->channels; ++c) {
      const int32_t sc = c < src_ch ? c : src_ch - 1;
      const size_t idx = frame * static_cast<size_t>(src_ch) + static_cast<size_t>(sc);
      float v;
      if (d->encoding == kPcmFloat) {
        std::memcpy(&v, data + idx * 4, 4);
      } else if (d->encoding == kPcm8) {
        v = (static_cast<int>(data[idx]) - 128) / 128.0f;
      } else {
        int16_t s;
        std::memcpy(&s, data + idx * 2, 2);
        v = s / 32768.0f;
      }
      out[i * static_cast<size_t>(d->channels) + static_cast<size_t>(c)] = v;
    }
  }
}

int Pump(AudioDecoder* d) {
  if (!d->input_done) {
    const ssize_t idx = AMediaCodec_dequeueInputBuffer(d->codec, kTimeoutUs);
    if (idx >= 0) {
      size_t cap = 0;
      uint8_t* buf = AMediaCodec_getInputBuffer(d->codec, static_cast<size_t>(idx), &cap);
      const ssize_t n = buf == nullptr ? -1 : AMediaExtractor_readSampleData(d->extractor, buf, cap);
      if (n < 0) {
        AMediaCodec_queueInputBuffer(d->codec, static_cast<size_t>(idx), 0, 0, 0, AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM);
        d->input_done = true;
      } else {
        const int64_t pts = AMediaExtractor_getSampleTime(d->extractor);
        AMediaCodec_queueInputBuffer(d->codec, static_cast<size_t>(idx), 0, static_cast<size_t>(n),
                                     static_cast<uint64_t>(pts < 0 ? 0 : pts), 0);
        AMediaExtractor_advance(d->extractor);
      }
    }
  }
  AMediaCodecBufferInfo info{};
  const ssize_t out = AMediaCodec_dequeueOutputBuffer(d->codec, &info, kTimeoutUs);
  if (out == AMEDIACODEC_INFO_OUTPUT_FORMAT_CHANGED) {
    AMediaFormat* f = AMediaCodec_getOutputFormat(d->codec);
    if (f != nullptr) {
      ReadOutputFormat(d, f);
      AMediaFormat_delete(f);
    }
    return 1;
  }
  if (out == AMEDIACODEC_INFO_TRY_AGAIN_LATER || out == AMEDIACODEC_INFO_OUTPUT_BUFFERS_CHANGED) return 0;
  if (out < 0) {
    SetErrorCode("audio decoder failed", static_cast<long>(out));
    return -1;
  }
  size_t cap = 0;
  uint8_t* buf = AMediaCodec_getOutputBuffer(d->codec, static_cast<size_t>(out), &cap);
  if (buf != nullptr && info.size > 0) {
    AppendFrames(d, buf + info.offset, static_cast<size_t>(info.size), info.presentationTimeUs);
  }
  const bool eos = (info.flags & AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM) != 0;
  AMediaCodec_releaseOutputBuffer(d->codec, static_cast<size_t>(out), false);
  if (eos) {
    d->output_done = true;
    return 2;
  }
  return 1;
}

void DestroyDecoder(AudioDecoder* d) {
  if (d == nullptr) return;
  if (d->codec != nullptr) {
    AMediaCodec_stop(d->codec);
    AMediaCodec_delete(d->codec);
  }
  if (d->extractor != nullptr) AMediaExtractor_delete(d->extractor);
  if (d->fd >= 0) close(d->fd);
  delete d;
}

struct Packet {
  std::vector<uint8_t> data;
  int64_t pts = 0;
  uint32_t flags = 0;
  bool video = true;
};

struct Encoder {
  int fd = -1;
  std::string path;
  AMediaMuxer* muxer = nullptr;
  AMediaCodec* video = nullptr;
  AMediaCodec* audio = nullptr;
  int32_t width = 0;
  int32_t height = 0;
  int32_t enc_w = 0;
  int32_t enc_h = 0;
  bool rotated = false;
  bool semi_planar = true;
  int32_t stride = 0;
  int32_t slice = 0;
  int32_t channels = 0;
  int32_t sample_rate = 0;
  bool has_audio = false;
  bool hardware = true;
  ssize_t video_track = -1;
  ssize_t audio_track = -1;
  bool started = false;
  std::vector<Packet> queued;
};

inline uint8_t Clamp8(int v) { return static_cast<uint8_t>(v < 0 ? 0 : (v > 255 ? 255 : v)); }

void ConvertFrame(const Encoder* e, const uint8_t* rgba, int32_t rgba_stride, uint8_t* dst) {
  const int32_t w = e->enc_w;
  const int32_t h = e->enc_h;
  const int32_t display_w = e->width;
  auto pixel = [&](int32_t x, int32_t y) -> const uint8_t* {
    int32_t sx = x, sy = y;
    if (e->rotated) {
      sx = display_w - 1 - y;
      sy = x;
    }
    return rgba + static_cast<size_t>(sy) * static_cast<size_t>(rgba_stride) + static_cast<size_t>(sx) * 4;
  };
  uint8_t* y_plane = dst;
  for (int32_t y = 0; y < h; ++y) {
    uint8_t* out = y_plane + static_cast<size_t>(y) * static_cast<size_t>(e->stride);
    if (!e->rotated) {
      const uint8_t* row = rgba + static_cast<size_t>(y) * static_cast<size_t>(rgba_stride);
      for (int32_t x = 0; x < w; ++x) {
        const int r = row[x * 4], g = row[x * 4 + 1], b = row[x * 4 + 2];
        out[x] = Clamp8(((47 * r + 157 * g + 16 * b + 128) >> 8) + 16);
      }
    } else {
      for (int32_t x = 0; x < w; ++x) {
        const uint8_t* p = pixel(x, y);
        out[x] = Clamp8(((47 * p[0] + 157 * p[1] + 16 * p[2] + 128) >> 8) + 16);
      }
    }
  }
  const size_t luma = static_cast<size_t>(e->stride) * static_cast<size_t>(e->slice);
  const int32_t cw = w / 2;
  const int32_t ch = h / 2;
  uint8_t* u_plane = dst + luma;
  uint8_t* v_plane = u_plane + static_cast<size_t>(e->stride / 2) * static_cast<size_t>(e->slice / 2);
  for (int32_t y = 0; y < ch; ++y) {
    for (int32_t x = 0; x < cw; ++x) {
      const int32_t x0 = x * 2, y0 = y * 2;
      const int32_t x1 = x0 + 1 < w ? x0 + 1 : x0;
      const int32_t y1 = y0 + 1 < h ? y0 + 1 : y0;
      const uint8_t* a = pixel(x0, y0);
      const uint8_t* b = pixel(x1, y0);
      const uint8_t* c = pixel(x0, y1);
      const uint8_t* d = pixel(x1, y1);
      const int r = (a[0] + b[0] + c[0] + d[0] + 2) >> 2;
      const int g = (a[1] + b[1] + c[1] + d[1] + 2) >> 2;
      const int bl = (a[2] + b[2] + c[2] + d[2] + 2) >> 2;
      const uint8_t u = Clamp8(((-26 * r - 87 * g + 112 * bl + 128) >> 8) + 128);
      const uint8_t v = Clamp8(((112 * r - 102 * g - 10 * bl + 128) >> 8) + 128);
      if (e->semi_planar) {
        uint8_t* row = u_plane + static_cast<size_t>(y) * static_cast<size_t>(e->stride);
        row[x * 2] = u;
        row[x * 2 + 1] = v;
      } else {
        u_plane[static_cast<size_t>(y) * static_cast<size_t>(e->stride / 2) + static_cast<size_t>(x)] = u;
        v_plane[static_cast<size_t>(y) * static_cast<size_t>(e->stride / 2) + static_cast<size_t>(x)] = v;
      }
    }
  }
}

size_t FrameBytes(const Encoder* e) {
  return static_cast<size_t>(e->stride) * static_cast<size_t>(e->slice) * 3 / 2;
}

bool WritePacket(Encoder* e, bool video, const uint8_t* data, size_t size, int64_t pts, uint32_t flags) {
  AMediaCodecBufferInfo info{};
  info.offset = 0;
  info.size = static_cast<int32_t>(size);
  info.presentationTimeUs = pts;
  info.flags = flags;
  const ssize_t track = video ? e->video_track : e->audio_track;
  const media_status_t st = AMediaMuxer_writeSampleData(e->muxer, static_cast<size_t>(track), data, &info);
  if (st != AMEDIA_OK) {
    SetErrorCode("muxer write failed", static_cast<long>(st));
    return false;
  }
  return true;
}

bool MaybeStart(Encoder* e) {
  if (e->started || e->video_track < 0 || (e->has_audio && e->audio_track < 0)) return true;
  const media_status_t st = AMediaMuxer_start(e->muxer);
  if (st != AMEDIA_OK) {
    SetErrorCode("muxer start failed", static_cast<long>(st));
    return false;
  }
  e->started = true;
  for (const Packet& p : e->queued) {
    if (!WritePacket(e, p.video, p.data.data(), p.data.size(), p.pts, p.flags)) return false;
  }
  e->queued.clear();
  e->queued.shrink_to_fit();
  return true;
}

int Drain(Encoder* e, bool video, bool until_eos) {
  AMediaCodec* codec = video ? e->video : e->audio;
  int idle = 0;
  while (true) {
    AMediaCodecBufferInfo info{};
    const ssize_t idx = AMediaCodec_dequeueOutputBuffer(codec, &info, until_eos ? kTimeoutUs : 0);
    if (idx == AMEDIACODEC_INFO_TRY_AGAIN_LATER) {
      if (!until_eos) return 0;
      if (++idle > 1500) {
        SetErrorText(video ? "video encoder did not finish" : "audio encoder did not finish");
        return -1;
      }
      continue;
    }
    if (idx == AMEDIACODEC_INFO_OUTPUT_BUFFERS_CHANGED) continue;
    if (idx == AMEDIACODEC_INFO_OUTPUT_FORMAT_CHANGED) {
      AMediaFormat* f = AMediaCodec_getOutputFormat(codec);
      const ssize_t track = f == nullptr ? -1 : AMediaMuxer_addTrack(e->muxer, f);
      if (f != nullptr) AMediaFormat_delete(f);
      if (track < 0) {
        SetErrorCode("muxer rejected track", static_cast<long>(track));
        return -1;
      }
      if (video) {
        e->video_track = track;
      } else {
        e->audio_track = track;
      }
      if (!MaybeStart(e)) return -1;
      continue;
    }
    if (idx < 0) {
      SetErrorCode("encoder output failed", static_cast<long>(idx));
      return -1;
    }
    idle = 0;
    size_t cap = 0;
    uint8_t* buf = AMediaCodec_getOutputBuffer(codec, static_cast<size_t>(idx), &cap);
    const bool eos = (info.flags & AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM) != 0;
    const bool config = (info.flags & AMEDIACODEC_BUFFER_FLAG_CODEC_CONFIG) != 0;
    bool ok = true;
    if (buf != nullptr && info.size > 0 && !config) {
      const uint32_t flags = info.flags & ~static_cast<uint32_t>(AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM);
      if (e->started) {
        ok = WritePacket(e, video, buf + info.offset, static_cast<size_t>(info.size), info.presentationTimeUs, flags);
      } else {
        Packet p;
        p.data.assign(buf + info.offset, buf + info.offset + info.size);
        p.pts = info.presentationTimeUs;
        p.flags = flags;
        p.video = video;
        e->queued.push_back(std::move(p));
      }
    }
    AMediaCodec_releaseOutputBuffer(codec, static_cast<size_t>(idx), false);
    if (!ok) return -1;
    if (eos) return 1;
  }
}

ssize_t AcquireInput(Encoder* e, bool video) {
  AMediaCodec* codec = video ? e->video : e->audio;
  for (int tries = 0; tries < 1500; ++tries) {
    const ssize_t idx = AMediaCodec_dequeueInputBuffer(codec, kTimeoutUs);
    if (idx >= 0) return idx;
    if (idx != AMEDIACODEC_INFO_TRY_AGAIN_LATER) {
      SetErrorCode("encoder input failed", static_cast<long>(idx));
      return -1;
    }
    if (Drain(e, video, false) < 0) return -1;
    if (e->has_audio && Drain(e, !video, false) < 0) return -1;
  }
  SetErrorText("encoder input stalled");
  return -1;
}

void DestroyEncoder(Encoder* e, bool remove_file) {
  if (e == nullptr) return;
  if (e->video != nullptr) {
    AMediaCodec_stop(e->video);
    AMediaCodec_delete(e->video);
  }
  if (e->audio != nullptr) {
    AMediaCodec_stop(e->audio);
    AMediaCodec_delete(e->audio);
  }
  if (e->muxer != nullptr) AMediaMuxer_delete(e->muxer);
  if (e->fd >= 0) close(e->fd);
  if (remove_file && !e->path.empty()) unlink(e->path.c_str());
  delete e;
}

AMediaCodec* CreateVideoCodec(bool hardware) {
  if (hardware) return AMediaCodec_createEncoderByType("video/avc");
  AMediaCodec* c = AMediaCodec_createCodecByName("c2.android.avc.encoder");
  if (c == nullptr) c = AMediaCodec_createCodecByName("OMX.google.h264.encoder");
  return c;
}

bool ConfigureVideo(Encoder* e, int32_t fps_num, int32_t fps_den, int32_t video_kbps, bool hardware) {
  const bool portrait = e->height > e->width;
  for (int attempt = 0; attempt < 4; ++attempt) {
    const bool rotated = attempt >= 2;
    if (rotated && !portrait) break;
    const int32_t color = (attempt % 2 == 0) ? kColorNv12 : kColorI420;
    AMediaCodec* codec = CreateVideoCodec(hardware);
    if (codec == nullptr) {
      SetErrorText("no H.264 encoder on this device");
      return false;
    }
    const int32_t w = rotated ? e->height : e->width;
    const int32_t h = rotated ? e->width : e->height;
    AMediaFormat* f = AMediaFormat_new();
    AMediaFormat_setString(f, AMEDIAFORMAT_KEY_MIME, "video/avc");
    AMediaFormat_setInt32(f, AMEDIAFORMAT_KEY_WIDTH, w);
    AMediaFormat_setInt32(f, AMEDIAFORMAT_KEY_HEIGHT, h);
    AMediaFormat_setInt32(f, AMEDIAFORMAT_KEY_BIT_RATE, video_kbps * 1000);
    AMediaFormat_setInt32(f, AMEDIAFORMAT_KEY_FRAME_RATE, (fps_num + fps_den / 2) / fps_den);
    AMediaFormat_setInt32(f, AMEDIAFORMAT_KEY_I_FRAME_INTERVAL, 2);
    AMediaFormat_setInt32(f, AMEDIAFORMAT_KEY_COLOR_FORMAT, color);
    const media_status_t st = AMediaCodec_configure(codec, f, nullptr, nullptr, AMEDIACODEC_CONFIGURE_FLAG_ENCODE);
    AMediaFormat_delete(f);
    if (st != AMEDIA_OK) {
      AMediaCodec_delete(codec);
      continue;
    }
    e->video = codec;
    e->rotated = rotated;
    e->enc_w = w;
    e->enc_h = h;
    e->semi_planar = color == kColorNv12;
    e->stride = w;
    e->slice = h;
    AMediaFormat* in = InputFormatOf(codec);
    if (in != nullptr) {
      int32_t v = 0;
      if (AMediaFormat_getInt32(in, "stride", &v) && v >= w) e->stride = v;
      if (AMediaFormat_getInt32(in, "slice-height", &v) && v >= h) e->slice = v;
      AMediaFormat_delete(in);
    }
    if (e->stride % 2 != 0) e->stride += 1;
    if (e->slice % 2 != 0) e->slice += 1;
    e->hardware = hardware && !IsSoftwareCodec(codec);
    return true;
  }
  SetErrorText("H.264 encoder rejected " + std::to_string(e->width) + "x" + std::to_string(e->height));
  return false;
}

bool ConfigureAudio(Encoder* e, int32_t audio_kbps) {
  AMediaCodec* codec = AMediaCodec_createEncoderByType("audio/mp4a-latm");
  if (codec == nullptr) {
    SetErrorText("no AAC encoder on this device");
    return false;
  }
  AMediaFormat* f = AMediaFormat_new();
  AMediaFormat_setString(f, AMEDIAFORMAT_KEY_MIME, "audio/mp4a-latm");
  AMediaFormat_setInt32(f, AMEDIAFORMAT_KEY_SAMPLE_RATE, e->sample_rate);
  AMediaFormat_setInt32(f, AMEDIAFORMAT_KEY_CHANNEL_COUNT, e->channels);
  AMediaFormat_setInt32(f, AMEDIAFORMAT_KEY_BIT_RATE, audio_kbps * 1000);
  AMediaFormat_setInt32(f, AMEDIAFORMAT_KEY_AAC_PROFILE, 2);
  AMediaFormat_setInt32(f, AMEDIAFORMAT_KEY_MAX_INPUT_SIZE, 8192 * e->channels * 2);
  const media_status_t st = AMediaCodec_configure(codec, f, nullptr, nullptr, AMEDIACODEC_CONFIGURE_FLAG_ENCODE);
  AMediaFormat_delete(f);
  if (st != AMEDIA_OK) {
    AMediaCodec_delete(codec);
    SetErrorCode("AAC encoder rejected settings", static_cast<long>(st));
    return false;
  }
  e->audio = codec;
  return true;
}

struct Player {
  std::vector<int16_t> pcm;
  int32_t frames = 0;
  int32_t sample_rate = 0;
  int32_t channels = 0;
  AAudioStream* stream = nullptr;
  int32_t start_frame = 0;
  std::atomic<int64_t> cursor{0};
  std::atomic<bool> ended{true};
};

aaudio_data_callback_result_t PlayerCallback(AAudioStream*, void* user, void* audio, int32_t num_frames) {
  auto* p = static_cast<Player*>(user);
  auto* out = static_cast<int16_t*>(audio);
  const int64_t at = p->cursor.load(std::memory_order_relaxed);
  const int64_t avail = static_cast<int64_t>(p->frames) - at;
  const int32_t n = avail <= 0 ? 0 : static_cast<int32_t>(std::min<int64_t>(avail, num_frames));
  const size_t ch = static_cast<size_t>(p->channels);
  if (n > 0) std::memcpy(out, p->pcm.data() + static_cast<size_t>(at) * ch, static_cast<size_t>(n) * ch * 2);
  if (n < num_frames) std::memset(out + static_cast<size_t>(n) * ch, 0, static_cast<size_t>(num_frames - n) * ch * 2);
  p->cursor.store(at + n, std::memory_order_relaxed);
  if (n == 0) {
    p->ended.store(true);
    return AAUDIO_CALLBACK_RESULT_STOP;
  }
  return AAUDIO_CALLBACK_RESULT_CONTINUE;
}

void PlayerError(AAudioStream*, void* user, aaudio_result_t) { static_cast<Player*>(user)->ended.store(true); }

void PlayerCloseStream(Player* p) {
  if (p->stream == nullptr) return;
  AAudioStream_requestStop(p->stream);
  AAudioStream_close(p->stream);
  p->stream = nullptr;
  p->ended.store(true);
}

int64_t NowNs() {
  timespec ts{};
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return static_cast<int64_t>(ts.tv_sec) * 1000000000LL + ts.tv_nsec;
}

}  // namespace

IB_API int32_t ib_version(void) { return 2; }

IB_API const char* ib_last_error(void) {
  std::lock_guard<std::mutex> lock(g_mutex);
  t_error_copy = g_error;
  return t_error_copy.c_str();
}

IB_API void* ib_alloc(int64_t size) { return size > 0 ? std::malloc(static_cast<size_t>(size)) : nullptr; }

IB_API void ib_free(void* ptr) { std::free(ptr); }

IB_API int64_t ib_free_space(const char* dir_utf8) {
  if (dir_utf8 == nullptr || dir_utf8[0] == 0) {
    SetErrorText("invalid path");
    return -1;
  }
  struct statvfs s {};
  if (statvfs(dir_utf8, &s) != 0) {
    SetErrorText("cannot query free space");
    return -1;
  }
  return static_cast<int64_t>(s.f_bavail) * static_cast<int64_t>(s.f_frsize);
}

IB_API void* ib_audio_open(const char* path_utf8, ib_audio_info* info) {
  if (path_utf8 == nullptr || path_utf8[0] == 0) {
    SetErrorText("invalid path");
    return nullptr;
  }
  auto* d = new AudioDecoder();
  auto fail = [&](const std::string& what) -> void* {
    SetErrorText(what);
    DestroyDecoder(d);
    return nullptr;
  };
  d->fd = open(path_utf8, O_RDONLY | O_CLOEXEC);
  if (d->fd < 0) return fail("cannot open audio file");
  struct stat st {};
  if (fstat(d->fd, &st) != 0 || st.st_size <= 0) return fail("cannot open audio file");
  d->extractor = AMediaExtractor_new();
  if (AMediaExtractor_setDataSourceFd(d->extractor, d->fd, 0, st.st_size) != AMEDIA_OK) {
    return fail("unsupported audio file");
  }
  const size_t tracks = AMediaExtractor_getTrackCount(d->extractor);
  AMediaFormat* format = nullptr;
  std::string mime;
  for (size_t i = 0; i < tracks; ++i) {
    AMediaFormat* f = AMediaExtractor_getTrackFormat(d->extractor, i);
    const char* m = nullptr;
    if (f != nullptr && AMediaFormat_getString(f, AMEDIAFORMAT_KEY_MIME, &m) && m != nullptr &&
        std::strncmp(m, "audio/", 6) == 0) {
      mime = m;
      format = f;
      AMediaExtractor_selectTrack(d->extractor, i);
      break;
    }
    if (f != nullptr) AMediaFormat_delete(f);
  }
  if (format == nullptr) return fail("file has no audio stream");
  int32_t v = 0;
  if (AMediaFormat_getInt32(format, AMEDIAFORMAT_KEY_SAMPLE_RATE, &v)) d->sample_rate = v;
  if (AMediaFormat_getInt32(format, AMEDIAFORMAT_KEY_CHANNEL_COUNT, &v)) d->out_channels = v;
  int64_t duration_us = 0;
  AMediaFormat_getInt64(format, AMEDIAFORMAT_KEY_DURATION, &duration_us);
  d->compressed = mime != "audio/raw";
  d->codec = AMediaCodec_createDecoderByType(mime.c_str());
  if (d->codec == nullptr) {
    AMediaFormat_delete(format);
    return fail("no decoder for " + mime);
  }
  media_status_t cs = AMediaCodec_configure(d->codec, format, nullptr, nullptr, 0);
  AMediaFormat_delete(format);
  if (cs != AMEDIA_OK || AMediaCodec_start(d->codec) != AMEDIA_OK) return fail("cannot start decoder for " + mime);
  d->channels = d->out_channels;
  for (int i = 0; i < 2000 && !d->output_done; ++i) {
    const int32_t before_ch = d->out_channels;
    const int r = Pump(d);
    if (r < 0) return fail(ib_last_error());
    if (d->channels <= 0 || before_ch != d->out_channels) d->channels = d->out_channels;
    if (!d->pending.empty()) break;
  }
  if (d->sample_rate <= 0 || d->channels <= 0 || d->channels > 8) return fail("unsupported decoded audio format");
  if (info != nullptr) {
    info->sample_rate = d->sample_rate;
    info->channels = d->channels;
    info->duration_us = duration_us;
    info->compressed = d->compressed ? 1 : 0;
  }
  return d;
}

IB_API int32_t ib_audio_read(void* handle, float* dst, int32_t max_frames) {
  auto* d = static_cast<AudioDecoder*>(handle);
  if (d == nullptr || dst == nullptr || max_frames <= 0) {
    SetErrorText("invalid arguments");
    return -1;
  }
  const size_t ch = static_cast<size_t>(d->channels);
  int32_t written = 0;
  int idle = 0;
  while (written < max_frames) {
    const size_t avail = (d->pending.size() - d->pending_pos) / ch;
    if (avail > 0) {
      const size_t n = std::min<size_t>(avail, static_cast<size_t>(max_frames - written));
      std::memcpy(dst + static_cast<size_t>(written) * ch, d->pending.data() + d->pending_pos, n * ch * sizeof(float));
      d->pending_pos += n * ch;
      written += static_cast<int32_t>(n);
      idle = 0;
      continue;
    }
    d->pending.clear();
    d->pending_pos = 0;
    if (d->output_done) break;
    const int r = Pump(d);
    if (r < 0) return -1;
    if (r == 0 && ++idle > 1500) {
      SetErrorText("audio decoder stalled");
      return -1;
    }
  }
  return written;
}

IB_API int32_t ib_audio_seek(void* handle, int64_t position_us) {
  auto* d = static_cast<AudioDecoder*>(handle);
  if (d == nullptr || position_us < 0) {
    SetErrorText("invalid arguments");
    return -1;
  }
  if (AMediaExtractor_seekTo(d->extractor, position_us, AMEDIAEXTRACTOR_SEEK_PREVIOUS_SYNC) != AMEDIA_OK) {
    SetErrorText("seek failed");
    return -1;
  }
  if (AMediaCodec_flush(d->codec) != AMEDIA_OK) {
    SetErrorText("decoder flush failed");
    return -1;
  }
  d->pending.clear();
  d->pending_pos = 0;
  d->input_done = false;
  d->output_done = false;
  d->discard_until_us = position_us;
  return 0;
}

IB_API void ib_audio_close(void* handle) { DestroyDecoder(static_cast<AudioDecoder*>(handle)); }

IB_API void* ib_encoder_open(const char* path_utf8, int32_t width, int32_t height, int32_t fps_num, int32_t fps_den,
                             int32_t video_kbps, int32_t sample_rate, int32_t channels, int32_t audio_kbps,
                             int32_t hardware) {
  if (path_utf8 == nullptr || path_utf8[0] == 0) {
    SetErrorText("invalid path");
    return nullptr;
  }
  if (width <= 0 || height <= 0 || (width % 2) != 0 || (height % 2) != 0) {
    SetErrorText("frame size must be positive and even");
    return nullptr;
  }
  if (fps_num <= 0 || fps_den <= 0 || video_kbps <= 0) {
    SetErrorText("invalid frame rate or bitrate");
    return nullptr;
  }
  auto* e = new Encoder();
  e->path = path_utf8;
  e->width = width;
  e->height = height;
  e->has_audio = sample_rate > 0 && channels > 0;
  e->sample_rate = sample_rate;
  e->channels = channels;
  e->fd = open(path_utf8, O_CREAT | O_TRUNC | O_RDWR | O_CLOEXEC, 0644);
  if (e->fd < 0) {
    SetErrorText("cannot create output file");
    DestroyEncoder(e, false);
    return nullptr;
  }
  e->muxer = AMediaMuxer_new(e->fd, AMEDIAMUXER_OUTPUT_FORMAT_MPEG_4);
  if (e->muxer == nullptr) {
    SetErrorText("cannot create MP4 writer");
    DestroyEncoder(e, true);
    return nullptr;
  }
  if (!ConfigureVideo(e, fps_num, fps_den, video_kbps, hardware != 0)) {
    DestroyEncoder(e, true);
    return nullptr;
  }
  if (e->rotated) AMediaMuxer_setOrientationHint(e->muxer, 90);
  if (e->has_audio && !ConfigureAudio(e, audio_kbps)) {
    DestroyEncoder(e, true);
    return nullptr;
  }
  if (AMediaCodec_start(e->video) != AMEDIA_OK || (e->audio != nullptr && AMediaCodec_start(e->audio) != AMEDIA_OK)) {
    SetErrorText("cannot start encoder");
    DestroyEncoder(e, true);
    return nullptr;
  }
  return e;
}

IB_API int32_t ib_encoder_video(void* handle, const uint8_t* rgba, int32_t stride, int64_t pts_100ns,
                                int64_t duration_100ns) {
  auto* e = static_cast<Encoder*>(handle);
  if (e == nullptr || rgba == nullptr || stride < e->width * 4 || duration_100ns <= 0 || pts_100ns < 0) {
    SetErrorText("invalid video frame arguments");
    return -1;
  }
  const ssize_t idx = AcquireInput(e, true);
  if (idx < 0) return -1;
  size_t cap = 0;
  uint8_t* buf = AMediaCodec_getInputBuffer(e->video, static_cast<size_t>(idx), &cap);
  const size_t need = FrameBytes(e);
  if (buf == nullptr || cap < need) {
    if (buf != nullptr && cap >= static_cast<size_t>(e->enc_w) * static_cast<size_t>(e->enc_h) * 3 / 2) {
      e->stride = e->enc_w;
      e->slice = e->enc_h;
    } else {
      SetErrorText("encoder input buffer too small");
      return -1;
    }
  }
  ConvertFrame(e, rgba, stride, buf);
  const media_status_t st = AMediaCodec_queueInputBuffer(e->video, static_cast<size_t>(idx), 0, FrameBytes(e),
                                                         static_cast<uint64_t>(pts_100ns / 10), 0);
  if (st != AMEDIA_OK) {
    SetErrorCode("queue video frame failed", static_cast<long>(st));
    return -1;
  }
  return Drain(e, true, false) < 0 ? -1 : 0;
}

IB_API int32_t ib_encoder_audio(void* handle, const int16_t* pcm, int32_t frames, int64_t pts_100ns) {
  auto* e = static_cast<Encoder*>(handle);
  if (e == nullptr || !e->has_audio || pcm == nullptr || frames <= 0 || pts_100ns < 0) {
    SetErrorText("invalid audio arguments");
    return -1;
  }
  const size_t frame_bytes = static_cast<size_t>(e->channels) * 2;
  int32_t done = 0;
  while (done < frames) {
    const ssize_t idx = AcquireInput(e, false);
    if (idx < 0) return -1;
    size_t cap = 0;
    uint8_t* buf = AMediaCodec_getInputBuffer(e->audio, static_cast<size_t>(idx), &cap);
    if (buf == nullptr || cap < frame_bytes) {
      SetErrorText("audio input buffer too small");
      return -1;
    }
    const int32_t n = static_cast<int32_t>(std::min<size_t>(cap / frame_bytes, static_cast<size_t>(frames - done)));
    std::memcpy(buf, pcm + static_cast<size_t>(done) * static_cast<size_t>(e->channels), static_cast<size_t>(n) * frame_bytes);
    const int64_t pts_us = pts_100ns / 10 + static_cast<int64_t>(done) * 1000000 / e->sample_rate;
    const media_status_t st = AMediaCodec_queueInputBuffer(e->audio, static_cast<size_t>(idx), 0,
                                                           static_cast<size_t>(n) * frame_bytes, static_cast<uint64_t>(pts_us), 0);
    if (st != AMEDIA_OK) {
      SetErrorCode("queue audio failed", static_cast<long>(st));
      return -1;
    }
    done += n;
    if (Drain(e, false, false) < 0) return -1;
  }
  return 0;
}

IB_API int32_t ib_encoder_finish(void* handle) {
  auto* e = static_cast<Encoder*>(handle);
  if (e == nullptr) {
    SetErrorText("invalid handle");
    return -1;
  }
  bool ok = true;
  const bool tracks[2] = {true, false};
  for (bool video : tracks) {
    if (!ok) break;
    if (!video && !e->has_audio) continue;
    AMediaCodec* codec = video ? e->video : e->audio;
    const ssize_t idx = AcquireInput(e, video);
    if (idx < 0) {
      ok = false;
      break;
    }
    if (AMediaCodec_queueInputBuffer(codec, static_cast<size_t>(idx), 0, 0, 0, AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM) !=
        AMEDIA_OK) {
      SetErrorText("cannot signal end of stream");
      ok = false;
      break;
    }
    if (Drain(e, video, true) < 0) ok = false;
  }
  if (ok && !e->started) {
    SetErrorText("no frames were encoded");
    ok = false;
  }
  if (ok && AMediaMuxer_stop(e->muxer) != AMEDIA_OK) {
    SetErrorText("cannot finalize MP4");
    ok = false;
  }
  DestroyEncoder(e, !ok);
  return ok ? 0 : -1;
}

IB_API void ib_encoder_abort(void* handle) { DestroyEncoder(static_cast<Encoder*>(handle), true); }

IB_API int32_t ib_encoder_is_hardware(void* handle) {
  auto* e = static_cast<Encoder*>(handle);
  return (e != nullptr && e->hardware) ? 1 : 0;
}

IB_API void* ib_player_open(const int16_t* pcm, int32_t frames, int32_t sample_rate, int32_t channels) {
  if (pcm == nullptr || frames <= 0 || sample_rate <= 0 || channels <= 0 || channels > 2) {
    SetErrorText("invalid player arguments");
    return nullptr;
  }
  auto* p = new Player();
  p->pcm.assign(pcm, pcm + static_cast<size_t>(frames) * static_cast<size_t>(channels));
  p->frames = frames;
  p->sample_rate = sample_rate;
  p->channels = channels;
  return p;
}

IB_API int32_t ib_player_play(void* handle, int32_t start_frame) {
  auto* p = static_cast<Player*>(handle);
  if (p == nullptr || start_frame < 0 || start_frame >= p->frames) {
    SetErrorText("invalid play position");
    return -1;
  }
  PlayerCloseStream(p);
  AAudioStreamBuilder* b = nullptr;
  if (AAudio_createStreamBuilder(&b) != AAUDIO_OK) {
    SetErrorText("audio output unavailable");
    return -1;
  }
  AAudioStreamBuilder_setFormat(b, AAUDIO_FORMAT_PCM_I16);
  AAudioStreamBuilder_setChannelCount(b, p->channels);
  AAudioStreamBuilder_setSampleRate(b, p->sample_rate);
  AAudioStreamBuilder_setSharingMode(b, AAUDIO_SHARING_MODE_SHARED);
  AAudioStreamBuilder_setPerformanceMode(b, AAUDIO_PERFORMANCE_MODE_NONE);
  AAudioStreamBuilder_setDataCallback(b, PlayerCallback, p);
  AAudioStreamBuilder_setErrorCallback(b, PlayerError, p);
  p->start_frame = start_frame;
  p->cursor.store(start_frame);
  p->ended.store(false);
  const aaudio_result_t r = AAudioStreamBuilder_openStream(b, &p->stream);
  AAudioStreamBuilder_delete(b);
  if (r != AAUDIO_OK || p->stream == nullptr) {
    p->stream = nullptr;
    p->ended.store(true);
    SetErrorCode("cannot open audio output", static_cast<long>(r));
    return -1;
  }
  if (AAudioStream_requestStart(p->stream) != AAUDIO_OK) {
    PlayerCloseStream(p);
    SetErrorText("cannot start audio output");
    return -1;
  }
  return 0;
}

IB_API int32_t ib_player_stop(void* handle) {
  auto* p = static_cast<Player*>(handle);
  if (p == nullptr) {
    SetErrorText("invalid handle");
    return -1;
  }
  PlayerCloseStream(p);
  return 0;
}

IB_API int64_t ib_player_position(void* handle) {
  auto* p = static_cast<Player*>(handle);
  if (p == nullptr || p->stream == nullptr) return -1;
  const int64_t cursor = p->cursor.load();
  int64_t frame_pos = 0;
  int64_t time_ns = 0;
  int64_t pos;
  if (AAudioStream_getTimestamp(p->stream, CLOCK_MONOTONIC, &frame_pos, &time_ns) == AAUDIO_OK) {
    const int64_t elapsed = (NowNs() - time_ns) * p->sample_rate / 1000000000LL;
    pos = p->start_frame + frame_pos + (elapsed > 0 ? elapsed : 0);
  } else {
    const int64_t buffered = AAudioStream_getBufferSizeInFrames(p->stream);
    pos = cursor - (buffered > 0 ? buffered : 0);
  }
  if (pos < p->start_frame) pos = p->start_frame;
  if (pos > cursor) pos = cursor;
  if (pos > p->frames) pos = p->frames;
  return pos;
}

IB_API int32_t ib_player_is_playing(void* handle) {
  auto* p = static_cast<Player*>(handle);
  if (p == nullptr || p->stream == nullptr) return 0;
  return p->ended.load() ? 0 : 1;
}

IB_API void ib_player_close(void* handle) {
  auto* p = static_cast<Player*>(handle);
  if (p == nullptr) return;
  PlayerCloseStream(p);
  delete p;
}
