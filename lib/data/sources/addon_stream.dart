import '../net.dart' show browserUserAgent;
import '../subtitles/subtitles.dart' show SubtitleTrack, subtitleTrack;
import 'addon_models.dart';
import 'badges.dart';
import 'sources.dart' show StreamSource;
import 'torrents.dart';

class AddonStream {
  AddonStream({
    required this.addon,
    required this.url,
    required this.text,
    this.name = '',
    this.description = '',
    this.filename,
    this.bingeGroup,
    this.headers = const {},
    this.sizeBytes,
    this.infoHash,
    this.fileIdx,
    this.trackers = const [],
    this.external,
    this.subtitles = const [],
    this.qualities = const [],
    this.hls,
    this.thumbsVtt,
  });
  final Addon addon;
  final String? thumbsVtt;

  /// From the source (a plugin's link need not end in .m3u8); null: judged by the link.
  final bool? hls;
  final String url; // empty for a torrent

  bool sameAs(AddonStream o) => torrent ? o.torrent && infoHash == o.infoHash && fileIdx == o.fileIdx : !o.torrent && url == o.url;

  final String? external;

  final List<SubtitleTrack> subtitles;

  final List<({String label, String url})> qualities;
  final String? infoHash;
  final int? fileIdx; // which file in the torrent (from 0)
  final List<String> trackers;
  bool get torrent => infoHash != null;
  final String text;
  final String name;
  final String description;
  final String? filename;
  final String? bingeGroup; // the same release for the next episode
  final Map<String, String> headers;
  final int? sizeBytes;

  static AddonStream? parse(Addon addon, Map<String, dynamic> j) {
    final url = '${j['url'] ?? ''}';
    final hash = '${j['infoHash'] ?? ''}';
    final isTorrent = !url.startsWith('http') && RegExp(r'^[0-9a-fA-F]{40}$').hasMatch(hash);
    final yt = '${j['ytId'] ?? ''}'.trim(), page = '${j['externalUrl'] ?? ''}'.trim();
    final external = url.startsWith('http') || isTorrent
        ? null
        : (yt.isNotEmpty ? 'https://www.youtube.com/watch?v=${Uri.encodeComponent(yt)}' : (page.startsWith('http') || page.startsWith('stremio:') ? page : null));
    // links play directly; torrents through our engine where it runs; a
    // page or YouTube video opens where it lives; anything else (archives) needs Stremio's own
    // server
    if (!url.startsWith('http') && !(isTorrent && Torrents.supported) && external == null) return null;
    final hints = j['behaviorHints'] is Map ? j['behaviorHints'] as Map : const {};
    final proxy = hints['proxyHeaders'] is Map ? hints['proxyHeaders'] as Map : const {};
    final request = proxy['request'] is Map ? proxy['request'] as Map : const {};
    final text = [j['name'], j['description'] ?? j['title']].whereType<String>().join('\n').trim();
    return AddonStream(
      addon: addon,
      url: url,
      text: text,
      name: '${j['name'] ?? ''}'.trim(),
      description: '${j['description'] ?? j['title'] ?? ''}'.trim(),
      filename: hints['filename'] as String?,
      bingeGroup: hints['bingeGroup'] as String?,
      headers: {for (final e in request.entries) '${e.key}': '${e.value}'},
      sizeBytes: (hints['videoSize'] as num?)?.toInt(),
      infoHash: isTorrent ? hash.toLowerCase() : null,
      fileIdx: isTorrent ? (j['fileIdx'] as num?)?.toInt() : null,
      trackers: [
        if (isTorrent)
          for (final s in (j['sources'] as List?) ?? const [])
            if ('$s'.startsWith('tracker:')) '$s'.substring(8),
      ],
      external: external,
      subtitles: [
        for (final (i, s) in (j['subtitles'] is List ? j['subtitles'] as List : const []).whereType<Map>().indexed)
          if ('${s['url'] ?? ''}'.startsWith('http'))
            subtitleTrack(
              'stream-${addon.id}-${hash.isEmpty ? url.hashCode : hash}-$i',
              addon.name,
              '${s['lang'] ?? 'eng'}',
              '${s['url']}',
              format: RegExp(r'\.(vtt|ass|ssa)(\?|$)').firstMatch('${s['url']}')?.group(1) ?? 'srt',
            ),
      ],
    );
  }

  bool get playable => external == null;

  /// A message listed as a stream with a dead `stremio:///` link (AIOStreams' "[❌] …" on failures).
  bool get notice {
    final e = external;
    if (e == null || !e.startsWith('stremio:')) return false;
    final u = Uri.tryParse(e);
    return u == null || (u.host.isEmpty && u.pathSegments.every((p) => p.isEmpty) && !u.hasQuery);
  }

  late final String _raw = '$text\n${filename ?? ''}';
  late final String _t = _raw.replaceAll(RegExp(r'[._]'), ' ');
  bool _has(String pattern) => RegExp(pattern, caseSensitive: false).hasMatch(_t);

  /// A resolution number wins over words like 4K/UHD in the description (1080p links were badged 4K).
  late final String quality = _resolution ?? (_has(r'\b4k\b|\buhd\b')
      ? '4K'
      : _has(r'1440p|\b2k\b')
          ? '1440p'
          : _has(r'1080p|\bfhd\b|full ?hd')
              ? '1080p'
              : _has(r'720p|\bhd\b')
                  ? '720p'
                  : _has(r'480p|576p')
                      ? '480p'
                      : 'SD');

  late final String? _resolution = () {
    for (final said in [filename ?? '', text]) {
      final m = RegExp(r'(?:^|[^0-9a-z])(2160|1440|1080|720|576|480)p(?![0-9a-z])', caseSensitive: false).firstMatch(said.replaceAll(RegExp(r'[._]'), ' '));
      if (m != null) {
        return switch (m[1]) { '2160' => '4K', '1440' => '1440p', '1080' => '1080p', '720' => '720p', _ => '480p' };
      }
    }
    return null;
  }();
  int get qualityRank => const {'4K': 5, '1440p': 4, '1080p': 3, '720p': 2, '480p': 1}[quality] ?? 0;

  String get bucket => switch (quality) {
    '4K' => '4K',
    '1440p' || '1080p' => '1080p',
    '720p' => '720p',
    _ => 'SD',
  };

  late final String? source = _has(r'\bremux\b')
      ? 'Remux'
      : _has(r'blu-?ray|\bbd ?rip\b|\bbr ?rip\b|\bbdremux\b|\bbd\b|\bbd(?=\d{3,4}p)')
          ? 'BluRay'
          : _has(r'web-?dl|\bwebdl\b')
              ? 'WEB-DL'
              : _has(r'web-?rip')
                  ? 'WEBRip'
                  : _has(r'\bhdtv\b')
                      ? 'HDTV'
                      : _has(r'dvd-?rip|\bdvd\b')
                          ? 'DVD'
                          : _has(r'\bcam(?:rip)?\b|\bhd-?cam\b|\btelesync\b|\bhd-?ts\b|\bts\b|\btelecine\b|\bhd-?tc\b')
                              ? 'Cam'
                              : null;

  bool get isCam => source == 'Cam';

  late final String? codec = _has(r'\bav1\b')
      ? 'AV1'
      : _has(r'hevc|x ?265|h ?265')
          ? 'HEVC'
          : _has(r'\bavc\b|x ?264|h ?264')
              ? 'AVC'
              : null;
  late final bool tenBit = _has(r'10 ?bit');

  late final String? hdr = _has(r'dolby ?vision|\bdovi\b|\bdv\b')
      ? 'Dolby Vision'
      : _has(r'hdr ?10 ?\+|hdr10plus')
          ? 'HDR10+'
          : _has(r'hdr ?10')
              ? 'HDR10'
              : _has(r'\bhdr\b')
                  ? 'HDR'
                  : null;

  late final String? audio = [
    if (_has(r'atmos')) 'Atmos',
    if (_has(r'true ?hd'))
      'TrueHD'
    else if (_has(r'dts ?-?hd ?(ma)?|dts ?x\b'))
      'DTS-HD'
    // release names stick the channels on: DD5.1, AAC2.0
    else if (_has(r'\bdts(?=\d|\b)'))
      'DTS'
    else if (_has(r'\bddp|dd\+|e-?ac-?3|eac3'))
      'Dolby Digital+'
    else if (_has(r'\bdd(?=\d|\b)|\bac-?3\b|dolby digital'))
      'Dolby Digital'
    else if (_has(r'\bflac(?=\d|\b)'))
      'FLAC'
    else if (_has(r'\baac(?=\d|\b)'))
      'AAC'
    else if (_has(r'\bopus(?=\d|\b)'))
      'Opus',
  ].join(' ').trim().let((s) => s.isEmpty ? null : s);

  // "Atmos.7.1" and "DDP5.1", but not the tail of a version number like 2.5.1
  late final String? channels = RegExp(r'(?<!\d)(?<!\d\.)([2578])[ .]([01])(?![\d])').firstMatch(_raw)?.let((m) => '${m[1]}.${m[2]}');

  /// 7.1 → 71, 5.1 → 51, stereo → 20; 0 when it doesn't say.
  late final int channelRank = ((double.tryParse(channels ?? '') ?? 0) * 10).round();

  late final int audioRank = () {
    final a = audio ?? '';
    final base = a.contains('TrueHD')
        ? 6
        : a.contains('DTS-HD')
        ? 5
        : a.contains('Digital+')
        ? 4
        : a.contains('Dolby Digital')
        ? 3
        : a.contains('DTS') || a.contains('FLAC')
        ? 2
        : a.isEmpty || a == 'Atmos'
        ? 0
        : 1;
    return (a.contains('Atmos') ? 10 : 0) + base;
  }();

  int get sourceRank => const {'Remux': 6, 'BluRay': 5, 'WEB-DL': 4, 'WEBRip': 3, 'HDTV': 2, 'DVD': 1, 'Cam': -5}[source] ?? 0;

  late final int rank = !playable
      ? -1
      : (source == 'Cam' ? 0 : 10000000) + (cached || !torrent ? 1000000 : 0) + qualityRank * 100000 + channelRank * 1000 + audioRank * 10;

  List<String> get languages => <String>{
    for (final m in _flags.allMatches(text)) ?_flagLanguage(m[0]!),
    for (final b in Badges.languages(badges)) b.name,
    if (_has(r'\bmulti\b|dual ?audio')) 'Multi',
  }.toList();

  static final _flags = RegExp(r'[\u{1F1E6}-\u{1F1FF}]{2}', unicode: true);

  late final String _badgeText = '$_raw ${[for (final m in _flags.allMatches(text)) ?_flagLanguage(m[0]!)].join(' ')}';

  List<SourceBadge> get badges => Badges.of(_badgeText);

  late final int? seeders = RegExp(r'👤\s*(\d+)').firstMatch(text)?.let((m) => int.tryParse(m[1]!));

  late final bool cached = RegExp(r'\[(RD|AD|PM|TB|DL|ED|OC|PKP|EN)\+\]|⚡|\bcached\b|instant', caseSensitive: false).hasMatch(text);

  late final int? size = sizeBytes ??
      RegExp(r'(\d+(?:[.,]\d+)?)\s*(TB|GB|GiB|MB|MiB)\b', caseSensitive: false).firstMatch(text)?.let((m) {
        final n = double.tryParse(m[1]!.replaceAll(',', '.')) ?? 0;
        final u = m[2]!.toUpperCase();
        final mult = u.startsWith('T') ? 1e12 : (u.startsWith('G') ? 1e9 : 1e6);
        return (n * mult).round();
      });

  String? get sizeLabel {
    final s = size;
    if (s == null || s <= 0) return null;
    return s >= 1e9 ? '${(s / 1e9).toStringAsFixed(s >= 1e10 ? 0 : 1)} GB' : '${(s / 1e6).round()} MB';
  }

  late final String? release = filename ??
      text.split('\n').skip(1).map((l) => l.trim()).where((l) => RegExp(r'\S+[.\s]\S+').hasMatch(l) && l.length > 12 && !l.contains('👤')).firstOrNull;

  StreamSource toSource() => StreamSource(
    url: url,
    server: addon.name,
    quality: quality,
    referrer: headers['Referer'] ?? headers['referer'] ?? '',
    userAgent: headers['User-Agent'] ?? headers['user-agent'] ?? browserUserAgent,
    headers: headers,
    hls: hls ?? url.contains('.m3u8'),
    qualities: qualities,
    playsUrlFirst: qualities.isNotEmpty,
    subtitles: subtitles,
    thumbsVtt: thumbsVtt,
  );
}

String? _flagLanguage(String flag) {
  final country = String.fromCharCodes(flag.runes.map((r) => r - 0x1F1E6 + 65));
  const lang = {
    'GB': 'English', 'US': 'English', 'AU': 'English', 'CA': 'English', 'JP': 'Japanese', 'FR': 'French',
    'ES': 'Spanish', 'MX': 'Latino', 'AR': 'Latino', 'DE': 'German', 'IT': 'Italian', 'RU': 'Russian',
    'UA': 'Ukrainian', 'KR': 'Korean', 'CN': 'Chinese', 'TW': 'Chinese', 'HK': 'Chinese', 'IN': 'Hindi',
    'BR': 'Portuguese', 'PT': 'Portuguese', 'NL': 'Dutch', 'PL': 'Polish', 'TR': 'Turkish', 'SA': 'Arabic',
    'AE': 'Arabic', 'EG': 'Arabic', 'SE': 'Swedish', 'DK': 'Danish', 'NO': 'Norwegian', 'FI': 'Finnish',
    'GR': 'Greek', 'IL': 'Hebrew', 'TH': 'Thai', 'VN': 'Vietnamese', 'ID': 'Indonesian', 'CZ': 'Czech',
    'HU': 'Hungarian', 'RO': 'Romanian', 'BG': 'Bulgarian', 'IR': 'Persian',
  };
  return lang[country];
}

extension _Let<T> on T {
  R let<R>(R Function(T) f) => f(this);
}
