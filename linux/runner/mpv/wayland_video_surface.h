#ifndef VYSE_LINUX_MPV_WAYLAND_VIDEO_SURFACE_H_
#define VYSE_LINUX_MPV_WAYLAND_VIDEO_SURFACE_H_

#include <EGL/egl.h>
#include <gtk/gtk.h>

#include <cstdint>
#include <functional>
#include <string>

#include "hdr_metadata.h"

struct wl_callback;
struct wl_compositor;
struct wl_display;
struct wl_egl_window;
struct wl_output;
struct wl_subcompositor;
struct wl_subsurface;
struct wl_surface;
struct wp_color_management_surface_v1;
struct wp_color_management_surface_feedback_v1;
struct wp_color_manager_v1;
struct wp_image_description_v1;
struct wp_image_description_info_v1;

namespace mpv {

// max_luminance is the output's target peak; nothing else in the protocol
// reveals it (PQ's encoded maximum is always 10000).
struct PreferredColorDescription {
  bool valid = false;
  bool pq = false;
  bool bt2020 = false;
  uint32_t max_luminance = 0;         // nits
  uint32_t min_luminance_scaled = 0;  // nits * 10000
  uint32_t reference_luminance = 0;   // nits, SDR white
};

// A wl_subsurface stacked below the Flutter toplevel that mpv renders into via
// EGL. Wayland protocol state is main-thread only; the plane render thread only
// touches the EGL surface. Position and stacking are parent state and only take
// effect on a parent commit, hence SetRect() asks the view to redraw.
class WaylandVideoSurface {
 public:
  WaylandVideoSurface() = default;
  ~WaylandVideoSurface();

  WaylandVideoSurface(const WaylandVideoSurface&) = delete;
  WaylandVideoSurface& operator=(const WaylandVideoSurface&) = delete;

  static bool IsSupported(GdkDisplay* display);

  // Tries 10-bit, then fp16 (NVIDIA offers no 10-bit unorm configs on Wayland),
  // then 8-bit.
  bool Create(GtkWidget* view, std::string* error);

  void Destroy();

  bool valid() const { return egl_surface_ != EGL_NO_SURFACE; }
  EGLDisplay egl_display() const { return egl_display_; }
  EGLConfig egl_config() const { return egl_config_; }
  EGLSurface egl_surface() const { return egl_surface_; }

  int32_t width() const { return width_; }
  int32_t height() const { return height_; }
  // Not width_/height_ != 0: SetRect floors the buffer at one scale-sized
  // block, so the stored size is never zero after the first call.
  bool has_size() const { return rect_valid_; }

  // Physical pixels in the toplevel's frame.
  void SetRect(int32_t x, int32_t y, int32_t width, int32_t height, int32_t scale);

  void SetVisible(bool visible);
  bool visible() const { return visible_; }

  // Don't render while set: compositors stop acknowledging frames for occluded
  // surfaces, so the work could never drain.
  bool frame_pending() const { return frame_pending_; }

  // An empty first present would arm a frame callback that an occluded surface
  // may never acknowledge, stalling the plane forever.
  bool first_frame_presented() const { return first_frame_presented_; }

  // Must trigger a render: mpv's redraw latch stays set while frames are
  // skipped and will not notify again on its own.
  void SetFrameCallback(std::function<void()> callback) { on_frame_ = std::move(callback); }

  // For commits mpv has no new frame for, e.g. withdrawing a description only
  // takes effect on the next eglSwapBuffers.
  void SetForcedRenderCallback(std::function<void()> callback) { on_forced_render_ = std::move(callback); }

  // Must precede eglSwapBuffers so the frame callback belongs to this frame.
  // On true, CompletePresent() must follow on the main thread.
  bool PreparePresent();

  bool CompletePresent(bool swapped);

  // Says nothing about whether the display is in HDR; see output_is_hdr().
  bool supports_hdr() const { return supports_hdr_; }

  const PreferredColorDescription& preferred() const { return preferred_; }

  bool output_is_hdr() const {
    return preferred_.valid && OutputHasHdrHeadroom(preferred_.max_luminance, preferred_.reference_luminance);
  }

  void SetPreferredChangedCallback(std::function<void()> callback) { on_preferred_changed_ = std::move(callback); }

  // The only signal that the plane moved: a move between monitors of the same
  // scale raises no GTK signal on Wayland.
  void SetMonitorEnteredCallback(std::function<void(GdkMonitor*)> callback) {
    on_monitor_entered_ = std::move(callback);
  }

  // PQ in 8 bits bands badly, so HDR needs at least 10.
  int depth_bits() const { return depth_bits_; }

  // Two-phase (see apply_hdr_state in mpv_plugin.cc): presents are held until
  // Commit or Abort with the matching token. on_settled may fire synchronously,
  // so callers must tolerate re-entry. Token 0 means nothing was staged.
  void BeginHdrTransition(bool describe, const HdrMetadata& metadata, std::function<void(uint64_t, bool)> on_settled);

  bool CommitHdrTransition(uint64_t token);

  void AbortHdrTransition(uint64_t token);

  bool hdr_transition_staged() const { return transition_staged_; }

  // For when mpv was forced back to SDR: the committed description would no
  // longer match the pixels.
  bool ForceUndescribed();

  // Must be checked before changing mpv's colour space, or pixels and
  // description disagree for a frame.
  bool CanDescribeSource(const HdrMetadata& metadata) const;

  bool hdr_active() const { return hdr_active_; }

  // Bounds each half of a transition. mpv_plugin.cc's mpv-leg timeout shares it:
  // both halves must give up together.
  static constexpr int kTransitionTimeoutSeconds = 5;
  // Ready, info burst, done, plus one spare.
  static constexpr int kBootstrapRoundtrips = 4;

 private:
  bool BindGlobals(GdkDisplay* display, std::string* error);
  void BuildImageDescription();
  bool InitEgl(std::string* error);
  void RequestParentCommit();
  void ClearFrameCallback();
  // A subsurface has no visibility of its own; detaching the buffer is hiding.
  void DetachBuffer();
  void ClearStagedDescription();
  void DiscardTransition();
  void SettleTransition(bool ok);

  static void HandleFrameDone(void* data, wl_callback* callback, uint32_t time);
  static void HandleSurfaceEnter(void* data, wl_surface* surface, wl_output* output);
  static void HandleSurfaceLeave(void* data, wl_surface* surface, wl_output* output);
  static void HandleSurfacePreferredBufferScale(void* data, wl_surface* surface, int32_t factor);
  static void HandleSurfacePreferredBufferTransform(void* data, wl_surface* surface, uint32_t transform);
  // Interface version 1 only; version 2 and later send ready2 in its place.
  static void HandleImageDescriptionReady(void* data, wp_image_description_v1* desc, uint32_t identity);
  // Interface version 2+.
  static void HandleImageDescriptionReady2(
      void* data, wp_image_description_v1* desc, uint32_t identity_hi, uint32_t identity_lo);
  static void HandleImageDescriptionFailed(
      void* data, wp_image_description_v1* desc, uint32_t cause, const char* message);

  void ArmTransitionWatchdog();
  void CancelTransitionWatchdog();
  guint watchdog_source_ = 0;

  // Compositors (Hyprland, KWin) may stop acknowledging frames for occluded
  // surfaces; without this bound one missed wl_callback freezes the plane.
  static constexpr int kFrameAckTimeoutMs = 500;
  static constexpr int kMaxConsecutiveFrameAckMisses = 5;
  void ArmFrameAckWatchdog();
  void CancelFrameAckWatchdog();
  guint frame_ack_source_ = 0;
  int consecutive_frame_acks_missed_ = 0;

  // Once the miss budget is spent nothing else can wake a stalled plane (no
  // callback outstanding, mpv's latch saturated, workspace switches invisible to
  // GTK), so this slowly re-runs the frame callback.
  static constexpr int kStalledRepresentIntervalMs = 1000;
  void ArmStalledRepresentTimer();
  void CancelStalledRepresentTimer();
  guint stalled_represent_source_ = 0;

  void BeginPreferredQuery();
  void ClearPreferredQuery();
  void CommitPreferredQuery();

  static void HandlePreferredChanged(void* data, wp_color_management_surface_feedback_v1* feedback, uint32_t identity);
  static void HandlePreferredChanged2(
      void* data, wp_color_management_surface_feedback_v1* feedback, uint32_t identity_hi, uint32_t identity_lo);
  static void HandlePreferredReady(void* data, wp_image_description_v1* desc, uint32_t identity);
  static void HandlePreferredReady2(
      void* data, wp_image_description_v1* desc, uint32_t identity_hi, uint32_t identity_lo);
  static void HandlePreferredFailed(void* data, wp_image_description_v1* desc, uint32_t cause, const char* message);

  static void HandleInfoDone(void* data, wp_image_description_info_v1* info);
  static void HandleInfoIccFile(void* data, wp_image_description_info_v1* info, int32_t icc, uint32_t icc_size);
  static void HandleInfoPrimaries(
      void* data, wp_image_description_info_v1* info, int32_t r_x, int32_t r_y, int32_t g_x, int32_t g_y, int32_t b_x,
      int32_t b_y, int32_t w_x, int32_t w_y);
  static void HandleInfoPrimariesNamed(void* data, wp_image_description_info_v1* info, uint32_t primaries);
  static void HandleInfoTfPower(void* data, wp_image_description_info_v1* info, uint32_t eexp);
  static void HandleInfoTfNamed(void* data, wp_image_description_info_v1* info, uint32_t tf);
  static void HandleInfoLuminances(
      void* data, wp_image_description_info_v1* info, uint32_t min_lum, uint32_t max_lum, uint32_t reference_lum);
  static void HandleInfoTargetPrimaries(
      void* data, wp_image_description_info_v1* info, int32_t r_x, int32_t r_y, int32_t g_x, int32_t g_y, int32_t b_x,
      int32_t b_y, int32_t w_x, int32_t w_y);
  static void HandleInfoTargetLuminance(
      void* data, wp_image_description_info_v1* info, uint32_t min_lum, uint32_t max_lum);
  static void HandleInfoTargetMaxCll(void* data, wp_image_description_info_v1* info, uint32_t max_cll);
  static void HandleInfoTargetMaxFall(void* data, wp_image_description_info_v1* info, uint32_t max_fall);

  static void HandleManagerIntent(void* data, wp_color_manager_v1* manager, uint32_t intent);
  static void HandleManagerFeature(void* data, wp_color_manager_v1* manager, uint32_t feature);
  static void HandleManagerTransferFunction(void* data, wp_color_manager_v1* manager, uint32_t tf);
  static void HandleManagerPrimaries(void* data, wp_color_manager_v1* manager, uint32_t primaries);
  static void HandleManagerDone(void* data, wp_color_manager_v1* manager);

  GtkWidget* view_ = nullptr;

  wl_display* wl_display_ = nullptr;           // owned by GDK
  wl_compositor* compositor_ = nullptr;        // owned by GDK
  wl_subcompositor* subcompositor_ = nullptr;  // bound by us
  wl_surface* surface_ = nullptr;
  wl_subsurface* subsurface_ = nullptr;
  wl_egl_window* egl_window_ = nullptr;

  EGLDisplay egl_display_ = EGL_NO_DISPLAY;
  EGLConfig egl_config_ = nullptr;
  EGLSurface egl_surface_ = EGL_NO_SURFACE;

  int32_t x_ = 0;
  int32_t y_ = 0;
  int32_t width_ = 0;
  int32_t height_ = 0;
  int32_t scale_ = 1;
  // Deferred until the first frame: the compositor must never see scale > 1
  // while EGL's pre-allocated 1x1 back buffer is live.
  int32_t scale_sent_ = 1;
  // The view's offset in the toplevel; non-zero under client-side decorations.
  int32_t view_x_ = 0;
  int32_t view_y_ = 0;
  bool visible_ = false;
  bool rect_valid_ = false;
  // Deliberately not "a buffer is attached": a detach keeps the committed
  // scale on the wire.
  bool first_frame_presented_ = false;
  bool frame_pending_ = false;
  wl_callback* frame_callback_ = nullptr;
  std::function<void()> on_frame_;
  std::function<void()> on_forced_render_;
  std::function<void(GdkMonitor*)> on_monitor_entered_;

  wp_color_manager_v1* color_manager_ = nullptr;
  wp_color_management_surface_v1* color_surface_ = nullptr;
  // Never the attached one: set_image_description copies, so that is destroyed
  // right after being handed over.
  wp_image_description_v1* staged_description_ = nullptr;
  bool transition_staged_ = false;
  uint64_t transition_token_ = 0;
  bool staged_describe_ = false;
  HdrMetadata staged_metadata_;
  std::function<void(uint64_t, bool)> on_transition_settled_;

  wp_color_management_surface_feedback_v1* color_feedback_ = nullptr;
  wp_image_description_v1* preferred_description_ = nullptr;
  wp_image_description_info_v1* preferred_info_ = nullptr;
  PreferredColorDescription preferred_;
  PreferredColorDescription pending_preferred_;
  std::function<void()> on_preferred_changed_;
  HdrMetadata metadata_;
  int depth_bits_ = 8;
  // Per-curve flags: whether a given source can be described depends on its
  // own curve, not on the aggregate.
  bool supports_hdr_ = false;
  bool supports_pq_ = false;
  bool supports_hlg_ = false;
  bool supports_bt2020_ = false;
  CompositorLuminanceSupport luminance_support_;
  struct ManagerCaps {
    bool parametric = false;
    bool perceptual = false;
    bool pq = false;
    bool hlg = false;
    bool bt2020 = false;
    bool mastering = false;
    bool extended_target_volume = false;
    bool done = false;
  };
  ManagerCaps manager_caps_;
  bool hdr_active_ = false;
};

}  // namespace mpv

#endif  // VYSE_LINUX_MPV_WAYLAND_VIDEO_SURFACE_H_
