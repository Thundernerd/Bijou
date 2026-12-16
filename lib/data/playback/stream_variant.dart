class StreamVariant {
  const StreamVariant({
    required this.url,
    this.width = 0,
    this.height = 0,
    this.bandwidth = 0,
    this.name,
    this.codecs,
    this.frameRate = 0,
    this.decoderDoubt = false,
  });
  final String url;
  final int width;
  final int height;
  final int bandwidth;
  final String? name;

  final String? codecs;

  final double frameRate;

  /// A decoder takes its size but none lists its profile and level (TVs under-report those). See DecodeCheck.
  final bool decoderDoubt;

  String get label => name ?? (width > 0 || height > 0 || bandwidth <= 0 ? qualityLabel(width, height) : '${(bandwidth / 1e6).toStringAsFixed(1)} Mbps');

  StreamVariant doubted() =>
      StreamVariant(url: url, width: width, height: height, bandwidth: bandwidth, name: name, codecs: codecs, frameRate: frameRate, decoderDoubt: true);

  int get lines => linesOf(label);

  static int linesOf(String label) {
    if (label.toUpperCase() == '4K') return 2160;
    return int.tryParse(RegExp(r'^(\d{3,4})p$').firstMatch(label)?[1] ?? '') ?? 0;
  }

  static StreamVariant? lightest(List<StreamVariant> all) {
    StreamVariant? best;
    for (final v in all) {
      if (v.lines <= 0) continue;
      if (best == null || v.lines < best.lines || (v.lines == best.lines && v.bandwidth > 0 && v.bandwidth < best.bandwidth)) best = v;
    }
    return best;
  }
}

/// Named by width so widescreen films (1920x800) still read as 1080p.
String qualityLabel(int width, int height) {
  if (width >= 3200 || height >= 2000) return '4K';
  if (width >= 2500 && height >= 1300) return '1440p';
  if (width >= 1700 || height >= 1000) return '1080p';
  if (width >= 1200 || height >= 700) return '720p';
  if (width >= 800 || height >= 460) return '480p';
  if (width > 0) return '360p';
  return 'Auto';
}
