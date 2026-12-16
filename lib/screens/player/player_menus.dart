import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/lean.dart';
import '../../dpad/dpad_traversal.dart';
import '../../dpad/dpad_reveal.dart';
import '../../dpad/input_mode_tracker.dart';
import '../../widgets/common.dart';
import 'tv_menus.dart';
import 'menu_kit.dart';

export 'menu_kit.dart';
export 'subtitles_pane.dart';

enum MenuTab {
  sources('Sources'),
  quality('Quality'),
  audio('Audio'),
  subtitles('Subtitles'),
  speed('Speed'),
  more('More'),

  info('Stream info');

  const MenuTab(this.label);
  final String label;
}

@immutable
class PanelFit {
  const PanelFit({required this.right, required this.bottom, required this.maxBody, required this.narrow, this.left, this.width, this.tv = false});

  final bool tv;
  final double? left;
  final double right;
  final double? width;
  final double bottom;
  final double maxBody;
  final bool narrow; // no room for two columns

  static const _tabs = 60.0;
  static const _shortTabs = 48.0;

  factory PanelFit.of(Size box, {required double side, required double top, required double dockH, required EdgeInsets safe}) {
    final w = box.width, h = box.height;
    if (h < 520) {
      final bottom = 8 + safe.bottom;
      final room = w - safe.horizontal - 20;
      return PanelFit(
        right: 10 + safe.right,
        width: math.min(room, (w * .52).clamp(340.0, 480.0)),
        bottom: bottom,
        maxBody: math.max(110, h - top - bottom - 8 - _shortTabs),
        narrow: true,
      );
    }
    if (w < 640) {
      return PanelFit(
        left: 10 + safe.left,
        right: 10 + safe.right,
        bottom: dockH + 6,
        maxBody: (h - dockH - top - 96 - _tabs).clamp(180.0, 480.0),
        narrow: true,
      );
    }
    final width = math.min(w - side * 2, w >= 1400 ? 640.0 : 580.0);
    return PanelFit(
      right: side,
      width: width,
      bottom: dockH + 6,
      maxBody: (h - dockH - top - 84 - _tabs).clamp(170.0, 460.0),
      narrow: width < 520,
    );
  }
}

class PlayerPanel extends StatefulWidget {
  const PlayerPanel({
    super.key,
    required this.open,
    required this.tab,
    required this.onTab,
    required this.side,
    required this.top,
    required this.dockH,
    required this.body,
    this.bodyOf,
    this.value,
  });
  final bool open;
  final MenuTab tab;
  final ValueChanged<MenuTab> onTab;
  final double side;
  final double top;
  final double dockH;
  final Widget Function(PanelFit fit) body;

  final Widget Function(MenuTab tab, PanelFit fit)? bodyOf;

  final String Function(MenuTab tab)? value;

  @override
  State<PlayerPanel> createState() => _PlayerPanelState();
}

class _PlayerPanelState extends State<PlayerPanel> with SingleTickerProviderStateMixin {
  late final _t = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
    reverseDuration: const Duration(milliseconds: 170),
    value: widget.open ? 1 : 0,
  );
  late final _v = CurvedAnimation(parent: _t, curve: MenuInk.ease, reverseCurve: Curves.easeInCubic);

  @override
  void didUpdateWidget(PlayerPanel old) {
    super.didUpdateWidget(old);
    if (old.open != widget.open) widget.open ? _t.forward() : _t.reverse();
    // Another menu while one is open: focus goes to its start once built (the row that was pressed is gone either way).
    // Back in More the ring goes to More's tab, since the list being left is still sliding out.
    if (widget.open && old.open && old.tab != widget.tab && (tvMenus || widget.tab == MenuTab.info || old.tab == MenuTab.info)) {
      _focusStartSoon(onTab: !tvMenus && old.tab == MenuTab.info);
    }
  }

  void _focusStartSoon({bool onTab = false}) {
    final scope = FocusScope.of(context, createDependency: false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || InputModeTracker.currentMode != InputMode.keyboard) return;
      final start = Dpad.firstStop(scope, where: onTab ? (n) => DpadReveal.startsPageElse[n] ?? false : null);
      if (start != null) Dpad.giveFocus(start);
    });
  }

  @override
  void dispose() {
    _v.dispose();
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => tvMenus ? _tv() : LayoutBuilder(
    builder: (context, box) {
      final fit = PanelFit.of(box.biggest, side: widget.side, top: widget.top, dockH: widget.dockH, safe: MediaQuery.paddingOf(context));
      final tight = tightMenus(context);
      final short = shortMenus(context);
      final content = !widget.open && _t.isDismissed
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(short ? 8 : 10, short ? 8 : 10, short ? 8 : 10, short ? 0 : 2),
                  child: MenuSegments<MenuTab>(
                    value: widget.tab == MenuTab.info ? MenuTab.more : widget.tab,
                    height: short ? 34 : (tight ? 36 : 40),
                    fontSize: tight ? 12 : 13,
                    options: [
                      for (final t in MenuTab.values)
                        if (t != MenuTab.info) (t, t.label),
                    ],
                    onChanged: widget.onTab,
                    start: true,
                  ),
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 340),
                  curve: MenuInk.ease,
                  alignment: Alignment.topCenter,
                  child: MenuSlide(
                    index: widget.tab.index,
                    child: ConstrainedBox(constraints: BoxConstraints(maxHeight: fit.maxBody), child: widget.body(fit)),
                  ),
                ),
              ],
            );
      return AnimatedBuilder(
        animation: _v,
        child: content,
        builder: (context, child) {
          if (child == null || _t.isDismissed) return const SizedBox.shrink();
          final v = _v.value.clamp(0.0, 1.0);
          final r = BorderRadius.circular(22);
          // The video is a native surface behind Flutter that a BackdropFilter can't see, so the pane is always solid.
          final Widget pane = DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: r,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  const Color(0xFF1B1D2A).withValues(alpha: .98 * v),
                  const Color(0xFF0B0C13).withValues(alpha: .98 * v),
                ],
              ),
              border: Border.all(color: Colors.white.withValues(alpha: .12 * v)),
            ),
            child: Opacity(opacity: const Interval(.1, 1).transform(v), child: child),
          );
          return Stack(
            children: [
              Positioned(
                left: fit.left,
                right: fit.right,
                width: fit.width,
                bottom: fit.bottom,
                child: IgnorePointer(
                  ignoring: !widget.open,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {}, // keep taps inside the panel from closing it
                    child: Transform.translate(
                      offset: Offset(0, 16 * (1 - v)),
                      child: Transform.scale(
                        scale: .965 + .035 * v,
                        alignment: Alignment.bottomRight,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: r,
                            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .5 * v), blurRadius: 46, offset: const Offset(0, 18))],
                          ),
                          child: ClipRRect(borderRadius: r, child: pane),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      );
    },
  );

  String _valueOf(MenuTab t) => widget.value?.call(t).trim() ?? '';

  static const _settings = [MenuTab.quality, MenuTab.speed, MenuTab.more];

  Widget _pane(MenuTab t, PanelFit fit) => widget.bodyOf?.call(t, fit) ?? (t == widget.tab ? widget.body(fit) : const SizedBox.shrink());

  Widget _tv() => AnimatedBuilder(
    animation: _v,
    builder: (context, _) {
      if (!widget.open && _t.isDismissed) return const SizedBox.shrink();
      const fit = PanelFit(right: 0, bottom: 0, maxBody: double.infinity, narrow: false, tv: true);
      final tab = widget.tab;
      final settings = _settings.contains(tab);
      // The same widgets for the whole fade: a row rebuilt as it finished would be a new row, and lose the ring.
      return IgnorePointer(
        ignoring: !widget.open,
        child: Opacity(
          // A fade is a screen-sized offscreen buffer while it lasts; lean TVs get the menu at once (core/lean.dart).
          opacity: Lean.on ? 1 : _v.value.clamp(0.0, 1.0),
          child: TvMenuScreen(
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.1)),
              child: settings
                  ? TvMenuFrame(
                      title: 'Settings',
                      child: TvRails([for (final t in _settings) TvMenuScope(start: t == tab, child: _pane(t, fit))]),
                    )
                  : TvMenuFrame(title: tab.label, detail: _valueOf(tab), child: TvMenuScope(child: _pane(tab, fit))),
            ),
          ),
        ),
      );
    },
  );
}

class MenuSource {
  const MenuSource({required this.name, this.note, this.quality, this.current = false, this.onTap});
  final String name;
  final String? note;
  final String? quality;
  final bool current;
  final VoidCallback? onTap;
}

class SourcesPane extends StatelessWidget {
  const SourcesPane({super.key, required this.sources, this.now, this.onMore, this.onReportBad});
  final List<MenuSource> sources;
  final Widget? now;
  final VoidCallback? onMore;
  final VoidCallback? onReportBad;

  @override
  Widget build(BuildContext context) {
    var i = 0;
    final tv = TvMenuScope.isIn(context);
    return _column(
      tv: tv,
      children: [
        if (now != null) Rise(index: i++, child: now!),
        for (final s in sources)
          Rise(
            index: i++,
            child: MenuRow(
              title: s.name,
              detail: s.note,
              value: s.quality,
              selected: s.current,
              live: true,
              onTap: s.onTap,
            ),
          ),
        if (onReportBad != null)
          Rise(
            index: i++,
            child: MenuRow(
              title: 'Wrong title / bad file',
              detail: 'Flag this source and switch to the next one',
              onTap: onReportBad!,
            ),
          ),
        if (onMore != null)
          Rise(
            index: i++,
            child: MenuOnward(title: 'Choose another source', detail: 'Your addons’ list, over the video', onTap: onMore!),
          ),
      ],
    );
  }

  static Widget _column({required bool tv, required List<Widget> children}) =>
      tv ? TvRail(title: 'Servers', width: 470, children: children) : MenuScroll(children: children);
}

class MenuNow extends StatelessWidget {
  const MenuNow({super.key, required this.title, required this.leading, this.badges});
  final String title;
  final Widget leading;
  final Widget? badges;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(13, 8, 13, 10),
    child: Row(
      children: [
        leading,
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: -.1, color: MenuInk.title)),
              if (badges != null) Padding(padding: const EdgeInsets.only(top: 5), child: badges),
            ],
          ),
        ),
        const SizedBox(width: 10),
        const LiveBars(),
      ],
    ),
  );
}

class MenuQuality {
  const MenuQuality({required this.label, this.detail, this.selected = false, this.onTap});
  final String label;
  final String? detail;
  final bool selected;
  final VoidCallback? onTap;
}

class QualityPane extends StatelessWidget {
  const QualityPane({super.key, required this.items, this.auto, this.only});
  final List<MenuQuality> items;
  final MenuQuality? auto;
  final MenuQuality? only;

  @override
  Widget build(BuildContext context) {
    var i = 0;
    if (TvMenuScope.isIn(context)) {
      return TvRail(
        title: 'Quality',
        width: 240,
        children: [
          if (only != null) MenuRow(title: only!.label, detail: only!.detail, selected: true, entry: true, onTap: () {}),
          if (auto != null) MenuRow(title: auto!.label, detail: auto!.detail, selected: auto!.selected, entry: auto!.selected, onTap: auto!.onTap),
          for (final q in items) MenuRow(title: q.label, detail: q.detail, selected: q.selected, entry: q.selected, onTap: q.onTap),
        ],
      );
    }
    return MenuScroll(
      children: [
        if (only != null) Rise(index: i++, child: MenuRow(title: only!.label, detail: only!.detail, selected: true, onTap: () {})),
        if (auto != null) Rise(index: i++, child: MenuRow(title: auto!.label, detail: auto!.detail, selected: auto!.selected, onTap: auto!.onTap)),
        for (final q in items)
          Rise(
            index: i++,
            child: MenuRow(title: q.label, value: q.detail, selected: q.selected, onTap: q.onTap),
          ),
      ],
    );
  }
}

class MenuAudio {
  const MenuAudio({required this.title, this.detail, this.current = false, this.onTap});
  final String title;
  final String? detail;
  final bool current;
  final VoidCallback? onTap;
}

class AudioPane extends StatelessWidget {
  const AudioPane({
    super.key,
    required this.tracks,
    this.sound = const [],
  });
  final List<MenuAudio> tracks;
  final List<Widget> sound;

  @override
  Widget build(BuildContext context) {
    var i = 0;
    if (TvMenuScope.isIn(context)) {
      return TvRails([
        TvRail(
          title: 'Tracks',
          width: 400,
          count: tracks.length > 1 ? tracks.length : null,
          children: [
            if (tracks.isEmpty) const TvNote('Loading…', busy: true),
            for (final t in tracks) MenuRow(title: t.title, detail: t.detail, selected: t.current, entry: t.current, live: true, onTap: t.onTap),
          ],
        ),
        if (sound.isNotEmpty) TvRail(title: 'Sound', width: 430, children: sound),
      ]);
    }
    return MenuScroll(
      children: [
        if (tracks.isEmpty) Rise(index: i++, child: const MenuRow(title: 'Loading…')),
        for (final t in tracks)
          Rise(
            index: i++,
            child: MenuRow(title: t.title, detail: t.detail, selected: t.current, live: true, onTap: t.onTap),
          ),
        if (sound.isNotEmpty) ...[
          const MenuCaption('SOUND'),
          for (final w in sound) Rise(index: i++, child: w),
        ],
      ],
    );
  }
}

class SpeedPane extends StatelessWidget {
  const SpeedPane({super.key, required this.speeds, this.more = const [], required this.value, required this.onChanged, required this.position, required this.duration});
  final List<(double, String)> speeds;
  final List<(double, String)> more;
  final double value;
  final ValueChanged<double> onChanged;
  final ValueListenable<Duration> position;
  final ValueListenable<Duration> duration;

  @override
  Widget build(BuildContext context) {
    final tight = tightMenus(context);
    final rounded = (value * 100).roundToDouble() / 100;
    final shown = rounded == rounded.roundToDouble() ? rounded.toStringAsFixed(0) : rounded.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '');
    if (TvMenuScope.isIn(context)) {
      final seen = <double>{};
      final all = <(double, String)>[];
      for (final item in [...speeds, ...more, (1.05, '1.05×'), (1.1, '1.1×'), (1.15, '1.15×'), (1.2, '1.2×')]) {
        if (seen.add(item.$1)) all.add(item);
      }
      all.sort((a, b) => a.$1.compareTo(b.$1));
      return TvRail(
        title: 'Speed',
        width: 190,
        children: [
          for (final (speed, label) in all) MenuRow(title: label, selected: (speed - rounded).abs() < 0.005, entry: (speed - rounded).abs() < 0.005, onTap: () => onChanged(speed)),
        ],
      );
    }
    return MenuScroll(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
      children: [
        Rise(
          index: 0,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: shown),
                    TextSpan(text: '×', style: TextStyle(fontSize: tight ? 22 : 28, fontWeight: FontWeight.w500, letterSpacing: 0, color: MenuInk.dim)),
                  ],
                ),
                style: TextStyle(fontSize: tight ? 38 : 50, height: 1, fontWeight: FontWeight.w800, letterSpacing: tight ? -1.4 : -2, color: MenuInk.title, fontFeatures: const [FontFeature.tabularFigures()]),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: AnimatedBuilder(
                  animation: Listenable.merge([position, duration]),
                  builder: (context, _) {
                    final left = duration.value - position.value;
                    final real = left * (1 / value);
                    final ends = duration.value > Duration.zero ? TimeOfDay.fromDateTime(DateTime.now().add(real)).format(context) : null;
                    final saved = (left - real).inMinutes;
                    return Text(
                      [
                        if (ends != null) 'Ends $ends',
                        if (saved > 0) '$saved min sooner',
                        if (saved < 0) '${-saved} min later',
                      ].join('\n'),
                      textAlign: TextAlign.right,
                      style: TextStyle(fontSize: tight ? 12 : 13, height: 1.35, color: MenuInk.dim),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: tight ? 12 : 16),
        Rise(
          index: 1,
          child: MenuSegments<double>(value: rounded, height: tight ? 38 : 42, fontSize: tight ? 12 : 13, options: speeds, onChanged: onChanged),
        ),
        if (more.isNotEmpty) ...[
          const SizedBox(height: 8),
          Rise(
            index: 2,
            child: MenuSegments<double>(value: rounded, height: tight ? 34 : 38, fontSize: tight ? 12 : 12.5, options: more, onChanged: onChanged),
          ),
        ],
        const SizedBox(height: 8),
        Rise(
          index: 3,
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _SpeedStepButton(label: '−0.05×', onTap: () => onChanged((rounded - 0.05).clamp(0.25, 8.0))),
              for (final p in const [1.05, 1.1, 1.15, 1.2])
                _SpeedStepButton(
                  label: '${p.toStringAsFixed(p == 1.1 || p == 1.2 ? 1 : 2)}×',
                  selected: (rounded - p).abs() < 0.005,
                  onTap: () => onChanged(p),
                ),
              _SpeedStepButton(label: '+0.05×', onTap: () => onChanged((rounded + 0.05).clamp(0.25, 8.0))),
            ],
          ),
        ),
      ],
    );
  }
}

class _SpeedStepButton extends StatelessWidget {
  const _SpeedStepButton({required this.label, required this.onTap, this.selected = false});
  final String label;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    builder: (context, hovered, _) => AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        color: selected ? Colors.white : (hovered ? const Color(0x28FFFFFF) : const Color(0x14FFFFFF)),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: selected ? Colors.black : Colors.white),
      ),
    ),
  );
}

class MorePane extends StatelessWidget {
  const MorePane({super.key, required this.sections});
  final List<(String, List<Widget>)> sections;

  @override
  Widget build(BuildContext context) {
    var i = 0;
    final children = [
      for (final (caption, rows) in sections)
        if (rows.isNotEmpty) ...[
          MenuCaption(caption),
          for (final r in rows) Rise(index: i++, child: r),
        ],
    ];
    return TvMenuScope.isIn(context) ? TvRail(title: 'More', width: 400, children: children) : MenuScroll(children: children);
  }
}
