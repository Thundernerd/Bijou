import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/format.dart';
import '../../core/layout.dart';
import '../../core/nav.dart';
import '../../core/theme.dart';
import '../../core/tv_theme.dart' show tvLook;
import '../../core/lean.dart';
import '../../data/catalog/tmdb.dart';
import '../../dpad/dpad_reveal.dart' show DpadReveal, DpadRevealBlock;
import '../../dpad/dpad_root.dart' show backBindings;
import '../../dpad/dpad_traversal.dart' show DpadRail, DpadStart;
import '../../widgets/common.dart';
import '../../widgets/hero_carousel.dart' show screenDecodeWidth;
import '../../widgets/media_rows.dart';
import '../../widgets/tv.dart' show TvButton, TvCard;
import '../../widgets/page_scrollbar.dart';
import '../../widgets/section_chrome.dart' show NetImage, pageRight;
import 'details_page.dart' show showFullText;

part 'person_header.dart';
part 'person_photos.dart';
part 'person_filmography.dart';

class PersonPage extends StatefulWidget {
  const PersonPage({super.key, required this.id, required this.name, this.profilePath, this.heroTag});
  final int id;
  final String name;
  final String? profilePath;
  final String? heroTag;

  @override
  State<PersonPage> createState() => _PersonPageState();
}

class _PersonPageState extends State<PersonPage> {
  final _scroll = ScrollController();
  late Future<PersonDetails> _details = HomeFeed.instance.person(widget.id);

  Person get _seed => Person(widget.id, widget.name, widget.profilePath, '', const [], 0);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _back() => Navigator.of(context).maybePop();

  @override
  Widget build(BuildContext context) {
    final phone = Layout.isPhone(context);
    final inset = Layout.inset(context);
    // (on a TV the page's own right margin, inside the overscan edge)
    final right = tvLook ? pageRight(context) : (phone ? 16.0 : 40.0);

    return Focus(
      autofocus: true,
      onKeyEvent: (_, e) {
        if (e is KeyDownEvent &&
            (e.logicalKey == LogicalKeyboardKey.escape || e.logicalKey == LogicalKeyboardKey.backspace)) {
          _back();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Listener(
        onPointerDown: (e) {
          if (e.buttons & kBackMouseButton != 0) _back();
        },
        child: ColoredBox(
          color: VyseColors.bg,
          child: FutureBuilder<PersonDetails>(
            future: _details,
            builder: (context, snap) {
              final d = snap.data;
              final person = d?.person ?? _seed;
              final backdrop = d?.knownFor.where((m) => m.backdropPath != null).firstOrNull;
              final header = Padding(
                padding: EdgeInsets.only(left: inset, right: right),
                child: _Header(person: person, details: d, heroTag: widget.heroTag, facts: !tvLook),
              );
              // (never on Back: one OK on landing left the page. On a TV a long biography's Read more
              // comes first, above, so the name stays in view.)
              final knownFor = d == null || d.knownFor.isEmpty
                  ? null
                  : DpadStart(
                      child: Shelf<Media>(
                        title: 'Known for',
                        load: () async => d.knownFor,
                        itemWidth: _posterW(context),
                        itemHeight: _posterW(context) * 1.5 + (tvLook ? TvCard.textHeight(context) : (PosterNames.on ? CardName.height : 0)),
                        itemBuilder: (_, m, _) => PosterCard(media: m, heroTag: 'person/${widget.id}/${m.key}', named: PosterNames.on),
                      ),
                    );

              return Stack(children: [
                Positioned.fill(child: _Backdrop(media: backdrop, scroll: _scroll)),
                PageScrollbar(
                  controller: _scroll,
                  child: ListView(
                    controller: _scroll,
                    padding: EdgeInsets.only(
                      top: Layout.topChrome(context) + (phone ? 10 : 22),
                      bottom: phone ? 100 + MediaQuery.paddingOf(context).bottom : 56,
                    ),
                    children: [
                      Padding(
                        padding: EdgeInsets.only(left: inset - 8),
                        child: Align(alignment: Alignment.centerLeft, child: _BackButton(onTap: _back)),
                      ),
                      SizedBox(height: phone ? 8 : 14),
                      // On a TV Known for sits right under the name, and the two are one reveal block:
                      // landing on Known for keeps the name on screen. The facts go below it.
                      if (tvLook && knownFor != null)
                        DpadRevealBlock(
                          overInner: true,
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [header, const SizedBox(height: 12), knownFor]),
                        )
                      else
                        header,
                      SizedBox(height: phone ? 28 : (tvLook && knownFor != null ? 8 : 40)),
                      if (snap.hasError)
                        Padding(
                          padding: EdgeInsets.only(left: inset),
                          child: Row(children: [
                            Text("Couldn't load this person.", style: TextStyle(color: VyseColors.textDim)),
                            TextButton(
                              onPressed: () => setState(() => _details = HomeFeed.instance.person(widget.id)),
                              child: const Text('Retry'),
                            ),
                          ]),
                        )
                      else if (d == null)
                        Padding(
                          padding: EdgeInsets.only(left: inset, right: right),
                          child: const _RowSkeleton(),
                        )
                      else ...[
                        if (!tvLook && knownFor != null) knownFor,
                        if (tvLook) ...[
                          Padding(padding: EdgeInsets.only(left: inset, right: right), child: _Facts(details: d)),
                          const SizedBox(height: 28),
                        ],
                        if (d.photos.length > 1)
                          Shelf<String>(
                            title: 'Photos',
                            load: () async => d.photos,
                            itemWidth: phone ? 100 : 128,
                            itemHeight: (phone ? 100 : 128) * 1.5,
                            itemBuilder: (_, url, i) => _PhotoTile(url: url, onTap: () => _openLightbox(context, d.photos, i)),
                          ),
                        if (d.credits.isNotEmpty)
                          Padding(
                            padding: EdgeInsets.only(left: inset, right: right),
                            child: DpadStart(start: d.knownFor.isEmpty, child: _Filmography(credits: d.credits)),
                          ),
                      ],
                    ],
                  ),
                ),
              ]);
            },
          ),
        ),
      ),
    );
  }

  double _posterW(BuildContext context) => switch (Layout.of(context)) {
        FormFactor.phone => 108.0,
        FormFactor.tablet => 128.0,
        FormFactor.desktop => (MediaQuery.sizeOf(context).width * .1).clamp(136.0, 180.0),
      };
}

class _BackButton extends StatelessWidget {
  const _BackButton({required this.onTap});
  final VoidCallback onTap;

  // On a TV the TV button the other details pages use, not a 13 px link.
  @override
  Widget build(BuildContext context) => tvLook ? TvButton.outlined(icon: Icons.chevron_left_rounded, label: 'Back', onTap: onTap) : _link(context);

  Widget _link(BuildContext context) => Pressable(
        onTap: onTap,
        tooltip: 'Back (Esc)',
        builder: (context, hovered, _) => AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.fromLTRB(6, 6, 12, 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            color: hovered ? VyseColors.ink.withValues(alpha: .1) : Colors.transparent,
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.chevron_left_rounded, size: 20, color: hovered ? VyseColors.text : VyseColors.textDim),
            Text('Back',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: hovered ? VyseColors.text : VyseColors.textDim)),
          ]),
        ),
      );
}
