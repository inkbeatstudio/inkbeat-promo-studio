#pragma once

#include <stdint.h>

#ifdef __cplusplus
#define IB_EXTERN extern "C"
#else
#define IB_EXTERN
#endif

#if defined(_WIN32)
#ifdef INKBEAT_MEDIA_EXPORTS
#define IB_API IB_EXTERN __declspec(dllexport)
#else
#define IB_API IB_EXTERN __declspec(dllimport)
#endif
#else
#define IB_API IB_EXTERN __attribute__((visibility("default"), used))
#endif

typedef struct ib_audio_info {
  int32_t sample_rate;
  int32_t channels;
  int64_t duration_us;
  int32_t compressed;
} ib_audio_info;

IB_API int32_t ib_version(void);
IB_API const char* ib_last_error(void);
IB_API void* ib_alloc(int64_t size);
IB_API void ib_free(void* ptr);
IB_API int64_t ib_free_space(const char* dir_utf8);

IB_API void* ib_audio_open(const char* path_utf8, ib_audio_info* info);
IB_API int32_t ib_audio_read(void* handle, float* dst, int32_t max_frames);
IB_API int32_t ib_audio_seek(void* handle, int64_t position_us);
IB_API void ib_audio_close(void* handle);

IB_API void* ib_encoder_open(const char* path_utf8, int32_t width, int32_t height, int32_t fps_num,
                             int32_t fps_den, int32_t video_kbps, int32_t sample_rate, int32_t channels,
                             int32_t audio_kbps, int32_t hardware);
IB_API int32_t ib_encoder_video(void* handle, const uint8_t* rgba, int32_t stride, int64_t pts_100ns,
                                int64_t duration_100ns);
IB_API int32_t ib_encoder_audio(void* handle, const int16_t* pcm, int32_t frames, int64_t pts_100ns);
IB_API int32_t ib_encoder_finish(void* handle);
IB_API void ib_encoder_abort(void* handle);
IB_API int32_t ib_encoder_is_hardware(void* handle);

IB_API void* ib_player_open(const int16_t* pcm, int32_t frames, int32_t sample_rate, int32_t channels);
IB_API int32_t ib_player_play(void* handle, int32_t start_frame);
IB_API int32_t ib_player_stop(void* handle);
IB_API int64_t ib_player_position(void* handle);
IB_API int32_t ib_player_is_playing(void* handle);
IB_API void ib_player_close(void* handle);
