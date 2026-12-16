// Kept free of JNI/Android includes so host test harnesses can compile it.
#ifndef VYSE_ASS_PACK_H
#define VYSE_ASS_PACK_H

#include <stddef.h>
#include <stdint.h>

#include "ass/ass.h"

// Denser frames fall back to the RGBA composite. Must match AssAtlasPipelineConfig.MAX_ATLAS_PAGES.
#define ASS_PACK_MAX_PAGES 4

// COMPOSITE flattens the frame into one premultiplied RGBA rect, bounding memory by frame area.
#define ASS_PACK_MODE_ATLAS 0
#define ASS_PACK_MODE_COMPOSITE 1

typedef struct {
  int mode;
  // ATLAS: row stride of every page. COMPOSITE: width of the RGBA rect.
  int atlasWidth;
  int quadCount;
  // Composite never drops content; it reports truncated == totalTiles only when nothing was written.
  int truncated;
  int requiredPages;
  int pageCount;
  int totalTiles;
  long long srcPixels;
  // COMPOSITE: pageHeights[0] = RGBA rect height, pageQuads[0] = 1.
  int pageHeights[ASS_PACK_MAX_PAGES];
  int pageQuads[ASS_PACK_MAX_PAGES];
} AssPackResult;

// When the buffers are too small nothing is written and requiredPages says how much to grow.
// Returns 0 only on allocation failure.
int ass_pack_frame(
    ASS_Image* image, uint8_t* atlasPixels, size_t atlasCap, int atlasMaxW, int atlasMaxH, float* vertices,
    size_t vertexCap, AssPackResult* out);

#endif  // VYSE_ASS_PACK_H
