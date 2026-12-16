#ifndef VYSE_LINUX_MPV_PLANE_GEOMETRY_H_
#define VYSE_LINUX_MPV_PLANE_GEOMETRY_H_

#include <cstdint>
#include <limits>

namespace mpv {

// Scale is an unvalidated channel argument; 0 would divide by zero.
inline int32_t NormalizePlaneScale(int32_t scale) { return scale < 1 ? 1 : scale; }

// Floor, not truncate, so a negative origin biases the plane outward like the extent.
inline int32_t PlaneOriginUnits(int32_t position, int32_t scale) {
  const int32_t divisor = NormalizePlaneScale(scale);
  const int32_t quotient = position / divisor;
  return (position % divisor != 0 && position < 0) ? quotient - 1 : quotient;
}

// Measured from the floored origin so the far edge is not left short (the
// desktop shows through any gap). Must be a multiple of the buffer scale or
// wl_surface.commit raises a fatal invalid_size. 64-bit: inputs are unvalidated.
inline int32_t PlaneBufferExtent(int32_t position, int32_t extent, int32_t scale) {
  const int64_t block = NormalizePlaneScale(scale);
  const int64_t start = PlaneOriginUnits(position, scale);
  const int64_t far = static_cast<int64_t>(position) + extent;
  const int64_t end = far >= 0 ? (far + block - 1) / block : -((-far) / block);
  int64_t span = (end - start) * block;
  // A zero size is not accepted by the compositor either.
  if (span < block) span = block;
  // Largest multiple of the block that fits in an int32.
  const int64_t cap = (static_cast<int64_t>(std::numeric_limits<int32_t>::max()) / block) * block;
  if (span > cap) span = cap;
  return static_cast<int32_t>(span);
}

// `view_offset` is added after the divide: GTK coordinates are already logical.
// 64-bit and clamped: position can be INT32_MAX, and adding the offset would be UB.
inline int32_t PlaneSurfacePosition(int32_t position, int32_t scale, int32_t view_offset) {
  const int64_t sum = static_cast<int64_t>(PlaneOriginUnits(position, scale)) + view_offset;
  constexpr int64_t kMin = std::numeric_limits<int32_t>::min();
  constexpr int64_t kMax = std::numeric_limits<int32_t>::max();
  return static_cast<int32_t>(sum < kMin ? kMin : (sum > kMax ? kMax : sum));
}

}  // namespace mpv

#endif  // VYSE_LINUX_MPV_PLANE_GEOMETRY_H_
