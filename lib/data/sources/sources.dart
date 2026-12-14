import '../subtitles/subtitles.dart' show SubtitleTrack;

/// A playable stream. [referrer] and [userAgent] go to mpv's own options; [headers] go to
/// mpv's http-header-fields.
class StreamSource {
  const StreamSource({
    required this.url,
    required this.server,
    required this.quality,
    required this.referrer,
    required this.userAgent,
    this.headers = const {},
    this.hls = true,
    this.audio,
    this.qualities = const [],
    this.playsUrlFirst = false,
    this.subtitles = const [],
    this.thumbsVtt,
  });

  /// Subtitles supplied with this stream, listed first while it plays.
  final List<SubtitleTrack> subtitles;
  final String? thumbsVtt;

  /// The master playlist when the server has one (its qualities are read from it), otherwise
  /// the best single stream.
  final String url;

  /// Separate streams per quality, for servers without a master playlist. Best first.
  final List<({String label, String url})> qualities;

  /// Start on [url] among [qualities] instead of preferring 1080p.
  final bool playsUrlFirst;

  /// The source's or server's own name, as the menus show it.
  final String server;

  /// Set when the server carries dubbed audio.
  final String? audio;
  final String quality;
  final String referrer;
  final String userAgent;
  final Map<String, String> headers;
  final bool hls;
}
