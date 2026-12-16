String? mpdToHls(String url, String mpd, Map<String, String> vod) {
  final mpdOpen = RegExp(r'<MPD\b([^>]*)>', caseSensitive: false).firstMatch(mpd);
  if (mpdOpen == null) return null;
  final mpdAttrs = mpdOpen.group(1) ?? '';
  if ((_xmlAttr(mpdAttrs, 'type') ?? 'static').toLowerCase() == 'dynamic') return null;

  final rootUri = Uri.parse(url);
  final totalSec = _isoDuration(_xmlAttr(mpdAttrs, 'mediaPresentationDuration'));
  final mpdBase = _resolveDirectBaseUrl(rootUri, mpd);

  final periodMatch = RegExp(r'<Period\b([^>]*)>(.*?)</Period>', caseSensitive: false, dotAll: true).firstMatch(mpd);
  final periodBody = periodMatch?.group(2) ?? mpd;
  final periodBase = _resolveDirectBaseUrl(mpdBase, periodBody);
  final periodTpl = _parseSegmentTemplate(periodBody, directOnly: true);

  final sets = RegExp(r'<AdaptationSet\b([^>]*)>(.*?)</AdaptationSet>', caseSensitive: false, dotAll: true).allMatches(periodBody);
  final videos = <_MpdTrack>[];
  final audios = <_MpdTrack>[];
  var trackIdx = 0;

  for (final setMatch in sets) {
    final setAttrs = setMatch.group(1) ?? '';
    final setBody = setMatch.group(2) ?? '';
    final setBase = _resolveDirectBaseUrl(periodBase, setBody);
    final setTpl = _mergeSegmentTemplate(_parseSegmentTemplate(setBody, directOnly: true), periodTpl);
    final setLang = _xmlAttr(setAttrs, 'lang') ?? '';
    final setContentType = (_xmlAttr(setAttrs, 'contentType') ?? '').toLowerCase();
    final setMime = (_xmlAttr(setAttrs, 'mimeType') ?? '').toLowerCase();
    final setFrameRate = _xmlAttr(setAttrs, 'frameRate');
    final maxW = int.tryParse(_xmlAttr(setAttrs, 'maxWidth') ?? '') ?? 0;
    final maxH = int.tryParse(_xmlAttr(setAttrs, 'maxHeight') ?? '') ?? 0;

    final reps = RegExp(r'<Representation\b([^>]*?)(?:/>|>(.*?)</Representation>)', caseSensitive: false, dotAll: true).allMatches(setBody);
    for (final repMatch in reps) {
      final repAttrs = repMatch.group(1) ?? '';
      final repBody = repMatch.group(2) ?? '';
      final repMime = (_xmlAttr(repAttrs, 'mimeType') ?? setMime).toLowerCase();
      final isVideo = setContentType == 'video' || repMime.startsWith('video/');
      final isAudio = !isVideo && (setContentType == 'audio' || repMime.startsWith('audio/') || setBody.contains('<AudioChannelConfiguration') || _xmlAttr(repAttrs, 'audioSamplingRate') != null);
      if (!isVideo && !isAudio) continue;

      final repBase = _resolveDirectBaseUrl(setBase, repBody);
      final tpl = _mergeSegmentTemplate(_parseSegmentTemplate(repBody, directOnly: false), setTpl);
      final repId = _xmlAttr(repAttrs, 'id') ?? '$trackIdx';
      final mediaPlaylist = _buildMpdTrackPlaylist(repBase, tpl, repId, totalSec);
      if (mediaPlaylist == null) continue;

      final trackUrl = _withQueryParam(url, '__mpd_track', '${isVideo ? 'v' : 'a'}${trackIdx++}');
      vod[trackUrl] = mediaPlaylist;
      final w = int.tryParse(_xmlAttr(repAttrs, 'width') ?? '') ?? (isVideo ? maxW : 0);
      final h = int.tryParse(_xmlAttr(repAttrs, 'height') ?? '') ?? (isVideo ? maxH : 0);
      final bw = int.tryParse(_xmlAttr(repAttrs, 'bandwidth') ?? '') ?? (isVideo ? 1000000 : 128000);
      final codecs = _xmlAttr(repAttrs, 'codecs') ?? '';
      final fps = _parseFrameRate(_xmlAttr(repAttrs, 'frameRate') ?? setFrameRate);
      final lang = _xmlAttr(repAttrs, 'lang') ?? setLang;
      final track = _MpdTrack(
        url: trackUrl,
        width: w,
        height: h,
        bandwidth: bw,
        codecs: codecs,
        frameRate: fps,
        lang: lang,
        isMain: setBody.contains('value="main"'),
      );
      (isVideo ? videos : audios).add(track);
    }
  }

  if (videos.isEmpty) return null;
  videos.sort((a, b) => b.height != a.height ? b.height - a.height : b.bandwidth.compareTo(a.bandwidth));
  audios.sort((a, b) {
    if (a.isMain != b.isMain) return a.isMain ? -1 : 1;
    return b.bandwidth.compareTo(a.bandwidth);
  });

  final master = StringBuffer()
    ..writeln('#EXTM3U')
    ..writeln('#EXT-X-VERSION:7');
  final hasAudio = audios.isNotEmpty;
  if (hasAudio) {
    for (var i = 0; i < audios.length; i++) {
      final a = audios[i];
      final langAttr = a.lang.isNotEmpty ? ',LANGUAGE="${_escAttr(a.lang)}"' : '';
      final name = a.lang.isNotEmpty ? '${a.lang.toUpperCase()}${i > 0 ? ' ${i + 1}' : ''}' : 'Audio${i > 0 ? ' ${i + 1}' : ''}';
      master.writeln(
        '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",NAME="${_escAttr(name)}"$langAttr,DEFAULT=${i == 0 ? 'YES' : 'NO'},AUTOSELECT=YES,URI="${a.url}"',
      );
    }
  }
  final primaryAudioCodec = audios.isNotEmpty ? audios.first.codecs : '';
  for (final v in videos) {
    final codecs = [if (v.codecs.isNotEmpty) v.codecs, if (primaryAudioCodec.isNotEmpty) primaryAudioCodec].join(',');
    final attrs = <String>[
      'BANDWIDTH=${v.bandwidth}',
      if (v.width > 0 && v.height > 0) 'RESOLUTION=${v.width}x${v.height}',
      if (codecs.isNotEmpty) 'CODECS="${_escAttr(codecs)}"',
      if (v.frameRate > 0) 'FRAME-RATE=${v.frameRate.toStringAsFixed(3)}',
      if (hasAudio) 'AUDIO="audio"',
    ];
    master
      ..writeln('#EXT-X-STREAM-INF:${attrs.join(',')}')
      ..writeln(v.url);
  }
  final out = master.toString();
  vod[url] = out;
  return out;
}

String? _buildMpdTrackPlaylist(Uri baseUri, _SegmentTemplate tpl, String repId, double totalSec) {
  final media = tpl.media;
  if (media == null || media.isEmpty) return null;
  final scale = tpl.timescale > 0 ? tpl.timescale : 1;
  final segs = <({String uri, double dur})>[];
  var seq = tpl.startNumber;
  var maxDur = 1.0;

  if (tpl.timeline.isNotEmpty) {
    var curT = 0;
    for (final s in tpl.timeline) {
      if (s.t != null) curT = s.t!;
      if (s.d <= 0) continue;
      final count = s.r < 0 ? 1 : (1 + s.r).clamp(1, 50000);
      final dur = s.d / scale;
      if (dur > maxDur) maxDur = dur;
      for (var k = 0; k < count; k++) {
        final rel = _expandDashTemplate(media, repId, seq, curT);
        segs.add((uri: baseUri.resolve(rel).toString(), dur: dur));
        curT += s.d;
        seq++;
      }
    }
  } else if (tpl.duration > 0 && totalSec > 0) {
    final dur = tpl.duration / scale;
    maxDur = dur;
    final count = ((totalSec * scale) / tpl.duration).ceil().clamp(1, 50000);
    var curT = 0;
    for (var k = 0; k < count; k++) {
      final rel = _expandDashTemplate(media, repId, seq, curT);
      segs.add((uri: baseUri.resolve(rel).toString(), dur: dur));
      curT += tpl.duration;
      seq++;
    }
  }
  if (segs.isEmpty) return null;

  final out = StringBuffer()
    ..writeln('#EXTM3U')
    ..writeln('#EXT-X-VERSION:7')
    ..writeln('#EXT-X-TARGETDURATION:${maxDur.ceil().clamp(1, 3600)}')
    ..writeln('#EXT-X-PLAYLIST-TYPE:VOD');
  if (tpl.initialization != null && tpl.initialization!.isNotEmpty) {
    final initRel = _expandDashTemplate(tpl.initialization!, repId, tpl.startNumber, 0);
    out.writeln('#EXT-X-MAP:URI="${baseUri.resolve(initRel).toString()}"');
  }
  for (final s in segs) {
    out
      ..writeln('#EXTINF:${s.dur.toStringAsFixed(6)},')
      ..writeln(s.uri);
  }
  out.writeln('#EXT-X-ENDLIST');
  return out.toString();
}

Uri _resolveDirectBaseUrl(Uri current, String xmlBody) {
  final stripped = xmlBody
      .replaceAll(RegExp(r'<Period\b.*?</Period>', caseSensitive: false, dotAll: true), '')
      .replaceAll(RegExp(r'<AdaptationSet\b.*?</AdaptationSet>', caseSensitive: false, dotAll: true), '')
      .replaceAll(RegExp(r'<Representation\b.*?(?:/>|>.*?</Representation>)', caseSensitive: false, dotAll: true), '');
  final m = RegExp(r'<BaseURL\b[^>]*>([^<]+)</BaseURL>', caseSensitive: false).firstMatch(stripped);
  if (m == null) return current;
  final raw = _xmlUnescape(m.group(1)!.trim());
  if (raw.isEmpty) return current;
  return current.resolve(raw);
}

_SegmentTemplate _parseSegmentTemplate(String body, {required bool directOnly}) {
  final hay = directOnly
      ? body
          .replaceAll(RegExp(r'<AdaptationSet\b.*?</AdaptationSet>', caseSensitive: false, dotAll: true), '')
          .replaceAll(RegExp(r'<Representation\b.*?(?:/>|>.*?</Representation>)', caseSensitive: false, dotAll: true), '')
      : body;
  final m = RegExp(r'<SegmentTemplate\b([^>]*?)(?:/>|>(.*?)</SegmentTemplate>)', caseSensitive: false, dotAll: true).firstMatch(hay);
  if (m == null) return const _SegmentTemplate();
  final attrs = m.group(1) ?? '';
  final inner = m.group(2) ?? '';
  final timeline = <_TimelineEntry>[];
  final tlMatch = RegExp(r'<SegmentTimeline\b[^>]*>(.*?)</SegmentTimeline>', caseSensitive: false, dotAll: true).firstMatch(inner);
  if (tlMatch != null) {
    for (final sm in RegExp(r'<S\b([^>]*)/?>', caseSensitive: false).allMatches(tlMatch.group(1)!)) {
      final sa = sm.group(1) ?? '';
      final d = int.tryParse(_xmlAttr(sa, 'd') ?? '') ?? 0;
      if (d <= 0) continue;
      timeline.add((
        t: int.tryParse(_xmlAttr(sa, 't') ?? ''),
        d: d,
        r: int.tryParse(_xmlAttr(sa, 'r') ?? '') ?? 0,
      ));
    }
  }
  return _SegmentTemplate(
    timescale: int.tryParse(_xmlAttr(attrs, 'timescale') ?? '') ?? 0,
    startNumber: int.tryParse(_xmlAttr(attrs, 'startNumber') ?? '') ?? 1,
    duration: int.tryParse(_xmlAttr(attrs, 'duration') ?? '') ?? 0,
    initialization: _xmlAttr(attrs, 'initialization'),
    media: _xmlAttr(attrs, 'media'),
    timeline: timeline,
  );
}

_SegmentTemplate _mergeSegmentTemplate(_SegmentTemplate child, _SegmentTemplate parent) => _SegmentTemplate(
  timescale: child.timescale > 0 ? child.timescale : parent.timescale,
  startNumber: child.media != null || child.initialization != null || child.timescale > 0 ? child.startNumber : parent.startNumber,
  duration: child.duration > 0 ? child.duration : parent.duration,
  initialization: child.initialization ?? parent.initialization,
  media: child.media ?? parent.media,
  timeline: child.timeline.isNotEmpty ? child.timeline : parent.timeline,
);

String _expandDashTemplate(String template, String repId, int number, int time) {
  return template
      .replaceAll(r'$$', '\u0000')
      .replaceAll(r'$RepresentationID$', repId)
      .replaceAllMapped(RegExp(r'\$(Number|Time)(?:%0(\d+)d)?\$'), (m) {
        final val = m.group(1) == 'Number' ? number : time;
        final pad = int.tryParse(m.group(2) ?? '') ?? 0;
        final s = '$val';
        return pad > 0 && s.length < pad ? s.padLeft(pad, '0') : s;
      })
      .replaceAll('\u0000', r'$');
}

String _withQueryParam(String url, String key, String value) {
  final u = Uri.parse(url);
  return u.replace(queryParameters: {...u.queryParameters, key: value}).toString();
}

String? _xmlAttr(String attrs, String name) {
  final m = RegExp('\\b$name\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\')', caseSensitive: false).firstMatch(attrs);
  final v = m?.group(1) ?? m?.group(2);
  return v == null ? null : _xmlUnescape(v);
}

String _xmlUnescape(String s) => s
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'");

String _escAttr(String s) => s.replaceAll('"', '');

double _parseFrameRate(String? raw) {
  if (raw == null || raw.trim().isEmpty) return 0;
  final parts = raw.trim().split('/');
  if (parts.length == 2) {
    final a = double.tryParse(parts[0]) ?? 0, b = double.tryParse(parts[1]) ?? 0;
    return a > 0 && b > 0 ? a / b : 0;
  }
  return double.tryParse(raw.trim()) ?? 0;
}

double _isoDuration(String? raw) {
  if (raw == null) return 0;
  final m = RegExp(r'^PT(?:(\d+(?:\.\d+)?)H)?(?:(\d+(?:\.\d+)?)M)?(?:(\d+(?:\.\d+)?)S)?$', caseSensitive: false).firstMatch(raw.trim());
  if (m == null) return 0;
  final h = double.tryParse(m.group(1) ?? '') ?? 0;
  final min = double.tryParse(m.group(2) ?? '') ?? 0;
  final s = double.tryParse(m.group(3) ?? '') ?? 0;
  return h * 3600 + min * 60 + s;
}

typedef _TimelineEntry = ({int? t, int d, int r});

class _SegmentTemplate {
  const _SegmentTemplate({
    this.timescale = 0,
    this.startNumber = 1,
    this.duration = 0,
    this.initialization,
    this.media,
    this.timeline = const [],
  });
  final int timescale;
  final int startNumber;
  final int duration;
  final String? initialization;
  final String? media;
  final List<_TimelineEntry> timeline;
}

class _MpdTrack {
  const _MpdTrack({
    required this.url,
    required this.width,
    required this.height,
    required this.bandwidth,
    required this.codecs,
    required this.frameRate,
    required this.lang,
    required this.isMain,
  });
  final String url;
  final int width;
  final int height;
  final int bandwidth;
  final String codecs;
  final double frameRate;
  final String lang;
  final bool isMain;
}
