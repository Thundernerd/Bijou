// AniList, ani.zip and TMDB as they answer for Shangri-La Frontier's seasons (BIJO-4), plus a few
// titles for the cases around it. Shared by the Android and Windows journeys of the series offer.
import 'dart:convert';

import 'package:vyse_tv/data/anime/anilist.dart';

import 'fake_net.dart';

/// AniList's Shangri-La Frontier seasons 1, 2 and 3, and TMDB's one show for all of them.
const slf1 = 151970, slf2 = 176508, slf3 = 189323, slfShow = 205050;

/// A TV anime with no other season; a film; one whose every lookup fails; one whose lookup hangs.
const standalone = 880001, film = 880002, failing = 880003, failingPrequel = 880004, slow = 880005, slowPrequel = 880006;

/// What ani.zip maps [failing] to; TMDB answers 500 for it.
const failingTmdb = 777001;

const _names = {
  slf1: 'Shangri-La Frontier',
  slf2: 'Shangri-La Frontier Season 2',
  slf3: 'Shangri-La Frontier Season 3',
  standalone: 'Lantern Street',
  film: 'Paper Cranes: The Movie',
  failing: 'Zzq Broken Bridge',
  failingPrequel: 'Zzq Broken Bridge Zero',
  slow: 'Zzq Slow River Season 2',
  slowPrequel: 'Zzq Slow River',
};

const _relations = <int, List<(String, int)>>{
  slf1: [('SEQUEL', slf2)],
  slf2: [('PREQUEL', slf1), ('SEQUEL', slf3)],
  slf3: [('PREQUEL', slf2)],
  failing: [('PREQUEL', failingPrequel)],
  slow: [('PREQUEL', slowPrequel)],
};

Map<String, Object?> _node(int id) => {
  'id': id,
  'idMal': null,
  'type': 'ANIME',
  'format': id == film ? 'MOVIE' : 'TV',
  'status': id == slf3 ? 'NOT_YET_RELEASED' : 'FINISHED',
  'title': {'romaji': _names[id], 'english': _names[id], 'native': ''},
  'synonyms': const <String>[],
  'coverImage': {'extraLarge': 'https://img.anilist.example/series$id.jpg', 'large': 'https://img.anilist.example/series$id.jpg', 'color': '#3d7bd9'},
  'bannerImage': 'https://img.anilist.example/series_banner$id.jpg',
  'episodes': id == slf3 ? null : (id == film ? 1 : 25),
  'duration': id == film ? 110 : 24,
  'season': 'FALL',
  'seasonYear': id == slf3 ? 2027 : (id == slf2 ? 2024 : 2023),
  'startDate': {'year': id == slf3 ? 2027 : (id == slf2 ? 2024 : 2023), 'month': 10, 'day': 1},
  'averageScore': id == slf3 ? null : 80,
  'popularity': 200000,
  'genres': const ['Action', 'Adventure', 'Fantasy'],
  'countryOfOrigin': 'JP',
  'isAdult': false,
  'siteUrl': 'https://anilist.co/anime/$id',
};

/// AniList's Media for [id], with its relations.
Map<String, Object?> seriesMedia(int id) => {
  ..._node(id),
  'description': 'A made-up description of ${_names[id]}, long enough to wrap onto a second line on most screens.',
  'studios': {
    'nodes': [
      {'name': 'Studio Marrow'},
    ],
  },
  'source': 'MANGA',
  'tags': const <Object>[],
  'relations': {
    'edges': [
      for (final (type, other) in _relations[id] ?? const <(String, int)>[]) {'relationType': type, 'node': _node(other)},
    ],
  },
  'recommendations': {'nodes': const <Object>[]},
  'characters': {'edges': const <Object>[]},
};

/// [id] as a card on a list shows it: no relations.
Anime seriesCard(int id) => Anime.fromJson(_node(id));

Map<String, Object?> _tmdbShow() => {
  'id': slfShow,
  'name': 'Shangri-La Frontier',
  'original_name': 'シャングリラ・フロンティア',
  'overview': 'A made-up overview of the whole series.',
  'first_air_date': '2023-10-01',
  'poster_path': '/slf_poster.jpg',
  'backdrop_path': '/slf_backdrop.jpg',
  'vote_average': 8.1,
  'vote_count': 900,
  'popularity': 120.0,
  'number_of_seasons': 2,
  'seasons': [
    {'season_number': 1, 'episode_count': 25, 'air_date': '2023-10-01'},
    {'season_number': 2, 'episode_count': 25, 'air_date': '2024-10-06'},
  ],
  'genres': [
    {'id': 16, 'name': 'Animation'},
    {'id': 10759, 'name': 'Action & Adventure'},
  ],
};

/// The bed's route for these titles; [lastBody] is what the request being answered sent.
FakeReply? seriesRoute(String method, Uri uri, String Function() lastBody) {
  if (uri.host == 'graphql.anilist.co') {
    final sent = json.decode(lastBody());
    final id = sent is Map && sent['variables'] is Map ? (sent['variables'] as Map)['id'] : null;
    if (id is int && _names.containsKey(id)) {
      return FakeReply.json({
        'data': {'Media': seriesMedia(id)},
      });
    }
    return null;
  }
  if (uri.host == 'api.ani.zip') {
    final id = int.tryParse(uri.queryParameters['anilist_id'] ?? '');
    final tmdb = switch (id) {
      slf1 || slf2 => slfShow,
      failing => failingTmdb,
      _ => null,
    };
    if (tmdb == null) return FakeReply.notFound;
    return FakeReply.json({
      'mappings': {'anilist_id': id, 'themoviedb_id': tmdb},
      'episodes': const <String, Object>{},
    });
  }
  if (uri.host == 'api.themoviedb.org') {
    if (uri.path == '/3/tv/$slfShow') return FakeReply.json(_tmdbShow());
    if (uri.path == '/3/tv/$failingTmdb') return const FakeReply(500, <int>[]);
    if (uri.path == '/3/search/tv' && (uri.queryParameters['query'] ?? '').startsWith('Zzq')) return const FakeReply(500, <int>[]);
  }
  return null;
}
