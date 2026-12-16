import 'dart:async';

import '../app_settings.dart';
import '../playback/decode_check.dart';
import 'addons.dart';
import 'debrid/debrid.dart';
import 'regions.dart' show sameLanguage;

class SourceQueue {
  SourceQueue({AddonPick? pick, String? Function()? ownLanguage}) : _current = pick, _ownLanguage = ownLanguage;

  final String? Function()? _ownLanguage;

  AddonPick? _current;
  List<AddonPick> _rest = const [];
  bool _chosen = false;
  int _tries = 0;
  String? _fetchedFor;
  bool _nextPressed = false;

  static const maxTries = 4;

  AddonPick? get current => _current;

  bool get chosenForYou => _chosen;

  static bool listed(AddonStream s) =>
      (!AppSettings.hideCamStreams.value || !s.isCam) && (!AppSettings.disableTorrentDebrid.value || !s.torrent);

  static bool eligible(AddonStream s) =>
      listed(s) &&
      s.playable &&
      !ReportedBadStreams.isBad(s) &&
      (!s.torrent || (!AppSettings.disableTorrentDebrid.value && (Debrid.active || AppSettings.p2pStreaming.value)));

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

  /// A step's best two lead, then the next step's: fallback moves down your order rather than
  /// through every copy of the same thing.
  static List<AddonStream> rank(Iterable<AddonStream> streams) {
    final order = AutoplayOrder.steps;
    final groups = [for (var i = 0; i <= order.length; i++) <(int, AddonStream)>[]];
    for (final (i, s) in streams.indexed) {
      if (!s.playable) continue;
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

  static AddonStream? bestOf(Iterable<AddonStream> list) {
    final playable = [for (final s in list) if (s.playable) s];
    return rank(playable).firstOrNull ?? (playable.isEmpty ? null : ([...playable]..sort(byBest)).first);
  }

  static List<AddonStream> badLast(Iterable<AddonStream> list) => [
    ...list.where((s) => s.playable && !ReportedBadStreams.isBad(s)),
    ...list.where((s) => s.playable && ReportedBadStreams.isBad(s)),
    ...list.where((s) => !s.playable),
  ];

  static AddonPick pickFrom(List<AddonStream> list, AddonStream s, AddonTarget t) {
    final i = list.indexOf(s);
    return AddonPick(s, t, rest: [
      for (final alt in i >= 0 ? list.skip(i + 1) : const <AddonStream>[])
        if (eligible(alt)) alt,
    ]);
  }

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
    final all = [
      for (final l in got)
        ...l.where((s) => listed(s) && !ReportedBadStreams.isBad(s) && t.matchesStream(s)),
    ];
    return rank(where == null ? all : all.where(where));
  }

  void handPick(AddonPick p) {
    _current = p;
    _chosen = false;
    _rest = const [];
    _tries = 0;
    _fetchedFor = null;
  }

  void pressNext([bool pressed = true]) => _nextPressed = pressed;

  bool takeNextPress() {
    final was = _nextPressed;
    _nextPressed = false;
    return was;
  }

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
    _chosen = false;
    _rest = const [];
    if (next == null) return SourceLoad.none;
    _current = next;
    return SourceLoad.followed;
  }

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

  AddonPick? markBad() {
    final pick = _current;
    if (pick == null) return null;
    ReportedBadStreams.report(pick.stream);
    return next();
  }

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

enum SourceLoad {
  same,

  best,

  followed,

  none,
}
