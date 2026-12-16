/// Platform APIs can't see past the TV (Samsung eARC caps PCM at 5.1, Fire TV drops 7.1 PCM to stereo, #2442), so
/// the viewer picks.
enum AudioChannelLimit {
  original,
  surround51,
  stereo;

  /// ExoPlayer only has the stereo downmix, and the backend is being removed,
  /// so [surround51] plays as [original] there.
  AudioChannelLimit get onExoPlayer => this == surround51 ? original : this;

  static List<AudioChannelLimit> available({required bool exoPlayer}) => exoPlayer ? const [original, stereo] : values;
}
