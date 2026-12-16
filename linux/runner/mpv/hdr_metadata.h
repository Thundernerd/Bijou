#ifndef VYSE_LINUX_MPV_HDR_METADATA_H_
#define VYSE_LINUX_MPV_HDR_METADATA_H_

#include <cstdint>

// Deliberately free of Wayland and GTK so the protocol validation is testable
// without a display server.

namespace mpv {

enum class SourceTransfer { kSdr, kPq, kHlg };

enum class SourcePrimaries { kOther, kBt2020 };

// A zero luminance field means the source did not carry it. Colorimetry must
// come from the stream, not a setting, or the compositor undoes a transform that
// was never applied.
struct HdrMetadata {
  SourceTransfer transfer = SourceTransfer::kSdr;
  SourcePrimaries primaries = SourcePrimaries::kOther;
  uint32_t max_cll = 0;        // nits, maximum content light level
  uint32_t max_fall = 0;       // nits, maximum frame-average light level
  uint32_t max_luminance = 0;  // nits, mastering display maximum
  double min_luminance = 0.0;  // nits, mastering display minimum
};

inline bool operator==(const HdrMetadata& a, const HdrMetadata& b) {
  return a.transfer == b.transfer && a.primaries == b.primaries && a.max_cll == b.max_cll && a.max_fall == b.max_fall &&
         a.max_luminance == b.max_luminance && a.min_luminance == b.min_luminance;
}

inline bool operator!=(const HdrMetadata& a, const HdrMetadata& b) { return !(a == b); }

inline bool SourceIsHdr(const HdrMetadata& metadata) { return metadata.transfer != SourceTransfer::kSdr; }

// kCompositor: declare source metadata and let the compositor tone-map.
// kPlayer: mpv tone-maps to the display peak and declares that peak.
enum class HdrToneMapping { kCompositor, kPlayer };

// Per-curve primary colour volume maxima; mixing them up trips a fatal
// invalid_luminance at create().
constexpr uint32_t kPqMaxLuminanceNits = 10000;
constexpr uint32_t kHlgMaxLuminanceNits = 1000;

constexpr uint32_t kMinLuminanceScale = 10000;

// 0.005 cd/m² (PQ and HLG floor) in the protocol's scaled units.
constexpr uint32_t kPrimaryVolumeMinScaled = 50;

inline uint32_t PrimaryVolumeMaxNits(SourceTransfer transfer) {
  switch (transfer) {
    case SourceTransfer::kHlg:
      return kHlgMaxLuminanceNits;
    case SourceTransfer::kPq:
    case SourceTransfer::kSdr:
      break;
  }
  return kPqMaxLuminanceNits;
}

struct CompositorLuminanceSupport {
  // feature.set_mastering_display_primaries.
  bool mastering = false;
  bool extended_target_volume = false;
  uint32_t interface_version = 1;
};

struct HdrLuminancePlan {
  bool send_mastering = false;
  uint32_t mastering_min_scaled = 0;
  uint32_t mastering_max = 0;
  bool send_max_cll = false;
  uint32_t max_cll = 0;
  bool send_max_fall = false;
  uint32_t max_fall = 0;
};

inline uint32_t ScaleMinLuminance(double nits) {
  if (!(nits > 0.0)) return 0;
  const double scaled = nits * static_cast<double>(kMinLuminanceScale) + 0.5;
  if (scaled >= static_cast<double>(UINT32_MAX)) return UINT32_MAX;
  return static_cast<uint32_t>(scaled);
}

// v1 range is (min, max]. 64-bit so a corrupt value cannot overflow the multiply.
inline bool LuminanceInMasteringRange(uint32_t value_nits, uint32_t min_lum_scaled, uint32_t max_lum_nits) {
  if (value_nits > max_lum_nits) return false;
  return static_cast<uint64_t>(value_nits) * kMinLuminanceScale > min_lum_scaled;
}

// Every constraint here is a protocol error on create() that disconnects the
// whole client, and real content violates them, so the stream is never trusted.
inline HdrLuminancePlan PlanHdrLuminance(const HdrMetadata& metadata, const CompositorLuminanceSupport& support) {
  HdrLuminancePlan plan;

  const uint32_t volume_max = PrimaryVolumeMaxNits(metadata.transfer);

  // Without extended_target_volume the mastering range must lie inside the
  // primary colour volume at both ends. Clamp rather than drop: the mastering max
  // is the compositor's fallback peak when there is no MaxCLL.
  const uint32_t mastering_ceiling = support.extended_target_volume ? kPqMaxLuminanceNits : volume_max;
  const uint32_t mastering_floor_scaled = support.extended_target_volume ? 0 : kPrimaryVolumeMinScaled;
  uint32_t mastering_max = metadata.max_luminance;
  if (mastering_max > mastering_ceiling) mastering_max = mastering_ceiling;
  uint32_t mastering_min_scaled = ScaleMinLuminance(metadata.min_luminance);
  if (mastering_min_scaled < mastering_floor_scaled) mastering_min_scaled = mastering_floor_scaled;
  if (support.mastering && mastering_max > 0 &&
      static_cast<uint64_t>(mastering_max) * kMinLuminanceScale > mastering_min_scaled) {
    plan.send_mastering = true;
    plan.mastering_min_scaled = mastering_min_scaled;
    plan.mastering_max = mastering_max;
  }

  plan.send_max_cll = metadata.max_cll > 0;
  plan.max_cll = metadata.max_cll;
  plan.send_max_fall = metadata.max_fall > 0;
  plan.max_fall = metadata.max_fall;

  // An unset mastering range takes the primary colour volume's range.
  const uint32_t range_max = plan.send_mastering ? plan.mastering_max : volume_max;
  const uint32_t range_min_scaled = plan.send_mastering ? plan.mastering_min_scaled : 0;

  // Light levels above the curve's volume max are invalid in every version, even
  // when extended_target_volume lets the mastering range go higher.
  if (plan.send_max_cll && plan.max_cll > volume_max) plan.send_max_cll = false;
  if (plan.send_max_fall && plan.max_fall > volume_max) plan.send_max_fall = false;

  // Version 1 additionally requires both to sit inside the mastering range;
  // version 2 dropped that.
  if (support.interface_version < 2) {
    if (plan.send_max_cll && !LuminanceInMasteringRange(plan.max_cll, range_min_scaled, range_max)) {
      plan.send_max_cll = false;
    }
    if (plan.send_max_fall && !LuminanceInMasteringRange(plan.max_fall, range_min_scaled, range_max)) {
      plan.send_max_fall = false;
    }
  }

  // max_fall <= max_cll applies only while both are set, so check after the drops.
  if (plan.send_max_cll && plan.send_max_fall && plan.max_fall > plan.max_cll) {
    plan.send_max_fall = false;
  }
  return plan;
}

inline HdrMetadata DescribeTonemappedTo(const HdrMetadata& source, uint32_t peak_nits) {
  HdrMetadata described = source;
  if (peak_nits == 0) return described;
  const uint32_t volume_max = PrimaryVolumeMaxNits(source.transfer);
  if (peak_nits > volume_max) peak_nits = volume_max;
  described.max_luminance = peak_nits;
  described.max_cll = peak_nits;
  described.max_fall = (source.max_fall > 0 && source.max_fall <= peak_nits) ? source.max_fall : 0;
  return described;
}

// Headroom, not transfer function: since KWin 6.7 the preferred description is
// gamma 2.2 even on HDR outputs. Half a stop because KWin dims SDR white in
// software (200 over 161 at 80%). 64-bit multiply avoids overflow and rounding.
inline bool OutputHasHdrHeadroom(uint32_t max_luminance, uint32_t reference_luminance) {
  if (reference_luminance == 0) return false;
  return static_cast<uint64_t>(max_luminance) * 2 >= static_cast<uint64_t>(reference_luminance) * 3;
}

struct CompositorColorSupport {
  bool bt2020 = false;
  bool pq = false;
  bool hlg = false;
};

// Naming an unadvertised curve is a fatal invalid_tf that disconnects the client.
inline bool SourceIsDescribable(const HdrMetadata& metadata, const CompositorColorSupport& support) {
  if (!SourceIsHdr(metadata)) return false;
  if (metadata.primaries != SourcePrimaries::kBt2020 || !support.bt2020) return false;
  switch (metadata.transfer) {
    case SourceTransfer::kPq:
      return support.pq;
    case SourceTransfer::kHlg:
      return support.hlg;
    case SourceTransfer::kSdr:
      break;
  }
  return false;
}

struct HdrInputs {
  bool allowed = false;              // the app's permission (the hdr-enabled setting)
  bool client_can_describe = false;  // 10-bit plane, colour-managed surface, advertised curve
  bool output_is_hdr = false;        // the output offers headroom above reference white
  bool source_describable = false;   // this source's curve and gamut are both advertised
  HdrToneMapping requested = HdrToneMapping::kCompositor;
  uint32_t display_peak_nits = 0;  // the output's peak while in HDR; 0 means unknown
  // Diffuse white: the most an undescribed SDR signal can reach. 0 means unknown.
  uint32_t sdr_reference_nits = 0;
};

struct HdrDecision {
  bool describe = false;            // attach an image description at all
  bool tone_map_in_player = false;  // mpv reduces the range rather than the compositor
  // Also the declared peak; one number so the compositor does not remap twice.
  // Zero means target-peak stays on auto.
  uint32_t target_peak_nits = 0;
};

// mpv's target-peak option accepts 10..10000; outside that there is nothing
// sensible to aim at and auto is the honest answer.
inline uint32_t UsableTargetPeak(uint32_t nits, uint32_t volume_max) {
  if (nits > volume_max) nits = volume_max;
  return nits >= 10 ? nits : 0;
}

// Undescribed, the target is the output's diffuse white, and only for HDR
// sources so plain SDR playback is untouched.
inline HdrDecision DecideHdr(const HdrInputs& inputs, const HdrMetadata& source) {
  HdrDecision decision;
  decision.describe = inputs.allowed && inputs.client_can_describe && inputs.output_is_hdr &&
                      inputs.source_describable && SourceIsHdr(source);
  if (!decision.describe) {
    if (SourceIsHdr(source)) {
      decision.target_peak_nits = UsableTargetPeak(inputs.sdr_reference_nits, kPqMaxLuminanceNits);
      decision.tone_map_in_player = decision.target_peak_nits > 0;
    }
    return decision;
  }

  if (inputs.requested == HdrToneMapping::kPlayer && inputs.display_peak_nits > 0) {
    const uint32_t peak = UsableTargetPeak(inputs.display_peak_nits, PrimaryVolumeMaxNits(source.transfer));
    if (peak > 0) {
      decision.tone_map_in_player = true;
      decision.target_peak_nits = peak;
    }
  }
  return decision;
}

}  // namespace mpv

#endif  // VYSE_LINUX_MPV_HDR_METADATA_H_
