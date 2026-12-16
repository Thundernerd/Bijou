#ifndef MPV_PLAYER_H_
#define MPV_PLAYER_H_

#include <Windows.h>
#include <flutter/encodable_value.h>
#include <mpv/client.h>

#include <atomic>
#include <chrono>
#include <cstdint>
#include <functional>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#include "../../../shared/mpv/mpv_player_common.h"

namespace mpv {
struct InnerWindowSubclassState;

// Style of the window mpv renders into. WS_DISABLED takes the host, and every
// window mpv creates inside it, out of input targeting so mouse, touch, and pen
// over the video reach the parent Flutter view instead of mpv's thread.
inline constexpr DWORD kVideoHostWindowStyle = WS_CHILD | WS_CLIPSIBLINGS | WS_DISABLED;

class MpvPlayer {
 public:
  using EventCallback = std::function<void(const flutter::EncodableValue&)>;

  // |audio_only| runs mpv as a windowless sound-only core: no child HWND, no VO,
  // video decode disabled entirely (vid=no).
  explicit MpvPlayer(bool audio_only = false);
  ~MpvPlayer();

  // In audio-only mode |view| is ignored (pass nullptr).
  bool Initialize(HWND view);

  void Dispose();

  bool IsInitialized() const { return mpv_ != nullptr; }

  void Command(const std::vector<std::string>& args);

  using StatusCallback = vyse::mpv_common::StatusCallback;
  using CommandCallback = vyse::mpv_common::CommandCallback;
  using GetPropertyCallback = vyse::mpv_common::GetPropertyCallback;

  void CommandAsync(const std::vector<std::string>& args, CommandCallback callback);

  void SetProperty(const std::string& name, const std::string& value);

  void SetPropertyAsync(const std::string& name, const std::string& value, StatusCallback callback);

  void GetPropertyAsync(const std::string& name, GetPropertyCallback callback);

  void ObserveProperty(const std::string& name, const std::string& format, int id);

  HWND GetHwnd() const { return hwnd_; }

  void SetRect(RECT rect, double device_pixel_ratio);

  void SetVisible(bool visible);

  void SetLogLevel(const std::string& level);

  void SetEventCallback(EventCallback callback);

  // NotifyPowerResume only sets an atomic flag for the event thread, so it can't race Dispose.
  void NotifyPowerSuspend();
  void NotifyPowerResume();

  // mpv re-reads the refresh rate only when its own window gets WM_DISPLAYCHANGE, so it is posted
  // to the inner window (#2484).
  void NotifyDisplayChange(WPARAM wparam, LPARAM lparam);

 private:
  friend class MpvPlayerPropertyContractTestPeer;

  void StartEventLoop();
  void StopEventLoop();
  void EventLoop();
  void HandleMpvEvent(mpv_event* event);
  void SendPropertyChange(const char* name, mpv_node* data);
  void SendActiveSourceEvent(const std::string& name);
  void SendPlaybackRestartEvent(const double* position_seconds);
  void SendEvent(const std::string& name, const flutter::EncodableMap& data = {});
  // Hands one message to the event callback, or to held_events_ while an error
  // end-file's drain is holding everything but log lines.
  void DeliverEvent(flutter::EncodableValue message, bool is_log_message);
  void ReleaseHeldEvents();
  void MaybeRunAudioRecovery();
  void TryAudioReload(const char* reason, int attempt, uint64_t request_generation);
  void LogRecovery(const std::string& text);
  void LogHdrPipelineOnce();
  void EnsureMpvInnerSubclassed();
  void DetachMpvInnerSubclass();

  const bool audio_only_;
  mpv_handle* mpv_ = nullptr;
  HWND hwnd_ = nullptr;
  HWND forward_target_view_ = nullptr;
  std::mutex inner_subclass_mutex_;
  std::shared_ptr<InnerWindowSubclassState> inner_subclass_;

  std::thread event_thread_;
  std::atomic<bool> running_{false};
  EventCallback event_callback_;
  std::mutex callback_mutex_;
  vyse::mpv_common::AudioRecoveryState audio_recovery_;
  // Set when audio recovery gave up and stopped playback itself; the END_FILE
  // that stop produces is then reported as the AO_INIT_FAILED error the core
  // would have raised without audio-fallback-to-null. Event thread only.
  bool audio_output_failed_ = false;

  vyse::mpv_common::AsyncRequestRegistry pending_requests_;
  vyse::mpv_common::PropertyObservationRegistry observed_properties_;
  // What an error END_FILE's drain holds back until it reaches
  // MPV_EVENT_NONE, so the log lines explaining the failure reach Dart first
  // (see ErrorEndFileHold). Event thread only; empty outside that drain.
  vyse::mpv_common::ErrorEndFileHold<flutter::EncodableValue> held_events_;
  // The playlist entry whose START_FILE event was most recently dequeued.
  // Event payloads copy this value before the plugin queues them to the
  // platform thread, so a later START_FILE cannot relabel delayed properties.
  int64_t active_source_id_ = 0;
  bool has_active_source_id_ = false;

  bool hdr_enabled_ = true;
  // Set during Initialize when a Qualcomm Adreno GPU is present; names the
  // tone-map LUT workaround so the first file load can log it.
  bool adreno_tone_map_workaround_ = false;
  bool hdr_config_logged_ = false;

  void SetHDREnabled(bool enabled, StatusCallback callback = nullptr);
};

}  // namespace mpv

#endif  // MPV_PLAYER_H_
