/*
 * Remuxes a film to HLS/MPEG-TS on 127.0.0.1 for TV players that can't play it directly.
 * Thread-safe. Returned strings are JSON, owned by the caller and freed with vtc_free.
 * "Blocking" calls read the film and can take seconds: call them off the UI thread.
 */
#ifndef VTC_H
#define VTC_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#if defined(_WIN32)
#define VTC_API __declspec(dllexport)
#else
#define VTC_API __attribute__((visibility("default")))
#endif

/* Every served path starts with /<key>/; anything else gets a 404. Idempotent. */
VTC_API char *vtc_start(const char *ca_file);

/* Blocking. */
VTC_API char *vtc_probe(const char *url, const char *options_json);

/* Blocking. [index_budget] in the plan: max bytes read to find keyframes; past it the film is cut
 * by time and sought by bytes. */
VTC_API char *vtc_open(const char *url, const char *plan_json);

VTC_API void vtc_close(const char *id);

VTC_API char *vtc_status(const char *id);

VTC_API char *vtc_subtitles(const char *id, int stream, int64_t since_ms, int max);

VTC_API char *vtc_log(void);

VTC_API void vtc_free(char *s);

#ifdef __cplusplus
}
#endif

#endif /* VTC_H */
