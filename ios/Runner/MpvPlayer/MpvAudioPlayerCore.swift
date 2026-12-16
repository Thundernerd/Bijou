import Foundation
import Libmpv

class MpvAudioPlayerCore: MpvPlayerCoreBase {
  func initialize() -> Bool {
    guard !isInitialized else {
      MpvLog.debug("[MpvAudioPlayerCore] Already initialized")
      return true
    }

    let created = createMpvContext { [self] mpv in
      checkError(mpv_set_option_string(mpv, "vid", "no"))
      // Critical: without this, embedded cover art is exposed as a video
      // track and mpv would try to present it.
      checkError(mpv_set_option_string(mpv, "audio-display", "no"))
      checkError(mpv_set_option_string(mpv, "force-window", "no"))
      // Dart arms gapless transitions via `loadfile append`.
      checkError(mpv_set_option_string(mpv, "gapless-audio", "weak"))
      // Match the video core: hold the final track at EOF (eof-reached flips
      // true) instead of unloading, so Dart's completed handling still works.
      checkError(mpv_set_option_string(mpv, "keep-open", "yes"))
    }
    guard created else { return false }

    isInitialized = true
    MpvLog.debug("[MpvAudioPlayerCore] Initialized successfully")
    return true
  }

  func dispose() {
    guard beginDisposal() else { return }

    disposeSharedState(destroySynchronously: false)
    isInitialized = false
    MpvLog.debug("[MpvAudioPlayerCore] Disposed")
  }

  deinit {
    dispose()
  }
}
