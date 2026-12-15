import 'dart:async';

import '../app_settings.dart';
import '../playback/decode_check.dart';
import 'addons.dart';
import 'debrid/debrid.dart';
import 'regions.dart' show sameLanguage;

/// Which of your addons' sources play, in what order, and what plays when one doesn't: the
/// player's line of sources for the episode it is on, carried on to the next episode.
///
/// It is seeded from a source picked by hand (the sources page, the Sources overlay: the ones
/// below it on the list line up behind it) or, by the Next episode button with "Autoplay the
/// best source" on, from the best of every addon's sources for that episode. The player then
/// only asks it: [load] when an episode is about to play, [next] when what's playing didn't,
/// [swap] when it stalled, [markBad] when you flag it.
///
/// What may play by itself ([eligible]), the order to try sources in ([rank], [byBest]), the
/// reported-bad streams and how many times it falls back are all decided here.
class SourceQueue {
  SourceQueue({AddonPick? pick, String? Function()? ownLanguage}) : _current = pick, _ownLanguage = ownLanguage;

  /// The language of what's playing (null till known): with Settings > Playback > Audio language
  /// asking for servers in another language, those lead the best ones.
  final String? Function()? _ownLanguage;

  AddonPick? _current;
  List<AddonPick> _rest = const []; // the next ones, should [_current] not play
  bool _chosen = false; // [_current] was chosen for you (by Next), not picked by hand
  int _tries = 0;
  String? _fetchedFor; // the episode whose other streams were looked up for a swap
  bool _nextPressed = false;

  /// How many times it falls back to the next source before giving up.
  static const maxTries = 4;

  /// What plays: picked by hand, or chosen for you.
  AddonPick? get current => _current;

  /// [current] was chosen for you by the Next episode button, not picked by hand.
  bool get chosenForYou => _chosen;

  // ── the rules ──

  /// Listed at all, by your settings: no cinema recordings when you hide them, and no torrents
  /// with Torrent & Debrid sources disabled.
  static bool listed(AddonStream s) =>
      (!AppSettings.hideCamStreams.value || !s.isCam) && (!AppSettings.disableTorrentDebrid.value || !s.torrent);

  /// May be played by itself (as the best source, or the next one when one didn't play):
  /// listed, a video rather than a link, not reported bad, and a torrent only through your
  /// debrid service or peer to peer once you've allowed that. Torrent & Debrid sources disabled
  /// rules torrents out whatever P2P says.
  static bool eligible(AddonStream s) =>
      listed(s) &&
      s.playable &&
      !ReportedBadStreams.isBad(s) &&
      (!s.torrent || (!AppSettings.disableTorrentDebrid.value && (Debrid.active || AppSettings.p2pStreaming.value)));

  /// Best first, for "Play best" and the quality sort: [AddonStream.rank], then HDR, the
  /// release's source (Remux down) and seeders. Reported bad streams sort last.
  static int byBest(AddonStream a, AddonStream b) {
    final badDiff = (ReportedBadStreams.isBad(a) ? 1 : 0) - (ReportedBadStreams.isBad(b) ? 1 : 0);
    if (badDiff != 0) return badDiff;
    for (final d in [
      b.rank - a.rank,
      (b.hdr != null ? 1 : 0) - (a.hdr != null ? 1 : 0),
      b.sourceRank - a.sourceRank,
      (b.seeders ?? 0) - (a.seeders ?? 0),
    ]) {
      if (d != 0) return d;
    }
    return 0;
  }

  /// [streams] in the order autoplay tries them, by your autoplay order ([AutoplayOrder]). Each
  /// goes to the first step that takes it (a cinema recording to none: it only ever plays as a
  /// last resort), and what no step takes comes last, or is left out when you've said only your
  /// steps count. Within a step the best first ([byBest]; ties stay as the addons sent them).
  ///
  /// A step's best two lead, then the next step's: when one doesn't play, the fallback moves
  /// down your order rather than through every copy of the same thing.
  static List<AddonStream> rank(Iterable<AddonStream> streams) {
    final order = AutoplayOrder.steps;
    final groups = [for (var i = 0; i <= order.length; i++) <(int, AddonStream)>[]];
    for (final (i, s) in streams.indexed) {
      if (!s.playable) continue; // (a page or a YouTube video: opened by hand, never played by itself)
      final step = s.source == 'Cam' ? -1 : order.indexWhere((x) => x.matches(s));
      groups[step < 0 ? order.length : step].add((i, s));
    }
    if (order.isNotEmpty && !AppSettings.autoplayRest.value) groups.last.clear();
    final avoidSoftAv1 = AppSettings.avoidSoftwareAv1.value && DecodeCheck.cachedHardwareAv1 == false;
    int softAv1Rank(AddonStream s) => avoidSoftAv1 && s.codec == 'AV1' ? 1 : 0;
    for (final g in groups) {
      g.sort((a, b) {
        final av1 = softAv1Rank(a.$2) - softAv1Rank(b.$2);
        if (av1 != 0) return av1;
        final d = byBest(a.$2, b.$2);
        return d != 0 ? d : a.$1 - b.$1;
      });
    }
    return [
      for (final g in groups) ...g.take(2).map((e) => e.$2),
      for (final g in groups) ...g.skip(2).map((e) => e.$2),
    ];
  }

  /// "Play best" on a list: what autoplay would pick (your autoplay order when you've set one),
  /// else the best of what plays.
  static AddonStream? bestOf(Iterable<AddonStream> list) {
    final playable = [for (final s in list) if (s.playable) s];
    return rank(playable).firstOrNull ?? (playable.isEmpty ? null : ([...playable]..sort(byBest)).first);
  }

  /// A list in the order it is shown: links that open elsewhere (a page, a YouTube video) after
  /// everything that plays, reported bad streams at the bottom of what plays.
  static List<AddonStream> badLast(Iterable<AddonStream> list) => [
    ...list.where((s) => s.playable && !ReportedBadStreams.isBad(s)),
    ...list.where((s) => s.playable && ReportedBadStreams.isBad(s)),
    ...list.where((s) => !s.playable),
  ];

  /// [s] picked by hand from [list] for [t]: the ones below it that may play by themselves line
  /// up behind it, should it not play.
  static AddonPick pickFrom(List<AddonStream> list, AddonStream s, AddonTarget t) {
    final i = list.indexOf(s);
    return AddonPick(s, t, rest: [
      for (final alt in i >= 0 ? list.skip(i + 1) : const <AddonStream>[])
        if (eligible(alt)) alt,
    ]);
  }

  /// Every stream addon's streams for [t] together (the [listed] ones, not reported bad, the
  /// right episode, and only those [where] allows), in the order autoplay tries them ([rank]).
  /// A slow addon gets [patience], then it goes with what the others sent.
  static Future<List<AddonStream>> best(AddonTarget t, {Duration patience = const Duration(seconds: 8), bool Function(AddonStream)? where}) async {
    final addons = Addons.streamAddons;
    if (addons.isEmpty) return const [];
    unawaited(DecodeCheck.hardwareAv1());
    final got = List<List<AddonStream>>.filled(addons.length, const []);
    final done = Completer<void>();
    var left = addons.length, timeUp = false;
    void check() {
      if (!done.isCompleted && (left == 0 || (timeUp && got.any((l) => l.isNotEmpty)))) done.complete();
    }

    for (final (i, a) in addons.indexed) {
      unawaited(() async {
        try {
          // (a plugin repository's streams count as they come: a slow plugin can't hold up autoplay)
          got[i] = (await Addons.streams(a, t, onSome: (l) {
                got[i] = l;
                check();
              }))?.streams ??
              const [];
        } catch (_) {}
        left--;
        check();
      }());
    }
    final timer = Timer(patience, () {
      timeUp = true;
      check();
    });
    await done.future;
    timer.cancel();
    // (never reported/CAM/disabled torrent/wrong-episode copies)
    final all = [
      for (final l in got)
        ...l.where((s) => listed(s) && !ReportedBadStreams.isBad(s) && t.matchesStream(s)),
    ];
    return rank(where == null ? all : all.where(where));
  }

  // ── seeding ──

  /// Another source picked by hand (the Sources overlay): the next episodes follow it, not the
  /// best. The ones below it line up when it loads ([load]). It starts a fresh fallback run: the
  /// tries so far and the episode's swap look-up are forgotten.
  void handPick(AddonPick p) {
    _current = p;
    _chosen = false;
    _rest = const [];
    _tries = 0;
    _fetchedFor = null;
  }

  /// Next was pressed (or not) for the episode about to load: [takeNextPress] tells that load.
  void pressNext([bool pressed = true]) => _nextPressed = pressed;

  /// Whether Next was pressed for this load, once: an episode picked in the list isn't "next".
  bool takeNextPress() {
    final was = _nextPressed;
    _nextPressed = false;
    return was;
  }

  // ── an episode about to play ──

  /// Lines [current] up for the episode [season]/[episode] about to play. Another episode comes
  /// from the same addon, the same release when it has it ([follow]). The exception is the Next
  /// episode button ([viaNext]) with "Autoplay the best source" on and addons to ask: then every
  /// addon is asked and the best match by your autoplay order plays ([SourceLoad.best]),
  /// staying with the source you had only when nothing fits. [findingBest] is told before that
  /// look-up starts. The same episode: a hand pick's rest lines up behind it.
  ///
  /// Null while nothing is to play: [live] went false during a look-up (nothing is changed then),
  /// or there is no [current].
  Future<SourceLoad?> load(int? season, int? episode, {bool viaNext = false, required bool Function() live, void Function()? findingBest}) async {
    final pick = _current;
    if (pick == null) return null;
    final t = pick.target;
    if (episode == null || (t.episode == episode && (t.anime || t.season == season))) {
      if (!_chosen && pick.rest.isNotEmpty) {
        _rest = [for (final s in pick.rest) AddonPick(s, t)];
        _tries = 0;
      }
      return SourceLoad.same;
    }
    if (viaNext && AppSettings.autoplayBest.value && Addons.streamAddons.isNotEmpty) {
      findingBest?.call();
      final found = await _find(pick, season, episode);
      if (!live()) return null;
      if (found.isNotEmpty) {
        _current = found.first;
        _rest = found.sublist(1);
        _chosen = true;
        _tries = 0;
        return SourceLoad.best;
      }
    }
    final next = await follow(pick, season, episode);
    if (!live()) return null;
    // following what you picked: there's no "next best" lined up behind it
    _chosen = false;
    _rest = const [];
    if (next == null) return SourceLoad.none;
    _current = next;
    return SourceLoad.followed;
  }

  /// [p]'s addon's stream for another episode: the same binge group (the same release) when it
  /// has one, else the same quality and cached-ness, else its first. Null when it has none.
  static Future<AddonPick?> follow(AddonPick p, int? season, int? episode) async {
    try {
      final t = await Addons.episodeOf(p.target, season, episode);
      final all = (await Addons.streams(p.stream.addon, t))?.streams.where((s) => s.playable).toList();
      if (all == null || all.isEmpty) return null;
      final was = p.stream;
      final same = was.bingeGroup == null ? null : all.where((s) => s.bingeGroup == was.bingeGroup).firstOrNull;
      final next = same ?? all.where((s) => s.quality == was.quality && s.cached == was.cached).firstOrNull ?? all.first;
      return AddonPick(next, t);
    } catch (_) {
      return null;
    }
  }

  // ── when one doesn't play ──

  /// What's playing didn't play: the next one down the line becomes [current], or null when
  /// there's none to try (fallback is off, the line ran out, or it has tried [maxTries] times).
  /// It falls back by itself for a source chosen for you with "Autoplay the best source" on, or
  /// for any with "Auto-swap stalled sources" on. [like]: the quality to keep to ('1080p'): the
  /// ones of that size first, then the nearest sizes, each in the line's order.
  AddonPick? next({String? like}) {
    final autoBest = _chosen && AppSettings.autoplayBest.value;
    if ((!autoBest && !AppSettings.autoSourceSwap.value) || _rest.isEmpty || _tries >= maxTries) return null;
    final candidates = [for (final p in _rest) if (!ReportedBadStreams.isBad(p.stream)) p];
    if (candidates.isEmpty) {
      _rest = const [];
      return null;
    }
    final want = _qualityRanks[like] ?? 0;
    if (want > 0) {
      final order = {for (var i = 0; i < candidates.length; i++) candidates[i]: i};
      int away(AddonPick p) => p.stream.qualityRank == 0 ? 9 : (p.stream.qualityRank - want).abs();
      candidates.sort((a, b) => away(a) != away(b) ? away(a).compareTo(away(b)) : order[a]!.compareTo(order[b]!));
    }
    _tries++;
    _current = candidates.first;
    _rest = candidates.sublist(1);
    return _current;
  }

  static const _qualityRanks = {'4K': 5, '1440p': 4, '1080p': 3, '720p': 2, '480p': 1};

  /// What's playing stalled or never started: [next], close to [like]. With nothing lined up
  /// (a source picked by hand from a list it was last on), every addon's others for this
  /// episode are looked up first, once per episode. Null when there's nothing to swap to, or
  /// [live] went false during the look-up (nothing is changed then).
  Future<AddonPick?> swap(int? season, int? episode, {String? like, required bool Function() live}) async {
    final pick = _current;
    if (pick == null) return null;
    final key = '$season/$episode';
    if (_rest.isEmpty && _fetchedFor != key) {
      _fetchedFor = key;
      final found = await _find(pick, season, episode);
      if (!live()) return null;
      bool same(AddonStream a, AddonStream b) => a.url == b.url && a.infoHash == b.infoHash && a.fileIdx == b.fileIdx && a.addon.id == b.addon.id;
      _rest = [for (final p in found) if (!same(p.stream, pick.stream)) p];
    }
    return next(like: like);
  }

  /// You flagged what's playing as bad: it is reported ([ReportedBadStreams]) and the next one
  /// down the line becomes [current], as [next].
  AddonPick? markBad() {
    final pick = _current;
    if (pick == null) return null;
    ReportedBadStreams.report(pick.stream);
    return next();
  }

  /// Your addons' streams for [season]/[episode] in the order to try them, from the [rank]
  /// order, the [eligible] ones. Among equals, [like]'s release (its binge group). With
  /// Settings > Playback > Audio language asking for servers in it, those that say they're in
  /// it lead, each in the order above (for a title not in that language already).
  Future<List<AddonPick>> _find(AddonPick like, int? season, int? episode) async {
    try {
      final t = await Addons.episodeOf(like.target, season, episode);
      final list = await best(t, where: eligible);
      final group = like.stream.bingeGroup;
      if (group != null && list.isNotEmpty) {
        final same = list.takeWhile((s) => s.rank == list.first.rank).where((s) => s.bingeGroup == group).firstOrNull;
        if (same != null) {
          list
            ..remove(same)
            ..insert(0, same);
        }
      }
      final want = AppSettings.audioLanguage.value;
      if (want.isNotEmpty && AppSettings.audioServers.value && !sameLanguage(_ownLanguage?.call(), want)) {
        final inIt = [for (final s in list) if (s.languages.any((l) => sameLanguage(l, want))) s];
        if (inIt.isNotEmpty && inIt.length < list.length) {
          list
            ..removeWhere(inIt.contains)
            ..insertAll(0, inIt);
        }
      }
      return [for (final s in list) AddonPick(s, t)];
    } catch (_) {
      return const [];
    }
  }
}

/// What [SourceQueue.load] lined up for an episode about to play.
enum SourceLoad {
  /// The same episode: what was picked plays.
  same,

  /// Another episode: the best of every addon's, chosen for you.
  best,

  /// Another episode: from the same addon as before.
  followed,

  /// Another episode, and nothing has it: its sources page, to pick from.
  none,
}
