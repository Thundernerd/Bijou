import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import '../catalog/tmdb_key.dart';
import '../net.dart';
import '../subtitles/subtitles.dart' show SubtitleTrack;

const sdkUA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';

class FoundStream {
  // ignore: prefer_initializing_formals
  const FoundStream({
    required this.url,
    this.server = 'Server',
    this.quality = 'Auto',
    String? type,
    this.headers = const {},
    this.label,
    this.audio,
    this.qualities = const [],
    this.subtitles = const [],
    this.thumbsVtt,
  }) : _type = type;
  final String url;
  final String? thumbsVtt;

  final List<SubtitleTrack> subtitles;

  final List<({String label, String url})> qualities;

  final String? audio;
  final String server;
  final String? label;
  final String quality;
  final String? _type;
  final Map<String, String> headers;

  String get type {
    final t = (_type ?? '').toLowerCase();
    if (t == 'hls' || t == 'm3u8') return 'hls';
    if (t == 'dash' || t == 'mpd') return 'dash';
    if (t.isNotEmpty) return 'mp4';
    return url.contains('.m3u8') ? 'hls' : (url.contains('.mpd') ? 'dash' : 'mp4');
  }

  @override
  String toString() => '[$type] $server ($quality) $url ${headers.isEmpty ? '' : headers}';
}

String? audioOf(dynamic v) {
  if (v is! String) return null;
  final s = v.trim();
  return switch (s.toLowerCase()) {
    '' || 'null' || 'unknown' || 'default' || 'auto' || 'shared' || 'multi' => null,
    _ => s,
  };
}

class HttpError implements Exception {
  HttpError(this.status, this.url);
  final int status;
  final String url;
  @override
  String toString() => 'HTTP $status';
}

const _defaultTimeout = Duration(seconds: 15);

Future<http.Response> fetchRaw(
  String url, {
  String method = 'GET',
  Map<String, String> headers = const {},
  Object? body,
  Duration timeout = _defaultTimeout,
  bool followRedirects = true,
}) async {
  final rq = http.Request(method, Uri.parse(url))
    ..followRedirects = followRedirects
    ..headers.addAll(headers);
  if (body is String) {
    rq.body = body;
  } else if (body is List<int>) {
    rq.bodyBytes = body;
  }
  final res = await netClient.send(rq).timeout(timeout);
  return http.Response.fromStream(res).timeout(timeout);
}

Future<String> fetchText(String url, {String method = 'GET', Map<String, String> headers = const {}, Object? body, Duration timeout = _defaultTimeout}) async {
  final r = await fetchRaw(url, method: method, headers: headers, body: body, timeout: timeout);
  if (r.statusCode < 200 || r.statusCode >= 300) throw HttpError(r.statusCode, url);
  return utf8.decode(r.bodyBytes, allowMalformed: true);
}

Future<dynamic> fetchJson(String url, {String method = 'GET', Map<String, String> headers = const {}, Object? body, Duration timeout = _defaultTimeout}) async =>
    json.decode(await fetchText(url, method: method, headers: headers, body: body, timeout: timeout));

Future<dynamic> tmdbJson(String path, {Map<String, String> query = const {}, Duration timeout = _defaultTimeout}) async {
  final r = await TmdbKey.get(path, query: query, timeout: timeout);
  if (r.statusCode < 200 || r.statusCode >= 300) throw HttpError(r.statusCode, 'https://api.themoviedb.org/3$path');
  return json.decode(utf8.decode(r.bodyBytes, allowMalformed: true));
}

dynamic dig(dynamic v, List<Object> path) {
  for (final k in path) {
    if (k is String && v is Map) {
      v = v[k];
    } else if (k is int && v is List && k >= 0 && k < v.length) {
      v = v[k];
    } else {
      return null;
    }
  }
  return v;
}

bool truthy(dynamic v) => !(v == null || v == false || v == 0 || v == '' || (v is double && v.isNaN));

dynamic firstTruthy(Iterable<dynamic> vs) {
  for (final v in vs) {
    if (truthy(v)) return v;
  }
  return null;
}

class TmdbMeta {
  const TmdbMeta({
    this.title = '',
    this.originalTitle = '',
    this.titles = const [],
    this.year,
    this.releaseDate = '',
    this.imdbId,
    this.isAnime = false,
    this.runtime = 0,
    this.seasons = const [],
  });
  final String title, originalTitle, releaseDate;
  final List<String> titles;
  final int? year;
  final String? imdbId;
  final bool isAnime;
  final int runtime;
  final List<dynamic> seasons;
}

final _metaCache = <String, Future<TmdbMeta>>{};

Future<TmdbMeta> getTmdbMetadata(String id, bool isTv) => _metaCache.putIfAbsent('$id-$isTv', () async {
      final type = isTv ? 'tv' : 'movie';
      try {
        final r = await TmdbKey.get('/$type/$id', query: {'append_to_response': 'external_ids,alternative_titles'}, timeout: const Duration(seconds: 6));
        if (r.statusCode != 200) return const TmdbMeta();
        final data = json.decode(r.body) as Map<String, dynamic>;
        final title = (firstTruthy([data['name'], data['title']]) ?? '') as String;
        final originalTitle = (firstTruthy([data['original_name'], data['original_title']]) ?? '') as String;
        final releaseDate = (firstTruthy([data['first_air_date'], data['release_date']]) ?? '') as String;
        final year = releaseDate.length >= 4 ? int.tryParse(releaseDate.substring(0, 4)) : null;
        final imdbId = (firstTruthy([data['imdb_id'], dig(data, ['external_ids', 'imdb_id'])])) as String?;
        final runtime = isTv ? ((dig(data, ['episode_run_time', 0]) as num?)?.toInt() ?? 24) : ((data['runtime'] as num?)?.toInt() ?? 90);
        final titles = <String>[];
        if (title.isNotEmpty) titles.add(title);
        if (originalTitle.isNotEmpty && !titles.contains(originalTitle)) titles.add(originalTitle);
        final alts = (firstTruthy([dig(data, ['alternative_titles', 'titles']), dig(data, ['alternative_titles', 'results'])]) as List?) ?? const [];
        for (final alt in alts) {
          final t = firstTruthy([dig(alt, ['title']), dig(alt, ['name'])]);
          if (t is String && !titles.contains(t)) titles.add(t);
        }
        final genres = (data['genres'] as List?) ?? const [];
        final isAnime = genres.any((g) => dig(g, ['id']) == 16) &&
            (((data['origin_country'] as List?) ?? const []).contains('JP') || data['original_language'] == 'ja');
        return TmdbMeta(
          title: title,
          originalTitle: originalTitle,
          titles: titles,
          year: year,
          releaseDate: releaseDate,
          imdbId: imdbId,
          isAnime: isAnime,
          runtime: runtime,
          seasons: (data['seasons'] as List?) ?? const [],
        );
      } catch (_) {
        return const TmdbMeta();
      }
    });
