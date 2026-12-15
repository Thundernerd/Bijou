import '../app_settings.dart';
import '../catalog/season_layouts.dart';
import '../catalog/tmdb.dart';
import '../sources/addons.dart';
import '../sources/debrid/debrid.dart';
import '../sources/source_queue.dart';
import '../sources/torrents.dart';
import 'downloads.dart';

/// Resolves an episode download from addons, plugins or debrid.
Future<DownloadRequest?> resolveEpisodeDownload(
  Media show,
  int season,
  int episode,
  String episodeName,
) async {
  final detail = '${SeasonLayouts.code(show, season, episode)}'
      '${episodeName.trim().isEmpty ? '' : ' · $episodeName'}';
  final target = await Addons.target(show, season: season, episode: episode);
  final meta = <String, Object?>{
    // (the subtitle sites count episodes as IMDb does)
    if (show.tmdbKnown) 'lookup': {'tmdb': show.id, 'tv': true, 'season': target.imdbSeason ?? season, 'episode': target.imdbEpisode ?? episode},
  };
  final allowP2p = AppSettings.p2pStreaming.value && Torrents.supported;
  final candidates = await SourceQueue.best(
    target,
    where: (s) => s.playable && (!s.torrent || Debrid.active || allowP2p),
  );
  for (final s in candidates) {
    if (s.torrent && Debrid.active) {
      try {
        final (fileSeason, fileEpisode) = target.fileNumbers(s);
        final file = await Debrid.resolve(s, season: fileSeason, episode: fileEpisode, episodeTitle: episodeName);
        if (file.downloadUrl.startsWith('http')) {
          return DownloadRequest(
            title: show.title,
            detail: detail,
            poster: show.poster(),
            kind: file.downloadUrl.toLowerCase().contains('.m3u8') ? DownloadKind.hls : DownloadKind.file,
            url: file.downloadUrl,
            subtitleLanguage: AppSettings.subtitleLanguage.value,
            meta: meta,
          );
        }
      } catch (_) {
        continue;
      }
    } else if (!s.torrent && s.url.startsWith('http')) {
      final hls = s.hls ?? s.url.toLowerCase().contains('.m3u8');
      if (!hls && RegExp(r'\.mpd($|\?)', caseSensitive: false).hasMatch(s.url)) continue;
      return DownloadRequest(
        title: show.title,
        detail: detail,
        poster: show.poster(),
        kind: hls ? DownloadKind.hls : DownloadKind.file,
        url: s.url,
        headers: s.headers,
        subtitleLanguage: AppSettings.subtitleLanguage.value,
        meta: meta,
      );
    }
  }
  return null;
}

/// Queues a batch of selected episodes, skipping items already downloaded or in progress.
Future<({int queued, int skipped, int failed})> queueEpisodeDownloads(
  Media show,
  int season,
  List<({int number, String name, int? runtime})> episodes, {
  Future<DownloadRequest?> Function(int episode, String name)? resolver,
}) async {
  await Downloads.instance.initialize();
  var queued = 0, skipped = 0, failed = 0;
  for (final ep in episodes) {
    final code = SeasonLayouts.code(show, season, ep.number);
    final already = Downloads.instance.items.any(
      (d) =>
          d.title == show.title &&
          d.state != DownloadState.failed &&
          (d.detail == code || d.detail.startsWith('$code · ')),
    );
    if (already) {
      skipped++;
      continue;
    }
    try {
      final req = resolver != null
          ? await resolver(ep.number, ep.name)
          : await resolveEpisodeDownload(show, season, ep.number, ep.name);
      if (req == null) {
        failed++;
        continue;
      }
      await Downloads.instance.add(req);
      queued++;
    } on DownloadRefused {
      skipped++;
    } catch (_) {
      failed++;
    }
  }
  return (queued: queued, skipped: skipped, failed: failed);
}
