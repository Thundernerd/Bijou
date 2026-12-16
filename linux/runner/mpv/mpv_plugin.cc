#include "mpv_plugin.h"

#include <cstring>
#include <deque>
#include <functional>
#include <limits>
#include <memory>
#include <new>
#include <optional>

#include "plane_render_executor.h"
#include "vyse_texture_fallback.h"
#include "wayland_video_surface.h"

using PlayerPtr = std::unique_ptr<mpv::MpvPlayer>;
using VideoSurfacePtr = std::unique_ptr<mpv::WaylandVideoSurface>;
using ExecutorPtr = std::unique_ptr<mpv::PlaneRenderExecutor>;
using TextureFallbackPtr = std::unique_ptr<vyse::TextureFallback>;

// `mode` is set only by the mode change itself; other requests take whatever mode
// is in force when their turn comes (one captured at enqueue may since have been refused).
struct PendingHdrRequest {
  bool allow = false;
  std::optional<mpv::HdrToneMapping> mode;
  std::function<void(int)> done;
};

using HdrQueue = std::deque<PendingHdrRequest>;

struct _MpvPlugin {
  GObject parent_instance;

  FlPluginRegistrar* registrar;
  FlMethodChannel* method_channel;
  FlEventChannel* event_channel;

  PlayerPtr player;
  VideoSurfacePtr video_surface;
  // Used where the plane is refused (X11); null whenever the plane is up.
  TextureFallbackPtr texture_fallback;
  // Redraw owed even without a new mpv frame (resize, becoming visible); sticky.
  gboolean plane_needs_render;
  // Renders off the GTK main thread (issue #2057). Drained before the player is disposed,
  // which RenderToSurface's lock-free render relies on. Null under VYSE_PLANE_RENDER_MAIN_THREAD.
  ExecutorPtr render_executor;
  // Between PreparePresent() and CompletePresent(); defers rect and HDR starts to the completion.
  gboolean render_in_flight;
  // Applied at completion: wl_egl_window_resize must not race the swap.
  gboolean rect_apply_deferred;
  gboolean hdr_start_deferred;
  gboolean visible;
  gboolean initialized;
  gboolean audio_only;
  // Kept so the plane can be re-described when the window moves to another monitor.
  gboolean hdr_wanted;
  // Kept even with no plane: Dart only re-sends a rect when it changes.
  struct PendingRect {
    int32_t x = 0;
    int32_t y = 0;
    int32_t width = 0;
    int32_t height = 0;
    int32_t scale = 1;
  };
  PendingRect pending_rect;
  gboolean has_pending_rect;
  // Bumped on teardown so async callbacks can tell they outlived their plane.
  guint64 generation;
  // Committed (accepted by mpv) vs desired: re-applies queued behind a mode change must
  // carry the desired mode, or the stale one would be applied last.
  mpv::HdrToneMapping hdr_tone_mapping = mpv::HdrToneMapping::kCompositor;
  mpv::HdrToneMapping hdr_tone_mapping_desired = mpv::HdrToneMapping::kCompositor;
  // Per-request serials: a failure only reverts state no newer request has claimed.
  uint64_t hdr_mode_request_serial = 0;
  uint64_t hdr_enable_request_serial = 0;
  // Bounds the mpv leg of the in-flight HDR transaction: a wedged core must cost one
  // transaction, not the queue.
  guint hdr_mpv_leg_timeout_source_ = 0;
  guint render_retry_source_ = 0;
  // One HDR transaction at a time: interleaving can leave mpv on one curve and the surface
  // describing another.
  bool hdr_transaction_in_flight = false;
  HdrQueue hdr_queue;
  // Internal re-applies coalesce here: no caller to answer, and they fire on every seek.
  bool hdr_reapply_pending = false;
  // 0 = not tone-mapped. Compared with the display peak so moving between HDR outputs registers.
  uint32_t applied_target_peak = 0;
  // In mHz, as GDK reports it; 0 until first written.
  int applied_display_fps_mhz = 0;
  // Quarantine after kUnknown: the output cannot be named. Tracked explicitly, not inferred
  // from the surface being hidden, which Dart's visibility changes also do.
  bool hdr_output_unnameable = false;
  // Avoids re-logging on every seek. Placement-constructed in init.
  mpv::HdrMetadata last_logged_source;
};

// g_type_create_instance zeroes the instance and runs no constructor, so the member
// initialisers above never run.
static_assert(
    static_cast<int>(mpv::HdrToneMapping::kCompositor) == 0,
    "MpvPlugin's zeroed instance memory must decode as kCompositor");

G_DEFINE_TYPE(MpvPlugin, mpv_plugin, G_TYPE_OBJECT)

static void mpv_plugin_handle_method_call(FlMethodChannel* channel, FlMethodCall* method_call, gpointer user_data);
static void release_video_resources(MpvPlugin* self);

static mpv::HdrMetadata read_source_hdr_metadata(MpvPlugin* self);
static void apply_hdr_state(MpvPlugin* self, bool allow, mpv::HdrToneMapping mode, std::function<void(int)> done);
static void request_hdr_reapply(MpvPlugin* self);
static void run_next_hdr_transaction(MpvPlugin* self);
static void submit_hdr_transaction(
    MpvPlugin* self, bool allow, std::optional<mpv::HdrToneMapping> mode, std::function<void(int)> done);

// playback-restart is the first point the source's colour space is known, so HDR is
// re-applied (a no-op when nothing changed, since this also fires on every seek).
static void observe_event_for_hdr(MpvPlugin* self, FlValue* event) {
  if (!self->video_surface) return;
  if (event == nullptr || fl_value_get_type(event) != FL_VALUE_TYPE_MAP) return;
  FlValue* name = fl_value_lookup_string(event, "name");
  if (name == nullptr || fl_value_get_type(name) != FL_VALUE_TYPE_STRING) return;
  if (g_strcmp0(fl_value_get_string(name), "playback-restart") != 0) return;
  // Lift a previous source's quarantine so one bad file does not hide every later one.
  if (self->hdr_output_unnameable) {
    self->hdr_output_unnameable = false;
    if (self->visible != FALSE) self->video_surface->SetVisible(true);
  }
  request_hdr_reapply(self);
}

static void send_event(MpvPlugin* self, FlValue* event) {
  observe_event_for_hdr(self, event);
  if (self->event_channel) {
    g_autoptr(GError) error = nullptr;
    if (!fl_event_channel_send(self->event_channel, event, nullptr, &error) && error != nullptr) {
      g_warning("Failed to send event: %s", error->message);
    }
  }
}

// Dart's decoder silently drops events without type:"event".
static void send_named_event(MpvPlugin* self, const char* name) {
  g_autoptr(FlValue) event = fl_value_new_map();
  fl_value_set_string_take(event, "type", fl_value_new_string("event"));
  fl_value_set_string_take(event, "name", fl_value_new_string(name));
  send_event(self, event);
}

static void release_video_resources(MpvPlugin* self) {
  ++self->generation;
  // The texture fallback's render context must go before the mpv core.
  if (self->texture_fallback) {
    self->texture_fallback->Stop();
    self->texture_fallback.reset();
  }
  // Both timeout sources hold a raw self pointer.
  if (self->hdr_mpv_leg_timeout_source_ != 0) {
    g_source_remove(self->hdr_mpv_leg_timeout_source_);
    self->hdr_mpv_leg_timeout_source_ = 0;
  }
  if (self->render_retry_source_ != 0) {
    g_source_remove(self->render_retry_source_);
    self->render_retry_source_ = 0;
  }
  // Each queued request may hold a Dart method call that must be answered.
  auto queued = std::move(self->hdr_queue);
  self->hdr_queue.clear();
  self->hdr_transaction_in_flight = false;
  self->hdr_reapply_pending = false;
  for (auto& request : queued) {
    if (request.done) request.done(MPV_ERROR_UNINITIALIZED);
  }
  // Drain the render thread first: its lock-free render relies on mpv_gl_, the EGL context and
  // surface outliving every job. The final job unbinds the EGL context so the teardown worker
  // can bind it.
  bool render_thread_wedged = false;
  if (self->render_executor) {
    const EGLDisplay unbind_display = self->video_surface ? self->video_surface->egl_display() : EGL_NO_DISPLAY;
    self->render_executor->Post(
        [unbind_display]() -> bool {
          if (unbind_display != EGL_NO_DISPLAY) {
            eglMakeCurrent(unbind_display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
          }
          return true;
        },
        nullptr);
    render_thread_wedged = !self->render_executor->ShutdownAndJoin(5000);
    self->render_executor.reset();
  }
  self->render_in_flight = FALSE;
  self->rect_apply_deferred = FALSE;
  self->hdr_start_deferred = FALSE;
  if (render_thread_wedged) {
    // A job is stuck in a driver call; freeing the player or plane under it would crash, so leak them.
    g_warning("MPV video plane: render thread did not drain; leaking this session's player and plane");
    if (self->player) {
      self->player->SetRedrawCallback(nullptr);
      self->player->SetSourceMetadataCallback(nullptr);
      self->player->SetEventCallback(nullptr);
      self->player->Command({"stop"});
      self->player.release();
    }
    if (self->video_surface) self->video_surface.release();
  }
  if (self->player) {
    // Revoke callbacks first; Dispose then drains any callback already running.
    self->player->SetRedrawCallback(nullptr);
    self->player->SetSourceMetadataCallback(nullptr);
    self->player->SetEventCallback(nullptr);
    self->player->Dispose();
    self->player.reset();
  }
  // After the player: its render context is released surfacelessly, so the EGL surface need
  // not outlive it.
  if (self->video_surface) {
    self->video_surface->Destroy();
    self->video_surface.reset();
  }
  self->initialized = FALSE;
  self->visible = FALSE;
  self->plane_needs_render = FALSE;
  // Reset with the plane, or a repeated mode write would match the old record and no-op.
  self->hdr_tone_mapping = mpv::HdrToneMapping::kCompositor;
  self->hdr_tone_mapping_desired = mpv::HdrToneMapping::kCompositor;
  self->applied_target_peak = 0;
  self->applied_display_fps_mhz = 0;
  // The quarantine belongs to the old mpv instance; left set it would hide the next session.
  self->hdr_output_unnameable = false;
  self->last_logged_source = mpv::HdrMetadata();
  // hdr_wanted too: this plugin is a process-lifetime singleton, and Dart re-pushes the
  // preference on each initialize assuming a fresh plane starts with HDR off.
  self->hdr_wanted = FALSE;
}

// Also called when a plane is created after a rect arrived; Dart re-sends only on change.
static void apply_pending_rect(MpvPlugin* self) {
  if (!self->has_pending_rect || self->video_surface == nullptr) return;
  const auto& rect = self->pending_rect;
  self->video_surface->SetRect(rect.x, rect.y, rect.width, rect.height, rect.scale);
}

// The inline fallback (VYSE_PLANE_RENDER_MAIN_THREAD) runs job and completion synchronously.
static bool post_render_job(MpvPlugin* self, std::function<bool()> job, std::function<void(bool)> completion) {
  if (self->render_executor) return self->render_executor->Post(std::move(job), std::move(completion));
  completion(job());
  return true;
}

static void render_video_plane(MpvPlugin* self, gboolean force);

constexpr guint kRenderRetryDelayMs = 100;

// Retried after a delay: retrying from the completion would spin, or recurse under the
// inline fallback.
static void schedule_render_retry(MpvPlugin* self) {
  if (self->render_retry_source_ != 0) return;
  self->render_retry_source_ = g_timeout_add(
      kRenderRetryDelayMs,
      +[](gpointer data) -> gboolean {
        MpvPlugin* self = static_cast<MpvPlugin*>(data);
        self->render_retry_source_ = 0;
        render_video_plane(self, FALSE);
        return G_SOURCE_REMOVE;
      },
      self);
}

// The render and swap run on the plane render thread (issue #2057). |force| renders even
// without a new mpv frame (resize, becoming visible).
static void render_video_plane(MpvPlugin* self, gboolean force) {
  if (force) self->plane_needs_render = TRUE;
  if (!self->player || !self->video_surface || !self->video_surface->valid()) return;
  // One job at a time; the completion re-runs this, so nothing is lost.
  if (self->render_in_flight) return;
  if (!self->video_surface->visible() || !self->video_surface->has_size()) return;
  // Presents are held while a colour transition is staged; CommitHdrTransition forces the
  // render that resumes.
  if (self->video_surface->hdr_transition_staged()) return;
  // Never present an empty first frame: a compositor may ignore an occluded surface's first
  // commit forever, stalling every later render (black screen).
  if (!self->video_surface->first_frame_presented() && !self->player->NeedsRedraw()) return;
  // An occluded plane is never acknowledged; do not render frames that cannot be shown.
  if (self->video_surface->frame_pending()) return;
  // Frame callbacks fire per display refresh; only render when mpv has a new frame.
  if (!self->plane_needs_render && !self->player->NeedsRedraw()) return;
  if (!self->video_surface->PreparePresent()) return;

  mpv::MpvPlayer* player = self->player.get();
  EGLDisplay display = self->video_surface->egl_display();
  EGLSurface egl_surface = self->video_surface->egl_surface();
  const int width = self->video_surface->width();
  const int height = self->video_surface->height();
  const guint64 generation = self->generation;
  self->render_in_flight = TRUE;
  const bool posted = post_render_job(
      self,
      [player, display, egl_surface, width, height]() -> bool {
        if (!player->RenderToSurface(egl_surface, width, height)) return false;
        // Non-throttled (eglSwapInterval 0), so the swap never blocks on the compositor.
        if (eglSwapBuffers(display, egl_surface) != EGL_TRUE) {
          g_warning("MPV video plane: eglSwapBuffers failed: 0x%x", eglGetError());
          return false;
        }
        return true;
      },
      [self, generation](bool swapped) {
        // Completions outlive the executor; the plane may be gone.
        if (self->generation != generation) return;
        self->render_in_flight = FALSE;
        if (self->video_surface == nullptr) return;
        if (self->video_surface->CompletePresent(swapped)) self->plane_needs_render = FALSE;
        // Deferred work in dependency order: geometry, then the HDR transaction, then the render.
        if (self->rect_apply_deferred) {
          self->rect_apply_deferred = FALSE;
          apply_pending_rect(self);
        }
        if (self->hdr_start_deferred) {
          self->hdr_start_deferred = FALSE;
          run_next_hdr_transaction(self);
        }
        if (swapped) {
          render_video_plane(self, FALSE);
        } else {
          schedule_render_retry(self);
        }
      });
  if (!posted) {
    // Shutdown has begun; undo the prepare so the frame callback does not wait forever.
    self->render_in_flight = FALSE;
    self->video_surface->CompletePresent(false);
  }
}

// Luminances are whole nits; positive values round to at least 1 so they do not read as
// "not stated".
static mpv::HdrMetadata read_source_hdr_metadata(MpvPlugin* self) {
  mpv::HdrMetadata metadata;
  if (!self->player) return metadata;
  mpv::SourceHdrMetadata source;
  if (!self->player->ReadSourceHdrMetadata(&source)) return metadata;

  // mpv's trc / primaries names, from video/csputils.c's tables.
  if (source.transfer == "pq") {
    metadata.transfer = mpv::SourceTransfer::kPq;
  } else if (source.transfer == "hlg") {
    metadata.transfer = mpv::SourceTransfer::kHlg;
  }
  if (source.primaries == "bt.2020") {
    metadata.primaries = mpv::SourcePrimaries::kBt2020;
  }

  auto nits = [](double value) -> uint32_t {
    if (!(value > 0.0)) return 0;
    const double rounded = value + 0.5;
    if (rounded >= 4294967295.0) return 4294967295u;
    const uint32_t whole = static_cast<uint32_t>(rounded);
    return whole > 0 ? whole : 1;
  };
  metadata.max_cll = nits(source.max_cll);
  metadata.max_fall = nits(source.max_fall);
  metadata.max_luminance = nits(source.max_luminance);
  metadata.min_luminance = source.min_luminance;
  // Only when it changes: playback-restart fires on every seek.
  if (metadata != self->last_logged_source) {
    self->last_logged_source = metadata;
    g_message(
        "MPV video plane: source is %s / %s, MaxCLL=%u MaxFALL=%u mastering=%.4f-%u nits",
        source.transfer.empty() ? "(no stream)" : source.transfer.c_str(),
        source.primaries.empty() ? "(no stream)" : source.primaries.c_str(), metadata.max_cll, metadata.max_fall,
        metadata.min_luminance, metadata.max_luminance);
  }
  return metadata;
}

// Not cached: the output's HDR state changes when the window moves between monitors.
static bool hdr_available(MpvPlugin* self) {
  return self->video_surface != nullptr && self->video_surface->supports_hdr() && self->video_surface->output_is_hdr();
}

// Shared by the apply path and the preferred-changed check so both see the same inputs.
// The caller must have established that the surface exists.
static mpv::HdrDecision decide_hdr(
    MpvPlugin* self, bool allow, mpv::HdrToneMapping mode, const mpv::HdrMetadata& source) {
  mpv::HdrInputs inputs;
  inputs.allowed = allow;
  inputs.client_can_describe = self->video_surface->supports_hdr();
  inputs.output_is_hdr = self->video_surface->output_is_hdr();
  inputs.source_describable = self->video_surface->CanDescribeSource(source);
  inputs.requested = mode;
  inputs.display_peak_nits = self->video_surface->preferred().max_luminance;
  inputs.sdr_reference_nits = self->video_surface->preferred().reference_luminance;
  return mpv::DecideHdr(inputs, source);
}

// Applies HDR state atomically on screen. The description and the buffer land on the same
// commit (eglSwapBuffers), so: stage and validate the description while holding Present(),
// switch mpv's output colour space, then commit and render. Any failure aborts, leaving both
// halves as they were.
static void apply_hdr_state(MpvPlugin* self, bool allow, mpv::HdrToneMapping mode, std::function<void(int)> done) {
  if (self->video_surface == nullptr || self->player == nullptr) {
    if (done) done(MPV_ERROR_UNINITIALIZED);
    return;
  }
  const mpv::HdrMetadata source = read_source_hdr_metadata(self);

  const mpv::HdrDecision decision = decide_hdr(self, allow, mode, source);

  // DecideHdr already clamped the peak, so mpv aims at exactly what the compositor is told.
  const mpv::HdrMetadata described =
      decision.tone_map_in_player ? mpv::DescribeTonemappedTo(source, decision.target_peak_nits) : source;
  const mpv::SourceTransfer transfer = decision.describe ? described.transfer : mpv::SourceTransfer::kSdr;
  const guint64 generation = self->generation;

  self->video_surface->BeginHdrTransition(
      decision.describe, described, [self, decision, transfer, mode, generation, done](uint64_t token, bool staged) {
        if (self->generation != generation || self->video_surface == nullptr || self->player == nullptr) {
          if (done) done(MPV_ERROR_UNINITIALIZED);
          return;
        }
        if (!staged) {
          self->video_surface->AbortHdrTransition(token);
          // mpv's redraw latch saturated while Present() was held; without a forced render the
          // plane stalls on its last buffer.
          render_video_plane(self, TRUE);
          g_warning("MPV video plane: colour transition abandoned; leaving HDR as it was");
          if (done) done(MPV_ERROR_UNSUPPORTED);
          return;
        }
        // Bound the mpv leg: a wedged core must cost one transaction, not the session. The shared
        // latch makes the timeout or the late reply the single caller of `done`.
        auto leg_finished = std::make_shared<bool>(false);
        auto finish_leg = [done, leg_finished](int error) {
          if (*leg_finished) return;
          *leg_finished = true;
          if (done) done(error);
        };
        self->player->SetHdrOutput(
            transfer, decision.target_peak_nits,
            [self, decision, mode, generation, token, leg_finished, finish_leg](
                mpv::MpvPlayer::HdrOutputResult result, int error) {
              using Result = mpv::MpvPlayer::HdrOutputResult;
              if (self->hdr_mpv_leg_timeout_source_ != 0) {
                g_source_remove(self->hdr_mpv_leg_timeout_source_);
                self->hdr_mpv_leg_timeout_source_ = 0;
              }
              if (self->generation != generation || self->video_surface == nullptr || self->player == nullptr) {
                finish_leg(error);
                return;
              }
              // The timeout already abandoned this transaction; nothing may be committed against this token.
              if (*leg_finished) {
                self->video_surface->ForceUndescribed();
                self->applied_target_peak = 0;
                return;
              }
              // Restore Dart's visibility after a kUnknown quarantine once mpv's output is nameable again.
              // A kApplied whose non-zero token was refused is not nameable: the watchdog withdrew the
              // description while mpv moved.
              const bool committed = result == Result::kApplied && self->video_surface->CommitHdrTransition(token);
              const bool nameable =
                  result != Result::kUnknown && (result != Result::kApplied || committed || token == 0);
              const bool unquarantined = nameable && self->hdr_output_unnameable;
              if (unquarantined) {
                self->hdr_output_unnameable = false;
                if (self->visible != FALSE) self->video_surface->SetVisible(true);
              }
              switch (result) {
                case Result::kApplied: {
                  if (committed || unquarantined) render_video_plane(self, TRUE);
                  if (committed && decision.describe) {
                    g_message(
                        "MPV video plane: HDR on, tone mapping by %s",
                        decision.tone_map_in_player ? "the player" : "the compositor");
                  }
                  // A refused non-zero token means the watchdog withdrew the description mid-flight; do not
                  // record it as applied, re-apply instead.
                  if (!committed && token != 0) {
                    g_warning("MPV video plane: the colour transition was withdrawn mid-flight; re-applying");
                    request_hdr_reapply(self);
                    break;
                  }
                  self->hdr_tone_mapping = mode;
                  self->applied_target_peak = decision.target_peak_nits;
                  break;
                }
                case Result::kRestored:
                  // mpv is back where it was, so the committed description still holds. The plane still needs
                  // restarting (see the !staged arm).
                  self->video_surface->AbortHdrTransition(token);
                  render_video_plane(self, TRUE);
                  g_warning(
                      "MPV video plane: mpv refused the %s output colour space and was put back, "
                      "so the surface description is unchanged: %s",
                      decision.describe ? "HDR" : "SDR", mpv_error_string(error));
                  break;
                case Result::kForcedSdr:
                  // mpv is now SDR; drop the HDR description immediately.
                  self->video_surface->ForceUndescribed();
                  render_video_plane(self, TRUE);
                  self->applied_target_peak = 0;
                  g_warning(
                      "MPV video plane: mpv's colour space could not be restored and was forced to "
                      "SDR; HDR withdrawn: %s",
                      mpv_error_string(error));
                  break;
                case Result::kUnknown:
                  // Present undescribed rather than hide unless the core is going away (hiding caused the
                  // AV1-transparent report). Quarantined until the next playback-restart so a setVisible
                  // cannot show the mislabelled plane.
                  self->hdr_output_unnameable = true;
                  self->video_surface->ForceUndescribed();
                  if (self->player->IsDisposed() || !self->player->CanCommandOutputProperties()) {
                    self->video_surface->SetVisible(false);
                  } else {
                    render_video_plane(self, TRUE);
                  }
                  self->applied_target_peak = 0;
                  g_warning(
                      "MPV video plane: mpv's output colour space is no longer commandable; the "
                      "plane is shown undescribed rather than hidden: %s",
                      mpv_error_string(error));
                  break;
              }
              finish_leg(error);
            });
        // Armed only while the reply is outstanding: a timer armed after a synchronous reply is an
        // orphan that withdrew the HDR description after every no-op re-apply (issue #2016).
        if (*leg_finished) return;
        struct MpvLegTimeout {
          MpvPlugin* self;
          guint64 generation;
          uint64_t token;
          std::function<void(int)> finish_leg;
        };
        auto* timeout_ctx = new MpvLegTimeout{self, generation, token, finish_leg};
        self->hdr_mpv_leg_timeout_source_ = g_timeout_add_seconds_full(
            G_PRIORITY_DEFAULT, mpv::WaylandVideoSurface::kTransitionTimeoutSeconds,
            +[](gpointer data) -> gboolean {
              auto* ctx = static_cast<MpvLegTimeout*>(data);
              MpvPlugin* self = ctx->self;
              self->hdr_mpv_leg_timeout_source_ = 0;
              if (self->generation == ctx->generation && self->video_surface != nullptr) {
                g_warning(
                    "MPV video plane: mpv never answered the output colour-space switch within %d "
                    "seconds; abandoning the transaction and resuming presentation",
                    mpv::WaylandVideoSurface::kTransitionTimeoutSeconds);
                // mpv's state is unknown: present undescribed (sRGB) rather than stay held.
                self->video_surface->AbortHdrTransition(ctx->token);
                self->video_surface->ForceUndescribed();
                render_video_plane(self, TRUE);
              }
              // A late reply from mpv is swallowed by the shared latch.
              ctx->finish_leg(MPV_ERROR_UNSUPPORTED);
              return G_SOURCE_REMOVE;
            },
            timeout_ctx, +[](gpointer data) { delete static_cast<MpvLegTimeout*>(data); });
      });
}

static void run_next_hdr_transaction(MpvPlugin* self) {
  if (self->hdr_queue.empty()) {
    self->hdr_transaction_in_flight = false;
    if (self->hdr_reapply_pending) {
      self->hdr_reapply_pending = false;
      request_hdr_reapply(self);
    }
    return;
  }
  // Let an in-flight render land first, or its swap would pair an old-colour buffer with the
  // staged description. The render completion re-enters here.
  if (self->render_in_flight) {
    self->hdr_transaction_in_flight = true;
    self->hdr_start_deferred = TRUE;
    return;
  }
  PendingHdrRequest request = std::move(self->hdr_queue.front());
  self->hdr_queue.pop_front();
  self->hdr_transaction_in_flight = true;
  // Resolved now so a mode refused since enqueue is not applied.
  const mpv::HdrToneMapping mode = request.mode.value_or(self->hdr_tone_mapping_desired);
  apply_hdr_state(self, request.allow, mode, [self, done = std::move(request.done)](int error) {
    if (done) done(error);
    run_next_hdr_transaction(self);
  });
}

static void submit_hdr_transaction(
    MpvPlugin* self, bool allow, std::optional<mpv::HdrToneMapping> mode, std::function<void(int)> done) {
  if (self->video_surface == nullptr || self->player == nullptr) {
    if (done) done(MPV_ERROR_UNINITIALIZED);
    return;
  }
  PendingHdrRequest request;
  request.allow = allow;
  request.mode = mode;
  request.done = std::move(done);
  self->hdr_queue.push_back(std::move(request));
  if (!self->hdr_transaction_in_flight) run_next_hdr_transaction(self);
}

// A non-empty queue always implies the flag is set, so the queue needs no separate test.
static bool hdr_busy(MpvPlugin* self) { return self->hdr_transaction_in_flight; }

// Internal re-applies (playback restart, preferred-description change) coalesce into a flag
// rather than queueing.
static void request_hdr_reapply(MpvPlugin* self) {
  if (self->video_surface == nullptr) return;
  if (hdr_busy(self)) {
    self->hdr_reapply_pending = true;
    return;
  }
  submit_hdr_transaction(self, self->hdr_wanted != FALSE, std::nullopt, nullptr);
}

static void handle_preferred_changed(MpvPlugin* self) {
  if (self->video_surface == nullptr) return;

  // Moving between monitors raises no Flutter event on Wayland, so this is how Dart learns
  // isHDRSupported may have changed. Sent even when the re-apply is deferred.
  send_named_event(self, "hdr-output-changed");

  // An in-flight transaction has not yet updated the state compared below; defer instead.
  if (hdr_busy(self)) {
    request_hdr_reapply(self);
    return;
  }

  // The peak matters too: moving between HDR outputs of different brightness changes it.
  const mpv::HdrMetadata source = read_source_hdr_metadata(self);
  const mpv::HdrDecision decision = decide_hdr(self, self->hdr_wanted != FALSE, self->hdr_tone_mapping_desired, source);

  if (decision.describe == self->video_surface->hdr_active() &&
      decision.target_peak_nits == self->applied_target_peak) {
    return;
  }
  g_message("MPV video plane: preferred description changed; re-evaluating HDR");
  request_hdr_reapply(self);
}

// vo=libmpv has no window, so display-fps reads 0 and display-sync has no vsync interval;
// display-fps-override supplies it. GDK reports millihertz.
static void apply_display_fps(MpvPlugin* self, GdkMonitor* monitor) {
  if (monitor == nullptr || !self->player) return;
  const int refresh_mhz = gdk_monitor_get_refresh_rate(monitor);
  if (refresh_mhz <= 0 || refresh_mhz == self->applied_display_fps_mhz) return;
  self->applied_display_fps_mhz = refresh_mhz;
  g_message("MPV video plane: display refresh rate %d mHz", refresh_mhz);
  self->player->SetPropertyAsync("display-fps-override", refresh_mhz / 1000.0, nullptr);
}

static gboolean start_video_plane(MpvPlugin* self, FlView* view, std::string* error) {
  if (view == nullptr) {
    *error = "The window has no Flutter view to place a video plane under";
    return FALSE;
  }
  GtkWidget* widget = GTK_WIDGET(view);
  if (!mpv::WaylandVideoSurface::IsSupported(gtk_widget_get_display(widget))) {
    *error =
        "Video needs a Wayland session. This looks like an X11 session; log in "
        "under Wayland, or run X11 applications through XWayland instead.";
    return FALSE;
  }

  // The plane sits below the toplevel and only shows through its alpha channel; without RGBA
  // the video area would silently go blank.
  GtkWidget* toplevel = gtk_widget_get_toplevel(widget);
  if (toplevel != nullptr && gtk_widget_is_toplevel(toplevel)) {
    GdkScreen* screen = gtk_widget_get_screen(toplevel);
    GdkVisual* rgba = screen != nullptr ? gdk_screen_get_rgba_visual(screen) : nullptr;
    if (rgba == nullptr || gtk_widget_get_visual(toplevel) != rgba) {
      *error = "The compositor gave the window no alpha channel, so a video plane below it could never be seen";
      return FALSE;
    }
  }

  auto surface = std::make_unique<mpv::WaylandVideoSurface>();
  if (!surface->Create(widget, error)) return FALSE;
  if (!self->player->InitRenderContextForSurface(
          surface->egl_display(), surface->egl_config(), surface->egl_surface(), surface->depth_bits())) {
    surface->Destroy();
    *error = "The GPU driver would not create a render context for the video plane";
    return FALSE;
  }

  self->video_surface = std::move(surface);
  self->video_surface->SetFrameCallback([self]() { render_video_plane(self, FALSE); });
  self->video_surface->SetForcedRenderCallback([self]() { render_video_plane(self, TRUE); });
  self->video_surface->SetPreferredChangedCallback([self]() { handle_preferred_changed(self); });
  // Until the plane reports its output, use the toplevel's monitor.
  self->video_surface->SetMonitorEnteredCallback([self](GdkMonitor* monitor) { apply_display_fps(self, monitor); });
  if (GdkWindow* window = toplevel != nullptr ? gtk_widget_get_window(toplevel) : nullptr) {
    apply_display_fps(self, gdk_display_get_monitor_at_window(gtk_widget_get_display(widget), window));
  }
  self->player->SetRedrawCallback([self]() { render_video_plane(self, FALSE); });
  // playback-restart is not ordered against the reconfigure that sets the source's colour
  // space, so the metadata parse re-applies too.
  self->player->SetSourceMetadataCallback([self]() { request_hdr_reapply(self); });
  // VYSE_PLANE_RENDER_MAIN_THREAD is an escape hatch for driver problems.
  if (g_getenv("VYSE_PLANE_RENDER_MAIN_THREAD") != nullptr) {
    g_message("MPV video plane: rendering on the GTK main thread (VYSE_PLANE_RENDER_MAIN_THREAD)");
  } else {
    self->render_executor = std::make_unique<mpv::PlaneRenderExecutor>();
  }
  // Dart re-sends a rect only on change, so hand over one that arrived early.
  apply_pending_rect(self);
  return TRUE;
}

static gboolean start_texture_fallback(MpvPlugin* self, std::string* error) {
  FlView* view = fl_plugin_registrar_get_view(self->registrar);
  auto fallback = std::make_unique<vyse::TextureFallback>();
  if (!fallback->Start(self->registrar, GTK_WIDGET(view), self->player->vyse_raw_handle(), error)) return FALSE;
  if (self->has_pending_rect) fallback->SetSize(self->pending_rect.width, self->pending_rect.height);
  self->texture_fallback = std::move(fallback);
  return TRUE;
}

static void mpv_plugin_dispose(GObject* object) {
  MpvPlugin* self = MPV_PLUGIN(object);
  release_video_resources(self);
  g_clear_object(&self->method_channel);
  g_clear_object(&self->event_channel);
  g_clear_object(&self->registrar);
  G_OBJECT_CLASS(mpv_plugin_parent_class)->dispose(object);
}

// g_type_create_instance runs no C++ constructors or destructors: non-trivial members are
// placement-constructed in init and destroyed here, in reverse (a zeroed std::deque crashes).
static void mpv_plugin_finalize(GObject* object) {
  MpvPlugin* self = MPV_PLUGIN(object);
  self->hdr_queue.~HdrQueue();
  self->render_executor.~ExecutorPtr();
  self->texture_fallback.~TextureFallbackPtr();
  self->video_surface.~VideoSurfacePtr();
  self->player.~PlayerPtr();
  G_OBJECT_CLASS(mpv_plugin_parent_class)->finalize(object);
}

static void mpv_plugin_class_init(MpvPluginClass* klass) {
  G_OBJECT_CLASS(klass)->dispose = mpv_plugin_dispose;
  G_OBJECT_CLASS(klass)->finalize = mpv_plugin_finalize;
}

static void mpv_plugin_init(MpvPlugin* self) {
  new (&self->player) PlayerPtr();
  new (&self->video_surface) VideoSurfacePtr();
  new (&self->texture_fallback) TextureFallbackPtr();
  new (&self->hdr_queue) HdrQueue();
  // Non-trivially-default-constructible, but trivially destructible.
  new (&self->last_logged_source) mpv::HdrMetadata();
  self->visible = FALSE;
  self->initialized = FALSE;
  self->audio_only = FALSE;
  self->generation = 0;
}

MpvPlugin* mpv_plugin_new(FlPluginRegistrar* registrar, const gchar* channel_name, gboolean audio_only) {
  MpvPlugin* self = MPV_PLUGIN(g_object_new(MPV_PLUGIN_TYPE, nullptr));

  self->registrar = FL_PLUGIN_REGISTRAR(g_object_ref(registrar));
  self->audio_only = audio_only;

  self->player = std::make_unique<mpv::MpvPlayer>(audio_only);

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->method_channel =
      fl_method_channel_new(fl_plugin_registrar_get_messenger(registrar), channel_name, FL_METHOD_CODEC(codec));

  fl_method_channel_set_method_call_handler(self->method_channel, mpv_plugin_handle_method_call, self, nullptr);

  g_autofree gchar* event_channel_name = g_strconcat(channel_name, "/events", nullptr);
  self->event_channel =
      fl_event_channel_new(fl_plugin_registrar_get_messenger(registrar), event_channel_name, FL_METHOD_CODEC(codec));

  return self;
}

[[maybe_unused]] static MpvPlugin* g_mpv_plugin = nullptr;

void mpv_plugin_register_with_registrar(FlPluginRegistrar* registrar) {
  g_mpv_plugin = mpv_plugin_new(registrar, "vyse/mpv_player", FALSE);
}

// Audio-only core that decodes a video's sound to a file (ao=pcm) for subtitle sync.
[[maybe_unused]] static MpvPlugin* g_mpv_audio_listener_plugin = nullptr;

void mpv_audio_listener_plugin_register_with_registrar(FlPluginRegistrar* registrar) {
  g_mpv_audio_listener_plugin = mpv_plugin_new(registrar, "vyse/mpv_audio_listener", TRUE);
}

// fl_method_success_response_new() takes its own reference.
static FlMethodResponse* bool_success_response(gboolean value) {
  g_autoptr(FlValue) result = fl_value_new_bool(value);
  return FL_METHOD_RESPONSE(fl_method_success_response_new(result));
}

static void mpv_plugin_handle_method_call(FlMethodChannel* channel, FlMethodCall* method_call, gpointer user_data) {
  (void)channel;
  MpvPlugin* self = MPV_PLUGIN(user_data);
  const gchar* method = fl_method_call_get_name(method_call);
  FlValue* args = fl_method_call_get_args(method_call);

  g_autoptr(FlMethodResponse) response = nullptr;

  if (strcmp(method, "initialize") == 0) {
    if (self->audio_only) {
      if (!self->initialized) {
        if (!self->player || self->player->IsDisposed()) {
          self->player = std::make_unique<mpv::MpvPlayer>(/*audio_only=*/true);
        }
        if (self->player->Initialize()) {
          self->player->SetEventCallback([self](FlValue* event) { send_event(self, event); });
          self->initialized = TRUE;
        }
      }
      if (self->initialized) {
        response = bool_success_response(TRUE);
      } else {
        response =
            FL_METHOD_RESPONSE(fl_method_error_response_new("INIT_FAILED", "Failed to initialize MPV player", nullptr));
      }
    } else if ((self->video_surface && self->video_surface->valid()) || self->texture_fallback) {
      response = bool_success_response(TRUE);
    } else {
      if (!self->player || self->player->IsDisposed()) {
        self->player = std::make_unique<mpv::MpvPlayer>();
      }

      std::string error;
      if (!self->player->Initialize()) {
        release_video_resources(self);
        response =
            FL_METHOD_RESPONSE(fl_method_error_response_new("INIT_FAILED", "Failed to initialize MPV player", nullptr));
      } else if (start_video_plane(self, fl_plugin_registrar_get_view(self->registrar), &error)) {
        ++self->generation;
        self->player->SetEventCallback([self](FlValue* event) { send_event(self, event); });
        self->initialized = TRUE;
        response = bool_success_response(TRUE);
      } else if (vyse::TextureFallback::Supported(GTK_WIDGET(fl_plugin_registrar_get_view(self->registrar))) &&
                 start_texture_fallback(self, &error)) {
        // SDR texture fallback; Dart picks it up through vyseTextureId.
        g_message("MPV: no video plane (%s); using the texture fallback", error.c_str());
        ++self->generation;
        self->player->SetEventCallback([self](FlValue* event) { send_event(self, event); });
        self->initialized = TRUE;
        response = bool_success_response(TRUE);
      } else {
        g_warning("MPV: no video plane: %s", error.c_str());
        release_video_resources(self);
        response = FL_METHOD_RESPONSE(fl_method_error_response_new("VIDEO_PLANE_UNSUPPORTED", error.c_str(), nullptr));
      }
    }
  } else if (strcmp(method, "dispose") == 0) {
    release_video_resources(self);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(method, "command") == 0) {
    if (!self->player || !self->initialized) {
      response = FL_METHOD_RESPONSE(fl_method_error_response_new("NOT_INITIALIZED", "Player not initialized", nullptr));
    } else {
      FlValue* args_value = fl_value_lookup_string(args, "args");
      if (args_value == nullptr || fl_value_get_type(args_value) != FL_VALUE_TYPE_LIST) {
        response = FL_METHOD_RESPONSE(fl_method_error_response_new("INVALID_ARGS", "Missing 'args' list", nullptr));
      } else {
        std::vector<std::string> command_args;
        size_t len = fl_value_get_length(args_value);
        for (size_t i = 0; i < len; i++) {
          FlValue* item = fl_value_get_list_value(args_value, i);
          if (fl_value_get_type(item) == FL_VALUE_TYPE_STRING) {
            command_args.push_back(fl_value_get_string(item));
          }
        }
        g_object_ref(method_call);
        self->player->CommandAsync(command_args, [method_call](int error, const mpv_node* command_result) {
          g_autoptr(FlMethodResponse) async_response = nullptr;
          if (error < 0) {
            async_response =
                FL_METHOD_RESPONSE(fl_method_error_response_new("COMMAND_FAILED", "MPV command failed", nullptr));
          } else {
            // loadfile answers with its playlist entry id so Dart can tie events to that source.
            int64_t playlist_entry_id = 0;
            g_autoptr(FlValue) reply = nullptr;
            if (vyse::mpv_common::PlaylistEntryIdFromCommandResult(command_result, &playlist_entry_id)) {
              reply = fl_value_new_map();
              fl_value_set_string_take(reply, "playlistEntryId", fl_value_new_int(playlist_entry_id));
            }
            async_response = FL_METHOD_RESPONSE(fl_method_success_response_new(reply));
          }
          fl_method_call_respond(method_call, async_response, nullptr);
          g_object_unref(method_call);
        });
        return;
      }
    }
  } else if (strcmp(method, "setProperty") == 0) {
    if (!self->player || !self->initialized) {
      response = FL_METHOD_RESPONSE(fl_method_error_response_new(
          vyse::mpv_common::kSetPropertyNotInitializedCode, "Player not initialized", nullptr));
    } else {
      FlValue* name_value = fl_value_lookup_string(args, "name");
      FlValue* value_value = fl_value_lookup_string(args, "value");

      if (name_value == nullptr || fl_value_get_type(name_value) != FL_VALUE_TYPE_STRING) {
        response = FL_METHOD_RESPONSE(fl_method_error_response_new("INVALID_ARGS", "Missing 'name'", nullptr));
      } else if (value_value == nullptr || fl_value_get_type(value_value) != FL_VALUE_TYPE_STRING) {
        response = FL_METHOD_RESPONSE(fl_method_error_response_new("INVALID_ARGS", "Missing 'value'", nullptr));
      } else if (self->video_surface && g_strcmp0(fl_value_get_string(name_value), "hdr-tone-mapping") == 0) {
        // Not an mpv property: selects who tone-maps. Unknown values are rejected rather than
        // defaulted, since this knob exists for A/B comparison.
        const char* mode = fl_value_get_string(value_value);
        const bool is_player = g_strcmp0(mode, "player") == 0;
        const bool is_compositor = g_strcmp0(mode, "compositor") == 0;
        if (!is_player && !is_compositor) {
          response = FL_METHOD_RESPONSE(fl_method_error_response_new(
              "INVALID_ARGS", "hdr-tone-mapping must be 'compositor' or 'player'", nullptr));
        } else {
          const mpv::HdrToneMapping requested =
              is_player ? mpv::HdrToneMapping::kPlayer : mpv::HdrToneMapping::kCompositor;
          // Not a no-op while a change is pending: `desired` may still be reverted.
          if (requested != self->hdr_tone_mapping || hdr_busy(self)) {
            // `hdr_tone_mapping` is committed only if mpv accepts, keeping native and Dart in agreement.
            self->hdr_tone_mapping_desired = requested;
            const uint64_t serial = ++self->hdr_mode_request_serial;
            const std::string mode_string = mode;
            g_object_ref(method_call);
            submit_hdr_transaction(
                self, self->hdr_wanted != FALSE, requested, [self, method_call, serial, mode_string](int error) {
                  g_autoptr(FlMethodResponse) async_response = nullptr;
                  if (vyse::mpv_common::SetPropertyStatusSucceeded(error)) {
                    async_response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
                  } else {
                    // Revert only if no newer request has claimed the desire.
                    if (self->hdr_mode_request_serial == serial) {
                      self->hdr_tone_mapping_desired = self->hdr_tone_mapping;
                    }
                    async_response = FL_METHOD_RESPONSE(fl_method_error_response_new(
                        vyse::mpv_common::kSetPropertyFailedCode,
                        (std::string("hdr-tone-mapping='") + mode_string + "' failed: " + mpv_error_string(error))
                            .c_str(),
                        nullptr));
                  }
                  fl_method_call_respond(method_call, async_response, nullptr);
                  g_object_unref(method_call);
                });
            return;
          }
          response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
        }
      } else if (self->video_surface && g_strcmp0(fl_value_get_string(name_value), "hdr-enabled") == 0) {
        // HDR needs mpv emitting PQ and the compositor told so; not a plain property.
        const bool enabled = vyse::mpv_common::ParseEnabledFlag(fl_value_get_string(value_value));
        // Kept even while the output is SDR, so the plane can be re-described on an HDR output;
        // refused only when the plane can never carry HDR.
        const gboolean previous_wanted = self->hdr_wanted;
        self->hdr_wanted = enabled ? TRUE : FALSE;
        if (enabled && !(self->video_surface->supports_hdr())) {
          self->hdr_wanted = previous_wanted;
          response = FL_METHOD_RESPONSE(fl_method_error_response_new(
              "HDR_UNSUPPORTED", "This compositor or video plane cannot carry HDR", nullptr));
        } else {
          g_object_ref(method_call);
          const uint64_t serial = ++self->hdr_enable_request_serial;
          submit_hdr_transaction(
              self, enabled, std::nullopt, [self, method_call, serial, previous_wanted, enabled](int error) {
                g_autoptr(FlMethodResponse) async_response = nullptr;
                if (vyse::mpv_common::SetPropertyStatusSucceeded(error)) {
                  async_response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
                } else {
                  if (self->hdr_enable_request_serial == serial) self->hdr_wanted = previous_wanted;
                  async_response = FL_METHOD_RESPONSE(fl_method_error_response_new(
                      vyse::mpv_common::kSetPropertyFailedCode,
                      (std::string("hdr-enabled='") + (enabled ? "yes" : "no") + "' failed: " + mpv_error_string(error))
                          .c_str(),
                      nullptr));
                }
                fl_method_call_respond(method_call, async_response, nullptr);
                g_object_unref(method_call);
              });
          return;
        }
      } else if (
          self->texture_fallback && (g_strcmp0(fl_value_get_string(name_value), "hdr-enabled") == 0 ||
                                     g_strcmp0(fl_value_get_string(name_value), "hdr-tone-mapping") == 0)) {
        // The texture fallback is SDR, and neither name is an mpv property.
        if (g_strcmp0(fl_value_get_string(name_value), "hdr-enabled") == 0 &&
            vyse::mpv_common::ParseEnabledFlag(fl_value_get_string(value_value))) {
          response = FL_METHOD_RESPONSE(
              fl_method_error_response_new("HDR_UNSUPPORTED", "HDR needs the Wayland video plane", nullptr));
        } else {
          response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
        }
      } else if (
          !self->audio_only && g_strcmp0(fl_value_get_string(name_value), "vo") == 0 &&
          g_strcmp0(fl_value_get_string(value_value), "libmpv") != 0) {
        // The render context is bound to vo=libmpv; switching vo would open a separate window and
        // orphan the plane.
        response = FL_METHOD_RESPONSE(fl_method_error_response_new(
            vyse::mpv_common::kSetPropertyFailedCode,
            "vo is owned by the player: embedded video renders through vo=libmpv and a windowed VO "
            "(gpu-next) cannot be used inside the app",
            nullptr));
      } else {
        // Name and value make refusals attributable; truncated so tokens or URLs stay bounded in the log.
        const std::string property_name = fl_value_get_string(name_value);
        const std::string property_value = fl_value_get_string(value_value);
        g_object_ref(method_call);
        self->player->SetPropertyAsync(
            property_name, property_value, [method_call, property_name, property_value](int error) {
              g_autoptr(FlMethodResponse) async_response = nullptr;
              if (vyse::mpv_common::SetPropertyStatusSucceeded(error)) {
                async_response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
              } else {
                const char* error_code = vyse::mpv_common::SetPropertyErrorCode(error);
                std::string description;
                if (error == MPV_ERROR_UNINITIALIZED) {
                  description = "Player not initialized";
                } else {
                  description = "setProperty '" + property_name + "'='" + property_value +
                                "' failed: " + vyse::mpv_common::SetPropertyErrorDescription(error);
                  if (description.size() > vyse::mpv_common::kSetPropertyErrorDescriptionLimit) {
                    description.resize(vyse::mpv_common::kSetPropertyErrorDescriptionLimit);
                  }
                }
                async_response =
                    FL_METHOD_RESPONSE(fl_method_error_response_new(error_code, description.c_str(), nullptr));
              }
              fl_method_call_respond(method_call, async_response, nullptr);
              g_object_unref(method_call);
            });
        return;
      }
    }
  } else if (strcmp(method, "setLogLevel") == 0) {
    if (!self->player || !self->initialized) {
      response = FL_METHOD_RESPONSE(fl_method_error_response_new("NOT_INITIALIZED", "Player not initialized", nullptr));
    } else {
      FlValue* level_value = fl_value_lookup_string(args, "level");

      if (level_value == nullptr || fl_value_get_type(level_value) != FL_VALUE_TYPE_STRING) {
        response = FL_METHOD_RESPONSE(fl_method_error_response_new("INVALID_ARGS", "Missing 'level'", nullptr));
      } else {
        self->player->SetLogLevel(fl_value_get_string(level_value));
        response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
      }
    }
  } else if (strcmp(method, "getProperty") == 0) {
    if (!self->player || !self->initialized) {
      response = FL_METHOD_RESPONSE(fl_method_error_response_new("NOT_INITIALIZED", "Player not initialized", nullptr));
    } else {
      FlValue* name_value = fl_value_lookup_string(args, "name");

      if (name_value == nullptr || fl_value_get_type(name_value) != FL_VALUE_TYPE_STRING) {
        response = FL_METHOD_RESPONSE(fl_method_error_response_new("INVALID_ARGS", "Missing 'name'", nullptr));
      } else {
        g_object_ref(method_call);
        self->player->GetPropertyAsync(
            fl_value_get_string(name_value), [method_call](int error, const std::string& value) {
              g_autoptr(FlMethodResponse) async_response = nullptr;
              if (error < 0 || value.empty()) {
                async_response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
              } else {
                g_autoptr(FlValue) reply = fl_value_new_string(value.c_str());
                async_response = FL_METHOD_RESPONSE(fl_method_success_response_new(reply));
              }
              fl_method_call_respond(method_call, async_response, nullptr);
              g_object_unref(method_call);
            });
        return;
      }
    }
  } else if (strcmp(method, "observeProperty") == 0) {
    if (!self->player || !self->initialized) {
      response = FL_METHOD_RESPONSE(fl_method_error_response_new("NOT_INITIALIZED", "Player not initialized", nullptr));
    } else {
      FlValue* name_value = fl_value_lookup_string(args, "name");
      FlValue* format_value = fl_value_lookup_string(args, "format");
      FlValue* id_value = fl_value_lookup_string(args, "id");

      if (name_value == nullptr || fl_value_get_type(name_value) != FL_VALUE_TYPE_STRING) {
        response = FL_METHOD_RESPONSE(fl_method_error_response_new("INVALID_ARGS", "Missing 'name'", nullptr));
      } else if (format_value == nullptr || fl_value_get_type(format_value) != FL_VALUE_TYPE_STRING) {
        response = FL_METHOD_RESPONSE(fl_method_error_response_new("INVALID_ARGS", "Missing 'format'", nullptr));
      } else if (id_value == nullptr || fl_value_get_type(id_value) != FL_VALUE_TYPE_INT) {
        response = FL_METHOD_RESPONSE(fl_method_error_response_new("INVALID_ARGS", "Missing 'id'", nullptr));
      } else {
        self->player->ObserveProperty(
            fl_value_get_string(name_value), fl_value_get_string(format_value),
            static_cast<int>(fl_value_get_int(id_value)));
        response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
      }
    }
  } else if (strcmp(method, "setVisible") == 0) {
    FlValue* visible_value = fl_value_lookup_string(args, "visible");

    if (visible_value == nullptr || fl_value_get_type(visible_value) != FL_VALUE_TYPE_BOOL) {
      response = FL_METHOD_RESPONSE(fl_method_error_response_new("INVALID_ARGS", "Missing 'visible'", nullptr));
    } else {
      self->visible = fl_value_get_bool(visible_value);

      if (self->video_surface) {
        // While quarantined, showing waits for a re-apply that can name the output first.
        if (self->visible && self->hdr_output_unnameable) {
          request_hdr_reapply(self);
        } else {
          self->video_surface->SetVisible(self->visible);
          // The redraw latch was consumed while hidden, so render explicitly.
          if (self->visible) render_video_plane(self, TRUE);
        }
      }
      if (self->texture_fallback && self->visible) self->texture_fallback->Redraw();

      response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
    }
  } else if (strcmp(method, "isHDRSupported") == 0) {
    response = bool_success_response(hdr_available(self));
  } else if (strcmp(method, "setVideoRect") == 0) {
    {
      auto read_int = [args](const char* key, int64_t* out) {
        FlValue* value = fl_value_lookup_string(args, key);
        if (value == nullptr || fl_value_get_type(value) != FL_VALUE_TYPE_INT) return false;
        *out = fl_value_get_int(value);
        return true;
      };
      int64_t left = 0, top = 0, right = 0, bottom = 0;
      if (!read_int("left", &left) || !read_int("top", &top) || !read_int("right", &right) ||
          !read_int("bottom", &bottom)) {
        response =
            FL_METHOD_RESPONSE(fl_method_error_response_new("INVALID_ARGS", "Missing video rect bounds", nullptr));
      } else {
        FlValue* dpr_value = fl_value_lookup_string(args, "devicePixelRatio");
        double dpr = 1.0;
        if (dpr_value != nullptr && fl_value_get_type(dpr_value) == FL_VALUE_TYPE_FLOAT) {
          dpr = fl_value_get_float(dpr_value);
        }
        // Clamp before the cast: an out-of-range double->int32 cast is UB (AArch64 saturates,
        // x86-64 gives INT32_MIN). NaN takes the default.
        if (!(dpr >= 1.0)) dpr = 1.0;
        if (dpr > 16.0) dpr = 16.0;
        const int32_t scale = static_cast<int32_t>(dpr + 0.5);
        // Clamp bounds to int32 before subtracting so a hostile rect cannot overflow.
        constexpr int64_t kMin = std::numeric_limits<int32_t>::min();
        constexpr int64_t kMax = std::numeric_limits<int32_t>::max();
        auto clamp32 = [](int64_t value) -> int64_t { return value < kMin ? kMin : (value > kMax ? kMax : value); };
        left = clamp32(left);
        top = clamp32(top);
        const int64_t width = clamp32(clamp32(right) - left);
        const int64_t height = clamp32(clamp32(bottom) - top);
        // Remembered even with no plane yet; Dart only re-sends a changed rect.
        self->pending_rect.x = static_cast<int32_t>(left);
        self->pending_rect.y = static_cast<int32_t>(top);
        self->pending_rect.width = static_cast<int32_t>(width);
        self->pending_rect.height = static_cast<int32_t>(height);
        self->pending_rect.scale = scale;
        self->has_pending_rect = TRUE;
        if (self->texture_fallback) self->texture_fallback->SetSize(static_cast<int>(width), static_cast<int>(height));
        if (self->video_surface) {
          if (self->render_in_flight) {
            // wl_egl_window_resize must not race the in-flight swap; the completion applies the rect.
            self->rect_apply_deferred = TRUE;
            self->plane_needs_render = TRUE;
          } else {
            apply_pending_rect(self);
            render_video_plane(self, TRUE);
          }
        }
        response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
      }
    }
  } else if (strcmp(method, "vyseTextureId") == 0) {
    if (self->texture_fallback && self->texture_fallback->texture_id() >= 0) {
      g_autoptr(FlValue) id = fl_value_new_int(self->texture_fallback->texture_id());
      response = FL_METHOD_RESPONSE(fl_method_success_response_new(id));
    } else {
      response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
    }
  } else if (strcmp(method, "updateFrame") == 0) {
    // Force a render: mpv may have no new frame, but the screen is stale.
    if (self->visible) render_video_plane(self, TRUE);
    if (self->texture_fallback) self->texture_fallback->Redraw();
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(method, "isInitialized") == 0) {
    gboolean initialized = self->player && self->initialized;
    response = bool_success_response(initialized);
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }

  fl_method_call_respond(method_call, response, nullptr);
}
