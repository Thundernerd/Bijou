import AVFoundation
import Foundation
import Libmpv
import QuartzCore

#if os(iOS) || os(tvOS)
  import UIKit
#elseif os(macOS)
  import Cocoa
#endif

struct MpvLifecycleUnavailableError: LocalizedError {
  let errorDescription: String?

  init(_ description: String) {
    errorDescription = description
  }
}

/// Gates debug traces: `print` is not compiled out of release builds, and the `@autoclosure`
/// message is never built while the gate is shut. Opened by a verbose `setLogLevel`.
enum MpvLog {
  #if DEBUG
    static var isDebugEnabled = true
  #else
    static var isDebugEnabled = false
  #endif

  static func isVerbose(_ level: String) -> Bool {
    level == "v" || level == "debug" || level == "trace"
  }

  static func debug(_ message: @autoclosure () -> String) {
    guard isDebugEnabled else { return }
    print(message())
  }

  static func error(_ message: String) {
    print(message)
  }
}

protocol MpvPlayerDelegate: AnyObject {
  func onPropertyChange(name: String, value: Any?, sourceId: Int64?)
  func onEvent(name: String, data: [String: Any]?)
  /// The player hides its video right after this; a delegate that moves it into PiP must do it here.
  func playerWindowHidden()
}

extension MpvPlayerDelegate {
  func playerWindowHidden() {}
}

class MpvVideoLayer: AVSampleBufferDisplayLayer {}

/// mpv does not guarantee UTF-8 (log messages, error strings, paths) and Flutter codecs reject
/// invalid UTF-8, so this falls back to Latin-1.
func safeString(_ cstr: UnsafePointer<CChar>) -> String {
  if let string = String(validatingUTF8: cstr) {
    return string
  }

  let length = strlen(cstr)
  let buffer = UnsafeBufferPointer(
    start: UnsafeRawPointer(cstr).assumingMemoryBound(to: UInt8.self),
    count: length
  )
  return String(buffer.map { Character(Unicode.Scalar($0)) })
}

final class MpvWakeupCallbackContext {
  private let lock = NSLock()
  private weak var core: MpvPlayerCoreBase?

  init(core: MpvPlayerCoreBase) {
    self.core = core
  }

  func dispatchWakeup() {
    lock.lock()
    defer { lock.unlock() }
    core?.readEventsFromCallback()
  }

  func detach() {
    lock.lock()
    core = nil
    lock.unlock()
  }
}

#if os(iOS)
  /// Activates the audio session while a video core is created so the first frame doesn't wait on
  /// the audio output doing it on mpv's thread (blocking, so off the main thread). Deactivates once no
  /// context is left, since a core whose output never opened would leave other apps' audio stopped.
  final class MpvAudioSessionActivation {
    struct Session {
      var activate: () throws -> Void
      var deactivate: () throws -> Void

      static let system = Session(
        activate: {
          // What ao_avfoundation sets before it activates the session.
          let session = AVAudioSession.sharedInstance()
          try session.setCategory(.playback, mode: .moviePlayback)
          try session.setActive(true)
        },
        deactivate: {
          try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
      )
    }

    static let shared = MpvAudioSessionActivation(session: .system)

    /// Serial, so that a core's activation and the deactivation after its
    /// disposal run in the order they were asked for.
    let queue = DispatchQueue(label: "com.vyse.mpv.audio-session", qos: .userInitiated)
    private let session: Session
    /// Counted on the caller's thread, not on `queue`: a deactivation still
    /// queued behind a slow activation must see an audio core created since,
    /// whose own output may already have activated the session.
    private let contextsLock = NSLock()
    private var liveContexts = 0
    /// Only touched on `queue`.
    private var activated = false

    init(session: Session) {
      self.session = session
    }

    func contextWillBeCreated(activating: Bool) {
      contextsLock.lock()
      liveContexts += 1
      contextsLock.unlock()
      guard activating else { return }
      queue.async { [self] in
        do {
          try session.activate()
          activated = true
        } catch {
          // mpv's audio output activates the session itself when it opens.
          MpvLog.debug("[MpvAudioSessionActivation] Failed to activate the audio session: \(error)")
        }
      }
    }

    func contextWasDestroyed() {
      contextsLock.lock()
      liveContexts -= 1
      contextsLock.unlock()
      queue.async { [self] in
        // Counted when the deactivation runs, not when it was asked for.
        guard activated, !hasLiveContexts else { return }
        do {
          try session.deactivate()
          activated = false
        } catch {
          MpvLog.debug("[MpvAudioSessionActivation] Failed to deactivate the audio session: \(error)")
        }
      }
    }

    private var hasLiveContexts: Bool {
      contextsLock.lock()
      defer { contextsLock.unlock() }
      return liveContexts > 0
    }
  }
#endif

class MpvPlayerCoreBase: NSObject {
  weak var delegate: MpvPlayerDelegate?

  var videoLayer: MpvVideoLayer?
  var isInitialized = false
  var isPipActive = false

  private struct LifecycleState {
    var mpv: OpaquePointer?
    var isTerminal = false
    var isBackgrounded = false
    var wakeupCallbackContext: UnsafeMutableRawPointer?
  }

  private let lifecycleLock = NSLock()
  private var lifecycleState = LifecycleState()
  private var cachedHDREnabled = true
  private var cachedLastSigPeak = 0.0
  private var cachedDoviProfile: Int64 = 0
  private var cachedDoviLevel: Int64 = 0
  private var cachedContainerFps: Double = 0
  private var cachedDeinterlaceActive = false
  private var cachedIvtcActive = false
  private var cachedEstimatedFps: Double = 0
  private var displayCriteriaUpdateScheduled = false
  /// Held between files so the previous file's criteria stay on the HDMI link until the next
  /// file's first frame; `applyDisplayCriteriaFromCaches` commits nothing while held.
  private var displayCriteriaHeld = true
  private var cachedVideoGamma: String?
  private var cachedVideoPrimaries: String?
  private var cachedVideoColorMatrix: String?
  private var cachedDvConversionMode = "auto"
  private var cachedDvConversionLogEnabled = false
  /// "Disable Dolby Vision" (#2543); see `applyDisplayCriteriaFromCaches`.
  private var cachedDolbyVisionOutputAllowed = true
  var hdrEnabled: Bool {
    cacheLock.lock()
    defer { cacheLock.unlock() }
    return cachedHDREnabled
  }
  var lastSigPeak: Double {
    cacheLock.lock()
    defer { cacheLock.unlock() }
    return cachedLastSigPeak
  }
  var doviProfile: Int64 {
    cacheLock.lock()
    defer { cacheLock.unlock() }
    return cachedDoviProfile
  }
  var doviLevel: Int64 {
    cacheLock.lock()
    defer { cacheLock.unlock() }
    return cachedDoviLevel
  }
  var containerFps: Double {
    cacheLock.lock()
    defer { cacheLock.unlock() }
    return cachedContainerFps
  }

  /// Still forwarded while backgrounded: track selection for an episode that auto-advances in
  /// PiP or background playback waits on the track properties.
  private static let criticalProperties: Set<String> = [
    "pause", "eof-reached", "paused-for-cache", "time-pos", "duration", "seekable",
    "track-list", "aid", "sid", "secondary-sid",
  ]

  /// mpv re-reports a property only when it changes, so values dropped while backgrounded are
  /// replayed on return. Accessed only on `queue`.
  private var backgroundedPropertyChanges: [String: (value: Any?, sourceId: Int64?)] = [:]

  private static let internalSigPeakObserverId: UInt64 = UInt64.max - 1
  private static let internalWidthObserverId: UInt64 = UInt64.max - 2
  private static let internalHeightObserverId: UInt64 = UInt64.max - 3
  private static let internalDoviProfileObserverId: UInt64 = UInt64.max - 4
  private static let internalDoviLevelObserverId: UInt64 = UInt64.max - 5
  private static let internalContainerFpsObserverId: UInt64 = UInt64.max - 6
  private static let internalVideoGammaObserverId: UInt64 = UInt64.max - 7
  private static let internalVideoPrimariesObserverId: UInt64 = UInt64.max - 8
  private static let internalVideoColorMatrixObserverId: UInt64 = UInt64.max - 9
  private static let internalDeinterlaceActiveObserverId: UInt64 = UInt64.max - 10
  private static let internalIvtcActiveObserverId: UInt64 = UInt64.max - 11
  private static let internalObserverIds: Set<UInt64> = [
    internalSigPeakObserverId,
    internalWidthObserverId,
    internalHeightObserverId,
    internalDoviProfileObserverId,
    internalDoviLevelObserverId,
    internalContainerFpsObserverId,
    internalVideoGammaObserverId,
    internalVideoPrimariesObserverId,
    internalVideoColorMatrixObserverId,
    internalDeinterlaceActiveObserverId,
    internalIvtcActiveObserverId,
  ]

  let queue = DispatchQueue(label: "mpv", qos: .userInitiated)
  private let queueKey = DispatchSpecificKey<Void>()
  /// Set on `queue`; pass it into delegate dispatch rather than reading it later on the main queue.
  private var activeSourceId: Int64?
  /// Deliveries deferred behind a failed file's END_FILE (see `handleEvent`). Accessed only on
  /// `queue`, as is `eventsDequeuedWhileDeferring`.
  private var deferredDeliveries: [DeferredDelivery]?
  private var eventsDequeuedWhileDeferring = 0

  /// A full verbose client log buffer (10000 lines, player/client.c) plus mpv's overflow notice
  /// (common/msg.c); caps how long a deferral can hold back other deliveries.
  private static let errorEndFileDrainLimit = 10_000 + 1

  private enum DeferredDelivery {
    case event(name: String, data: [String: Any]?)
    case property(name: String, value: Any?, sourceId: Int64?)
  }

  private enum PendingRequest {
    case void((Result<Void, Error>) -> Void)
    /// A command reply. The payload is the playlist entry `loadfile` created
    /// (the `sourceId` that entry's events carry); nil for every other command.
    case command((Result<Int64?, Error>) -> Void)
    case getProperty((Result<String?, Error>) -> Void)

    func fail(with error: Error) {
      switch self {
      case .void(let completion):
        completion(.failure(error))
      case .command(let completion):
        completion(.failure(error))
      case .getProperty(let completion):
        completion(.failure(error))
      }
    }
  }

  private var pendingRequests: [UInt64: PendingRequest] = [:]
  private let pendingRequestsLock = NSLock()
  private var nextRequestId: UInt64 = 1

  private let cacheLock = NSLock()
  private var cachedPaused = true
  private var confirmedPaused = true
  private var resolvedPauseGeneration: UInt64 = 0
  private var pauseIntentGeneration: UInt64 = 0
  private var pauseObservationRevision: UInt64 = 0
  private var pendingPauseIntents: [UInt64: Bool] = [:]
  private var cachedDuration = 0.0
  private var cachedTimePos = 0.0
  private var cachedWidth = 0.0
  private var cachedHeight = 0.0
  private var currentPanscan = 0.0
  private var aspectOverrideActive = false

  override init() {
    super.init()
    queue.setSpecific(key: queueKey, value: ())
  }

  @discardableResult
  func beginDisposal() -> Bool {
    lifecycleLock.lock()
    defer { lifecycleLock.unlock() }
    guard !lifecycleState.isTerminal else { return false }
    lifecycleState.isTerminal = true
    return true
  }

  func setBackgrounded(_ backgrounded: Bool) {
    lifecycleLock.lock()
    lifecycleState.isBackgrounded = backgrounded
    lifecycleLock.unlock()
    guard !backgrounded else { return }
    queue.async { [weak self] in
      self?.replayBackgroundedPropertyChanges()
    }
  }

  /// Runs on `queue` after property events that saw the core foregrounded, so
  /// a live delivery has already removed its stale entry here.
  private func replayBackgroundedPropertyChanges() {
    guard !isLifecycleBackgrounded, !backgroundedPropertyChanges.isEmpty else { return }
    let changes = backgroundedPropertyChanges
    backgroundedPropertyChanges.removeAll()
    for (name, change) in changes {
      dispatchDelegateProperty(name: name, value: change.value, sourceId: change.sourceId)
    }
  }

  var hasActiveMpv: Bool {
    lifecycleLock.lock()
    defer { lifecycleLock.unlock() }
    return !lifecycleState.isTerminal && lifecycleState.mpv != nil
  }

  private var isLifecycleActive: Bool {
    lifecycleLock.lock()
    defer { lifecycleLock.unlock() }
    return !lifecycleState.isTerminal
  }

  private var isLifecycleBackgrounded: Bool {
    lifecycleLock.lock()
    defer { lifecycleLock.unlock() }
    return lifecycleState.isBackgrounded
  }

  private func withActiveMpv<T>(_ body: (OpaquePointer) -> T) -> T? {
    lifecycleLock.lock()
    defer { lifecycleLock.unlock() }
    guard !lifecycleState.isTerminal, let mpv = lifecycleState.mpv else { return nil }
    return body(mpv)
  }

  func updateEDRMode(sigPeak: Double) {}

  /// tvOS drives `AVDisplayManager.preferredDisplayCriteria` from this; other platforms ignore it.
  /// Always called on the main thread.
  @discardableResult
  func updateDisplayCriteria(
    doviProfile: Int64,
    doviLevel: Int64,
    doviCompatibilityId: Int64?,
    fps: Double,
    width: Int32,
    height: Int32,
    sigPeak: Double,
    gamma: String?,
    primaries: String?,
    colorMatrix: String?
  ) -> Bool { false }

  /// Coalesced, but coherence comes from `displayCriteriaHeld` plus the synchronous
  /// PLAYBACK_RESTART read, not from the coalescing. Also the only path by which the tvOS HDR
  /// toggle reaches the HDMI link.
  func scheduleDisplayCriteriaUpdate() {
    cacheLock.lock()
    let alreadyScheduled = displayCriteriaUpdateScheduled
    displayCriteriaUpdateScheduled = true
    cacheLock.unlock()
    if alreadyScheduled { return }

    DispatchQueue.main.async { [weak self] in
      self?.applyDisplayCriteriaFromCaches()
    }
  }

  private func applyDisplayCriteriaFromCaches() {
    cacheLock.lock()
    displayCriteriaUpdateScheduled = false
    if displayCriteriaHeld {
      cacheLock.unlock()
      return
    }
    var profile = cachedDoviProfile
    var level = cachedDoviLevel
    var compatibilityId: Int64?
    // The stream is presented one frame per field when mpv's own
    // deinterlacer is active (bwdif send_field, d3d11vpp, vavpp all emit
    // fields) or when the measured cadence says the decoder did it; either
    // way the presented rate is twice the container rate (#2322). Inverse
    // telecine (the fork's `deinterlace=ivtc`) instead rebuilds the film
    // frames and drops one in five: 29.97i is presented at 23.976 (#2710).
    let presentedFps: Double
    if cachedIvtcActive {
      presentedFps = cachedContainerFps * 4 / 5
    } else if cachedDeinterlaceActive
      || Self.presentsFields(container: cachedContainerFps, presented: cachedEstimatedFps)
    {
      presentedFps = cachedContainerFps * 2
    } else {
      presentedFps = cachedContainerFps
    }
    let fps = Self.nominalRefreshRate(presentedFps)
    let width = Int32(cachedWidth)
    let height = Int32(cachedHeight)
    let sigPeak = cachedLastSigPeak
    var gamma = cachedVideoGamma
    var primaries = cachedVideoPrimaries
    var colorMatrix = cachedVideoColorMatrix
    if profile == 7 {
      // The track property reports the bitstream's profile 7, but the fork
      // converts P7 to 8.1 in `auto`/`dv81` and strips it to its HDR10 base
      // layer otherwise — ask the display for what the decoder emits.
      if cachedDvConversionMode == "auto" || cachedDvConversionMode == "dv81" {
        profile = 8
      } else {
        profile = 0
        level = 0
      }
      compatibilityId = 1
      gamma = gamma ?? "smpte2084"
      primaries = primaries ?? "bt2020"
      colorMatrix = colorMatrix ?? "bt2020nc"
    }
    if profile > 0 && !cachedDolbyVisionOutputAllowed {
      // "Disable Dolby Vision" (#2543): ask the TV for the base layer's range
      // instead of Dolby Vision. VideoToolbox still decodes the DV stream;
      // the display pipeline maps it to the requested range, as it does
      // when the HDR toggle drives a DV source in SDR (#1262). P5's IPT-PQ
      // signal carries no usable colour tags or compatibility id but is
      // PQ/BT.2020 once reshaped, so it asks for HDR10 rather than SDR.
      if profile == 5 {
        gamma = "smpte2084"
        primaries = "bt2020"
      }
      profile = 0
      level = 0
    }
    cacheLock.unlock()

    updateDisplayCriteria(
      doviProfile: profile,
      doviLevel: level,
      doviCompatibilityId: compatibilityId,
      fps: fps,
      width: width,
      height: height,
      sigPeak: sigPeak,
      gamma: gamma,
      primaries: primaries,
      colorMatrix: colorMatrix
    )
  }

  /// The band absorbs Matroska's millisecond timestamp rounding and one duplicated timestamp per
  /// ten frames while rejecting 3.0, 0.5 and 1.25 cadences. Mirrors Dart's `PlayerOutputFormat.presentsFields`.
  static func presentsFields(container: Double, presented: Double) -> Bool {
    guard container > 0, presented > 0 else { return false }
    let ratio = presented / container
    return ratio > 1.7 && ratio < 2.3
  }

  /// Rates a TV advertises display modes for, in Hz.
  private static let nominalRefreshRates: [Double] = [
    23.976, 24, 25, 29.97, 30, 48, 50, 59.94, 60, 100, 119.88, 120,
  ]

  /// Snaps to a nominal rate within 1% (FFmpeg's band): container rates are declared or averaged,
  /// and tvOS lets AVDisplayManager pick the mode, which only exists for nominal rates.
  static func nominalRefreshRate(_ fps: Double) -> Double {
    guard fps > 0 else { return 0 }
    guard let nearest = nominalRefreshRates.min(by: { abs($0 - fps) < abs($1 - fps) }) else { return fps }
    return abs(nearest - fps) / nearest < 0.01 ? nearest : fps
  }

  func setupMpv() -> Bool {
    guard let renderLayer = videoLayer else { return false }

    applyDvConversionModeEnvironment()

    let created = createMpvContext(activatingAudioSession: true) { [self] mpv in
      var layer = Int64(Int(bitPattern: Unmanaged.passUnretained(renderLayer).toOpaque()))
      checkError(mpv_set_option(mpv, "wid", MPV_FORMAT_INT64, &layer))
      applySharedMpvOptions(mpv: mpv)
    }
    guard created else { return false }

    let observed: Void? = withActiveMpv { mpv in
      mpv_observe_property(mpv, Self.internalSigPeakObserverId, "video-params/sig-peak", MPV_FORMAT_DOUBLE)
      mpv_observe_property(mpv, Self.internalWidthObserverId, "width", MPV_FORMAT_DOUBLE)
      mpv_observe_property(mpv, Self.internalHeightObserverId, "height", MPV_FORMAT_DOUBLE)
      mpv_observe_property(
        mpv, Self.internalDoviProfileObserverId,
        "current-tracks/video/dolby-vision-profile", MPV_FORMAT_INT64)
      mpv_observe_property(
        mpv, Self.internalDoviLevelObserverId,
        "current-tracks/video/dolby-vision-level", MPV_FORMAT_INT64)
      mpv_observe_property(
        mpv, Self.internalContainerFpsObserverId,
        "container-fps", MPV_FORMAT_DOUBLE)
      mpv_observe_property(
        mpv, Self.internalDeinterlaceActiveObserverId,
        "deinterlace-active", MPV_FORMAT_FLAG)
      mpv_observe_property(
        mpv, Self.internalIvtcActiveObserverId,
        "ivtc-active", MPV_FORMAT_FLAG)
      mpv_observe_property(mpv, Self.internalVideoGammaObserverId, "video-params/gamma", MPV_FORMAT_STRING)
      mpv_observe_property(mpv, Self.internalVideoPrimariesObserverId, "video-params/primaries", MPV_FORMAT_STRING)
      mpv_observe_property(
        mpv, Self.internalVideoColorMatrixObserverId,
        "video-params/colormatrix", MPV_FORMAT_STRING)
    }
    return observed != nil
  }

  func createMpvContext(activatingAudioSession: Bool = false, configure: (OpaquePointer) -> Void) -> Bool {
    #if os(iOS)
      MpvAudioSessionActivation.shared.contextWillBeCreated(activating: activatingAudioSession)
      var contextCreated = false
      defer {
        if !contextCreated { MpvAudioSessionActivation.shared.contextWasDestroyed() }
      }
    #endif
    guard let mpv = mpv_create() else {
      MpvLog.error("[MpvPlayerCore] Failed to create MPV context")
      return false
    }

    #if DEBUG
      let defaultLogLevel = "v"
    #else
      let defaultLogLevel = "warn"
    #endif
    checkError(mpv_request_log_messages(mpv, defaultLogLevel))

    #if os(macOS)
      // Disable ytdl_hook: on a failed open it spawns yt-dlp with the full stream URL (access token
      // included) in its argv. Must be set before mpv_initialize; iOS/tvOS libmpv has no Lua.
      checkError(mpv_set_option_string(mpv, "ytdl", "no"))
    #else
      // A constant spares the core thread re-expanding `media-title` on every OSD update; nothing here shows it.
      checkError(mpv_set_option_string(mpv, "title", "mpv"))
    #endif

    applyPlatformAudioOutput(mpv: mpv)
    configure(mpv)

    let initResult = mpv_initialize(mpv)
    if initResult < 0 {
      MpvLog.error("[MpvPlayerCore] mpv_initialize failed: \(safeString(mpv_error_string(initResult)))")
      mpv_terminate_destroy(mpv)
      return false
    }

    // mpv stores this context without retaining it. The core owns the context,
    // while the context keeps only a weak callback target; disposal atomically
    // detaches it before removing the C callback. A late callback can therefore
    // neither retain/dereference a dead core nor enqueue work against a replacement.
    let callbackOwner = MpvWakeupCallbackContext(core: self)
    let wakeupContext = Unmanaged.passRetained(callbackOwner).toOpaque()

    lifecycleLock.lock()
    guard !lifecycleState.isTerminal, lifecycleState.mpv == nil else {
      lifecycleLock.unlock()
      mpv_terminate_destroy(mpv)
      Unmanaged<MpvWakeupCallbackContext>.fromOpaque(wakeupContext).release()
      return false
    }
    lifecycleState.mpv = mpv
    lifecycleState.wakeupCallbackContext = wakeupContext
    mpv_set_wakeup_callback(
      mpv,
      { context in
        guard let context else { return }
        Unmanaged<MpvWakeupCallbackContext>.fromOpaque(context)
          .takeUnretainedValue()
          .dispatchWakeup()
      },
      wakeupContext
    )
    lifecycleLock.unlock()
    #if os(iOS)
      contextCreated = true
    #endif
    return true
  }

  static var audioSpdifCodecs: String {
    #if os(iOS) || os(tvOS)
      if #available(iOS 26, tvOS 26, *) { return "ac3,eac3,truehd,dts-hd" }
    #endif
    return "ac3,eac3"
  }

  /// Runs before `configure`, so a core can still narrow it. ao_spatial (iOS/tvOS 26) takes only
  /// TrueHD/DTS-HD passthrough and refuses other formats before touching the audio session.
  private func applyPlatformAudioOutput(mpv: OpaquePointer) {
    #if os(iOS)
      // AVFoundation first: ao_audiounit sizes its output from the route's channels and AirPods report
      // 2, which remixed 5.1/7.1 to stereo (#2264). audiounit stays as the fallback.
      if #available(iOS 26, *) {
        checkError(mpv_set_option_string(mpv, "ao", "spatial,avfoundation,audiounit"))
      } else {
        checkError(mpv_set_option_string(mpv, "ao", "avfoundation,audiounit"))
      }
    #elseif os(macOS)
      // CoreAudio first for its HAL timing path. AVFoundation remains for Dolby passthrough on outputs
      // without IEC 61937 substreams (#2477) and for CoreAudio init failures, which would otherwise
      // mean no audio at all (#1964).
      checkError(mpv_set_option_string(mpv, "ao", "coreaudio,avfoundation"))
    #elseif os(tvOS)
      // The trailing comma keeps mpv's default outputs after ao_spatial.
      if #available(tvOS 26, *) {
        checkError(mpv_set_option_string(mpv, "ao", "spatial,"))
      }
    #endif
    // Otherwise tvOS keeps mpv's default (audiounit, then avfoundation):
    // audiounit drives HDMI multichannel PCM, and refusing passthrough formats
    // hands AC3/EAC3 to the AVFoundation Dolby sink.
  }

  func setLogLevel(_ level: String) {
    _ = withActiveMpv { mpv in
      mpv_request_log_messages(mpv, level)
    }
  }

  func setProperty(_ name: String, value: String) {
    setPropertyAsync(name, value: value) { _ in }
  }

  func setPropertyAsync(
    _ name: String,
    value: String,
    completion: @escaping (Result<Void, Error>) -> Void
  ) {
    guard isLifecycleActive else {
      completeOnMain { completion(.failure(self.lifecycleUnavailableError())) }
      return
    }
    #if targetEnvironment(simulator)
      if name == "hwdec" {
        if value != "no" {
          MpvLog.debug("[MpvPlayerCore] Simulator does not support hardware decoding; forcing hwdec=no")
        }
        setRawStringPropertyAsync(name, value: "no", completion: completion)
        return
      }
    #endif

    if isManagedRendererProperty(name) {
      MpvLog.debug("[MpvPlayerCore] Ignoring managed renderer property: \(name)=\(value)")
      completeOnMain { completion(.success(())) }
      return
    }

    updateVideoGravityIfNeeded(name: name, value: value)

    if name == "pause" {
      let paused = parseBoolProperty(value)
      let intent = beginCachedPauseIntent(paused)
      setRawStringPropertyAsync(name, value: value) { [weak self] result in
        self?.finishCachedPauseIntent(intent, result: result)
        completion(result)
      }
      return
    }

    if name == "speed" {
      setSpeedAsync(value, completion: completion)
      return
    }

    if name == "hdr-enabled" {
      let enabled = value == "yes" || value == "true" || value == "1"
      setHDREnabled(enabled, completion: completion)
      return
    }

    if name == "dv-conversion-mode" {
      setDvConversionMode(value)
      completeOnMain { completion(.success(())) }
      return
    }

    if name == "dolby-vision-output" {
      setDolbyVisionOutputAllowed(parseBoolProperty(value))
      completeOnMain { completion(.success(())) }
      return
    }

    if name == "dv-conversion-log" {
      setDvConversionLogEnabled(parseBoolProperty(value))
      completeOnMain { completion(.success(())) }
      return
    }

    setRawStringPropertyAsync(name, value: value, completion: completion)
  }

  /// ao_avfoundation holds ~4 s already filtered at the old speed, leaving playback (old - new) x 4 s
  /// off; seeking back to the position read before the write flushes it. Read first because the
  /// audio clock jumps the moment the write lands. Other AOs need no flush.
  private func setSpeedAsync(_ value: String, completion: @escaping (Result<Void, Error>) -> Void) {
    getPropertyAsync("current-ao") { [weak self] ao in
      guard let self else { return completion(.failure(MpvLifecycleUnavailableError("Player disposed"))) }
      guard case .success("avfoundation") = ao else {
        self.setRawStringPropertyAsync("speed", value: value, completion: completion)
        return
      }
      self.getPropertyAsync("time-pos") { [weak self] position in
        guard let self else { return completion(.failure(MpvLifecycleUnavailableError("Player disposed"))) }
        self.setRawStringPropertyAsync("speed", value: value) { [weak self] result in
          guard let self, case .success = result, case .success(let position?) = position else {
            return completion(result)
          }
          self.commandAsync(["seek", position, "absolute+exact"]) { seek in
            if case .failure(let error) = seek {
              MpvLog.debug("[MpvPlayerCore] Audio flush after speed change failed: \(error.localizedDescription)")
            }
            completion(result)
          }
        }
      }
    }
  }

  private func parseBoolProperty(_ value: String) -> Bool {
    switch value.lowercased() {
    case "1", "true", "yes", "on":
      return true
    default:
      return false
    }
  }

  private func normalizeDvConversionMode(_ value: String) -> String {
    switch value.lowercased() {
    case "disabled", "native":
      return "disabled"
    case "dv81", "p8", "p7_to_p8", "p7-to-p8":
      return "dv81"
    case "hevc", "hevc_strip", "p7_to_hevc", "p7-to-hevc":
      return "hevc_strip"
    default:
      return "auto"
    }
  }

  private func applyDvConversionModeEnvironment() {
    cacheLock.lock()
    let mode = cachedDvConversionMode
    let logEnabled = cachedDvConversionLogEnabled
    cacheLock.unlock()

    // libmpv (mpv-build) reads these two by these names, so they stay as it spells them.
    setenv("PLEZY_DV_CONVERSION_MODE", mode, 1)
    setenv("PLEZY_DV_CONVERSION_LOG", logEnabled ? "1" : "0", 1)
  }

  func setDvConversionMode(_ mode: String) {
    cacheLock.lock()
    cachedDvConversionMode = normalizeDvConversionMode(mode)
    let normalized = cachedDvConversionMode
    let logEnabled = cachedDvConversionLogEnabled
    cacheLock.unlock()

    applyDvConversionModeEnvironment()
    if logEnabled {
      MpvLog.debug("[MpvPlayerCore] DV conversion mode: \(normalized)")
    }
  }

  func setDvConversionLogEnabled(_ enabled: Bool) {
    cacheLock.lock()
    cachedDvConversionLogEnabled = enabled
    let mode = cachedDvConversionMode
    cacheLock.unlock()

    applyDvConversionModeEnvironment()
    if enabled {
      MpvLog.debug("[MpvPlayerCore] DV conversion logging enabled (mode: \(mode))")
    }
  }

  func getDvConversionMode() -> String {
    cacheLock.lock()
    defer { cacheLock.unlock() }
    return cachedDvConversionMode
  }

  func getDvConversionLogEnabled() -> Bool {
    cacheLock.lock()
    defer { cacheLock.unlock() }
    return cachedDvConversionLogEnabled
  }

  func setDolbyVisionOutputAllowed(_ allowed: Bool) {
    cacheLock.lock()
    cachedDolbyVisionOutputAllowed = allowed
    cacheLock.unlock()
    #if os(tvOS)
      scheduleDisplayCriteriaUpdate()
    #endif
  }

  func setInt64PropertyAsync(
    _ name: String,
    value: Int64,
    completion: @escaping (Result<Void, Error>) -> Void
  ) {
    var propertyValue = value
    submitAsyncRequest(.void(completion)) { mpv, requestId in
      name.withCString { namePointer in
        mpv_set_property_async(mpv, requestId, namePointer, MPV_FORMAT_INT64, &propertyValue)
      }
    }
  }

  func setHDREnabled(_ enabled: Bool, completion: ((Result<Void, Error>) -> Void)? = nil) {
    cacheLock.lock()
    cachedHDREnabled = enabled
    let sigPeak = cachedLastSigPeak
    cacheLock.unlock()

    MpvLog.debug("[MpvPlayerCore] HDR enabled: \(enabled)")

    setRawStringPropertyAsync(
      "target-colorspace-hint",
      value: enabled ? "auto" : "no",
      completion: completion ?? { _ in }
    )

    DispatchQueue.main.async {
      self.updateEDRMode(sigPeak: sigPeak)
    }

    // On tvOS the toggle only takes effect through the HDMI display-mode path
    // (target-colorspace-hint is inert in the avfoundation VO and EDR is
    // iOS/macOS only), so re-evaluate the display criteria with the new flag.
    #if os(tvOS)
      scheduleDisplayCriteriaUpdate()
    #endif
  }

  /// iOS PiP presents the display layer directly, so subtitles must be composited into the
  /// samples; macOS PiP hosts the OSD layer itself.
  func setPipSubtitleCompositing(_ enabled: Bool) {
    #if os(iOS)
      let value = enabled ? "yes" : "no"
      setRawStringPropertyAsync("avfoundation-pip-composite-osd", value: value) { result in
        if case .failure(let error) = result {
          MpvLog.debug(
            "[MpvPlayerCore] Failed to set PiP subtitle compositing "
              + "to \(value): \(error.localizedDescription)"
          )
        }
      }
    #endif
  }

  func getPropertyAsync(_ name: String, completion: @escaping (Result<String?, Error>) -> Void) {
    guard isLifecycleActive else {
      completeOnMain { completion(.failure(self.lifecycleUnavailableError())) }
      return
    }
    if name == "dv-conversion-mode" {
      completeOnMain { completion(.success(self.getDvConversionMode())) }
      return
    }

    if name == "dv-conversion-log" {
      completeOnMain { completion(.success(self.getDvConversionLogEnabled() ? "yes" : "no")) }
      return
    }

    submitAsyncRequest(.getProperty(completion)) { mpv, requestId in
      name.withCString { namePointer in
        mpv_get_property_async(mpv, requestId, namePointer, MPV_FORMAT_STRING)
      }
    }
  }

  func observeProperty(_ name: String, format: String) {
    let mpvFormat: mpv_format
    switch format {
    case "double":
      mpvFormat = MPV_FORMAT_DOUBLE
    case "flag":
      mpvFormat = MPV_FORMAT_FLAG
    case "node":
      mpvFormat = MPV_FORMAT_NODE
    case "string":
      mpvFormat = MPV_FORMAT_STRING
    default:
      return
    }

    _ = withActiveMpv { mpv in
      mpv_observe_property(mpv, 0, name, mpvFormat)
    }
  }

  func command(_ args: [String]) {
    commandAsync(args) { _ in }
  }

  func commandAsync(_ args: [String], completion: @escaping (Result<Int64?, Error>) -> Void) {
    guard !args.isEmpty else {
      completeOnMain { completion(.success(nil)) }
      return
    }

    var cargs: [UnsafeMutablePointer<CChar>?] = args.map { strdup($0) }
    cargs.append(nil)

    submitAsyncRequest(.command(completion)) { mpv, requestId in
      cargs.withUnsafeBufferPointer { buffer in
        var constPointers = buffer.map { UnsafePointer($0) }
        return mpv_command_async(mpv, requestId, &constPointers)
      }
    }

    for pointer in cargs {
      free(pointer)
    }
  }

  private func setRawStringPropertyAsync(
    _ name: String,
    value: String,
    completion: @escaping (Result<Void, Error>) -> Void
  ) {
    submitAsyncRequest(.void(completion)) { mpv, requestId in
      name.withCString { namePointer in
        value.withCString { valuePointer in
          var propertyValue: UnsafePointer<CChar>? = valuePointer
          return mpv_set_property_async(mpv, requestId, namePointer, MPV_FORMAT_STRING, &propertyValue)
        }
      }
    }
  }

  var isPaused: Bool {
    cacheLock.lock()
    defer { cacheLock.unlock() }
    return cachedPaused
  }

  var duration: Double {
    cacheLock.lock()
    defer { cacheLock.unlock() }
    return cachedDuration
  }

  var timePos: Double {
    cacheLock.lock()
    defer { cacheLock.unlock() }
    return cachedTimePos
  }

  var videoSize: CGSize? {
    cacheLock.lock()
    defer { cacheLock.unlock() }
    guard cachedWidth > 0, cachedHeight > 0 else { return nil }
    return CGSize(width: cachedWidth, height: cachedHeight)
  }

  /// `onDestroyed` runs on `queue` once mpv, its VO included, is gone.
  func disposeSharedState(destroySynchronously: Bool, onDestroyed: (() -> Void)? = nil) {
    cancelPendingRequests()

    cacheLock.lock()
    displayCriteriaHeld = true
    cachedDoviProfile = 0
    cachedDoviLevel = 0
    cachedContainerFps = 0
    cachedLastSigPeak = 0
    cachedVideoGamma = nil
    cachedVideoPrimaries = nil
    cachedVideoColorMatrix = nil
    cachedDeinterlaceActive = false
    cachedIvtcActive = false
    cachedEstimatedFps = 0
    cacheLock.unlock()

    lifecycleLock.lock()
    lifecycleState.isTerminal = true
    let mpvHandle = lifecycleState.mpv
    let callbackContext = lifecycleState.wakeupCallbackContext
    lifecycleState.mpv = nil
    lifecycleState.wakeupCallbackContext = nil
    lifecycleLock.unlock()
    if let callbackContext {
      Unmanaged<MpvWakeupCallbackContext>.fromOpaque(callbackContext)
        .takeUnretainedValue()
        .detach()
    }

    let destroy = {
      if let mpvHandle {
        mpv_set_wakeup_callback(mpvHandle, nil, nil)
        mpv_terminate_destroy(mpvHandle)
        #if os(iOS)
          MpvAudioSessionActivation.shared.contextWasDestroyed()
        #endif
      }
      if let callbackContext {
        Unmanaged<MpvWakeupCallbackContext>.fromOpaque(callbackContext).release()
      }
      onDestroyed?()
    }

    if destroySynchronously {
      if DispatchQueue.getSpecific(key: queueKey) != nil {
        destroy()
      } else {
        queue.sync(execute: destroy)
      }
    } else {
      queue.async(execute: destroy)
    }
  }

  private func applySharedMpvOptions(mpv: OpaquePointer) {
    checkError(mpv_set_option_string(mpv, "vo", "avfoundation"))
    // Host-clock presentation: a media-time timebase jumps on backward seeks and stops, which on
    // macOS 27 can stall WindowServer or panic the Mac (#2823); it also avoids drift (#1776).
    checkError(mpv_set_option_string(mpv, "avfoundation-presentation", "host"))
    // No per-frame CI composite of the OSD: tvOS HDR is HDMI mode switching, not EDR, so it buys nothing.
    checkError(mpv_set_option_string(mpv, "avfoundation-composite-osd", "no"))
    #if targetEnvironment(simulator)
      checkError(mpv_set_option_string(mpv, "hwdec", "no"))
    #else
      checkError(mpv_set_option_string(mpv, "hwdec", "videotoolbox"))
    #endif
    checkError(mpv_set_option_string(mpv, "hwdec-codecs", "all"))
    checkError(mpv_set_option_string(mpv, "hwdec-software-fallback", "yes"))
    checkError(mpv_set_option_string(mpv, "target-colorspace-hint", "auto"))
    // Seeking back after the video ends still works (matches Linux/Windows).
    checkError(mpv_set_option_string(mpv, "keep-open", "yes"))
  }

  private func isManagedRendererProperty(_ name: String) -> Bool {
    name == "vo" || name == "wid" || name == "gpu-api" || name == "gpu-context"
      || name == "avfoundation-composite-osd" || name == "avfoundation-pip-composite-osd"
  }

  private func updateVideoGravityIfNeeded(name: String, value: String) {
    let gravity: AVLayerVideoGravity
    cacheLock.lock()
    switch name {
    case "panscan":
      currentPanscan = Double(value) ?? 0
    case "video-aspect-override":
      aspectOverrideActive = value != "no" && value != "-1" && value != "0"
    default:
      cacheLock.unlock()
      return
    }

    if aspectOverrideActive {
      gravity = .resize
    } else if currentPanscan > 0 {
      gravity = .resizeAspectFill
    } else {
      gravity = .resizeAspect
    }
    cacheLock.unlock()

    DispatchQueue.main.async { [weak self] in
      self?.videoLayer?.videoGravity = gravity
    }
  }

  private func completeOnMain(_ completion: @escaping () -> Void) {
    if Thread.isMainThread {
      completion()
    } else {
      DispatchQueue.main.async(execute: completion)
    }
  }

  private func cancelPendingRequests() {
    pendingRequestsLock.lock()
    let pending = pendingRequests
    pendingRequests.removeAll()
    pendingRequestsLock.unlock()

    let error = MpvLifecycleUnavailableError("Player disposed")
    for (_, request) in pending {
      DispatchQueue.main.async {
        request.fail(with: error)
      }
    }
  }

  private func registerRequest(_ request: PendingRequest) -> UInt64 {
    pendingRequestsLock.lock()
    defer { pendingRequestsLock.unlock() }

    let requestId = nextRequestId
    nextRequestId += 1
    pendingRequests[requestId] = request
    return requestId
  }

  private func takeRequest(_ requestId: UInt64) -> PendingRequest? {
    pendingRequestsLock.lock()
    defer { pendingRequestsLock.unlock() }
    return pendingRequests.removeValue(forKey: requestId)
  }

  private func lifecycleUnavailableError() -> MpvLifecycleUnavailableError {
    MpvLifecycleUnavailableError("Player is not initialized or has been disposed")
  }

  private func mpvError(_ status: CInt) -> NSError {
    NSError(
      domain: "mpv",
      code: Int(status),
      userInfo: [NSLocalizedDescriptionKey: safeString(mpv_error_string(status))]
    )
  }

  private func submitAsyncRequest(
    _ request: PendingRequest,
    submission: (OpaquePointer, UInt64) -> CInt
  ) {
    var requestId: UInt64?
    guard
      let status = withActiveMpv({ mpv in
        let id = registerRequest(request)
        requestId = id
        return submission(mpv, id)
      }),
      let requestId
    else {
      let error = lifecycleUnavailableError()
      completeOnMain {
        request.fail(with: error)
      }
      return
    }
    completeRequestIfSubmissionFailed(requestId: requestId, status: status)
  }

  private func completeRequestIfSubmissionFailed(requestId: UInt64, status: CInt) {
    guard status < 0, let request = takeRequest(requestId) else { return }
    let error = mpvError(status)
    DispatchQueue.main.async {
      request.fail(with: error)
    }
  }

  private func completeVoidRequest(requestId: UInt64, error status: CInt) {
    guard case .void(let completion) = takeRequest(requestId) else { return }
    let result: Result<Void, Error> =
      status < 0 ? .failure(mpvError(status)) : .success(())
    DispatchQueue.main.async {
      completion(result)
    }
  }

  private func completeCommandRequest(_ event: mpv_event) {
    guard case .command(let completion) = takeRequest(event.reply_userdata) else { return }

    if event.error < 0 {
      let error = mpvError(event.error)
      DispatchQueue.main.async {
        completion(.failure(error))
      }
      return
    }

    // The result node belongs to the event: read it here, on the event queue.
    var playlistEntryId: Int64?
    if let commandPointer = event.data?.assumingMemoryBound(to: mpv_event_command.self) {
      playlistEntryId = Self.playlistEntryId(in: commandPointer.pointee.result)
    }
    DispatchQueue.main.async {
      completion(.success(playlistEntryId))
    }
  }

  private static func playlistEntryId(in result: mpv_node) -> Int64? {
    guard result.format == MPV_FORMAT_NODE_MAP, let list = result.u.list else { return nil }
    let map = list.pointee
    guard map.num > 0, let keys = map.keys, let values = map.values else { return nil }
    for index in 0..<Int(map.num) {
      guard let key = keys[index], strcmp(key, "playlist_entry_id") == 0 else { continue }
      let value = values[index]
      return value.format == MPV_FORMAT_INT64 ? value.u.int64 : nil
    }
    return nil
  }

  private func completeGetPropertyRequest(_ event: mpv_event) {
    guard case .getProperty(let completion) = takeRequest(event.reply_userdata) else { return }

    if event.error < 0 {
      let error = mpvError(event.error)
      DispatchQueue.main.async {
        completion(.failure(error))
      }
      return
    }

    var value: String?
    if let propertyPointer = event.data?.assumingMemoryBound(to: mpv_event_property.self) {
      let property = propertyPointer.pointee
      if property.format == MPV_FORMAT_STRING, let data = property.data {
        let cstring = data.assumingMemoryBound(to: UnsafePointer<CChar>?.self).pointee
        value = cstring.map { safeString($0) }
      }
    }

    DispatchQueue.main.async {
      completion(.success(value))
    }
  }

  fileprivate func readEventsFromCallback() {
    queue.async { [weak self] in
      guard let self else { return }

      while let mpv = self.withActiveMpv({ $0 }) {
        let event = mpv_wait_event(mpv, 0)
        guard let event else { break }

        if event.pointee.event_id == MPV_EVENT_NONE {
          break
        }

        // The END_FILE that begins a deferral is not counted; one inside it
        // joins it and counts like any other event.
        let deferring = self.deferredDeliveries != nil
        self.handleEvent(event.pointee)
        if deferring {
          self.eventsDequeuedWhileDeferring += 1
          if self.eventsDequeuedWhileDeferring >= Self.errorEndFileDrainLimit {
            self.postDeferredDeliveries()
          }
        }
      }
      self.postDeferredDeliveries()
    }
  }

  /// Posts the deferred end-file, then everything dequeued after it, in mpv order.
  private func postDeferredDeliveries() {
    guard let deferred = deferredDeliveries else { return }
    deferredDeliveries = nil
    eventsDequeuedWhileDeferring = 0
    for delivery in deferred {
      switch delivery {
      case .event(let name, let data):
        dispatchDelegateEvent(name: name, data: data)
      case .property(let name, let value, let sourceId):
        dispatchDelegateProperty(name: name, value: value, sourceId: sourceId)
      }
    }
  }

  func dispatchDelegateEvent(name: String, data: [String: Any]?, sourceId: Int64? = nil) {
    var sourcedData = data
    if let sourceId {
      if sourcedData == nil { sourcedData = [:] }
      sourcedData?["sourceId"] = sourceId
    }
    let eventData = sourcedData
    guard deferredDeliveries == nil else {
      deferredDeliveries?.append(.event(name: name, data: eventData))
      return
    }
    postDelegateEvent(name: name, data: eventData)
  }

  private func postDelegateEvent(name: String, data: [String: Any]?) {
    DispatchQueue.main.async { [weak self] in
      guard let self, self.isLifecycleActive else { return }
      self.delegate?.onEvent(name: name, data: data)
    }
  }

  func dispatchDelegateProperty(name: String, value: Any?, sourceId: Int64?) {
    guard deferredDeliveries == nil else {
      deferredDeliveries?.append(.property(name: name, value: value, sourceId: sourceId))
      return
    }
    DispatchQueue.main.async { [weak self] in
      guard let self, self.isLifecycleActive else { return }
      self.delegate?.onPropertyChange(name: name, value: value, sourceId: sourceId)
    }
  }

  private func handleEvent(_ event: mpv_event) {
    switch event.event_id {
    case MPV_EVENT_PROPERTY_CHANGE:
      guard let data = event.data else { break }
      let property = data.assumingMemoryBound(to: mpv_event_property.self).pointee
      let name = safeString(property.name)
      handlePropertyChange(
        name: name,
        property: property,
        replyUserdata: event.reply_userdata,
        sourceId: activeSourceId
      )

    case MPV_EVENT_COMMAND_REPLY:
      completeCommandRequest(event)

    case MPV_EVENT_SET_PROPERTY_REPLY:
      completeVoidRequest(requestId: event.reply_userdata, error: event.error)

    case MPV_EVENT_GET_PROPERTY_REPLY:
      completeGetPropertyRequest(event)

    case MPV_EVENT_START_FILE:
      cacheLock.lock()
      cachedEstimatedFps = 0
      displayCriteriaHeld = true
      cacheLock.unlock()
      if let startFilePtr = event.data?.assumingMemoryBound(to: mpv_event_start_file.self) {
        let sourceId = startFilePtr.pointee.playlist_entry_id
        activeSourceId = sourceId
        dispatchDelegateEvent(name: "start-file", data: nil, sourceId: sourceId)
      } else {
        activeSourceId = nil
        dispatchDelegateEvent(name: "start-file", data: nil)
      }

    case MPV_EVENT_FILE_LOADED:
      dispatchDelegateEvent(name: "file-loaded", data: nil, sourceId: activeSourceId)

    case MPV_EVENT_END_FILE:
      // Queued after the video chain is torn down but before this client can
      // receive any teardown-valued property change, so the hold is in place
      // before those deliveries could commit a partial snapshot.
      cacheLock.lock()
      displayCriteriaHeld = true
      cacheLock.unlock()
      if let endFilePtr = event.data?.assumingMemoryBound(to: mpv_event_end_file.self) {
        let endFile = endFilePtr.pointee
        var data: [String: Any] = ["reason": Int(endFile.reason.rawValue)]
        if endFile.reason == MPV_END_FILE_REASON_ERROR {
          data["error"] = Int(endFile.error)
          data["message"] = safeString(mpv_error_string(endFile.error))
          // mpv hands out queued events before pending property changes and log lines, so END_FILE
          // can arrive ahead of the lines Dart classifies the failure by. Defer every delivery but log
          // lines until this drain runs dry or `errorEndFileDrainLimit` events pass. Only failures defer:
          // a stop's END_FILE must precede the replacement's lines, which Dart's per-file reset drops.
          if deferredDeliveries == nil { deferredDeliveries = [] }
        }
        dispatchDelegateEvent(
          name: "end-file",
          data: data,
          sourceId: endFile.playlist_entry_id
        )
      } else {
        dispatchDelegateEvent(name: "end-file", data: nil)
      }

    case MPV_EVENT_SHUTDOWN:
      MpvLog.debug("[MpvPlayerCore] MPV shutdown event")

    case MPV_EVENT_PLAYBACK_RESTART:
      // The first shown frame: the presented cadence is known now. Read every display-criteria input
      // synchronously as authoritative, since observer caches may still hold the previous file's
      // values or teardown nils. Scheduled before the delegate dispatch to stay ahead of the
      // `playback-restart` Dart gates its mode-switch wait on.
      let estimatedFps = readDoubleProperty("estimated-vf-fps") ?? 0
      let containerFps = readDoubleProperty("container-fps") ?? 0
      let deinterlaceActive = readFlagProperty("deinterlace-active") ?? false
      let ivtcActive = readFlagProperty("ivtc-active") ?? false
      let videoParams = readMapProperty("video-params") ?? [:]
      let videoTrack = readMapProperty("current-tracks/video") ?? [:]
      cacheLock.lock()
      cachedEstimatedFps = estimatedFps
      cachedContainerFps = containerFps
      cachedDeinterlaceActive = deinterlaceActive
      cachedIvtcActive = ivtcActive
      cachedWidth = Double((videoParams["w"] as? Int64) ?? 0)
      cachedHeight = Double((videoParams["h"] as? Int64) ?? 0)
      cachedLastSigPeak = (videoParams["sig-peak"] as? Double) ?? 0
      cachedVideoGamma = videoParams["gamma"] as? String
      cachedVideoPrimaries = videoParams["primaries"] as? String
      cachedVideoColorMatrix = videoParams["colormatrix"] as? String
      cachedDoviProfile = (videoTrack["dolby-vision-profile"] as? Int64) ?? 0
      cachedDoviLevel = (videoTrack["dolby-vision-level"] as? Int64) ?? 0
      displayCriteriaHeld = false
      cacheLock.unlock()
      scheduleDisplayCriteriaUpdate()
      var data: [String: Any]?
      if let position = readDoubleProperty("time-pos") {
        data = ["positionSeconds": position]
      }
      dispatchDelegateEvent(
        name: "playback-restart",
        data: data,
        sourceId: activeSourceId
      )

    case MPV_EVENT_LOG_MESSAGE:
      if let messagePointer = event.data?.assumingMemoryBound(to: mpv_event_log_message.self) {
        let message = messagePointer.pointee
        // Backgrounded, only warnings and errors reach Dart: they carry the failure details it needs,
        // and chattier levels would keep waking a hidden player's main thread.
        if message.log_level.rawValue > MPV_LOG_LEVEL_WARN.rawValue, isLifecycleBackgrounded { break }
        let prefix = message.prefix.map { safeString($0) } ?? ""
        let level = message.level.map { safeString($0) } ?? ""
        let text = message.text.map { safeString($0) } ?? ""

        postDelegateEvent(
          name: "log-message",
          data: ["prefix": prefix, "level": level, "text": text]
        )
      }

    default:
      break
    }
  }

  /// `mpv_get_property` can block behind the avfoundation VO waiting on the main thread, which
  /// takes `lifecycleLock`; so snapshot the handle under the lock and query without it. Must run on
  /// `queue`, where destruction is serialized.
  private func readDoubleProperty(_ name: String) -> Double? {
    dispatchPrecondition(condition: .onQueue(queue))
    guard let mpv = withActiveMpv({ $0 }) else { return nil }
    var value = 0.0
    let status = mpv_get_property(mpv, name, MPV_FORMAT_DOUBLE, &value)
    guard status >= 0, value.isFinite else { return nil }
    return value
  }

  /// Same constraints as `readDoubleProperty`.
  private func readFlagProperty(_ name: String) -> Bool? {
    dispatchPrecondition(condition: .onQueue(queue))
    guard let mpv = withActiveMpv({ $0 }) else { return nil }
    var value: Int32 = 0
    let status = mpv_get_property(mpv, name, MPV_FORMAT_FLAG, &value)
    guard status >= 0 else { return nil }
    return value != 0
  }

  /// Same constraints as `readDoubleProperty`.
  private func readMapProperty(_ name: String) -> [String: Any]? {
    dispatchPrecondition(condition: .onQueue(queue))
    guard let mpv = withActiveMpv({ $0 }) else { return nil }
    var node = mpv_node()
    let status = mpv_get_property(mpv, name, MPV_FORMAT_NODE, &node)
    guard status >= 0 else { return nil }
    defer { mpv_free_node_contents(&node) }
    return convertNode(node) as? [String: Any]
  }

  private func handlePropertyChange(
    name: String,
    property: mpv_event_property,
    replyUserdata: UInt64,
    sourceId: Int64?
  ) {
    var value: Any?

    switch property.format {
    case MPV_FORMAT_DOUBLE:
      if let data = property.data {
        value = data.assumingMemoryBound(to: Double.self).pointee
      }

    case MPV_FORMAT_INT64:
      if let data = property.data {
        value = data.assumingMemoryBound(to: Int64.self).pointee
      }

    case MPV_FORMAT_FLAG:
      if let data = property.data {
        value = data.assumingMemoryBound(to: Int32.self).pointee != 0
      }

    case MPV_FORMAT_NODE:
      if let data = property.data {
        let node = data.assumingMemoryBound(to: mpv_node.self).pointee
        value = convertNode(node)
      }

    case MPV_FORMAT_STRING:
      if let data = property.data {
        let cstring = data.assumingMemoryBound(to: UnsafePointer<CChar>?.self).pointee
        value = cstring.map { safeString($0) }
      }

    default:
      break
    }

    updateCachedProperty(name: name, value: value)

    if name == "video-params/sig-peak", let sigPeak = value as? Double {
      cacheLock.lock()
      cachedLastSigPeak = sigPeak
      cacheLock.unlock()
      DispatchQueue.main.async {
        self.updateEDRMode(sigPeak: sigPeak)
      }
      scheduleDisplayCriteriaUpdate()
    }

    // Observers cache only available values: an unavailable delivery is ambiguous (teardown, stale
    // read, or absent) and only the PLAYBACK_RESTART snapshot can tell.
    switch name {
    case "current-tracks/video/dolby-vision-profile":
      guard let profile = value as? Int64 else { break }
      cacheLock.lock()
      cachedDoviProfile = profile
      cacheLock.unlock()
      scheduleDisplayCriteriaUpdate()
    case "current-tracks/video/dolby-vision-level":
      guard let level = value as? Int64 else { break }
      cacheLock.lock()
      cachedDoviLevel = level
      cacheLock.unlock()
      scheduleDisplayCriteriaUpdate()
    case "container-fps":
      guard let fps = value as? Double else { break }
      cacheLock.lock()
      cachedContainerFps = fps
      cacheLock.unlock()
      scheduleDisplayCriteriaUpdate()
    case "deinterlace-active":
      guard let active = value as? Bool else { break }
      cacheLock.lock()
      cachedDeinterlaceActive = active
      cacheLock.unlock()
      scheduleDisplayCriteriaUpdate()
    case "ivtc-active":
      guard let active = value as? Bool else { break }
      cacheLock.lock()
      cachedIvtcActive = active
      cacheLock.unlock()
      scheduleDisplayCriteriaUpdate()
    case "video-params/gamma":
      guard let gamma = value as? String else { break }
      cacheLock.lock()
      cachedVideoGamma = gamma
      cacheLock.unlock()
      scheduleDisplayCriteriaUpdate()
    case "video-params/primaries":
      guard let primaries = value as? String else { break }
      cacheLock.lock()
      cachedVideoPrimaries = primaries
      cacheLock.unlock()
      scheduleDisplayCriteriaUpdate()
    case "video-params/colormatrix":
      guard let colorMatrix = value as? String else { break }
      cacheLock.lock()
      cachedVideoColorMatrix = colorMatrix
      cacheLock.unlock()
      scheduleDisplayCriteriaUpdate()
    case "width", "height":
      if value != nil { scheduleDisplayCriteriaUpdate() }
    default:
      break
    }

    if Self.internalObserverIds.contains(replyUserdata) { return }
    if isLifecycleBackgrounded && !Self.criticalProperties.contains(name) {
      backgroundedPropertyChanges[name] = (value: value, sourceId: sourceId)
      return
    }

    backgroundedPropertyChanges.removeValue(forKey: name)
    dispatchDelegateProperty(name: name, value: value, sourceId: sourceId)
  }

  private func updateCachedProperty(name: String, value: Any?) {
    cacheLock.lock()
    defer { cacheLock.unlock() }

    switch name {
    case "pause":
      if let paused = value as? Bool {
        pauseObservationRevision &+= 1
        confirmedPaused = paused
        if pendingPauseIntents.isEmpty { cachedPaused = paused }
      }
    case "duration":
      if let duration = value as? Double { cachedDuration = duration }
    case "time-pos":
      if let timePos = value as? Double { cachedTimePos = timePos }
    case "width":
      if let width = value as? Double { cachedWidth = width }
    case "height":
      if let height = value as? Double { cachedHeight = height }
    default:
      break
    }
  }

  #if DEBUG
    func observeCachedPauseForTesting(_ paused: Bool) {
      updateCachedProperty(name: "pause", value: paused)
    }

    /// The caller releases it with `mpv_destroy`.
    func createClientForTesting() -> OpaquePointer? {
      withActiveMpv { mpv_create_client($0, "test") } ?? nil
    }
  #endif

  private func retirePauseIntents(through generation: UInt64) {
    pendingPauseIntents = pendingPauseIntents.filter { $0.key > generation }
  }

  func beginCachedPauseIntent(
    _ paused: Bool
  ) -> (generation: UInt64, observationRevision: UInt64, paused: Bool) {
    cacheLock.lock()
    pauseIntentGeneration &+= 1
    let intent = (
      generation: pauseIntentGeneration,
      observationRevision: pauseObservationRevision,
      paused: paused
    )
    pendingPauseIntents[intent.generation] = paused
    cachedPaused = paused
    cacheLock.unlock()
    return intent
  }

  func finishCachedPauseIntent(
    _ intent: (generation: UInt64, observationRevision: UInt64, paused: Bool),
    result: Result<Void, Error>
  ) {
    cacheLock.lock()
    pendingPauseIntents.removeValue(forKey: intent.generation)
    if intent.generation >= resolvedPauseGeneration {
      resolvedPauseGeneration = intent.generation
      if case .success = result,
        intent.observationRevision == pauseObservationRevision
      {
        confirmedPaused = intent.paused
      }
      retirePauseIntents(through: intent.generation)
    }
    if let latest = pendingPauseIntents.lazy
      .filter({ $0.key > self.resolvedPauseGeneration })
      .max(by: { $0.key < $1.key })
    {
      cachedPaused = latest.value
    } else {
      cachedPaused = confirmedPaused
    }
    cacheLock.unlock()
  }

  private static let maximumNodeDepth = 32
  private static let maximumNodeEntries = 4_096
  private static let maximumNodeByteCount = 16 * 1_024 * 1_024
  private static let maximumSideDataDimension: Int64 = 16_384
  private static let maximumSideDataPixels: Int64 = 64 * 1_024 * 1_024

  private struct NodeConversionBudget {
    var remainingEntries = MpvPlayerCoreBase.maximumNodeEntries
    var remainingBytes = MpvPlayerCoreBase.maximumNodeByteCount
  }

  func convertNode(_ node: mpv_node) -> Any? {
    var budget = NodeConversionBudget()
    return convertNode(node, depth: 0, budget: &budget)
  }

  func validateSideDataDimensions(width: Int64, height: Int64) -> Bool {
    guard width > 0, height > 0,
      width <= Self.maximumSideDataDimension,
      height <= Self.maximumSideDataDimension
    else { return false }
    let (pixels, overflow) = width.multipliedReportingOverflow(by: height)
    return !overflow && pixels <= Self.maximumSideDataPixels
  }

  private func dimensionValue(_ node: mpv_node) -> Int64? {
    switch node.format {
    case MPV_FORMAT_INT64:
      return node.u.int64
    case MPV_FORMAT_DOUBLE:
      let value = node.u.double_
      guard value.isFinite, value.rounded() == value,
        value >= Double(Int64.min), value <= Double(Int64.max)
      else { return nil }
      return Int64(value)
    default:
      return nil
    }
  }

  private func convertNodeString(
    _ pointer: UnsafePointer<CChar>,
    budget: inout NodeConversionBudget
  ) -> String? {
    let length = strnlen(pointer, budget.remainingBytes + 1)
    guard length <= budget.remainingBytes else { return nil }
    budget.remainingBytes -= length
    if let string = String(validatingUTF8: pointer) {
      return string
    }
    let bytes = UnsafeBufferPointer(
      start: UnsafeRawPointer(pointer).assumingMemoryBound(to: UInt8.self),
      count: length
    )
    return String(bytes.map { Character(Unicode.Scalar($0)) })
  }

  private func hasValidSideDataDimensions(_ list: mpv_node_list, count: Int) -> Bool {
    var hasByteArray = false
    var widthNode: mpv_node?
    var heightNode: mpv_node?
    for index in 0..<count {
      let value = list.values[index]
      hasByteArray = hasByteArray || value.format == MPV_FORMAT_BYTE_ARRAY
      guard let keyPointer = list.keys[index] else { continue }
      if strcmp(keyPointer, "width") == 0 || strcmp(keyPointer, "w") == 0 {
        widthNode = value
      } else if strcmp(keyPointer, "height") == 0 || strcmp(keyPointer, "h") == 0 {
        heightNode = value
      }
    }
    guard hasByteArray, widthNode != nil || heightNode != nil else { return true }
    guard let widthNode, let heightNode,
      let width = dimensionValue(widthNode),
      let height = dimensionValue(heightNode)
    else { return false }
    return validateSideDataDimensions(width: width, height: height)
  }

  private func convertNode(
    _ node: mpv_node,
    depth: Int,
    budget: inout NodeConversionBudget
  ) -> Any? {
    guard depth <= Self.maximumNodeDepth, budget.remainingEntries > 0 else { return nil }
    budget.remainingEntries -= 1

    switch node.format {
    case MPV_FORMAT_STRING:
      guard let string = node.u.string else { return nil }
      return convertNodeString(string, budget: &budget)

    case MPV_FORMAT_FLAG:
      return node.u.flag != 0

    case MPV_FORMAT_INT64:
      return node.u.int64

    case MPV_FORMAT_DOUBLE:
      return node.u.double_

    case MPV_FORMAT_BYTE_ARRAY:
      guard let byteArray = node.u.ba?.pointee else { return nil }
      let byteCount = byteArray.size
      guard byteCount <= budget.remainingBytes else { return nil }
      guard byteCount == 0 || byteArray.data != nil else { return nil }
      budget.remainingBytes -= byteCount
      guard byteCount > 0, let data = byteArray.data else { return Data() }
      return Data(bytes: data, count: byteCount)

    case MPV_FORMAT_NODE_ARRAY:
      guard let list = node.u.list?.pointee else { return nil }
      let count = Int(list.num)
      guard list.num >= 0, count <= budget.remainingEntries else { return nil }
      guard count == 0 || list.values != nil else { return nil }
      var array = [Any]()
      array.reserveCapacity(count)
      for index in 0..<count {
        if let item = convertNode(list.values[index], depth: depth + 1, budget: &budget) {
          array.append(item)
        }
      }
      return array

    case MPV_FORMAT_NODE_MAP:
      guard let list = node.u.list?.pointee else { return nil }
      let count = Int(list.num)
      guard list.num >= 0, count <= budget.remainingEntries else { return nil }
      guard count == 0 || (list.values != nil && list.keys != nil) else { return nil }
      guard hasValidSideDataDimensions(list, count: count) else { return nil }
      var dictionary = [String: Any]()
      dictionary.reserveCapacity(count)
      for index in 0..<count {
        if let keyPointer = list.keys[index],
          let key = convertNodeString(keyPointer, budget: &budget),
          let value = convertNode(list.values[index], depth: depth + 1, budget: &budget)
        {
          dictionary[key] = value
        }
      }
      return dictionary

    default:
      return nil
    }
  }

  func checkError(_ status: CInt) {
    if status < 0 {
      MpvLog.error("[MpvPlayerCore] MPV error: \(safeString(mpv_error_string(status)))")
    }
  }
}
