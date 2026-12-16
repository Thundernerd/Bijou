import '../models.dart';

class PlayerSourceStarted {
  const PlayerSourceStarted(this.sourceId);

  final int sourceId;
}

/// [position] is sampled at the source's first playback-restart, after PTS updated its clock.
class PlayerSourceReady {
  const PlayerSourceReady({required this.sourceId, required this.position});

  final int sourceId;
  final Duration position;
}

class PlayerSourceFailed {
  const PlayerSourceFailed(this.sourceId);

  final int sourceId;
}

class PlayerStreams {
  final Stream<bool> playing;

  final Stream<bool> completed;

  final Stream<bool> buffering;

  final Stream<Duration> position;

  /// Announced at request time, not completion (intent, maybe corrected later); null when the backend picks the
  /// destination (`sub-seek`). Listeners that seek must recognise their own targets. [position] can't stand in:
  /// stale ticks report the pre-seek position until the seek lands.
  final Stream<Duration?> playheadJump;

  final Stream<Duration> duration;

  final Stream<bool> seekable;

  final Stream<Duration> buffer;

  final Stream<double> volume;

  final Stream<double> rate;

  final Stream<Tracks> tracks;

  final Stream<TrackSelection> track;

  final Stream<PlayerLog> log;

  final Stream<PlayerError> error;

  final Stream<AudioDevice> audioDevice;

  final Stream<List<AudioDevice>> audioDevices;

  final Stream<void> playbackRestart;

  final Stream<void> fileLoaded;

  /// Delimits load-scoped signals for callers that arm before [Player.open].
  final Stream<void> fileStarted;

  /// Generic errors stay on [error] and must not be mistaken for a media-open failure.
  final Stream<void> fileLoadFailed;

  /// Unlike [fileStarted], source-qualified, so it can delimit updates across async native queues.
  final Stream<PlayerSourceStarted> sourceStarted;

  final Stream<PlayerSourceReady> sourceReady;

  final Stream<PlayerSourceFailed> sourceFailed;

  /// Unlike [fileLoaded], can fire before remote subtitle sidecars finish opening.
  final Stream<void> primaryMediaReady;

  /// Silence while a load is pending means neither network nor decoder is moving. ExoPlayer never emits.
  final Stream<void> demuxerProgress;

  /// Linux only: dragging a window between monitors raises no lifecycle event on Wayland.
  final Stream<void> hdrOutputChanged;

  final Stream<List<BufferRange>> bufferRanges;

  final Stream<void> backendSwitched;

  /// Audio players only, for an item armed via [Player.setNext]; the value is its [Media.uri].
  final Stream<String> trackTransition;

  const PlayerStreams({
    required this.playing,
    required this.completed,
    required this.buffering,
    required this.position,
    required this.duration,
    required this.seekable,
    required this.buffer,
    required this.volume,
    required this.rate,
    required this.tracks,
    required this.track,
    required this.log,
    required this.error,
    required this.audioDevice,
    required this.audioDevices,
    required this.bufferRanges,
    required this.playbackRestart,
    this.playheadJump = const Stream<Duration?>.empty(),
    this.fileLoaded = const Stream<void>.empty(),
    this.fileStarted = const Stream<void>.empty(),
    this.fileLoadFailed = const Stream<void>.empty(),
    this.sourceStarted = const Stream<PlayerSourceStarted>.empty(),
    this.sourceReady = const Stream<PlayerSourceReady>.empty(),
    this.sourceFailed = const Stream<PlayerSourceFailed>.empty(),
    this.primaryMediaReady = const Stream<void>.empty(),
    this.demuxerProgress = const Stream<void>.empty(),
    this.hdrOutputChanged = const Stream<void>.empty(),
    required this.backendSwitched,
    this.trackTransition = const Stream<String>.empty(),
  });
}
