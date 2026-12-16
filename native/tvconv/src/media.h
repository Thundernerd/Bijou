#ifndef VTC_MEDIA_H
#define VTC_MEDIA_H

#include <libavformat/avformat.h>

#include "http_src.h"
#include "util.h"

typedef struct {
  http_src *src;
  AVFormatContext *fmt;
  AVIOContext *io;
  volatile int stop;
  volatile int jump;     /* the producer must drop what it reads and start elsewhere */
  int64_t budget_until;  /* while > 0: reads fail once the network has given this many bytes */
  int custom_io_owned;
} input;

/* [name]: the file name, for FFmpeg to guess the container by. */
input *input_open(const char *url, const char *headers, const char *name, int timeout_ms, char *err, size_t errlen);
void input_close(input *in);

/* Falls back to the longest track: MP4 read without stream analysis has no container duration. */
int64_t media_duration_us(const AVFormatContext *f);

char *media_probe_json(input *in);

/* From the file's index, in the stream's time base. 0: no usable index. [by_dts]: decode times
 * (MP4) rather than presentation times (Matroska). */
int media_keyframes(input *in, int vidx, int64_t budget, int64_t **out, int *by_dts);

const void *media_dovi(const AVStream *st);

void media_video_info(const AVCodecParameters *par, int *profile, int *level, int *bit_depth);

#endif
