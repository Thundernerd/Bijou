import 'package:flutter/material.dart';

import '../core/layout.dart';
import '../core/theme.dart';
import '../core/tv_theme.dart' show tvLook;
import 'back_link.dart';
import 'common.dart';
import 'section_chrome.dart' show pageRight;

/// The insets and gaps the browsing pages (Movies, TV Shows, Top Rated, Discover, Anime, My List) share, so their
/// headers and the rows under them start at the same place on every page.
abstract final class BrowseLayout {
  /// Left edge of the header, its controls and the grid under them.
  static double side(BuildContext context) => Layout.isPhone(context) ? 16 : Layout.inset(context);

  /// Right edge of the header's trailing buttons, the controls and the grid.
  static double right(BuildContext context) => pageRight(context);

  /// Top of the title (or of the back link above it).
  static double top(BuildContext context) => Layout.topChrome(context) + (Layout.isPhone(context) ? 12 : 24);

  /// Under the title, before the subtitle.
  static const titleGap = 8.0;

  /// Under the header, before the first row of controls (search box and buttons).
  static const headerGap = 20.0;

  /// Between rows of controls (search and buttons, then the tabs).
  static const rowGap = 12.0;

  /// Under the last row of controls, before the grid: 12, a 2 px reload bar, then 10, 24 in all.
  static const toolsGap = 12.0;
  static const reloadBar = 2.0;
  static const gridGap = 10.0;
  static const belowTools = toolsGap + reloadBar + gridGap;
}

/// A browsing page's title, the line under it and, at its right, the page's own buttons (sources, Can't decide?).
class BrowseHeader extends StatelessWidget {
  const BrowseHeader({super.key, required this.title, required this.subtitle, this.detail, this.logo, this.trailing});

  final String title;
  final String subtitle;

  /// After the subtitle, past a faint dot (a count of titles).
  final Widget? detail;

  /// Above the title (a studio's logo).
  final Widget? logo;

  /// At the right, level with the subtitle's baseline end.
  final Widget? trailing;

  static TextStyle titleStyle(BuildContext context) =>
      TextStyle(fontSize: Layout.isPhone(context) ? 28 : 32, fontWeight: FontWeight.w600, letterSpacing: -.5, height: 1.05);

  static TextStyle get subtitleStyle =>
      TextStyle(color: VyseColors.textDim, fontSize: 13, fontFeatures: const [FontFeature.tabularFigures()]);

  static TextStyle get detailStyle =>
      TextStyle(color: VyseColors.textFaint, fontSize: 13, fontFeatures: const [FontFeature.tabularFigures()]);

  @override
  Widget build(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    final text = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (canPop && !tvLook) ...[
        // (none on a TV: its remote's Back leaves the page, and the browsing pages' headers all look alike)
        Transform.translate(offset: const Offset(-8, 0), child: BackLink(onTap: () => Navigator.of(context).maybePop())),
        const SizedBox(height: 10),
      ],
      if (logo != null) ...[FadeSlideIn(offset: 10, child: logo!), const SizedBox(height: 14)],
      FadeSlideIn(offset: 10, child: Text(title, style: titleStyle(context))),
      const SizedBox(height: BrowseLayout.titleGap),
      FadeSlideIn(
        delay: const Duration(milliseconds: 60),
        offset: 8,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(child: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: subtitleStyle)),
          if (detail != null) ...[
            Text('  ·  ', style: detailStyle),
            DefaultTextStyle.merge(style: detailStyle, child: detail!),
          ],
        ]),
      ),
    ]);
    if (trailing == null) return text;
    return Row(crossAxisAlignment: CrossAxisAlignment.end, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
      Flexible(child: text),
      const SizedBox(width: 16),
      Flexible(child: trailing!),
    ]);
  }
}
