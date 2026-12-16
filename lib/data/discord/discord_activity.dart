// Never shown: titles and pictures with Show titles off, and adult anime by name.

import '../../widgets/common.dart' show discordInvite;

abstract final class VyseDiscord {
  /// Public value.
  static const clientId = '1430114242815725579';
  static const site = 'https://vysetv.cc';
  static const icon = 'https://vysetv.cc/assets/icon-512.png';
  static const invite = discordInvite;
}

abstract final class DiscordType {
  static const playing = 0;
  static const watching = 3;
}

abstract final class DiscordLine {
  static const name = 0; // "Playing VyseTV"
  static const details = 2; // "Watching Interstellar (2014)"
}

class NowWatching {
  const NowWatching({
    required this.title,
    required this.at,
    this.year,
    this.image,
    this.link,
    this.show = false,
    this.anime = false,
    this.adult = false,
    this.season,
    this.episode,
    this.episodeName,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.paused = false,
  });

  final String title;
  final String? year;

  final String? image;

  final String? link;
  final bool show;
  final bool anime;

  final bool adult;
  final int? season;
  final int? episode;
  final String? episodeName;
  final Duration position;
  final Duration duration;
  final bool paused;

  final DateTime at;
}

class PresenceSnapshot {
  const PresenceSnapshot({
    required this.started,
    this.section = 'home',
    this.inSettings = false,
    this.video,
  });

  final DateTime started;

  final String section;
  final bool inSettings;
  final NowWatching? video;
}

Map<String, dynamic> discordActivity(PresenceSnapshot s, {required bool titles, required DateTime now}) {
  final v = s.video;
  if (v != null) return _video(v, titles: titles && !v.adult);
  return _browsing(s);
}

String browsingLine(String section, {bool settings = false}) {
  if (settings) return 'In Settings';
  return switch (section) {
    'home' => 'Browsing Home',
    'discover' => 'Discovering something to watch',
    'search' => 'Searching',
    'movies' => 'Browsing Movies',
    'tv' => 'Browsing TV Shows',
    'anime' => 'Browsing Anime',
    'top' => 'Browsing Top Rated',
    'list' => 'Browsing My List',
    'downloads' => 'Browsing Downloads',
    'history' => 'Browsing History',
    _ => 'Browsing Bijou',
  };
}

Map<String, dynamic> _video(NowWatching v, {required bool titles}) {
  final ep = v.episode;
  final noSeason = v.anime || v.season == null || v.season == 0;
  final shortEp = !v.show || ep == null ? null : (noSeason ? 'Episode $ep' : 'S${v.season} · E$ep');
  final longEp = !v.show || ep == null ? null : (noSeason ? 'Episode $ep' : 'Season ${v.season}, Episode $ep');
  final String? state;
  if (!titles) {
    state = v.paused ? 'Paused' : null;
  } else if (v.paused) {
    state = _join(['Paused', ?shortEp, _at(v.position, v.duration)]);
  } else {
    state = v.show ? (shortEp == null ? 'Series' : _join([shortEp, ?_clean(v.episodeName)])) : (v.anime ? 'Anime film' : 'Movie');
  }
  final name = v.show || v.year == null || v.year!.isEmpty ? v.title : '${v.title} (${v.year})';
  return _activity(
    type: DiscordType.watching,
    line: titles ? DiscordLine.details : DiscordLine.name,
    details: titles ? name : (v.anime ? 'Watching anime' : (v.show ? 'Watching a show' : 'Watching a movie')),
    detailsUrl: titles ? v.link : null,
    state: state,
    timestamps: v.paused ? null : _bar(v.at, v.position, v.duration),
    image: titles ? v.image : null,
    imageText: titles ? (longEp == null ? name : '${v.title} · $longEp') : null,
    imageUrl: titles ? v.link : null,
  );
}

Map<String, dynamic> _browsing(PresenceSnapshot s) => _activity(
      type: DiscordType.playing,
      line: DiscordLine.name,
      details: browsingLine(s.section, settings: s.inSettings),
      timestamps: {'start': s.started.millisecondsSinceEpoch},
    );

Map<String, dynamic> _activity({
  required int type,
  required int line,
  required String details,
  String? detailsUrl,
  String? state,
  Map<String, int>? timestamps,
  String? image,
  String? imageText,
  String? imageUrl,
}) {
  final big = discordImage(image);
  final link = _url(detailsUrl);
  final a = <String, dynamic>{
    'type': type,
    'status_display_type': line,
    'details': fitDiscordText(details),
    'details_url': ?link,
    'state': ?fitDiscordText(state),
    'timestamps': ?timestamps,
    'assets': big == null
        ? {'large_image': VyseDiscord.icon, 'large_text': fitDiscordText(imageText) ?? 'Bijou', 'large_url': VyseDiscord.site}
        : {
            'large_image': big,
            'large_text': ?fitDiscordText(imageText),
            'large_url': ?_url(imageUrl),
            'small_image': VyseDiscord.icon,
            'small_text': 'Bijou',
            'small_url': VyseDiscord.site,
          },
    'buttons': [
      {'label': 'Get Bijou', 'url': VyseDiscord.site},
      {'label': 'Join the Bijou Discord', 'url': VyseDiscord.invite},
    ],
  };
  return a;
}

Map<String, dynamic> basicDiscordActivity(Map<String, dynamic> full) {
  final a = Map<String, dynamic>.of(full)
    ..remove('status_display_type')
    ..remove('details_url')
    ..remove('state_url');
  final assets = a['assets'];
  if (assets is Map) {
    a['assets'] = Map<String, dynamic>.of(assets.cast<String, dynamic>())
      ..remove('large_url')
      ..remove('small_url');
  }
  return a;
}

Map<String, int>? _bar(DateTime at, Duration position, Duration duration) {
  final start = at.subtract(position).millisecondsSinceEpoch;
  if (duration <= Duration.zero) return {'start': start};
  return {'start': start, 'end': start + duration.inMilliseconds};
}

String _at(Duration position, Duration duration) =>
    duration > Duration.zero ? '${_clock(position)} of ${_clock(duration)}' : _clock(position);

String _clock(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
}

String? _join(List<String> parts) {
  final kept = [for (final p in parts) if (p.trim().isNotEmpty) p.trim()];
  return kept.isEmpty ? null : kept.join(' · ');
}

String? _clean(String? s) {
  final t = s?.replaceAll(RegExp(r'\s+'), ' ').trim();
  return t == null || t.isEmpty ? null : t;
}

/// Discord takes 2 to 128 characters per line: longer is cut (never through a surrogate pair), one character gets an invisible second.
String? fitDiscordText(String? s) {
  var t = _clean(s);
  if (t == null) return null;
  if (t.length > 128) {
    var cut = 127;
    final unit = t.codeUnitAt(cut - 1);
    if (unit >= 0xD800 && unit <= 0xDBFF) cut--; // the first half of a pair
    t = '${t.substring(0, cut).trimRight()}…';
  }
  if (t.length < 2) t = '$t​';
  return t;
}

/// Only https, a host name, no port, not a home server, nothing that looks like a key: everyone on Discord loads it.
String? discordImage(String? url) {
  final t = url?.trim();
  if (t == null || t.isEmpty || t.length > 256) return null;
  final u = Uri.tryParse(t);
  if (u == null || u.scheme != 'https' || u.host.isEmpty || u.userInfo.isNotEmpty) return null;
  if (u.hasPort && u.port != 443) return null;
  final host = u.host.toLowerCase();
  if (host.contains(':') || RegExp(r'^\d+(\.\d+){3}$').hasMatch(host)) return null;
  if (host == 'localhost' || !host.contains('.')) return null;
  for (final home in const ['.local', '.lan', '.home', '.internal', '.localhost', '.home.arpa']) {
    if (host.endsWith(home)) return null;
  }
  if (RegExp(r'token|key|auth|sig|session|pass|secret|credential|access|login|user', caseSensitive: false).hasMatch(u.query)) return null;
  return t;
}

String? _url(String? url) {
  final t = url?.trim();
  if (t == null || t.isEmpty || t.length > 256 || !t.startsWith('https://')) return null;
  return t;
}
