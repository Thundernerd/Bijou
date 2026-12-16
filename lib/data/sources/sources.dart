import '../subtitles/subtitles.dart' show SubtitleTrack;

class StreamSource {
  const StreamSource({
    required this.url,
    required this.server,
    required this.quality,
    required this.referrer,
    required this.userAgent,
    this.headers = const {},
    this.hls = true,
    this.qualities = const [],
    this.playsUrlFirst = false,
    this.subtitles = const [],
    this.thumbsVtt,
  });

  final List<SubtitleTrack> subtitles;
  final String? thumbsVtt;

  final String url;

  final List<({String label, String url})> qualities;

  final bool playsUrlFirst;

  final String server;

  final String quality;
  final String referrer;
  final String userAgent;
  final Map<String, String> headers;
  final bool hls;
}
