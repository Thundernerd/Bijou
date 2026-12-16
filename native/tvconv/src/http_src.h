#ifndef VTC_HTTP_SRC_H
#define VTC_HTTP_SRC_H

#include <stdint.h>
#include <stddef.h>

typedef struct http_src http_src;

/* [headers]: extra "Name: value\r\n" lines, or NULL. Reads give up once *[stop] is set. */
http_src *http_src_new(const char *url, const char *headers, int timeout_ms, const volatile int *stop);
void http_src_free(http_src *s);

int http_src_open(http_src *s, char *err, size_t errlen);

/* 0 at the end, -1 on error (after retries), -2 when stopped. */
int http_src_read(http_src *s, uint8_t *buf, int len);

/* Forward jumps under 1 MiB are read through; anything else opens a new request lazily. */
int http_src_seek(http_src *s, int64_t pos);

int64_t http_src_size(const http_src *s);
int64_t http_src_pos(const http_src *s);
int64_t http_src_bytes(const http_src *s);
const char *http_src_type(const http_src *s);
const char *http_src_error(const http_src *s);

#endif
