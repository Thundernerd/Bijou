#ifndef MPV_PLAYER_H_
#define MPV_PLAYER_H_

#include <epoxy/egl.h>
#include <epoxy/gl.h>
#include <gtk/gtk.h>
#include <mpv/client.h>
#include <mpv/render.h>
#include <mpv/render_gl.h>

#include <atomic>
#include <condition_variable>
#include <cstdint>
#include <deque>
#include <functional>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <tuple>
#include <vector>

#include "../../../shared/mpv/mpv_player_common.h"
#include "hdr_metadata.h"
#include "screensaver_inhibit.h"
#include "video_params.h"

struct _FlValue;

namespace mpv {

using EventCallback = std::function<void(::_FlValue*)>;

/// Called from mpv's render update thread.
using RedrawCallback = std::function<void()>;

// A render context may only be released while its EGL context is current; the
// mpv handle is retained until every render/context pair is released.
struct NativeRenderTeardownResource {
  mpv_render_context* render = nullptr;
  EGLDisplay display = EGL_NO_DISPLAY;
  EGLContext context = EGL_NO_CONTEXT;
};

struct NativeRenderTeardownBatch {
  std::vector<NativeRenderTeardownResource> resources;
  mpv_handle* handle = nullptr;
  std::shared_ptr<void> callback_keep_alive;
};

struct NativeRenderTeardownOperations {
  std::function<bool(EGLDisplay, EGLContext)> make_current;
  std::function<bool(EGLDisplay)> release_current;
  std::function<bool(EGLDisplay, EGLContext)> destroy_context;
  std::function<void(mpv_render_context*)> free_render;
  std::function<void(mpv_handle*)> terminate_handle;
};

// Failed resources remain in |batch| for a later retry.
bool TryReleaseNativeRenderTeardown(NativeRenderTeardownBatch& batch, const NativeRenderTeardownOperations& operations);

#ifdef VYSE_MPV_PLAYER_LIFECYCLE_TEST
void ConfigureNativeRenderTeardownQueueForTesting(NativeRenderTeardownOperations operations);
void EnqueueNativeRenderTeardownForTesting(NativeRenderTeardownBatch batch);
#endif

class MpvPlayer {
 public:
  /// With |audio_only|, InitRenderContextForSurface must not be called.
  explicit MpvPlayer(bool audio_only = false);
  ~MpvPlayer();

  bool Initialize();

  /// `depth_bits` must be passed: mpv ignores the FBO internal_format and
  /// otherwise assumes 8 bits, banding a 10-bit PQ plane.
  bool InitRenderContextForSurface(EGLDisplay display, EGLConfig config, EGLSurface surface, int depth_bits);

  /// Holds no lock; the caller must drain the render thread before Dispose.
  /// Leaves the EGL context current on the calling thread.
  bool RenderToSurface(EGLSurface surface, int width, int height);

  void Dispose();

  bool IsInitialized() const;

  bool IsDisposed() const { return disposed_.load(); }

  bool HasMpvHandle() const;
  // Valid between Initialize() and Dispose().
  mpv_handle* vyse_raw_handle() const { return mpv_; }

  void Command(const std::vector<std::string>& args);

  using StatusCallback = vyse::mpv_common::StatusCallback;
  using CommandCallback = vyse::mpv_common::CommandCallback;
  using GetPropertyCallback = vyse::mpv_common::GetPropertyCallback;

  void CommandAsync(const std::vector<std::string>& args, CommandCallback callback);

  void SetProperty(const std::string& name, const std::string& value);

  void SetPropertyAsync(const std::string& name, const std::string& value, StatusCallback callback);

  /// Typed so the value never passes through the locale's number formatting.
  void SetPropertyAsync(const std::string& name, double value, StatusCallback callback);

  enum class HdrOutputResult {
    /// mpv is in the requested colour space; the caller's new description is true.
    kApplied,
    /// Refused, and mpv is back in the colour space it had; the previously
    /// committed description is still true and must be left alone.
    kRestored,
    /// Refused, and could not be put back, so it was forced to SDR. Any committed
    /// HDR description is now a lie about the pixels and must be unset.
    kForcedSdr,
    /// Refused, and mpv no longer accepts even `auto`. What it emits is unknowable,
    /// so no description is correct and the plane should not be presented.
    kUnknown,
  };
  using HdrOutputCallback = std::function<void(HdrOutputResult, int)>;

  /// Not `target-colorspace-hint`: the render API's legacy gpu renderer ignores
  /// it and reads target-trc/target-prim. A zero `target_peak_nits` leaves
  /// target-peak on auto, so the compositor tone-maps.
  void SetHdrOutput(SourceTransfer transfer, uint32_t target_peak_nits, HdrOutputCallback callback);

#ifdef VYSE_MPV_PLAYER_LIFECYCLE_TEST
  /// Installing a writer makes the output properties commandable with no core.
  using PropertyWriteForTesting =
      std::function<void(const std::string& name, const std::string& value, StatusCallback callback)>;
  void ConfigurePropertyWritesForTesting(PropertyWriteForTesting writer);

  using PropertyReadForTesting = std::function<void(const std::string& name, GetPropertyCallback callback)>;
  void ConfigurePropertyReadsForTesting(PropertyReadForTesting reader);

  /// Replaces `mpv_wait_event(mpv, 0)`; return MPV_EVENT_NONE to end a pass.
  using EventWaitForTesting = std::function<mpv_event*()>;
  void ConfigureEventWaitsForTesting(EventWaitForTesting wait);

  struct AppliedOutputColourSpace {
    std::string target_trc;
    std::string target_prim;
    std::string tone_mapping;
    std::string target_peak;
  };
  AppliedOutputColourSpace AppliedOutputColourSpaceForTesting() const;
#endif

  /// Reads a cache rather than the core: called on the GTK main thread on every seek.
  bool ReadSourceHdrMetadata(SourceHdrMetadata* out);

  /// `video-params` changes are not ordered against playback-restart, so the HDR
  /// decision must re-run from here.
  using SourceMetadataCallback = std::function<void()>;
  void SetSourceMetadataCallback(SourceMetadataCallback callback);

  void GetPropertyAsync(const std::string& name, GetPropertyCallback callback);

  void ObserveProperty(const std::string& name, const std::string& format, int id);

  void SetEventCallback(EventCallback callback);

  void SetRedrawCallback(RedrawCallback callback);

  bool NeedsRedraw() const { return needs_redraw_.load(); }

  void ClearRedrawFlag() { needs_redraw_.store(false); }

  void SetLogLevel(const std::string& level);

  bool CanCommandOutputProperties() const;

  static void RetryPendingNativeTeardown();

 private:
  class CallbackContext {
   public:
    class Lease {
     public:
      Lease() = default;
      Lease(const Lease&) = delete;
      Lease& operator=(const Lease&) = delete;
      Lease(Lease&& other) noexcept;
      Lease& operator=(Lease&& other) noexcept;
      ~Lease();

      explicit operator bool() const { return player_ != nullptr; }
      MpvPlayer* player() const { return player_; }

     private:
      friend class CallbackContext;
      Lease(CallbackContext* context, MpvPlayer* player);
      void Release();

      CallbackContext* context_ = nullptr;
      MpvPlayer* player_ = nullptr;
    };

    explicit CallbackContext(MpvPlayer* player);
    ~CallbackContext();

    Lease Acquire();
    void DetachAndWait();
    void WaitUntilDetached();
    GMainContext* main_context() const { return main_context_; }

   private:
    void ReleaseLease();

    std::mutex mutex_;
    std::condition_variable quiescent_;
    MpvPlayer* player_;
    size_t in_flight_ = 0;
    GMainContext* main_context_;
  };

  struct SourceCallbackData;

  friend class MpvPlayerLifecycleTestPeer;

  /// Called from an mpv thread.
  static void OnMpvWakeup(void* ctx);

  static void OnMpvRenderUpdate(void* ctx);

  static gboolean DispatchWakeupSource(gpointer data);
  static gboolean DispatchRedrawSource(gpointer data);
  static gboolean DispatchRecoverySource(gpointer data);
  static void DestroySourceCallbackData(gpointer data);

  void ScheduleWakeupSource();
  void ScheduleRedrawSource();
  void ScheduleRecoverySource();
  void RemoveTrackedSources();

  bool ProcessEvents();

  void HandleMpvEvent(mpv_event* event);

  void SendPropertyChange(const char* name, mpv_node* data);

  void SendActiveSourceEvent(const std::string& name);

  void SendPlaybackRestartEvent(bool has_source_id, int64_t source_id, const double* position_seconds);

  /// Run at START_FILE/END_FILE so no restart is reported after its source's boundary.
  void FlushPendingRestartPositions();

  /// The callback runs outside native_mutex_ because it reads the cache back.
  void UpdateSourceHdrMetadata(const mpv_node* params);

  void SendEvent(const std::string& name, ::_FlValue* data = nullptr);
  void DeliverEvent(::_FlValue* message, bool is_log_message);
  void ReleaseHeldEvents();
  void MaybeRunAudioRecovery();
  void TryAudioReload(const char* reason, int attempt, uint64_t request_generation);
  void EnsureAudioRecoveryTimer();
  void LogRecovery(const std::string& text);

  /// mpv's stop-screensaver does nothing under vo=libmpv (no window), so the
  /// embedder inhibits over D-Bus.
  void UpdateScreensaverInhibit();

  void SetHDREnabled(bool enabled, StatusCallback callback = nullptr);

  struct PropertyChange {
    std::string name;
    std::string value;
    std::string rollback;
  };

  void ApplyPropertySequence(
      std::shared_ptr<std::vector<PropertyChange>> changes, size_t index, StatusCallback callback);

  /// Awaited, not fire-and-forget: the caller releases the present hold as soon
  /// as it is told, and an in-flight rollback would show a half-applied colour space.
  void RollbackPropertySequence(
      std::shared_ptr<std::vector<PropertyChange>> changes, size_t undo_count, int failure, StatusCallback callback);

  void ForceSdrOutput(size_t index, int failure, StatusCallback callback);

  void RecordAppliedOutputProperty(const std::string& name, const std::string& value);

  void RunPendingHdrOutput();

  struct HdrOutputRequest {
    SourceTransfer transfer = SourceTransfer::kSdr;
    uint32_t peak_nits = 0;
    HdrOutputCallback callback;
  };

  ::_FlValue* NodeToFlValue(mpv_node* node);
  ::_FlValue* NodeToFlValue(mpv_node* node, vyse::mpv_common::NodeConversionBudget* budget);

  const bool audio_only_;
  mpv_handle* mpv_ = nullptr;
  mpv_render_context* mpv_gl_ = nullptr;

  EGLDisplay egl_display_ = EGL_NO_DISPLAY;
  EGLContext egl_context_ = EGL_NO_CONTEXT;

  // Last accepted in full; the rollback target.
  std::string applied_target_peak_ = "auto";
  std::string applied_target_prim_ = "auto";
  std::string applied_target_trc_ = "auto";
  // Not global: in this mpv it also drives gamut reduction, which would reach
  // wide-gamut SDR content.
  std::string applied_tone_mapping_ = "auto";
  // False after a partly refused forced-SDR reset; the no-op short-circuit must
  // not trust the strings above then.
  bool output_state_known_ = true;
  HdrOutputResult hdr_unwind_result_ = HdrOutputResult::kRestored;
  // GLib main context only.
  bool hdr_sequence_in_flight_ = false;
  std::deque<HdrOutputRequest> hdr_queue_;
#ifdef VYSE_MPV_PLAYER_LIFECYCLE_TEST
  PropertyWriteForTesting test_property_write_;
  PropertyReadForTesting test_property_read_;
  EventWaitForTesting test_event_wait_;
#endif
  // The restart position is read asynchronously (a sync read can deadlock with
  // the playloop), so events emitted before the reply precede the envelope.
  int pending_restart_positions_ = 0;
  uint64_t restart_epoch_ = 0;
  int surface_depth_bits_ = 8;
  // Guarded by native_mutex_.
  SourceHdrMetadata source_hdr_metadata_;
  mutable std::mutex native_mutex_;

  std::atomic<bool> needs_redraw_{false};
  std::atomic<bool> disposed_{false};
  EventCallback event_callback_;
  RedrawCallback redraw_callback_;
  SourceMetadataCallback source_metadata_callback_;
  std::mutex callback_mutex_;
  vyse::mpv_common::AudioRecoveryState audio_recovery_;
  // The END_FILE from recovery's own stop is reported as AO_INIT_FAILED, which
  // audio-fallback-to-null would otherwise hide.
  bool audio_output_failed_ = false;

  vyse::ScreensaverInhibitor screensaver_inhibitor_;
  bool screensaver_file_active_ = false;
  bool screensaver_paused_ = false;

  vyse::mpv_common::AsyncRequestRegistry pending_requests_;
  vyse::mpv_common::PropertyObservationRegistry observed_properties_;
  // Held so an error END_FILE's log lines reach Dart first. Each entry owns a ref.
  vyse::mpv_common::ErrorEndFileHold<::_FlValue*> held_events_;
  int64_t active_source_id_ = 0;
  bool has_active_source_id_ = false;
  bool hdr_enabled_ = true;

  std::shared_ptr<CallbackContext> callback_context_;
  std::mutex source_mutex_;
  guint wakeup_source_id_ = 0;
  guint redraw_source_id_ = 0;
  guint recovery_source_id_ = 0;
};

}  // namespace mpv

#endif  // MPV_PLAYER_H_
