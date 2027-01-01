// Saving one AniList season of an anime: offers the whole TMDB series instead, when there is one.

import 'package:flutter/material.dart';

import '../../core/layout.dart';
import '../../core/theme.dart';
import '../../data/anime/anilist.dart';
import '../../data/anime/anime_series.dart';
import '../../data/catalog/tmdb.dart';
import '../../data/trackers/tracker_hub.dart';
import '../../dpad/dpad_traversal.dart' show DpadStart;
import '../common.dart';
import '../section_chrome.dart' show NetImage;

/// What the user picked; null is Cancel, Back, Escape or a tap outside.
enum SeriesChoice { series, season }

/// Saves [season], or, when [series] is found, asks first whether to save the series instead.
Future<void> offerSeries(BuildContext context, {required Media season, required String seasonTitle, required AnimeSeries? series}) async {
  if (series == null || !context.mounted) {
    TrackerHub.myListAdd(season);
    return;
  }
  final already = MyList.has(series.show);
  final choice = await showDialog<SeriesChoice>(
    context: context,
    useRootNavigator: true,
    barrierColor: Colors.black.withValues(alpha: .6),
    builder: (_) => SeriesOfferDialog(series: series, seasonTitle: seasonTitle, already: already),
  );
  switch (choice) {
    case SeriesChoice.series:
      TrackerHub.myListAdd(series.show);
      if (context.mounted) {
        showToast(context, Text('Saved ${series.show.title} to My List', style: const TextStyle(fontSize: 13)), icon: Icons.favorite_rounded);
      }
    case SeriesChoice.season:
      TrackerHub.myListAdd(season);
    case null:
      break;
  }
}

/// The one way in for an anime add that has no busy state of its own: looks for the series, then offers it.
Future<void> saveAnimeOfferingSeries(BuildContext context, Anime a) async {
  final series = await AnimeSeriesLookup.within(a);
  if (!context.mounted) {
    TrackerHub.myListAdd(a.media);
    return;
  }
  await offerSeries(context, season: a.media, seasonTitle: a.title, series: series);
}

class SeriesOfferDialog extends StatelessWidget {
  const SeriesOfferDialog({super.key, required this.series, required this.seasonTitle, required this.already});

  final AnimeSeries series;
  final String seasonTitle;

  /// The series is in My List already: then only this season can be added.
  final bool already;

  @override
  Widget build(BuildContext context) {
    final show = series.show;
    final phone = Layout.isPhone(context);
    final n = series.seasons;
    final meta = [?show.year, if (n != null) n == 1 ? '1 season' : '$n seasons'].join('  ·  ');
    final bold = TextStyle(fontWeight: FontWeight.w700, color: VyseColors.text);
    void pick(SeriesChoice? c) => Navigator.of(context).pop(c);

    final cancel = PillButton(label: 'Cancel', icon: Icons.close_rounded, expand: phone, onTap: () => pick(null));
    final List<Widget> buttons = already
        ? [
            DpadStart(child: cancel),
            PillButton(label: 'Save this season too', icon: Icons.favorite_rounded, primary: true, expand: phone, onTap: () => pick(SeriesChoice.season)),
          ]
        : [
            cancel,
            PillButton(label: 'Save this season only', icon: Icons.favorite_outline_rounded, expand: phone, onTap: () => pick(SeriesChoice.season)),
            DpadStart(
              child: PillButton(label: 'Save series', icon: Icons.favorite_rounded, primary: true, expand: phone, onTap: () => pick(SeriesChoice.series)),
            ),
          ];

    return Dialog(
      backgroundColor: VyseColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: VyseColors.stroke)),
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                already ? '${show.title} is already in My List' : 'Save the whole series?',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(
                        width: 84,
                        height: 126,
                        child: ColoredBox(
                          color: VyseColors.surfaceHi,
                          child: NetImage(url: show.poster('w185'), decodeWidth: NetImage.decodeWidthFor(context, 84)),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(show.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                        if (meta.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(meta, style: TextStyle(fontSize: 13, color: VyseColors.textDim)),
                        ],
                        const SizedBox(height: 12),
                        Text.rich(
                          TextSpan(
                            children: already
                                ? [TextSpan(text: seasonTitle, style: bold), const TextSpan(text: ' is one season of it.')]
                                : [
                                    TextSpan(text: seasonTitle, style: bold),
                                    const TextSpan(text: ' is one season of '),
                                    TextSpan(text: show.title, style: bold),
                                    const TextSpan(text: '. Save the series to keep every season in one place.'),
                                  ],
                          ),
                          style: TextStyle(fontSize: 13.5, color: VyseColors.textDim, height: 1.45),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              if (phone)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final b in buttons.reversed) Padding(padding: const EdgeInsets.only(top: 8), child: b),
                  ],
                )
              else
                Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: buttons),
            ],
          ),
        ),
      ),
    );
  }
}
