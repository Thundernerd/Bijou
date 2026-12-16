// Fake libSDL2 for older webOS: before webOS 26 the media library (NDL) asks SDL for the app's
// exported window, and with no SDL window any playback killed the app. Loaded at startup via
// tool/webos/older.sh (loading it later is too late on webOS 6-25). Approach and call list follow
// an open BSD-3-Clause project that runs LG's Flutter apps on older webOS.

#define _GNU_SOURCE

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define EXPORT __attribute__((visibility("default")))

static char vyse_window[256];

#define VYSE_NO_WINDOW "_vyse_sound_only_"

// "" or NULL means audio only.
EXPORT void VyseSdlUseWindow(const char *id) {
  if (id != NULL && id[0] != '\0') {
    strncpy(vyse_window, id, sizeof vyse_window - 1);
    vyse_window[sizeof vyse_window - 1] = '\0';
  } else {
    vyse_window[0] = '\0';
  }
  fprintf(stderr, "[vyse] media: the next player shows its picture in %s\n", vyse_window[0] != '\0' ? vyse_window : "no window (sound alone)");
}

typedef struct {
  int x, y, w, h;
} vyse_rect;

// NDL only checks the window pointer is non-null.
static int vyse_fake_window;

EXPORT void *SDL_GL_GetCurrentWindow(void) {
  fprintf(stderr, "[vyse] media asked SDL: the current window\n");
  return &vyse_fake_window;
}

EXPORT void *SDL_GetWindowFromID(uint32_t id) {
  fprintf(stderr, "[vyse] media asked SDL: window %u\n", id);
  return &vyse_fake_window;
}

EXPORT void SDL_GetWindowSize(void *window, int *w, int *h) {
  (void)window;
  if (w != NULL) *w = 1920;
  if (h != NULL) *h = 1080;
}

EXPORT const char *SDL_GetError(void) { return ""; }

// The caller frees the result, as with real SDL.
EXPORT const char *SDL_webOSCreateExportedWindow(int type) {
  const char *id = vyse_window[0] != '\0' ? vyse_window : VYSE_NO_WINDOW;
  fprintf(stderr, "[vyse] media asked SDL: an exported window (type %d), given %s\n", type, id);
  return strdup(id);
}

EXPORT int SDL_webOSSetExportedWindow(const char *id, vyse_rect *src, vyse_rect *dst) {
  (void)src;
  if (dst != NULL) {
    fprintf(stderr, "[vyse] media asked SDL: place %s at %d,%d %dx%d (left to the app)\n", id != NULL ? id : "", dst->x, dst->y, dst->w, dst->h);
  }
  return 1;  // SDL_TRUE
}

EXPORT int SDL_webOSExportedSetProperty(const char *id, const char *name, const char *value) {
  fprintf(stderr, "[vyse] media asked SDL: %s's %s = %s (left to the app)\n", id != NULL ? id : "", name != NULL ? name : "", value != NULL ? value : "");
  return 1;
}

// Stubbed so unforeseen calls succeed instead of crashing; the embedder places the window.
EXPORT int SDL_webOSExportedSetCropRegion(const char *id, vyse_rect *org, vyse_rect *src, vyse_rect *dst) {
  (void)org;
  (void)src;
  (void)dst;
  fprintf(stderr, "[vyse] media asked SDL: crop %s (left to the app)\n", id != NULL ? id : "");
  return 1;
}

EXPORT int SDL_webOSGetPanelResolution(int *width, int *height) {
  fprintf(stderr, "[vyse] media asked SDL: the panel's size\n");
  if (width != NULL) *width = 1920;
  if (height != NULL) *height = 1080;
  return 1;
}

EXPORT int SDL_webOSGetRefreshRate(int *rate) {
  fprintf(stderr, "[vyse] media asked SDL: the refresh rate\n");
  if (rate != NULL) *rate = 60;
  return 1;
}

EXPORT void SDL_webOSDestroyExportedWindow(const char *id) {
  fprintf(stderr, "[vyse] media asked SDL: remove %s (left to the app)\n", id != NULL ? id : "");
}
