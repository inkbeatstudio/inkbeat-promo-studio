#define INKBEAT_MEDIA_EXPORTS
#include "inkbeat_media.h"

#include <windows.h>
#include <objbase.h>
#include <oleauto.h>
#include <strmif.h>
#include <mfapi.h>
#include <mfidl.h>
#include <mferror.h>
#include <mfreadwrite.h>
#include <codecapi.h>
#include <propvarutil.h>
#include <mmsystem.h>
#include <wrl/client.h>

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <string>
#include <vector>

using Microsoft::WRL::ComPtr;

namespace {

std::mutex g_mutex;
std::string g_error;
int g_mf_refs = 0;
thread_local std::string t_error_copy;

void SetError(const char* what, HRESULT hr) {
  char buf[512];
  std::snprintf(buf, sizeof(buf), "%s (hr=0x%08lX)", what, static_cast<unsigned long>(hr));
  std::lock_guard<std::mutex> lock(g_mutex);
  g_error = buf;
}

void SetErrorText(const std::string& text) {
  std::lock_guard<std::mutex> lock(g_mutex);
  g_error = text;
}

bool EnsureCom() {
  HRESULT hr = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  return SUCCEEDED(hr) || hr == RPC_E_CHANGED_MODE;
}

bool AcquireMf() {
  if (!EnsureCom()) {
    SetErrorText("COM initialisation failed");
    return false;
  }
  std::lock_guard<std::mutex> lock(g_mutex);
  if (g_mf_refs == 0) {
    HRESULT hr = MFStartup(MF_VERSION, MFSTARTUP_LITE);
    if (FAILED(hr)) {
      char buf[128];
      std::snprintf(buf, sizeof(buf), "MFStartup failed (hr=0x%08lX)", static_cast<unsigned long>(hr));
      g_error = buf;
      return false;
    }
  }
  ++g_mf_refs;
  return true;
}

void ReleaseMf() {
  std::lock_guard<std::mutex> lock(g_mutex);
  if (g_mf_refs > 0 && --g_mf_refs == 0) MFShutdown();
}

std::wstring Widen(const char* utf8) {
  if (utf8 == nullptr) return std::wstring();
  int n = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, utf8, -1, nullptr, 0);
  if (n <= 0) return std::wstring();
  std::wstring out(static_cast<size_t>(n), L'\0');
  MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, utf8, -1, &out[0], n);
  out.resize(static_cast<size_t>(n - 1));
  return out;
}

void SetColorAttributes(IMFMediaType* t) {
  t->SetUINT32(MF_MT_VIDEO_PRIMARIES, MFVideoPrimaries_BT709);
  t->SetUINT32(MF_MT_TRANSFER_FUNCTION, MFVideoTransFunc_709);
  t->SetUINT32(MF_MT_YUV_MATRIX, MFVideoTransferMatrix_BT709);
  t->SetUINT32(MF_MT_VIDEO_NOMINAL_RANGE, MFNominalRange_16_235);
}

struct AudioDecoder {
  ComPtr<IMFSourceReader> reader;
  int32_t sample_rate = 0;
  int32_t channels = 0;
  std::vector<float> pending;
  size_t pending_pos = 0;
  int64_t expected_frames = 0;
  int64_t skip_frames = 0;
  bool compressed = true;
  bool eof = false;
};

int64_t FramesFor100ns(int64_t t100ns, int32_t rate) {
  if (t100ns >= 0) return (t100ns * rate + 5000000) / 10000000;
  return -((-t100ns * rate + 5000000) / 10000000);
}

HRESULT FillPending(AudioDecoder* d) {
  while (!d->eof && d->pending_pos >= d->pending.size()) {
    d->pending.clear();
    d->pending_pos = 0;
    DWORD stream = 0;
    DWORD flags = 0;
    LONGLONG ts = 0;
    ComPtr<IMFSample> sample;
    HRESULT hr = d->reader->ReadSample(static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM), 0, &stream, &flags, &ts, &sample);
    if (FAILED(hr)) {
      SetError("ReadSample failed", hr);
      return hr;
    }
    if (flags & MF_SOURCE_READERF_ENDOFSTREAM) d->eof = true;
    if (!sample) continue;
    ComPtr<IMFMediaBuffer> buffer;
    hr = sample->ConvertToContiguousBuffer(&buffer);
    if (FAILED(hr)) {
      SetError("ConvertToContiguousBuffer failed", hr);
      return hr;
    }
    BYTE* data = nullptr;
    DWORD length = 0;
    hr = buffer->Lock(&data, nullptr, &length);
    if (FAILED(hr)) {
      SetError("buffer Lock failed", hr);
      return hr;
    }
    const size_t floats = length / sizeof(float);
    const size_t frames = floats / static_cast<size_t>(d->channels);
    const int64_t start_frame = FramesFor100ns(ts, d->sample_rate);
    int64_t skip = 0;
    if (start_frame > d->expected_frames + 1) {
      const int64_t gap = start_frame - d->expected_frames;
      d->pending.assign(static_cast<size_t>(gap) * static_cast<size_t>(d->channels), 0.0f);
    } else if (start_frame < d->expected_frames) {
      skip = d->expected_frames - start_frame;
    }
    if (skip < static_cast<int64_t>(frames)) {
      const float* src = reinterpret_cast<const float*>(data) + static_cast<size_t>(skip) * static_cast<size_t>(d->channels);
      const size_t count = (frames - static_cast<size_t>(skip)) * static_cast<size_t>(d->channels);
      d->pending.insert(d->pending.end(), src, src + count);
    }
    buffer->Unlock();
    const int64_t added = static_cast<int64_t>(d->pending.size() / static_cast<size_t>(d->channels));
    d->expected_frames += added;
    if (d->skip_frames > 0) {
      const int64_t drop = d->skip_frames < added ? d->skip_frames : added;
      d->pending.erase(d->pending.begin(), d->pending.begin() + static_cast<ptrdiff_t>(drop * d->channels));
      d->skip_frames -= drop;
    }
  }
  return S_OK;
}

struct Encoder {
  ComPtr<IMFSinkWriter> writer;
  DWORD video_stream = 0;
  DWORD audio_stream = 0;
  int32_t width = 0;
  int32_t height = 0;
  int32_t channels = 0;
  int32_t sample_rate = 0;
  bool hardware = false;
  bool has_audio = false;
};

inline uint8_t Clamp8(int v) { return static_cast<uint8_t>(v < 0 ? 0 : (v > 255 ? 255 : v)); }

void RgbaToNv12(const uint8_t* rgba, int32_t stride, int32_t w, int32_t h, uint8_t* dst) {
  uint8_t* y_plane = dst;
  uint8_t* uv_plane = dst + static_cast<size_t>(w) * static_cast<size_t>(h);
  for (int32_t y = 0; y < h; ++y) {
    const uint8_t* row = rgba + static_cast<size_t>(y) * static_cast<size_t>(stride);
    uint8_t* out = y_plane + static_cast<size_t>(y) * static_cast<size_t>(w);
    for (int32_t x = 0; x < w; ++x) {
      const int r = row[x * 4], g = row[x * 4 + 1], b = row[x * 4 + 2];
      out[x] = Clamp8(((47 * r + 157 * g + 16 * b + 128) >> 8) + 16);
    }
  }
  for (int32_t y = 0; y < h; y += 2) {
    const uint8_t* r0 = rgba + static_cast<size_t>(y) * static_cast<size_t>(stride);
    const uint8_t* r1 = rgba + static_cast<size_t>(y + 1 < h ? y + 1 : y) * static_cast<size_t>(stride);
    uint8_t* out = uv_plane + static_cast<size_t>(y / 2) * static_cast<size_t>(w);
    for (int32_t x = 0; x < w; x += 2) {
      const int x1 = x + 1 < w ? x + 1 : x;
      const int r = (r0[x * 4] + r0[x1 * 4] + r1[x * 4] + r1[x1 * 4] + 2) >> 2;
      const int g = (r0[x * 4 + 1] + r0[x1 * 4 + 1] + r1[x * 4 + 1] + r1[x1 * 4 + 1] + 2) >> 2;
      const int b = (r0[x * 4 + 2] + r0[x1 * 4 + 2] + r1[x * 4 + 2] + r1[x1 * 4 + 2] + 2) >> 2;
      out[x] = Clamp8(((-26 * r - 87 * g + 112 * b + 128) >> 8) + 128);
      out[x + 1] = Clamp8(((112 * r - 102 * g - 10 * b + 128) >> 8) + 128);
    }
  }
}

HRESULT ConfigureEncoder(Encoder* e, const std::wstring& path, int32_t fps_num, int32_t fps_den, int32_t video_kbps,
                         int32_t audio_kbps) {
  ComPtr<IMFAttributes> attrs;
  HRESULT hr = MFCreateAttributes(&attrs, 4);
  if (FAILED(hr)) { SetError("MFCreateAttributes failed", hr); return hr; }
  attrs->SetUINT32(MF_READWRITE_ENABLE_HARDWARE_TRANSFORMS, e->hardware ? TRUE : FALSE);
  attrs->SetUINT32(MF_SINK_WRITER_DISABLE_THROTTLING, TRUE);
  attrs->SetGUID(MF_TRANSCODE_CONTAINERTYPE, MFTranscodeContainerType_MPEG4);
  hr = MFCreateSinkWriterFromURL(path.c_str(), nullptr, attrs.Get(), &e->writer);
  if (FAILED(hr)) { SetError("MFCreateSinkWriterFromURL failed", hr); return hr; }

  ComPtr<IMFMediaType> vout;
  MFCreateMediaType(&vout);
  vout->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
  vout->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_H264);
  vout->SetUINT32(MF_MT_AVG_BITRATE, static_cast<UINT32>(video_kbps) * 1000u);
  vout->SetUINT32(MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive);
  vout->SetUINT32(MF_MT_MPEG2_PROFILE, eAVEncH264VProfile_Main);
  MFSetAttributeSize(vout.Get(), MF_MT_FRAME_SIZE, static_cast<UINT32>(e->width), static_cast<UINT32>(e->height));
  MFSetAttributeRatio(vout.Get(), MF_MT_FRAME_RATE, static_cast<UINT32>(fps_num), static_cast<UINT32>(fps_den));
  MFSetAttributeRatio(vout.Get(), MF_MT_PIXEL_ASPECT_RATIO, 1, 1);
  SetColorAttributes(vout.Get());
  hr = e->writer->AddStream(vout.Get(), &e->video_stream);
  if (FAILED(hr)) { SetError("AddStream(video H.264) failed", hr); return hr; }

  ComPtr<IMFMediaType> vin;
  MFCreateMediaType(&vin);
  vin->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
  vin->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_NV12);
  vin->SetUINT32(MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive);
  vin->SetUINT32(MF_MT_DEFAULT_STRIDE, static_cast<UINT32>(e->width));
  vin->SetUINT32(MF_MT_ALL_SAMPLES_INDEPENDENT, TRUE);
  MFSetAttributeSize(vin.Get(), MF_MT_FRAME_SIZE, static_cast<UINT32>(e->width), static_cast<UINT32>(e->height));
  MFSetAttributeRatio(vin.Get(), MF_MT_FRAME_RATE, static_cast<UINT32>(fps_num), static_cast<UINT32>(fps_den));
  MFSetAttributeRatio(vin.Get(), MF_MT_PIXEL_ASPECT_RATIO, 1, 1);
  SetColorAttributes(vin.Get());
  hr = e->writer->SetInputMediaType(e->video_stream, vin.Get(), nullptr);
  if (FAILED(hr)) { SetError("SetInputMediaType(video NV12) failed", hr); return hr; }

  ComPtr<ICodecAPI> codec;
  if (SUCCEEDED(e->writer->GetServiceForStream(e->video_stream, GUID_NULL, IID_PPV_ARGS(&codec))) && codec) {
    VARIANT v;
    VariantInit(&v);
    v.vt = VT_UI4;
    v.ulVal = static_cast<ULONG>((fps_num + fps_den - 1) / fps_den);
    codec->SetValue(&CODECAPI_AVEncMPVGOPSize, &v);
    VARIANT b;
    VariantInit(&b);
    b.vt = VT_UI4;
    b.ulVal = 0;
    codec->SetValue(&CODECAPI_AVEncMPVDefaultBPictureCount, &b);
  }

  if (e->has_audio) {
    ComPtr<IMFMediaType> aout;
    MFCreateMediaType(&aout);
    aout->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
    aout->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_AAC);
    aout->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
    aout->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, static_cast<UINT32>(e->sample_rate));
    aout->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS, static_cast<UINT32>(e->channels));
    aout->SetUINT32(MF_MT_AUDIO_AVG_BYTES_PER_SECOND, static_cast<UINT32>(audio_kbps) * 1000u / 8u);
    aout->SetUINT32(MF_MT_AAC_PAYLOAD_TYPE, 0);
    aout->SetUINT32(MF_MT_AAC_AUDIO_PROFILE_LEVEL_INDICATION, 0x29);
    hr = e->writer->AddStream(aout.Get(), &e->audio_stream);
    if (FAILED(hr)) { SetError("AddStream(audio AAC) failed", hr); return hr; }

    ComPtr<IMFMediaType> ain;
    MFCreateMediaType(&ain);
    ain->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
    ain->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_PCM);
    ain->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
    ain->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, static_cast<UINT32>(e->sample_rate));
    ain->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS, static_cast<UINT32>(e->channels));
    ain->SetUINT32(MF_MT_AUDIO_BLOCK_ALIGNMENT, static_cast<UINT32>(e->channels) * 2u);
    ain->SetUINT32(MF_MT_AUDIO_AVG_BYTES_PER_SECOND,
                   static_cast<UINT32>(e->sample_rate) * static_cast<UINT32>(e->channels) * 2u);
    ain->SetUINT32(MF_MT_ALL_SAMPLES_INDEPENDENT, TRUE);
    hr = e->writer->SetInputMediaType(e->audio_stream, ain.Get(), nullptr);
    if (FAILED(hr)) { SetError("SetInputMediaType(audio PCM) failed", hr); return hr; }
  }

  hr = e->writer->BeginWriting();
  if (FAILED(hr)) { SetError("BeginWriting failed", hr); return hr; }
  return S_OK;
}

HRESULT WriteBuffer(IMFSinkWriter* w, DWORD stream, const void* data, DWORD size, int64_t pts, int64_t dur) {
  ComPtr<IMFMediaBuffer> buffer;
  HRESULT hr = MFCreateMemoryBuffer(size, &buffer);
  if (FAILED(hr)) { SetError("MFCreateMemoryBuffer failed", hr); return hr; }
  BYTE* dst = nullptr;
  hr = buffer->Lock(&dst, nullptr, nullptr);
  if (FAILED(hr)) { SetError("buffer Lock failed", hr); return hr; }
  std::memcpy(dst, data, size);
  buffer->Unlock();
  buffer->SetCurrentLength(size);
  ComPtr<IMFSample> sample;
  hr = MFCreateSample(&sample);
  if (FAILED(hr)) { SetError("MFCreateSample failed", hr); return hr; }
  sample->AddBuffer(buffer.Get());
  sample->SetSampleTime(pts);
  sample->SetSampleDuration(dur);
  hr = w->WriteSample(stream, sample.Get());
  if (FAILED(hr)) { SetError("WriteSample failed", hr); return hr; }
  return S_OK;
}

}

IB_API int32_t ib_version(void) { return 2; }

IB_API const char* ib_last_error(void) {
  std::lock_guard<std::mutex> lock(g_mutex);
  t_error_copy = g_error;
  return t_error_copy.c_str();
}

IB_API void* ib_alloc(int64_t size) { return size > 0 ? std::malloc(static_cast<size_t>(size)) : nullptr; }

IB_API void ib_free(void* ptr) { std::free(ptr); }

IB_API int64_t ib_free_space(const char* dir_utf8) {
  const std::wstring dir = Widen(dir_utf8);
  if (dir.empty()) { SetErrorText("invalid path"); return -1; }
  ULARGE_INTEGER available;
  if (!GetDiskFreeSpaceExW(dir.c_str(), &available, nullptr, nullptr)) {
    SetError("GetDiskFreeSpaceExW failed", HRESULT_FROM_WIN32(GetLastError()));
    return -1;
  }
  return static_cast<int64_t>(available.QuadPart);
}

IB_API void* ib_audio_open(const char* path_utf8, ib_audio_info* info) {
  const std::wstring path = Widen(path_utf8);
  if (path.empty()) { SetErrorText("invalid path"); return nullptr; }
  if (!AcquireMf()) return nullptr;
  auto* d = new AudioDecoder();
  auto fail = [&](const char* what, HRESULT hr) -> void* {
    SetError(what, hr);
    delete d;
    ReleaseMf();
    return nullptr;
  };
  HRESULT hr = MFCreateSourceReaderFromURL(path.c_str(), nullptr, &d->reader);
  if (FAILED(hr)) return fail("cannot open audio file", hr);
  d->reader->SetStreamSelection(static_cast<DWORD>(MF_SOURCE_READER_ALL_STREAMS), FALSE);
  hr = d->reader->SetStreamSelection(static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM), TRUE);
  if (FAILED(hr)) return fail("file has no audio stream", hr);
  ComPtr<IMFMediaType> native_type;
  if (SUCCEEDED(d->reader->GetNativeMediaType(static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM), 0, &native_type))) {
    GUID subtype = GUID_NULL;
    native_type->GetGUID(MF_MT_SUBTYPE, &subtype);
    d->compressed = !(subtype == MFAudioFormat_PCM || subtype == MFAudioFormat_Float);
  }
  ComPtr<IMFMediaType> partial;
  MFCreateMediaType(&partial);
  partial->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
  partial->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_Float);
  hr = d->reader->SetCurrentMediaType(static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM), nullptr, partial.Get());
  if (FAILED(hr)) return fail("cannot decode audio to float PCM", hr);
  ComPtr<IMFMediaType> current;
  hr = d->reader->GetCurrentMediaType(static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM), &current);
  if (FAILED(hr)) return fail("GetCurrentMediaType failed", hr);
  UINT32 rate = 0, channels = 0, bits = 0;
  current->GetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, &rate);
  current->GetUINT32(MF_MT_AUDIO_NUM_CHANNELS, &channels);
  current->GetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, &bits);
  if (rate == 0 || channels == 0 || channels > 8 || bits != 32) return fail("unsupported decoded audio format", E_FAIL);
  d->sample_rate = static_cast<int32_t>(rate);
  d->channels = static_cast<int32_t>(channels);
  int64_t duration_us = 0;
  PROPVARIANT var;
  PropVariantInit(&var);
  if (SUCCEEDED(d->reader->GetPresentationAttribute(static_cast<DWORD>(MF_SOURCE_READER_MEDIASOURCE), MF_PD_DURATION, &var)) &&
      var.vt == VT_UI8) {
    duration_us = static_cast<int64_t>(var.uhVal.QuadPart / 10);
  }
  PropVariantClear(&var);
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
  if (d == nullptr || dst == nullptr || max_frames <= 0) { SetErrorText("invalid arguments"); return -1; }
  EnsureCom();
  int32_t written = 0;
  while (written < max_frames) {
    if (FAILED(FillPending(d))) return -1;
    const size_t avail_frames = (d->pending.size() - d->pending_pos) / static_cast<size_t>(d->channels);
    if (avail_frames == 0) break;
    const size_t take = avail_frames < static_cast<size_t>(max_frames - written) ? avail_frames : static_cast<size_t>(max_frames - written);
    const size_t count = take * static_cast<size_t>(d->channels);
    std::memcpy(dst + static_cast<size_t>(written) * static_cast<size_t>(d->channels), d->pending.data() + d->pending_pos,
                count * sizeof(float));
    d->pending_pos += count;
    written += static_cast<int32_t>(take);
  }
  return written;
}

IB_API int32_t ib_audio_seek(void* handle, int64_t position_us) {
  auto* d = static_cast<AudioDecoder*>(handle);
  if (d == nullptr || position_us < 0) { SetErrorText("invalid arguments"); return -1; }
  EnsureCom();
  const int64_t target_frames = FramesFor100ns(position_us * 10, d->sample_rate);
  const int64_t seek_us = d->compressed ? 0 : position_us;
  PROPVARIANT var;
  InitPropVariantFromInt64(seek_us * 10, &var);
  HRESULT hr = d->reader->SetCurrentPosition(GUID_NULL, var);
  PropVariantClear(&var);
  if (FAILED(hr)) { SetError("seek failed", hr); return -1; }
  d->pending.clear();
  d->pending_pos = 0;
  d->eof = false;
  if (d->compressed) {
    d->expected_frames = 0;
    d->skip_frames = target_frames;
  } else {
    d->expected_frames = target_frames;
    d->skip_frames = 0;
  }
  return 0;
}

IB_API void ib_audio_close(void* handle) {
  auto* d = static_cast<AudioDecoder*>(handle);
  if (d == nullptr) return;
  EnsureCom();
  delete d;
  ReleaseMf();
}

IB_API void* ib_encoder_open(const char* path_utf8, int32_t width, int32_t height, int32_t fps_num, int32_t fps_den,
                             int32_t video_kbps, int32_t sample_rate, int32_t channels, int32_t audio_kbps,
                             int32_t hardware) {
  const std::wstring path = Widen(path_utf8);
  if (path.empty()) { SetErrorText("invalid path"); return nullptr; }
  if (width < 16 || height < 16 || (width & 1) || (height & 1) || width > 4096 || height > 4096) {
    SetErrorText("width and height must be even and within 16..4096");
    return nullptr;
  }
  if (fps_num <= 0 || fps_den <= 0 || video_kbps <= 0) { SetErrorText("invalid frame rate or bitrate"); return nullptr; }
  if (channels < 0 || channels > 2 || (channels > 0 && sample_rate != 44100 && sample_rate != 48000)) {
    SetErrorText("audio must be mono/stereo at 44100 or 48000 Hz");
    return nullptr;
  }
  if (!AcquireMf()) return nullptr;
  auto* e = new Encoder();
  e->width = width;
  e->height = height;
  e->channels = channels;
  e->sample_rate = sample_rate;
  e->hardware = hardware != 0;
  e->has_audio = channels > 0;
  if (FAILED(ConfigureEncoder(e, path, fps_num, fps_den, video_kbps, audio_kbps))) {
    e->writer.Reset();
    delete e;
    ReleaseMf();
    DeleteFileW(path.c_str());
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
  EnsureCom();
  const DWORD size = static_cast<DWORD>(e->width) * static_cast<DWORD>(e->height) * 3u / 2u;
  std::vector<uint8_t> nv12(size);
  RgbaToNv12(rgba, stride, e->width, e->height, nv12.data());
  return FAILED(WriteBuffer(e->writer.Get(), e->video_stream, nv12.data(), size, pts_100ns, duration_100ns)) ? -1 : 0;
}

IB_API int32_t ib_encoder_audio(void* handle, const int16_t* pcm, int32_t frames, int64_t pts_100ns) {
  auto* e = static_cast<Encoder*>(handle);
  if (e == nullptr || !e->has_audio || pcm == nullptr || frames <= 0 || pts_100ns < 0) {
    SetErrorText("invalid audio arguments");
    return -1;
  }
  EnsureCom();
  const DWORD size = static_cast<DWORD>(frames) * static_cast<DWORD>(e->channels) * 2u;
  const int64_t dur = (static_cast<int64_t>(frames) * 10000000 + e->sample_rate / 2) / e->sample_rate;
  return FAILED(WriteBuffer(e->writer.Get(), e->audio_stream, pcm, size, pts_100ns, dur)) ? -1 : 0;
}

IB_API int32_t ib_encoder_finish(void* handle) {
  auto* e = static_cast<Encoder*>(handle);
  if (e == nullptr) { SetErrorText("invalid handle"); return -1; }
  EnsureCom();
  HRESULT hr = e->writer->Finalize();
  if (FAILED(hr)) SetError("Finalize failed", hr);
  e->writer.Reset();
  delete e;
  ReleaseMf();
  return FAILED(hr) ? -1 : 0;
}

IB_API void ib_encoder_abort(void* handle) {
  auto* e = static_cast<Encoder*>(handle);
  if (e == nullptr) return;
  EnsureCom();
  e->writer.Reset();
  delete e;
  ReleaseMf();
}

IB_API int32_t ib_encoder_is_hardware(void* handle) {
  auto* e = static_cast<Encoder*>(handle);
  return (e != nullptr && e->hardware) ? 1 : 0;
}

namespace {

struct Player {
  HWAVEOUT wave = nullptr;
  std::vector<int16_t> pcm;
  int32_t frames = 0;
  int32_t channels = 0;
  int32_t sample_rate = 0;
  WAVEHDR header{};
  bool prepared = false;
  int32_t start_frame = 0;
};

void PlayerReset(Player* p) {
  if (p->wave == nullptr) return;
  waveOutReset(p->wave);
  if (p->prepared) {
    waveOutUnprepareHeader(p->wave, &p->header, sizeof(WAVEHDR));
    p->prepared = false;
  }
}

}

IB_API void* ib_player_open(const int16_t* pcm, int32_t frames, int32_t sample_rate, int32_t channels) {
  if (pcm == nullptr || frames <= 0 || sample_rate <= 0 || channels < 1 || channels > 2) {
    SetErrorText("invalid player arguments");
    return nullptr;
  }
  auto* p = new Player();
  p->pcm.assign(pcm, pcm + static_cast<size_t>(frames) * static_cast<size_t>(channels));
  p->frames = frames;
  p->channels = channels;
  p->sample_rate = sample_rate;
  WAVEFORMATEX fmt{};
  fmt.wFormatTag = WAVE_FORMAT_PCM;
  fmt.nChannels = static_cast<WORD>(channels);
  fmt.nSamplesPerSec = static_cast<DWORD>(sample_rate);
  fmt.wBitsPerSample = 16;
  fmt.nBlockAlign = static_cast<WORD>(channels * 2);
  fmt.nAvgBytesPerSec = fmt.nSamplesPerSec * fmt.nBlockAlign;
  MMRESULT mm = waveOutOpen(&p->wave, WAVE_MAPPER, &fmt, 0, 0, CALLBACK_NULL);
  if (mm != MMSYSERR_NOERROR) {
    char buf[128];
    std::snprintf(buf, sizeof(buf), "no audio output device (waveOutOpen error %u)", static_cast<unsigned>(mm));
    SetErrorText(buf);
    delete p;
    return nullptr;
  }
  return p;
}

IB_API int32_t ib_player_play(void* handle, int32_t start_frame) {
  auto* p = static_cast<Player*>(handle);
  if (p == nullptr || start_frame < 0 || start_frame >= p->frames) { SetErrorText("invalid play position"); return -1; }
  PlayerReset(p);
  p->start_frame = start_frame;
  std::memset(&p->header, 0, sizeof(WAVEHDR));
  p->header.lpData = reinterpret_cast<LPSTR>(p->pcm.data() + static_cast<size_t>(start_frame) * static_cast<size_t>(p->channels));
  p->header.dwBufferLength = static_cast<DWORD>(p->frames - start_frame) * static_cast<DWORD>(p->channels) * 2u;
  MMRESULT mm = waveOutPrepareHeader(p->wave, &p->header, sizeof(WAVEHDR));
  if (mm != MMSYSERR_NOERROR) { SetErrorText("waveOutPrepareHeader failed"); return -1; }
  p->prepared = true;
  mm = waveOutWrite(p->wave, &p->header, sizeof(WAVEHDR));
  if (mm != MMSYSERR_NOERROR) { SetErrorText("waveOutWrite failed"); PlayerReset(p); return -1; }
  return 0;
}

IB_API int32_t ib_player_stop(void* handle) {
  auto* p = static_cast<Player*>(handle);
  if (p == nullptr) { SetErrorText("invalid handle"); return -1; }
  PlayerReset(p);
  return 0;
}

IB_API int64_t ib_player_position(void* handle) {
  auto* p = static_cast<Player*>(handle);
  if (p == nullptr || !p->prepared) return -1;
  MMTIME t{};
  t.wType = TIME_SAMPLES;
  if (waveOutGetPosition(p->wave, &t, sizeof(MMTIME)) != MMSYSERR_NOERROR || t.wType != TIME_SAMPLES) return -1;
  int64_t pos = static_cast<int64_t>(p->start_frame) + static_cast<int64_t>(t.u.sample);
  return pos > p->frames ? p->frames : pos;
}

IB_API int32_t ib_player_is_playing(void* handle) {
  auto* p = static_cast<Player*>(handle);
  if (p == nullptr || !p->prepared) return 0;
  return (p->header.dwFlags & WHDR_DONE) ? 0 : 1;
}

IB_API void ib_player_close(void* handle) {
  auto* p = static_cast<Player*>(handle);
  if (p == nullptr) return;
  PlayerReset(p);
  if (p->wave != nullptr) waveOutClose(p->wave);
  delete p;
}
