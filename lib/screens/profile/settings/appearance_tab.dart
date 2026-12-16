

import '../../../data/sources/addons.dart';
import '../../../core/platform/platform_detector.dart' show PlatformDetector;

import 'package:flutter/material.dart';

import '../../../core/accent.dart';
import '../../../core/compat.dart' show reorderTo;
import '../../../core/layout.dart';
import '../../../core/nav_sections.dart';
import '../../../core/theme.dart';
import '../../../core/tv_theme.dart';
import '../../../data/app_settings.dart';
import '../../../widgets/common.dart';
import '../../../data/settings_catalogue.dart';
import 'catalogue_rows.dart';
import 'settings_kit.dart';

typedef _C = SettingsCatalogue;

class AppearanceTab extends StatelessWidget {
  const AppearanceTab({super.key, this.open});
  final ({String? part, int n})? open;

  @override
  Widget build(BuildContext context) => SettingsParts(
    tab: 'Appearance',
    open: open,
    parts: [
      SettingsPart('Look', 'Style, light or dark, interface size and the theme', Icons.palette_outlined, (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
            SettingsSection(title: 'Look', children: [
              // VyseTV's own (navy, the theme glowing behind) or Solid (the theme colours everything)
              CatalogueRow(_C.themeStyle),
              // light or dark (a TV is always dark)
              if (_C.themeMode.available) CatalogueRow(_C.themeMode),
              CatalogueRow(_C.uiScale, scroll: true), // six options don't fit a phone's width
              if (_C.smoothMotion.available) CatalogueRow(_C.smoothMotion),
            ]),
            // the catalogue's Look (SettingsCatalogue.themeId), drawn as cards
            Padding(
              padding: const EdgeInsets.only(bottom: 34),
              child: ValueListenableBuilder(
                valueListenable: AppSettings.themeId,
                builder: (context, id, _) => LayoutBuilder(
                  builder: (context, c) {
                    const gap = 14.0;
                    final cols = c.maxWidth > 760 ? 3 : (c.maxWidth > 460 ? 2 : 1);
                    final w = (c.maxWidth - gap * (cols - 1)) / cols;
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        for (final t in appThemes)
                          SizedBox(
                            width: w,
                            child: _ThemeCard(theme: t, selected: t.id == id, onTap: () => _C.themeId.write(t.id)),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
        ],
      )),
      SettingsPart('Home', 'Cards, rows, the hero, and titles not out yet', Icons.home_outlined, (context) => const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [_HomeLookSection(), _UnreleasedSection()],
      )),
      SettingsPart('Title pages', 'What a film or show page shows', Icons.movie_outlined, (context) => SettingsSection(
        title: 'Title pages',
        children: [CatalogueRow(_C.franchise), CatalogueRow(_C.preferSeasonGroups)],
      )),
      SettingsPart('Player', 'What shows over the video', Icons.smart_display_outlined, (context) => SettingsSection(
        title: 'Player',
        children: [
          CatalogueRow(_C.contentWarning),
          if (_C.playSideways.available) CatalogueRow(_C.playSideways),
        ],
      )),
      if (PlatformDetector.isTV())
        SettingsPart('Interface', 'Animations, frame timing and the renderer on this TV', Icons.tv_rounded, (context) => SettingsSection(
          title: 'Interface',
          children: [CatalogueRow(_C.lean), CatalogueRow(_C.frameTiming), if (_C.renderer.available) CatalogueRow(_C.renderer)],
        )),
      SettingsPart('Navigation', 'The tabs in the navigation bar and their order', Icons.view_sidebar_outlined, (context) => const _Navigation()),
    ],
  );
}

/// Settings > Appearance > Home: where titles that are not out yet show (data/catalog/unreleased.dart).
class _UnreleasedSection extends StatelessWidget {
  const _UnreleasedSection();

  @override
  Widget build(BuildContext context) => SettingsSection(title: 'Not out yet', children: [CatalogueRow(_C.unreleased, scroll: true)]);
}

/// Settings > Appearance: how Home lays out its rows (screens/home/home_look.dart). Home follows
/// at once.
class _HomeLookSection extends StatelessWidget {
  const _HomeLookSection();

  @override
  Widget build(BuildContext context) => SettingsSection(
    title: 'Home',
    subtitle: 'How Home lays out its rows of films and shows.',
    children: [
      CatalogueRow(_C.homeCards, scroll: true), // four options don't fit a phone's width
      CatalogueRow(_C.homeCardSize, scroll: true),
      CatalogueRow(_C.homeHero),
      CatalogueRow(_C.homeCategories),
      // (each shows once there is something of its kind with rows on Home)
      if (Addons.list.value.any((a) => a.catalogs.isNotEmpty && a.source.homeRows == AppSettings.homeAddonRows)) CatalogueRow(_C.homeAddonRows),
      if (Addons.list.value.any((a) => a.catalogs.isNotEmpty && a.source.homeRows == AppSettings.homePluginRows)) CatalogueRow(_C.homePluginRows),
      CatalogueRow(_C.homeLogos, inline: true),
      CatalogueRow(_C.homeNames),
    ],
  );
}

/// Settings → Appearance: the navbar's sections in your order, each with a switch. Drag a row by
/// its handle or use the arrows; the rail and the phone's bar follow at once (the shell listens
/// to [NavLayout.changes]). Profile and settings aren't in the list: they can't be hidden.
class _Navigation extends StatelessWidget {
  const _Navigation();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([NavLayout.changes, AppSettings.phoneNav]),
    builder: (context, _) {
      final list = NavLayout.all;
      final more = AppSettings.phoneNav.value == 'more';
      final shown = NavLayout.visible;
      final accent = accentOf(context);
      void move(int from, int to) {
        final next = [...list];
        next.insert(to, next.removeAt(from));
        NavLayout.setOrder(next);
      }

      return SettingsSection(
        title: 'Navigation',
        subtitle: 'The sections in the navbar, in order: top to bottom on the rail; on a phone, ${more ? 'the first three in the bar and the rest under More' : 'left to right in a bar that slides'}. '
            'Drag a row or use the arrows to move it; switch one off to hide it. '
            'Bijou opens on the first one showing, and Back returns to it. Profile and settings are always there.',
        children: [
          // a phone's bar: every section sliding sideways, or the first few and More
          if (_C.phoneNav.available) CatalogueRow(_C.phoneNav),
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: list.length,
            // ignore: deprecated_member_use
            onReorder: reorderTo(move),
            proxyDecorator: (child, _, _) => Material(
              color: Colors.transparent,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: VyseColors.surfaceHi,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: accent.withValues(alpha: .35)),
                  boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 18, offset: Offset(0, 6))],
                ),
                child: child,
              ),
            ),
            itemBuilder: (context, i) {
              final on = shown.contains(list[i]);
              return _NavRow(
                key: ValueKey(list[i].id),
                item: list[i],
                index: i,
                count: list.length,
                on: on,
                first: list[i] == shown.first,
                // the last one showing stays: an empty navbar leads nowhere
                locked: on && shown.length == 1,
                onMove: (d) => move(i, i + d),
              );
            },
          ),
          SettingsRow(
            title: 'Default order',
            subtitle: 'Home first and every section showing',
            trailing: SettingsSmallButton(label: 'Reset', icon: Icons.restart_alt_rounded, onTap: NavLayout.reset),
          ),
        ],
      );
    },
  );
}

class _NavRow extends StatelessWidget {
  const _NavRow({
    super.key,
    required this.item,
    required this.index,
    required this.count,
    required this.on,
    required this.first,
    required this.locked,
    required this.onMove,
  });
  final NavItem item;
  final int index;
  final int count;
  final bool on;

  /// The first one showing: where the app opens and where Back ends up.
  final bool first;

  /// The only one showing: its switch stays on.
  final bool locked;
  final ValueChanged<int> onMove;

  @override
  Widget build(BuildContext context) {
    final accent = accentOf(context);
    final phone = Layout.isPhone(context);
    final handle = ReorderableDragStartListener(
      index: index,
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: Padding(
          padding: EdgeInsets.only(right: 10),
          child: Icon(Icons.drag_indicator_rounded, size: 20, color: VyseColors.textFaint),
        ),
      ),
    );
    final tint = on ? accent : VyseColors.textFaint;
    final badge = AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(9),
        color: on ? accent.withValues(alpha: .16) : VyseColors.ink.withValues(alpha: .06),
      ),
      child: item.glyph != null
          ? Text(item.glyph!, style: TextStyle(fontSize: 16, height: 1, fontWeight: FontWeight.w700, color: tint))
          : Icon(on ? item.activeIcon : item.icon, size: 18, color: tint),
    );
    final info = Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(item.label, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: on ? VyseColors.text : VyseColors.textDim)),
        if (first) const SettingsKind('Opens first', Icons.flag_rounded),
        if (!on) const SettingsKind('Hidden', Icons.visibility_off_outlined),
      ],
    );
    final controls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SettingsIconAction(icon: Icons.arrow_upward_rounded, tooltip: 'Move up', onTap: index == 0 ? null : () => onMove(-1)),
        SettingsIconAction(icon: Icons.arrow_downward_rounded, tooltip: 'Move down', onTap: index == count - 1 ? null : () => onMove(1)),
        const SizedBox(width: 8),
        Tooltip(
          message: locked ? 'At least one section stays on' : (on ? 'Hide this section' : 'Show this section'),
          child: SettingsSwitch(value: on, onChanged: (v) => NavLayout.setOn(item, v)),
        ),
      ],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (index > 0) Divider(height: 1, thickness: 1, color: VyseColors.stroke),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: phone
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [handle, badge, const SizedBox(width: 14), Expanded(child: info)]),
                    const SizedBox(height: 6),
                    Align(alignment: Alignment.centerRight, child: controls),
                  ],
                )
              : Row(children: [handle, badge, const SizedBox(width: 16), Expanded(child: info), const SizedBox(width: 16), controls]),
        ),
      ],
    );
  }
}

class _ThemeCard extends StatelessWidget {
  const _ThemeCard({required this.theme, required this.selected, required this.onTap});
  final AppTheme theme;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    builder: (context, hovered, _) => AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: settingsCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: selected ? (theme.id == 'vyse' && AppSettings.solidStyle ? Theme.of(context).colorScheme.primary : theme.swatch) : VyseColors.ink.withValues(alpha: hovered ? .2 : .06),
          width: selected ? 1.5 : 1,
        ),
        // (the TV look: nothing blurred to draw at rest)
        boxShadow: selected && !tvLook ? [BoxShadow(color: theme.swatch.withValues(alpha: .25), blurRadius: 24, spreadRadius: -6)] : null,
      ),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: SweepGradient(colors: [theme.swatch, theme.swatch.withValues(alpha: .35), VyseColors.bg, theme.swatch]),
              border: Border.all(color: VyseColors.ink.withValues(alpha: .15)),
            ),
            child: selected ? Icon(Icons.check_rounded, size: 20, color: theme.swatch.computeLuminance() > .5 ? Colors.black : Colors.white) : null,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(theme.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                const SizedBox(height: 3),
                Text(
                  theme.about,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: VyseColors.textDim),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
