#include "inkbeat_media.h"

#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <Foundation/Foundation.h>

#include <sys/statvfs.h>
#include <unistd.h>

#include <atomic>
#include <deque>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

namespace {

std::mutex g_mutex;
std::string g_error;
thread_local std::string t_error_copy;

void SetErrorText(const std::string& text) {
  std::lock_guard<std::mutex> lock(g_mutex);
  g_error = text;
}

void SetErrorNs(const char* what, NSError* error) {
  std::string text(what);
  if (error != nil) {
    const char* d = error.localizedDescription.UTF8String;
    if (d != nullptr) text += std::string(": ") + d;
  }
  SetErrorText(text);
}

NSURL* FileUrl(const char* path_utf8) {
  NSString* p = [NSString stringWithUTF8String:path_utf8];
  return p == nil ? nil : [NSURL fileURLWithPath:p];
}

struct AudioDecoder {
  AVAudioFile* file = nil;
  AVAudioPCMBuffer* buffer = nil;
  int32_t sample_rate = 0;
  int32_t channels = 0;
  AVAudioFramePosition length = 0;
};

struct Encoder {
  AVAssetWriter* writer = nil;
  AVAssetWriterInput* video = nil;
  AVAssetWriterInputPixelBufferAdaptor* adaptor = nil;
  AVAssetWriterInput* audio = nil;
  CMAudioFormatDescriptionRef audio_format = nullptr;
  std::string path;
  int32_t width = 0;
  int32_t height = 0;
  int32_t channels = 0;
  int32_t sample_rate = 0;
  bool has_audio = false;
  std::deque<CMSampleBufferRef> pending_audio;
  int64_t video_frames = 0;
  bool video_started = false;
  bool audio_finished = false;

  ~Encoder() {
    for (CMSampleBufferRef b : pending_audio) CFRelease(b);
    if (audio_format != nullptr) CFRelease(audio_format);
  }
};

bool WriterFailed(Encoder* e) {
  if (e->writer.status == AVAssetWriterStatusFailed || e->writer.status == AVAssetWriterStatusCancelled) {
    SetErrorNs("video writer failed", e->writer.error);
    return true;
  }
  return false;
}

bool DrainAudio(Encoder* e) {
  while (!e->pending_audio.empty() && e->audio.readyForMoreMediaData) {
    CMSampleBufferRef b = e->pending_audio.front();
    e->pending_audio.pop_front();
    const BOOL ok = [e->audio appendSampleBuffer:b];
    CFRelease(b);
    if (!ok) {
      SetErrorNs("cannot append audio", e->writer.error);
      return false;
    }
  }
  if (e->video_started && e->pending_audio.empty() && !e->audio_finished) {
    [e->audio markAsFinished];
    e->audio_finished = true;
  }
  return true;
}

bool WaitVideoReady(Encoder* e) {
  for (int i = 0; i < 30000; ++i) {
    if (e->audio != nil && !DrainAudio(e)) return false;
    if (e->video.readyForMoreMediaData) return true;
    if (WriterFailed(e)) return false;
    usleep(1000);
  }
  SetErrorText("video writer is not accepting frames (written " + std::to_string(e->video_frames) + ", audio queued " +
               std::to_string(e->pending_audio.size()) + ")");
  return false;
}

bool FlushAudio(Encoder* e) {
  for (int i = 0; i < 30000 && !e->pending_audio.empty(); ++i) {
    if (!DrainAudio(e)) return false;
    if (e->pending_audio.empty()) break;
    if (WriterFailed(e)) return false;
    usleep(1000);
  }
  if (!e->pending_audio.empty()) {
    SetErrorText("audio writer is not accepting data");
    return false;
  }
  return true;
}

void RemoveFile(const std::string& path) {
  if (!path.empty()) unlink(path.c_str());
}

struct PlayerState {
  std::atomic<bool> ended{true};
  std::atomic<int> generation{0};
};

struct Player {
  AVAudioEngine* engine = nil;
  AVAudioPlayerNode* node = nil;
  AVAudioFormat* format = nil;
  std::vector<int16_t> pcm;
  int32_t frames = 0;
  int32_t sample_rate = 0;
  int32_t channels = 0;
  int32_t start_frame = 0;
  bool started = false;
  std::shared_ptr<PlayerState> state = std::make_shared<PlayerState>();
};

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
  @autoreleasepool {
    if (path_utf8 == nullptr || path_utf8[0] == 0) {
      SetErrorText("invalid path");
      return nullptr;
    }
    NSURL* url = FileUrl(path_utf8);
    if (url == nil) {
      SetErrorText("invalid path");
      return nullptr;
    }
    NSError* error = nil;
    AVAudioFile* file = [[AVAudioFile alloc] initForReading:url
                                               commonFormat:AVAudioPCMFormatFloat32
                                                interleaved:YES
                                                      error:&error];
    if (file == nil) {
      SetErrorNs("cannot open audio file", error);
      return nullptr;
    }
    AVAudioFormat* fmt = file.processingFormat;
    const int32_t rate = static_cast<int32_t>(fmt.sampleRate);
    const int32_t channels = static_cast<int32_t>(fmt.channelCount);
    if (rate <= 0 || channels <= 0 || channels > 8) {
      SetErrorText("unsupported decoded audio format");
      return nullptr;
    }
    auto* d = new AudioDecoder();
    d->file = file;
    d->sample_rate = rate;
    d->channels = channels;
    d->length = file.length;
    NSNumber* formatId = file.fileFormat.settings[AVFormatIDKey];
    const bool compressed = formatId == nil || formatId.unsignedIntValue != kAudioFormatLinearPCM;
    if (info != nullptr) {
      info->sample_rate = rate;
      info->channels = channels;
      info->duration_us = d->length > 0 ? static_cast<int64_t>(d->length) * 1000000 / rate : 0;
      info->compressed = compressed ? 1 : 0;
    }
    return d;
  }
}

IB_API int32_t ib_audio_read(void* handle, float* dst, int32_t max_frames) {
  @autoreleasepool {
    auto* d = static_cast<AudioDecoder*>(handle);
    if (d == nullptr || dst == nullptr || max_frames <= 0) {
      SetErrorText("invalid arguments");
      return -1;
    }
    if (d->file.framePosition >= d->length) return 0;
    if (d->buffer == nil || d->buffer.frameCapacity < static_cast<AVAudioFrameCount>(max_frames)) {
      d->buffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:d->file.processingFormat
                                                frameCapacity:static_cast<AVAudioFrameCount>(max_frames)];
      if (d->buffer == nil) {
        SetErrorText("out of memory");
        return -1;
      }
    }
    NSError* error = nil;
    if (![d->file readIntoBuffer:d->buffer frameCount:static_cast<AVAudioFrameCount>(max_frames) error:&error]) {
      if (d->file.framePosition >= d->length) return 0;
      SetErrorNs("audio decode failed", error);
      return -1;
    }
    const AVAudioFrameCount got = d->buffer.frameLength;
    if (got == 0) return 0;
    const float* src = d->buffer.floatChannelData[0];
    std::memcpy(dst, src, static_cast<size_t>(got) * static_cast<size_t>(d->channels) * sizeof(float));
    return static_cast<int32_t>(got);
  }
}

IB_API int32_t ib_audio_seek(void* handle, int64_t position_us) {
  auto* d = static_cast<AudioDecoder*>(handle);
  if (d == nullptr || position_us < 0) {
    SetErrorText("invalid arguments");
    return -1;
  }
  AVAudioFramePosition frame = static_cast<AVAudioFramePosition>(position_us * d->sample_rate / 1000000);
  if (frame > d->length) frame = d->length;
  d->file.framePosition = frame;
  return 0;
}

IB_API void ib_audio_close(void* handle) {
  @autoreleasepool {
    delete static_cast<AudioDecoder*>(handle);
  }
}

IB_API void* ib_encoder_open(const char* path_utf8, int32_t width, int32_t height, int32_t fps_num, int32_t fps_den,
                             int32_t video_kbps, int32_t sample_rate, int32_t channels, int32_t audio_kbps,
                             int32_t hardware) {
  (void)hardware;
  @autoreleasepool {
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
    RemoveFile(path_utf8);
    NSError* error = nil;
    AVAssetWriter* writer = [AVAssetWriter assetWriterWithURL:FileUrl(path_utf8) fileType:AVFileTypeMPEG4 error:&error];
    if (writer == nil) {
      SetErrorNs("cannot create MP4 writer", error);
      return nullptr;
    }
    const double fps = static_cast<double>(fps_num) / fps_den;
    NSDictionary* compression = @{
      AVVideoAverageBitRateKey : @(video_kbps * 1000),
      AVVideoMaxKeyFrameIntervalKey : @(static_cast<int>(fps * 2 + 0.5)),
      AVVideoExpectedSourceFrameRateKey : @(fps),
      AVVideoProfileLevelKey : AVVideoProfileLevelH264HighAutoLevel,
      AVVideoAllowFrameReorderingKey : @NO,
    };
    NSDictionary* videoSettings = @{
      AVVideoCodecKey : AVVideoCodecTypeH264,
      AVVideoWidthKey : @(width),
      AVVideoHeightKey : @(height),
      AVVideoCompressionPropertiesKey : compression,
    };
    AVAssetWriterInput* video = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:videoSettings];
    video.expectsMediaDataInRealTime = NO;
    if (![writer canAddInput:video]) {
      SetErrorText("H.264 encoder rejected " + std::to_string(width) + "x" + std::to_string(height));
      return nullptr;
    }
    [writer addInput:video];
    NSDictionary* pixelAttrs = @{
      (NSString*)kCVPixelBufferPixelFormatTypeKey : @(kCVPixelFormatType_32BGRA),
      (NSString*)kCVPixelBufferWidthKey : @(width),
      (NSString*)kCVPixelBufferHeightKey : @(height),
    };
    AVAssetWriterInputPixelBufferAdaptor* adaptor =
        [AVAssetWriterInputPixelBufferAdaptor assetWriterInputPixelBufferAdaptorWithAssetWriterInput:video
                                                                         sourcePixelBufferAttributes:pixelAttrs];
    auto* e = new Encoder();
    e->path = path_utf8;
    e->writer = writer;
    e->video = video;
    e->adaptor = adaptor;
    e->width = width;
    e->height = height;
    e->has_audio = sample_rate > 0 && channels > 0;
    e->sample_rate = sample_rate;
    e->channels = channels;
    if (e->has_audio) {
      NSDictionary* audioSettings = @{
        AVFormatIDKey : @(kAudioFormatMPEG4AAC),
        AVSampleRateKey : @(sample_rate),
        AVNumberOfChannelsKey : @(channels),
        AVEncoderBitRateKey : @(audio_kbps * 1000),
      };
      AVAssetWriterInput* audio = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeAudio outputSettings:audioSettings];
      audio.expectsMediaDataInRealTime = NO;
      if (![writer canAddInput:audio]) {
        SetErrorText("AAC encoder rejected settings");
        delete e;
        return nullptr;
      }
      [writer addInput:audio];
      e->audio = audio;
      AudioStreamBasicDescription asbd{};
      asbd.mSampleRate = sample_rate;
      asbd.mFormatID = kAudioFormatLinearPCM;
      asbd.mFormatFlags = kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked;
      asbd.mBytesPerPacket = static_cast<UInt32>(2 * channels);
      asbd.mFramesPerPacket = 1;
      asbd.mBytesPerFrame = static_cast<UInt32>(2 * channels);
      asbd.mChannelsPerFrame = static_cast<UInt32>(channels);
      asbd.mBitsPerChannel = 16;
      if (CMAudioFormatDescriptionCreate(kCFAllocatorDefault, &asbd, 0, nullptr, 0, nullptr, nullptr, &e->audio_format) != noErr) {
        SetErrorText("cannot describe audio format");
        delete e;
        return nullptr;
      }
    }
    if (![writer startWriting]) {
      SetErrorNs("cannot start MP4 writer", writer.error);
      delete e;
      RemoveFile(path_utf8);
      return nullptr;
    }
    [writer startSessionAtSourceTime:kCMTimeZero];
    return e;
  }
}

IB_API int32_t ib_encoder_video(void* handle, const uint8_t* rgba, int32_t stride, int64_t pts_100ns,
                                int64_t duration_100ns) {
  @autoreleasepool {
    auto* e = static_cast<Encoder*>(handle);
    if (e == nullptr || rgba == nullptr || stride < e->width * 4 || duration_100ns <= 0 || pts_100ns < 0) {
      SetErrorText("invalid video frame arguments");
      return -1;
    }
    e->video_started = true;
    if (!WaitVideoReady(e)) return -1;
    CVPixelBufferPoolRef pool = e->adaptor.pixelBufferPool;
    CVPixelBufferRef pb = nullptr;
    CVReturn cr = pool != nullptr ? CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pb)
                                  : CVPixelBufferCreate(kCFAllocatorDefault, e->width, e->height, kCVPixelFormatType_32BGRA, nullptr, &pb);
    if (cr != kCVReturnSuccess || pb == nullptr) {
      SetErrorText("cannot allocate video frame");
      return -1;
    }
    CVPixelBufferLockBaseAddress(pb, 0);
    auto* base = static_cast<uint8_t*>(CVPixelBufferGetBaseAddress(pb));
    const size_t row_bytes = CVPixelBufferGetBytesPerRow(pb);
    for (int32_t y = 0; y < e->height; ++y) {
      const uint8_t* src = rgba + static_cast<size_t>(y) * static_cast<size_t>(stride);
      uint8_t* dst = base + static_cast<size_t>(y) * row_bytes;
      for (int32_t x = 0; x < e->width; ++x) {
        dst[x * 4] = src[x * 4 + 2];
        dst[x * 4 + 1] = src[x * 4 + 1];
        dst[x * 4 + 2] = src[x * 4];
        dst[x * 4 + 3] = 255;
      }
    }
    CVPixelBufferUnlockBaseAddress(pb, 0);
    const BOOL ok = [e->adaptor appendPixelBuffer:pb withPresentationTime:CMTimeMake(pts_100ns, 10000000)];
    CVPixelBufferRelease(pb);
    if (!ok) {
      SetErrorNs("cannot append video frame", e->writer.error);
      return -1;
    }
    e->video_frames++;
    if (e->audio != nil && !DrainAudio(e)) return -1;
    return 0;
  }
}

IB_API int32_t ib_encoder_audio(void* handle, const int16_t* pcm, int32_t frames, int64_t pts_100ns) {
  @autoreleasepool {
    auto* e = static_cast<Encoder*>(handle);
    if (e == nullptr || !e->has_audio || pcm == nullptr || frames <= 0 || pts_100ns < 0) {
      SetErrorText("invalid audio arguments");
      return -1;
    }
    if (e->audio_finished) {
      SetErrorText("audio must be written before the first video frame");
      return -1;
    }
    const size_t bytes = static_cast<size_t>(frames) * static_cast<size_t>(e->channels) * 2;
    CMBlockBufferRef block = nullptr;
    OSStatus st = CMBlockBufferCreateWithMemoryBlock(kCFAllocatorDefault, nullptr, bytes, kCFAllocatorDefault, nullptr, 0,
                                                     bytes, kCMBlockBufferAssureMemoryNowFlag, &block);
    if (st != noErr || block == nullptr) {
      SetErrorText("cannot allocate audio block");
      return -1;
    }
    CMBlockBufferReplaceDataBytes(pcm, block, 0, bytes);
    const int64_t pts_samples = (pts_100ns * e->sample_rate + 5000000) / 10000000;
    CMSampleBufferRef sample = nullptr;
    st = CMAudioSampleBufferCreateReadyWithPacketDescriptions(kCFAllocatorDefault, block, e->audio_format, frames,
                                                              CMTimeMake(pts_samples, e->sample_rate), nullptr, &sample);
    CFRelease(block);
    if (st != noErr || sample == nullptr) {
      SetErrorText("cannot create audio sample");
      return -1;
    }
    e->pending_audio.push_back(sample);
    if (WriterFailed(e)) return -1;
    return DrainAudio(e) ? 0 : -1;
  }
}

IB_API int32_t ib_encoder_finish(void* handle) {
  @autoreleasepool {
    auto* e = static_cast<Encoder*>(handle);
    if (e == nullptr) {
      SetErrorText("invalid handle");
      return -1;
    }
    [e->video markAsFinished];
    if (e->audio != nil && !e->audio_finished) {
      e->video_started = true;
      if (!FlushAudio(e)) {
        [e->writer cancelWriting];
        RemoveFile(e->path);
        delete e;
        return -1;
      }
      if (!e->audio_finished) {
        [e->audio markAsFinished];
        e->audio_finished = true;
      }
    }
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [e->writer finishWritingWithCompletionHandler:^{
      dispatch_semaphore_signal(done);
    }];
    const long waited = dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 120LL * NSEC_PER_SEC));
    bool ok = waited == 0 && e->writer.status == AVAssetWriterStatusCompleted;
    if (!ok) {
      SetErrorNs("cannot finalize MP4", e->writer.error);
      if (waited != 0) [e->writer cancelWriting];
      RemoveFile(e->path);
    }
    delete e;
    return ok ? 0 : -1;
  }
}

IB_API void ib_encoder_abort(void* handle) {
  @autoreleasepool {
    auto* e = static_cast<Encoder*>(handle);
    if (e == nullptr) return;
    if (e->writer.status == AVAssetWriterStatusWriting) [e->writer cancelWriting];
    RemoveFile(e->path);
    delete e;
  }
}

IB_API int32_t ib_encoder_is_hardware(void* handle) { return handle != nullptr ? 1 : 0; }

IB_API void* ib_player_open(const int16_t* pcm, int32_t frames, int32_t sample_rate, int32_t channels) {
  @autoreleasepool {
    if (pcm == nullptr || frames <= 0 || sample_rate <= 0 || channels <= 0 || channels > 2) {
      SetErrorText("invalid player arguments");
      return nullptr;
    }
    NSError* error = nil;
    AVAudioSession* session = [AVAudioSession sharedInstance];
    [session setCategory:AVAudioSessionCategoryPlayback error:&error];
    [session setActive:YES error:&error];
    AVAudioFormat* format = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:sample_rate
                                                                          channels:static_cast<AVAudioChannelCount>(channels)];
    if (format == nil) {
      SetErrorText("unsupported audio output format");
      return nullptr;
    }
    auto* p = new Player();
    p->pcm.assign(pcm, pcm + static_cast<size_t>(frames) * static_cast<size_t>(channels));
    p->frames = frames;
    p->sample_rate = sample_rate;
    p->channels = channels;
    p->format = format;
    p->engine = [[AVAudioEngine alloc] init];
    p->node = [[AVAudioPlayerNode alloc] init];
    [p->engine attachNode:p->node];
    [p->engine connect:p->node to:p->engine.mainMixerNode format:format];
    [p->engine prepare];
    return p;
  }
}

IB_API int32_t ib_player_play(void* handle, int32_t start_frame) {
  @autoreleasepool {
    auto* p = static_cast<Player*>(handle);
    if (p == nullptr || start_frame < 0 || start_frame >= p->frames) {
      SetErrorText("invalid play position");
      return -1;
    }
    const int generation = p->state->generation.fetch_add(1) + 1;
    [p->node stop];
    NSError* error = nil;
    if (!p->engine.isRunning && ![p->engine startAndReturnError:&error]) {
      SetErrorNs("cannot start audio output", error);
      return -1;
    }
    const AVAudioFrameCount count = static_cast<AVAudioFrameCount>(p->frames - start_frame);
    AVAudioPCMBuffer* buffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:p->format frameCapacity:count];
    if (buffer == nil) {
      SetErrorText("out of memory");
      return -1;
    }
    buffer.frameLength = count;
    float* const* out = buffer.floatChannelData;
    const int16_t* src = p->pcm.data() + static_cast<size_t>(start_frame) * static_cast<size_t>(p->channels);
    for (AVAudioFrameCount i = 0; i < count; ++i) {
      for (int32_t c = 0; c < p->channels; ++c) {
        out[c][i] = src[static_cast<size_t>(i) * static_cast<size_t>(p->channels) + static_cast<size_t>(c)] / 32768.0f;
      }
    }
    p->start_frame = start_frame;
    p->state->ended.store(false);
    std::shared_ptr<PlayerState> state = p->state;
    [p->node scheduleBuffer:buffer
                     atTime:nil
                    options:0
     completionCallbackType:AVAudioPlayerNodeCompletionDataPlayedBack
          completionHandler:^(AVAudioPlayerNodeCompletionCallbackType) {
            if (state->generation.load() == generation) state->ended.store(true);
          }];
    [p->node play];
    p->started = true;
    return 0;
  }
}

IB_API int32_t ib_player_stop(void* handle) {
  @autoreleasepool {
    auto* p = static_cast<Player*>(handle);
    if (p == nullptr) {
      SetErrorText("invalid handle");
      return -1;
    }
    p->state->generation.fetch_add(1);
    p->state->ended.store(true);
    [p->node stop];
    return 0;
  }
}

IB_API int64_t ib_player_position(void* handle) {
  @autoreleasepool {
    auto* p = static_cast<Player*>(handle);
    if (p == nullptr || !p->started) return -1;
    AVAudioTime* nodeTime = p->node.lastRenderTime;
    AVAudioTime* playerTime = nodeTime == nil ? nil : [p->node playerTimeForNodeTime:nodeTime];
    int64_t pos = p->start_frame;
    if (playerTime != nil && playerTime.sampleTimeValid) {
      const double scale = playerTime.sampleRate > 0 ? p->sample_rate / playerTime.sampleRate : 1.0;
      const int64_t played = static_cast<int64_t>(playerTime.sampleTime * scale);
      if (played > 0) pos += played;
    }
    if (pos > p->frames) pos = p->frames;
    return pos;
  }
}

IB_API int32_t ib_player_is_playing(void* handle) {
  auto* p = static_cast<Player*>(handle);
  if (p == nullptr || !p->started) return 0;
  return p->state->ended.load() ? 0 : 1;
}

IB_API void ib_player_close(void* handle) {
  @autoreleasepool {
    auto* p = static_cast<Player*>(handle);
    if (p == nullptr) return;
    p->state->generation.fetch_add(1);
    [p->node stop];
    [p->engine stop];
    delete p;
  }
}
