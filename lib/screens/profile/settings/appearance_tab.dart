

import '../../../data/sources/addons.dart';
import '../../home/home_look.dart';
import '../../../data/catalog/unreleased.dart';
import '../../../core/platform/device_performance.dart' show DevicePerformance;
import '../../../core/platform/platform_detector.dart' show PlatformDetector;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';

import '../../../core/accent.dart';
import '../../../core/compat.dart' show reorderTo;
import '../../../core/layout.dart';
import '../../../core/nav_sections.dart';
import '../../../core/platform/smooth_motion.dart';
import '../../../core/theme.dart';
import '../../../core/lean.dart';
import '../../../core/tv_theme.dart';
import '../../../data/app_settings.dart';
import '../../../widgets/common.dart';
import 'settings_kit.dart';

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
              ValueListenableBuilder<String>(
                valueListenable: AppSettings.themeStyle,
                builder: (context, style, _) => SettingsRow(
                  title: 'Style',
                  subtitle: style == 'solid'
                      ? "Solid: the whole app in your theme's colours, no glow"
                      : 'Bijou: deep navy, your theme in the accents and glowing behind the pages',
                  below: SettingsSegmented<String>(
                    setting: AppSettings.themeStyle,
                    options: const ['glow', 'solid'],
                    label: (s) => s == 'solid' ? 'Solid' : 'Bijou',
                  ),
                ),
              ),
              // light or dark (a TV is always dark)
              if (!PlatformDetector.isTV())
                SettingsRow(
                  title: 'Light or dark',
                  subtitle: 'Dark by default. System follows your device',
                  below: SettingsSegmented<String>(
                    setting: AppSettings.themeMode,
                    options: const ['dark', 'light', 'system'],
                    label: (m) => switch (m) {
                      'light' => 'Light',
                      'system' => 'System',
                      _ => 'Dark',
                    },
                  ),
                ),
              const _ScaleRow(),
              if (SmoothMotion.offered)
                SettingsRow(
                  title: 'Smooth motion',
                  subtitle: "Draws Bijou at your screen's fastest refresh rate (90 or 120 Hz) when it has one. Uses a little more battery",
                  trailing: SettingsToggle(AppSettings.smoothMotion),
                ),
            ]),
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
                            child: _ThemeCard(theme: t, selected: t.id == id, onTap: () => AppSettings.themeId.set(t.id)),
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
      SettingsPart('Title pages', 'What a film or show page shows', Icons.movie_outlined, (context) => const _TitlePagesSection()),
      SettingsPart('Player', 'What shows over the video', Icons.smart_display_outlined, (context) => SettingsSection(
        title: 'Player',
        children: [
          SettingsRow(
            title: 'Content warning',
            subtitle: "For a few seconds when a film or an episode starts: its age rating and what's in it "
                '(violence, language, nudity, drugs), top left',
            trailing: SettingsToggle(AppSettings.contentWarning),
          ),
          if (_handheld) const _SidewaysRow(),
        ],
      )),
      if (PlatformDetector.isTV())
        SettingsPart('Interface', 'Animations, frame timing and the renderer on this TV', Icons.tv_rounded, (context) => SettingsSection(
          title: 'Interface',
          children: [const _LeanRow(), const _FrameTimingRow(), if (defaultTargetPlatform == TargetPlatform.android) const _RendererRow()],
        )),
      SettingsPart('Navigation', 'The tabs in the navigation bar and their order', Icons.view_sidebar_outlined, (context) => const _Navigation()),
    ],
  );
}

/// Settings > Appearance > Home: where titles that are not out yet show (data/catalog/unreleased.dart).
class _UnreleasedSection extends StatelessWidget {
  const _UnreleasedSection();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: AppSettings.unreleased,
    builder: (context, _, _) {
      final mode = Unreleased.mode;
      return SettingsSection(
        title: 'Not out yet',
        children: [
          SettingsRow(
            title: 'Unreleased titles',
            subtitle: mode.blurb,
            below: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SettingsChoice<UnreleasedMode>(
                value: mode,
                options: UnreleasedMode.values,
                label: (m) => m.label,
                onChanged: (m) => AppSettings.unreleased.set(m.name),
              ),
            ),
          ),
        ],
      );
    },
  );
}

/// Settings > Appearance > Title pages.
class _TitlePagesSection extends StatelessWidget {
  const _TitlePagesSection();

  @override
  Widget build(BuildContext context) => SettingsSection(
    title: 'Title pages',
    children: [
      SettingsRow(
        title: 'Complete franchise',
        subtitle: "A film's page lists every film of its series, numbered in release order, in a Franchise tab",
        trailing: SettingsToggle(AppSettings.franchise),
      ),
      SettingsRow(
        title: 'Prefer "Seasons" order',
        subtitle: "Splits a show's episodes by its Seasons group on TMDB when it has one. Off: TMDB's default. Any show can be set by itself, over its episode list",
        trailing: SettingsToggle(AppSettings.preferSeasonGroups),
      ),
    ],
  );
}

/// Settings > Appearance: how Home lays out its rows (screens/home/home_look.dart). Home follows
/// at once.
class _HomeLookSection extends StatelessWidget {
  const _HomeLookSection();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: HomeLook.changes,
    builder: (context, _) {
      final cards = HomeLook.cards;
      return SettingsSection(
        title: 'Home',
        subtitle: 'How Home lays out its rows of films and shows.',
        children: [
          SettingsRow(
            title: 'Cards',
            subtitle: cards.blurb,
            below: SingleChildScrollView(
              scrollDirection: Axis.horizontal, // four options don't fit a phone's width
              child: SettingsChoice<HomeCards>(
                value: cards,
                options: HomeCards.values,
                label: (c) => c.label,
                onChanged: (c) => AppSettings.homeCards.set(c.name),
              ),
            ),
          ),
          SettingsRow(
            title: 'Card size',
            subtitle: 'Larger reads better from across the room; smaller fits more on the screen',
            below: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SettingsChoice<HomeCardSize>(
                value: HomeLook.size,
                options: HomeCardSize.values,
                label: (s) => s.label,
                onChanged: (s) => AppSettings.homeCardSize.set(s.name),
              ),
            ),
          ),
          SettingsRow(
            title: 'Hero carousel',
            subtitle: 'The big slideshow of featured titles at the top. Off: Home is only rows',
            trailing: SettingsToggle(AppSettings.homeHero),
          ),
          SettingsRow(
            title: 'Genre and collection cards',
            subtitle: "Explore genres, and each addon's More from cards. Off: they're still in Discover",
            trailing: SettingsToggle(AppSettings.homeCategories),
          ),
          // (each shows once there is something of its kind with rows on Home)
          if (Addons.list.value.any((a) => !a.builtIn && !a.plugins && a.catalogs.isNotEmpty))
            SettingsRow(
              title: 'Addon rows',
              subtitle: "Your Stremio addons' catalogs as rows on Home. Off: Home leaves them out; they're still in Discover",
              trailing: SettingsToggle(AppSettings.homeAddonRows),
            ),
          if (Addons.list.value.any((a) => a.plugins && a.catalogs.isNotEmpty))
            SettingsRow(
              title: 'Plugin rows',
              subtitle: "Your plugin repositories' catalogs as rows on Home. Off: Home leaves them out; they're still in Discover",
              trailing: SettingsToggle(AppSettings.homePluginRows),
            ),
          SettingsRow(
            title: 'On backdrop cards',
            subtitle: "The title's logo art, or its name in plain letters",
            trailing: SettingsChoice<bool>(
              value: HomeLook.logos,
              options: const [true, false],
              label: (v) => v ? 'Logo' : 'Name',
              onChanged: AppSettings.homeLogos.set,
            ),
          ),
          SettingsRow(
            title: 'Names under posters',
            subtitle: "The title and its year under every poster: Home, Discover, Movies, TV Shows, Anime, My List and a title's rows. On a TV they're always there",
            trailing: SettingsToggle(AppSettings.homeNames),
          ),
        ],
      );
    },
  );
}

/// A phone or tablet (not a TV, not a computer): where the screen can be turned.
bool get _handheld => (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS) && !PlatformDetector.isTV();

/// Settings → Appearance, on a phone or tablet: the player opens sideways, or goes the way the
/// device is held.
class _SidewaysRow extends StatelessWidget {
  const _SidewaysRow();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: AppSettings.playSideways,
    builder: (context, on, _) => SettingsRow(
      title: 'Play videos sideways',
      subtitle: 'The player turns the screen sideways by itself. Off: it follows how you hold your phone',
      trailing: SettingsSwitch(value: on, onChanged: AppSettings.playSideways.set),
    ),
  );
}

/// Settings → Appearance, on a TV: the lean way of drawing (core/lean.dart), on or off.
class _LeanRow extends StatelessWidget {
  const _LeanRow();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: Lean.changes,
    builder: (context, on, _) => SettingsRow(
      title: 'Lighter interface',
      subtitle: 'Fewer animations and effects, so Bijou stays quick on this TV. Switch it off for the full look if your TV keeps up',
      trailing: SettingsSwitch(value: on, onChanged: Lean.choose),
    ),
  );
}

/// Settings → Appearance, on a TV: Flutter's frame graphs and a line of what the app runs with,
/// over every page (core/frame_timing.dart), for a tester to photograph.
class _FrameTimingRow extends StatelessWidget {
  const _FrameTimingRow();

  @override
  Widget build(BuildContext context) => SettingsRow(
    title: 'Show frame timing',
    subtitle: 'Graphs of how long each frame takes to draw, over every page, with the renderer, the picture memory in use and the screen size. For testing: a photo of it shows how this TV copes',
    trailing: SettingsToggle(AppSettings.frameTiming),
  );
}

/// Settings → Appearance, on an Android TV: what draws VyseTV, Skia or Impeller, picked here or
/// by the app for this TV (RendererChoice in FlutterRendererPolicy.kt). It applies at the next
/// start; a pick the TV can't start with is dropped by itself after two tries.
class _RendererRow extends StatelessWidget {
  const _RendererRow();

  static String _label(String v) => switch (v) {
    'skia' => 'Skia',
    'impeller' => 'Impeller',
    _ => 'Automatic',
  };

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: AppSettings.renderer,
    builder: (context, chosen, _) {
      final auto = DevicePerformance.rendererAutomatic, now = DevicePerformance.renderer;
      return SettingsRow(
        title: 'Renderer',
        subtitle: 'What draws Bijou. One can be quicker than the other on a given TV: compare them with the frame timing. '
            'Automatic picks for this TV${auto == null ? '' : ' ($auto here)'}. A change applies the next time Bijou starts'
            '${now == null ? '' : '; $now draws it now'}',
        below: SettingsChoice<String>(
          value: const ['skia', 'impeller'].contains(chosen) ? chosen : '',
          options: const ['', 'skia', 'impeller'],
          label: _label,
          onChanged: AppSettings.renderer.set,
        ),
      );
    },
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
          if (!PlatformDetector.isTV())
            SettingsRow(
              title: 'Phone navbar',
              subtitle: more ? 'The first sections, and the rest behind More' : 'Every section, in a bar you slide sideways',
              below: SettingsSegmented<String>(
                setting: AppSettings.phoneNav,
                options: const ['slide', 'more'],
                label: (v) => v == 'more' ? 'More button' : 'Sliding',
              ),
            ),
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

/// Settings > Appearance > Interface size: the whole interface bigger or smaller, like a zoom
/// (on this device only).
class _ScaleRow extends StatelessWidget {
  const _ScaleRow();

  static const _sizes = [75, 85, 100, 115, 130, 150];

  @override
  Widget build(BuildContext context) => SettingsRow(
    title: 'Interface size',
    subtitle: 'Everything bigger or smaller, on this device. Smaller fits more on the screen; bigger reads better from across the room',
    below: SingleChildScrollView(
      scrollDirection: Axis.horizontal, // six options don't fit a phone's width
      child: SettingsSegmented<int>(
        setting: AppSettings.uiScale,
        options: _sizes,
        label: (s) => '$s%',
      ),
    ),
  );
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
