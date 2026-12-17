import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/layout.dart';
import '../../core/theme.dart';
import '../../core/tv_theme.dart' show tvLook;
import '../../data/anime/anilist.dart';
import '../../widgets/media_rows.dart';
import '../../widgets/section_chrome.dart' show NetImage;
import '../details/details_page.dart' show openAnime, animeColor, airsIn;

class AnimeCard extends StatelessWidget {
  const AnimeCard({super.key, required this.anime, this.heroTag, this.named = false});
  final Anime anime;
  final String? heroTag; // only where it's unique on screen

  final bool named;

  @override
  Widget build(BuildContext context) {
    final a = anime;
    final tag = heroTag;
    final tint = animeColor(a) ?? VyseColors.surface;
    final tv = tvLook && named;
    final cover = Layout.isPhone(context) ? a.coverSmall : a.cover;
    final badge = a.nextEpisode != null && a.nextEpisodeAt != null
        ? 'EP ${a.nextEpisode} · ${airsIn(a.nextEpisodeAt!)}'
        : (a.format != 'TV' && a.format.isNotEmpty ? a.formatLabel.toUpperCase() : null);
    return OutlineCard(
      label: a.title,
      onTap: () => openAnime(context, a, heroTag: tag),
      // (on a TV the line under the card is all the text a card has, so the score is there too; no ★: the app's
      // font has none, and the taller symbol font Android draws it from overflows CardName's fixed height)
      below: named
          ? CardName(
              title: a.title,
              detail: [if (a.formatLabel.isNotEmpty) a.formatLabel, if (a.year != null) '${a.year}', if (tv && a.score != null) '${a.score}%'].join(' · '),
            )
          : null,
      builder: (hovered) => Stack(fit: StackFit.expand, children: [
        // The decode width is worked out outside the Hero so its flight back keeps this copy.
        LayoutBuilder(
          builder: (context, c) => _MaybeHero(
            tag: tag,
            child: cover == null
                ? Container(
                    color: tint.withValues(alpha: .35),
                    padding: const EdgeInsets.all(12),
                    alignment: Alignment.center,
                    child: Text(a.title,
                        textAlign: TextAlign.center,
                        maxLines: 5,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: VyseColors.textDim)),
                  )
                : CachedNetworkImage(
                    imageUrl: cover,
                    httpHeaders: NetImage.effectiveHeaders(cover),
                    fit: BoxFit.cover,
                    memCacheWidth: NetImage.note(cover, decodeWidth(context, coverWidth(c))),
                    fadeInDuration: const Duration(milliseconds: 300),
                    placeholder: (_, _) => ColoredBox(color: tint.withValues(alpha: .35)),
                    errorWidget: (_, _, _) => ColoredBox(color: tint.withValues(alpha: .35)),
                  ),
          ),
        ),
        if (!tv) AnimatedOpacity(
          opacity: hovered ? 1 : 0,
          duration: const Duration(milliseconds: 200),
          child: const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.center, colors: [Color(0xF0000000), Color(0x00000000)]),
            ),
          ),
        ),
        if (!tv) Positioned(
          left: 10,
          right: 10,
          bottom: 9,
          child: AnimatedOpacity(
            opacity: hovered ? 1 : 0,
            duration: const Duration(milliseconds: 200),
            child: AnimatedSlide(
              offset: Offset(0, hovered ? 0 : .3),
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                if (!named) ...[
                  Text(a.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, height: 1.2)),
                  const SizedBox(height: 3),
                ],
                Row(children: [
                  Expanded(
                    child: Text(
                      [a.formatLabel, if (a.year != null) '${a.year}', if (a.episodes != null && !a.isMovie) '${a.episodes} ep'].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10.5, color: VyseColors.textDim),
                    ),
                  ),
                  if (a.score != null) ...[
                    const Icon(Icons.star_rounded, size: 12, color: VyseColors.star),
                    const SizedBox(width: 2),
                    Text('${a.score}%', style: const TextStyle(fontSize: 10.5, color: VyseColors.star)),
                  ],
                ]),
              ]),
            ),
          ),
        ),
        if (badge != null)
          Positioned(
            top: 7,
            left: 7,
            right: 7,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: .65), borderRadius: BorderRadius.circular(4)),
                child: Text(badge, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: tv ? 12 : 8.5, fontWeight: FontWeight.w800, letterSpacing: .4)),
              ),
            ),
          ),
      ]),
    );
  }
}

class _MaybeHero extends StatelessWidget {
  const _MaybeHero({required this.tag, required this.child});
  final String? tag;
  final Widget child;

  @override
  Widget build(BuildContext context) => tag == null ? child : Hero(tag: tag!, child: child);
}
