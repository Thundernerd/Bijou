part of 'details_page.dart';

class _Actions extends ConsumerWidget {
  const _Actions({required this.media, required this.details, this.centered = false});
  final Media media;
  final MediaDetails? details;
  final bool centered;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final real = [for (final s in details?.seasons ?? const <Season>[]) if (s.number > 0 && s.episodes > 0) s];
    final marked = real.isNotEmpty || !media.isAddon ? real : [for (final s in details?.seasons ?? const <Season>[]) if (s.episodes > 0) s];
    final store = ref.watch(episodesProvider(media));
    return Wrap(
      alignment: centered ? WrapAlignment.center : WrapAlignment.start,
      spacing: tvLook ? 12 : 8,
      runSpacing: 8,
      children: [
        ListenableBuilder(
          listenable: Listenable.merge([WatchProgress.entries, UpNext.answered, SeasonLayouts.changed]),
          builder: (context, _) {
            final films = details?.parts ?? const <Media>[];
            final saved = films.isEmpty ? WatchProgress.find(media) : null;
            PlayerEpisode? at;
            var resume = false;
            if (saved != null && !saved.blank) {
              if (!media.isTv) {
                resume = !saved.finished && saved.position > Duration.zero;
              } else if (saved.season != null && saved.episode != null) {
                resume = !saved.finished;
                // (where the episodes below open: after the finale, that one again, not S1 E1)
                at = UpNext.landing(saved, seasons: details?.seasons ?? const [], lastOut: details?.lastOut);
              }
            }
            final which = at == null ? '' : ' ${SeasonLayouts.label(media, at.season, at.number)}';
            return _Pill(
              icon: Icons.play_arrow_rounded,
              label: '${resume ? 'Resume' : 'Play'}$which',
              primary: true,
              onTap: () async {
                if (films.isNotEmpty) {
                  unawaited(openPlayer(context, films.where((p) => !(WatchProgress.find(p)?.finished ?? false)).firstOrNull ?? films.first));
                  return;
                }
                final episode = media.isTv ? at ?? await store.first : null;
                if (!context.mounted) return;
                unawaited(openPlayer(
                  context,
                  media,
                  episode: episode,
                  runtime: details?.runtime,
                ));
              },
            );
          },
        ),
        _SaveButton(media: media),
        if (!media.isTv && (details?.parts.isEmpty ?? true)) WatchedButton(media: media, runtime: details?.runtime),
        if (media.isTv && !media.anime && marked.isNotEmpty)
          SeriesWatchedButton(
            media: media,
            seasons: marked,
            episodes: (n) async => [for (final e in await store.season(n)) if (!e.upcoming) e.toMark()],
          ),
        if (media.isTv && !media.anime && marked.isNotEmpty) _RandomEpisode(media: media, seasons: marked, store: store),
      ],
    );
  }
}

class _RandomEpisode extends StatefulWidget {
  const _RandomEpisode({required this.media, required this.seasons, required this.store});
  final Media media;

  final List<Season> seasons;
  final EpisodeSource store;

  @override
  State<_RandomEpisode> createState() => _RandomEpisodeState();
}

class _RandomEpisodeState extends State<_RandomEpisode> {
  bool _busy = false;

  Future<void> _pick() async {
    if (_busy) return;
    _busy = true;
    final media = widget.media;
    (Season, Episode)? pick;
    try {
      // A TMDB episode with no date hasn't aired; an addon's often has none.
      pick = await randomEpisode<Episode>(widget.seasons, widget.store.season, (e) => !e.upcoming && (e.aired != null || media.isAddon));
    } catch (_) {}
    _busy = false;
    if (!mounted) return;
    if (pick == null) {
      showToast(context, const Text("Couldn't pick an episode", style: TextStyle(fontSize: 13)), icon: Icons.error_outline);
      return;
    }
    final (_, e) = pick;
    unawaited(openPlayer(context, media, episode: e.toPlayer()));
  }

  // Round: another pill would wrap the buttons on a TV, and Down from Play would no longer reach the tabs.
  @override
  Widget build(BuildContext context) => _RoundAction(icon: Icons.shuffle_rounded, tooltip: 'Random episode', onTap: _pick);
}

Future<void> _open(BuildContext context, String url) async {
  final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) {
    showToast(context, const Text("Couldn't open the link", style: TextStyle(fontSize: 13)), icon: Icons.error_outline);
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({required this.icon, required this.tooltip, required this.onTap});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => classicLook ? _vyse(context) : _m3(context);

  Widget _m3(BuildContext context) => tvLook
      ? TvIconButton(icon: icon, label: tooltip, onTap: onTap)
      : M3IconButton(icon: icon, tooltip: tooltip, onTap: onTap, kind: M3IconKind.outlined);

  Widget _vyse(BuildContext context) => Pressable(
    tooltip: tooltip,
    onTap: onTap,
    builder: (context, hovered, pressed) => AnimatedScale(
      scale: pressed ? .92 : 1,
      duration: const Duration(milliseconds: 120),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: hovered ? VyseColors.pill(false) : VyseColors.ink.withValues(alpha: .06),
          border: Border.all(color: VyseColors.ink.withValues(alpha: hovered ? 0 : .08)),
        ),
        child: Icon(icon, size: 17, color: hovered ? VyseColors.onPill : VyseColors.text),
      ),
    ),
  );
}

class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.label, required this.onTap, this.primary = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  final bool primary;

  @override
  Widget build(BuildContext context) => classicLook ? _vyse(context) : _m3(context);

  Widget _m3(BuildContext context) => tvLook
      ? primary
          ? TvButton(icon: icon, label: label, onTap: onTap, autofocus: true, minWidth: 96)
          : TvButton.outlined(icon: icon, label: label, onTap: onTap)
      : M3Button(icon: icon, label: label, onTap: onTap, autofocus: primary, kind: primary ? M3Kind.filled : M3Kind.tonal);

  Widget _vyse(BuildContext context) => Pressable(
    onTap: onTap,
    autofocus: primary,
    builder: (context, hovered, pressed) {
      final fg = primary ? VyseColors.onPill : VyseColors.text;
      return AnimatedScale(
        scale: pressed ? .95 : 1,
        duration: const Duration(milliseconds: 120),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 38,
          padding: EdgeInsets.symmetric(horizontal: primary ? 22 : 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            color: primary ? VyseColors.pill(hovered) : VyseColors.ink.withValues(alpha: hovered ? .14 : .06),
            border: primary ? null : Border.all(color: VyseColors.ink.withValues(alpha: hovered ? .22 : .08)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: primary ? 20 : 17, color: fg),
              const SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(color: fg, fontWeight: FontWeight.w600, fontSize: 13),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Save or Saved. On an AniList page ([anime] given) saving one season of a longer series first looks
/// for the TMDB series and offers it; it reads Checking… meanwhile. Every other case saves at once.
class _SaveButton extends StatefulWidget {
  const _SaveButton({required this.media, this.anime, this.loaded = false});
  final Media media;

  final Anime? anime;

  /// [anime] carries its relations, so whether it is one season among several is known without asking.
  final bool loaded;

  @override
  State<_SaveButton> createState() => _SaveButtonState();
}

class _SaveButtonState extends State<_SaveButton> {
  bool _busy = false;

  Future<void> _tap() async {
    if (_busy) return;
    final media = widget.media, anime = widget.anime;
    if (anime == null || MyList.has(media)) {
      TrackerHub.myListToggle(media);
      return;
    }
    if (AnimeSeriesLookup.isFilm(anime) || (widget.loaded && !AnimeSeriesLookup.qualifies(anime))) {
      TrackerHub.myListAdd(media);
      return;
    }
    setState(() => _busy = true);
    AnimeSeries? series;
    try {
      series = await AnimeSeriesLookup.within(anime);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) {
      // (the page closed while it looked: the tap still saves, as it did before)
      TrackerHub.myListAdd(media);
      return;
    }
    await offerSeries(context, season: media, seasonTitle: anime.title, series: series);
  }

  // (always wrapped alike, so the button keeps its place and focus while busy)
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: _busy,
    label: _busy ? 'Checking for the whole series' : null,
    child: classicLook ? _vyse(context) : _m3(context),
  );

  Widget _m3(BuildContext context) => ValueListenableBuilder<Set<String>>(
    valueListenable: MyList.saved,
    builder: (context, saved, _) {
      final on = saved.contains(widget.media.key);
      final icon = _busy ? Icons.hourglass_top_rounded : (on ? Icons.favorite_rounded : Icons.favorite_outline_rounded);
      final label = _busy ? 'Checking…' : (on ? 'Saved' : 'Save');
      // (busy, it still takes taps and does nothing: a TV's focus ring stays on it)
      return tvLook
          ? TvButton.outlined(icon: icon, label: label, onTap: _tap)
          : M3Button(icon: icon, label: label, onTap: _tap, kind: M3Kind.tonal);
    },
  );

  Widget _vyse(BuildContext context) => ValueListenableBuilder<Set<String>>(
    valueListenable: MyList.saved,
    builder: (context, saved, _) {
      final on = saved.contains(widget.media.key);
      return Pressable(
        onTap: _tap,
        builder: (context, hovered, pressed) => AnimatedScale(
          scale: pressed ? .95 : 1,
          duration: const Duration(milliseconds: 120),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              color: on ? VyseColors.accent.withValues(alpha: hovered ? .26 : .18) : VyseColors.ink.withValues(alpha: hovered ? .14 : .06),
              border: Border.all(color: on ? VyseColors.accent.withValues(alpha: .5) : VyseColors.ink.withValues(alpha: hovered ? .22 : .08)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 260),
                  transitionBuilder: (c, a) => ScaleTransition(
                    scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack),
                    child: c,
                  ),
                  child: _busy
                      ? SizedBox(
                          key: const ValueKey('busy'),
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2, color: VyseColors.text),
                        )
                      : Icon(
                          on ? Icons.favorite_rounded : Icons.favorite_outline_rounded,
                          key: ValueKey(on),
                          size: 17,
                          color: on ? VyseColors.accent : VyseColors.text,
                        ),
                ),
                const SizedBox(width: 7),
                Text(
                  _busy ? 'Checking…' : (on ? 'Saved' : 'Save'),
                  style: TextStyle(color: VyseColors.text, fontWeight: FontWeight.w600, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _BackButton extends StatelessWidget {
  const _BackButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => classicLook ? _vyse(context) : _m3(context);

  Widget _m3(BuildContext context) => tvLook
      ? TvButton.outlined(icon: Icons.chevron_left_rounded, label: 'Back', onTap: onTap)
      : M3Button(icon: Icons.arrow_back_rounded, label: 'Back', onTap: onTap, kind: M3Kind.text, tooltip: 'Back (Esc)');

  Widget _vyse(BuildContext context) => Pressable(
    onTap: onTap,
    tooltip: 'Back (Esc)',
    builder: (context, hovered, _) => AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: const EdgeInsets.fromLTRB(6, 6, 12, 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        color: hovered ? VyseColors.ink.withValues(alpha: .1) : Colors.transparent,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedSlide(
            offset: Offset(hovered ? -.15 : 0, 0),
            duration: const Duration(milliseconds: 180),
            child: Icon(Icons.chevron_left_rounded, size: 20, color: hovered ? VyseColors.text : VyseColors.textDim),
          ),
          Text(
            'Back',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: hovered ? VyseColors.text : VyseColors.textDim),
          ),
        ],
      ),
    ),
  );
}
