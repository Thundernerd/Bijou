part of 'search_page.dart';

class _Results extends StatefulWidget {
  const _Results({super.key, required this.query, required this.onPick, required this.onExact, this.exact = false});
  final String query;
  final ValueChanged<String> onPick;

  final ValueChanged<String> onExact;

  final bool exact;

  @override
  State<_Results> createState() => _ResultsState();
}

class _Found {
  const _Found(this.movies, this.shows, this.people, this.studios, this.others, {required this.query, this.typed});
  final List<Media> movies;
  final List<Media> shows;
  final List<Person> people;
  final List<Studio> studios;
  final List<(String, List<Media>)> others;

  final String query;

  final String? typed;

  _Found respelling(String typed) => _Found(movies, shows, people, studios, others, query: query, typed: typed);

  List<Media> get titles => [...movies, ...shows, for (final o in others) ...o.$2];

  bool get isEmpty => movies.isEmpty && shows.isEmpty && people.isEmpty && studios.isEmpty && others.isEmpty;

  bool get missed => titles.isEmpty && !people.any((p) => p.photo != null && p.popularity >= 2);

  bool thin(String typed) {
    final t = titles;
    if (t.isEmpty || t.length > 4) return false;
    final n = Spelling.norm(typed);
    return !t.any((m) => Spelling.norm(m.title).contains(n)) && t.every((m) => m.voteCount < 50);
  }

  int get best => titles.fold(0, (most, m) => math.max(most, m.voteCount));

  String get named {
    final n = Spelling.norm(query);
    return titles.where((m) => Spelling.norm(m.title) == n).firstOrNull?.title ?? query;
  }
}

class _ResultsState extends State<_Results> {
  // (its failure is the builder's to show, even when it fails before the builder is told of it)
  late Future<_Found> _all = _load()..ignore();

  Future<_Found?>? _better;

  bool _respelling = false;

  bool _failed = false;

  @override
  void initState() {
    super.initState();
    TmdbReach.retry.addListener(_onReach);
  }

  @override
  void dispose() {
    TmdbReach.retry.removeListener(_onReach);
    super.dispose();
  }

  void _onReach() {
    if (mounted && _failed) _retry();
  }

  void _retry() => setState(() {
        _better = null;
        _respelling = false;
        _all = _load()..ignore();
      });

  Future<_Found> _load() async {
    _failed = false;
    final q = widget.query;
    try {
      // (asked once more if TMDB became worth asking again while this was on its way)
      final found = await TmdbReach.again(() => _search(q));
      if (widget.exact) return found;
      if (found.missed) {
        unawaited(_lookForBetter(q, found));
      } else if (found.thin(q)) {
        _better = _respell(q, found).timeout(const Duration(seconds: 6), onTimeout: () => null);
      }
      return found;
    } catch (_) {
      _failed = true;
      rethrow;
    }
  }

  /// Nothing found: a better spelling of [q], looked for once the typing has stopped (not awaited, so searching stays fast).
  Future<void> _lookForBetter(String q, _Found found) async {
    await Future<void>.delayed(SearchPage.spellingPause);
    if (!mounted || widget.query != q) return;
    setState(() => _respelling = true);
    final f = await _respell(q, found).timeout(const Duration(seconds: 6), onTimeout: () => null);
    if (!mounted || widget.query != q) return;
    setState(() {
      _respelling = false;
      if (f != null) _all = Future.value(f);
    });
  }

  Future<_Found?> _respell(String typed, _Found first) async {
    try {
      final tries = [...await Spelling.suggest(typed)];
      if (tries.isEmpty && Addons.tmdbOn) {
        final t = await Spelling.fromTmdb(typed);
        if (t != null) tries.add(t);
      }
      for (final t in tries.take(2)) {
        final f = await _search(t);
        if (f.titles.isNotEmpty && f.best > first.best && !f.thin(t)) return f.respelling(typed);
      }
    } catch (_) {
    }
    return null;
  }

  Future<_Found> _search(String q) async {
    final feed = HomeFeed.instance;
    final tmdb = Addons.tmdbOn
        ? (
            feed.searchMedia(q, tv: false),
            feed.searchMedia(q, tv: true),
            feed.searchPeople(q),
            // A studio lookup failing shouldn't sink the whole search.
            feed.searchStudios(q).catchError((Object _) => <Studio>[]),
          ).wait
        : null;
    final addons = MetaAddons.searchable ? MetaAddons.search(q) : Future.value(const <(String, Media)>[]);
    var (movies, shows, people, studios) = (const <Media>[], const <Media>[], const <Person>[], const <Studio>[]);
    Object? failed;
    if (tmdb != null) {
      try {
        (movies, shows, people, studios) = await tmdb;
      } catch (e) {
        failed = e;
      }
    }
    final found = await addons;
    if (failed != null && found.isEmpty) throw failed;
    if (found.isEmpty) return _Found(movies, shows, people, studios, const <(String, List<Media>)>[], query: q);

    String norm(Media m) => '${m.title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '')}|${m.year ?? ''}|${m.isTv}';
    final keys = {for (final m in [...movies, ...shows]) m.key};
    final same = {for (final m in [...movies, ...shows]) norm(m)};
    final moreMovies = <Media>[], moreShows = <Media>[], others = <String, List<Media>>{};
    for (final (kind, m) in found) {
      if (!keys.add(m.key) || !same.add(norm(m))) continue;
      switch (kind) {
        case 'movie':
          moreMovies.add(m);
        case 'series':
          moreShows.add(m);
        default:
          (others[MetaAddons.typeLabel(kind)] ??= []).add(m);
      }
    }
    // TMDB's and the addons' in turn: a row shows twenty, and the addons' results mustn't all fall
    // past the end of TMDB's
    List<Media> turns(List<Media> a, List<Media> b) => [
      for (var i = 0; i < a.length || i < b.length; i++) ...[if (i < a.length) a[i], if (i < b.length) b[i]],
    ];
    return _Found(
      turns(movies, moreMovies),
      turns(shows, moreShows),
      people,
      studios,
      [for (final e in others.entries) (e.key, e.value)],
      query: q,
    );
  }

  Media? _topResult(String query, List<Media> movies, List<Media> shows, [List<Media> others = const []]) {
    final q = query.toLowerCase();
    final pool = [...movies.take(6), ...shows.take(6), ...others.take(6)].where((m) => m.backdropPath != null).toList();
    if (pool.isEmpty) return null;
    int score(Media m) {
      final t = m.title.toLowerCase();
      final match = t == q ? 3 : (t.startsWith(q) ? 2 : (t.contains(q) ? 1 : 0));
      return match * 100000 + m.voteCount.clamp(0, 99999);
    }

    pool.sort((a, b) => score(b).compareTo(score(a)));
    return pool.first;
  }

  @override
  Widget build(BuildContext context) {
    final ff = Layout.of(context);
    final phone = ff == FormFactor.phone;
    final inset = Layout.inset(context);
    final right = phone ? 16.0 : 40.0;
    final tv = tvLook;
    final posterW = tv ? 124.0 : switch (ff) {
      FormFactor.phone => 112.0,
      FormFactor.tablet => 132.0,
      FormFactor.desktop => (MediaQuery.sizeOf(context).width * .1).clamp(140.0, 184.0),
    };

    return FutureBuilder<_Found>(
      future: _all,
      builder: (context, snap) {
        if (snap.hasError) {
          return ValueListenableBuilder<bool>(
            valueListenable: TmdbReach.offline,
            builder: (context, offline, _) => EmptyState(
              icon: Icons.wifi_off_rounded,
              title: offline ? "You're offline" : "Couldn't reach TMDB",
              body: offline ? 'Connect to the internet and try again.' : 'Check your connection and try again.',
              action: ('Retry', _retry),
            ),
          );
        }
        if (!snap.hasData) return _ResultsSkeleton(posterW: posterW);

        if (!Addons.tmdbOn && !MetaAddons.searchable) {
          return const EmptyState(
            icon: Icons.extension_outlined,
            title: 'Nothing to search',
            body: 'TMDB is off and none of your metadata addons can search. Turn one on in Settings > Sources > Addons.',
          );
        }
        final found = snap.data!;
        final (movies, shows, rawPeople, studios, others) = (found.movies, found.shows, found.people, found.studios, found.others);
        // TMDB lists every name-match; lead with recognisable faces.
        final people = [...rawPeople]..sort((a, b) {
            final photo = (b.photo != null ? 1 : 0) - (a.photo != null ? 1 : 0);
            return photo != 0 ? photo : b.popularity.compareTo(a.popularity);
          });
        if (found.isEmpty) {
          return EmptyState(
            icon: Icons.search_off_rounded,
            title: 'No results for "${widget.query}"',
            body: _respelling ? 'Looking for a better spelling…' : 'Check the spelling, or try a shorter title.',
          );
        }

        final q = found.query;
        final top = _topResult(q, movies, shows, [for (final o in others) ...o.$2]);
        List<Media> withPosters(List<Media> l) => l.where((m) => m.posterPath != null && m != top).toList();
        final typed = found.typed;
        final better = _better;

        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (typed != null)
            _SpellingNote.showing(better: found.named, typed: typed, onTyped: () => widget.onExact(typed))
          else if (better != null)
            FutureBuilder<_Found?>(
              future: better,
              builder: (context, s) {
                final f = s.data;
                return AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  alignment: Alignment.topLeft,
                  child: f == null
                      ? const SizedBox(width: double.infinity)
                      : _SpellingNote.didYouMean(better: f.named, onBetter: () => widget.onPick(f.named)),
                );
              },
            ),
          if (top != null)
            Padding(
              padding: EdgeInsets.fromLTRB(inset, 0, right, phone ? 26 : 36),
              child: FadeSlideIn(offset: 16, child: _TopResult(media: top)),
            ),
          if (withPosters(movies).isNotEmpty)
            Shelf<Media>(
              key: ValueKey('movies/$q'),
              title: 'Movies',
              load: () async => withPosters(movies),
              itemWidth: posterW,
              itemHeight: posterW * 1.5 + (tv ? TvCard.textHeight(context) : 38),
              itemBuilder: (_, m, _) => _TitledPoster(media: m, heroTag: 'search/movies/${m.key}'),
            ),
          if (withPosters(shows).isNotEmpty)
            Shelf<Media>(
              key: ValueKey('shows/$q'),
              title: 'TV Shows',
              load: () async => withPosters(shows),
              itemWidth: posterW,
              itemHeight: posterW * 1.5 + (tv ? TvCard.textHeight(context) : 38),
              itemBuilder: (_, m, _) => _TitledPoster(media: m, heroTag: 'search/shows/${m.key}'),
            ),
          for (final (kind, list) in others)
            if (withPosters(list).isNotEmpty)
              Shelf<Media>(
                key: ValueKey('$kind/$q'),
                title: kind,
                load: () async => withPosters(list),
                itemWidth: posterW,
                itemHeight: posterW * 1.5 + (tv ? TvCard.textHeight(context) : 38),
                itemBuilder: (_, m, _) => _TitledPoster(media: m, heroTag: 'search/$kind/${m.key}'),
              ),
          if (people.isNotEmpty)
            Shelf<Person>(
              key: ValueKey('people/$q'),
              title: 'People',
              load: () async => people,
              itemWidth: tv ? 124 : 108,
              itemHeight: tv ? 124 * 1.5 + TvCard.textHeight(context, subtitle: true) : 150,
              spacing: tv ? tvRowGap : 8,
              itemBuilder: (_, p, _) => _PersonTile(person: p, onPick: widget.onPick),
            ),
          if (studios.isNotEmpty)
            Shelf<Studio>(
              key: ValueKey('studios/$q'),
              title: 'Studios & Networks',
              load: () async => studios,
              itemWidth: phone ? 150 : 180,
              itemHeight: (phone ? 150 : 180) * .56 + 40,
              itemBuilder: (_, s, _) => StudioTile(studio: s),
            ),
        ]);
      },
    );
  }
}
