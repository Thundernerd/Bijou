import 'package:flutter/material.dart';

import '../../core/layout.dart';
import '../../core/nav_sections.dart';
import '../../core/theme.dart';
import '../../core/tv_theme.dart';
import '../../data/app_settings.dart';
import '../../dpad/input_mode_tracker.dart';
import '../../widgets/common.dart';
import '../../widgets/tv.dart';
import 'floating.dart';
import '../profile/profile_page.dart';

class SideRail extends StatefulWidget {
  const SideRail({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelect,
    required this.onOpenChanged,
    required this.onProfile,
    this.region,
    this.focusNodeFor,
  });

  final FocusScopeNode? region;

  final FocusNode Function(String id)? focusNodeFor;

  final List<NavItem> items;

  final String selected;
  final ValueChanged<String> onSelect;
  final ValueChanged<bool> onOpenChanged;
  final VoidCallback onProfile;

  @override
  State<SideRail> createState() => _SideRailState();
}

class _SideRailState extends State<SideRail> {
  bool _open = false;
  bool _hovered = false;

  void _setOpen(bool v) {
    if (v == _open) return;
    setState(() => _open = v);
    widget.onOpenChanged(v);
  }

  void _sync() {
    if (!mounted) return;
    _setOpen(_hovered || ((widget.region?.hasFocus ?? false) && InputModeTracker.currentMode == InputMode.keyboard));
  }

  @override
  void initState() {
    super.initState();
    widget.region?.addListener(_sync);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // the mouse taking over closes a rail that focus had opened (after this build: opening
    // or closing rebuilds the shell)
    InputModeTracker.isKeyboardMode(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
  }

  @override
  void dispose() {
    widget.region?.removeListener(_sync);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => classicLook ? _vyse(context) : _m3(context);

  Widget _m3(BuildContext context) {
    final top = Layout.topChrome(context);
    final items = widget.items;
    return MouseRegion(
      onEnter: (_) {
        _hovered = true;
        _sync();
      },
      onExit: (_) {
        _hovered = false;
        _sync();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutQuart,
        // (on a TV wider, so its icons start inside the overscan margin: see tvRailEdge)
        width: _open ? Layout.railExpanded : (tvLook ? tvRailCollapsed : Layout.railCollapsed),
        child: LayoutBuilder(builder: (context, c) {
          final itemH = c.maxHeight < 480 ? 38.0 : (c.maxHeight < 620 ? 46.0 : 60.0);
          return Column(children: [
            // (on a TV the mark clears the 27 px overscan margin at the top)
            SizedBox(height: top + (tvLook ? 24 : (isDesktopNative ? 0 : (c.maxHeight < 480 ? 8 : 18)))),
            _RailBrand(open: _open),
            // (on a TV the y's tail hangs into this gap: it needs it all)
            SizedBox(height: tvLook ? 26 : (c.maxHeight < 480 ? 8 : (c.maxHeight < 620 ? 20 : 44))),
            Expanded(
              child: SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                child: Stack(children: [
                  Column(children: [
                    for (final item in items)
                      _RailItem(
                        key: ValueKey(item.id),
                        item: item,
                        height: itemH,
                        active: item.id == widget.selected,
                        open: _open,
                        onTap: () => widget.onSelect(item.id),
                        focusNode: widget.focusNodeFor?.call(item.id),
                      ),
                  ]),
                ]),
              ),
            ),
            _RailFloating(open: _open),
            _RailProfile(open: _open, onTap: widget.onProfile, focusNode: widget.focusNodeFor?.call('profile')),
            const SizedBox(height: 20),
          ]);
        }),
      ),
    );
  }

  Widget _vyse(BuildContext context) {
    final top = Layout.topChrome(context);
    final items = widget.items;
    final at = items.indexWhere((s) => s.id == widget.selected);
    return MouseRegion(
      onEnter: (_) {
        _hovered = true;
        _sync();
      },
      onExit: (_) {
        _hovered = false;
        _sync();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutQuart,
        width: _open ? Layout.railExpanded : Layout.railCollapsed,
        child: LayoutBuilder(builder: (context, c) {
          final itemH = c.maxHeight < 480 ? 38.0 : (c.maxHeight < 620 ? 46.0 : 60.0);
          return Column(children: [
            SizedBox(height: top + (isDesktopNative ? 0 : (c.maxHeight < 480 ? 8 : 18))),
            _RailBrand(open: _open),
            SizedBox(height: c.maxHeight < 480 ? 8 : (c.maxHeight < 620 ? 20 : 44)),
            Expanded(
              child: SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                child: Stack(children: [
                  if (at >= 0)
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 380),
                    curve: Curves.easeOutCubic,
                    left: 12,
                    right: 12,
                    top: at * itemH + 6,
                    height: itemH - 12,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        gradient: LinearGradient(
                          colors: [VyseColors.accent.withValues(alpha: .2), VyseColors.accent.withValues(alpha: .04)],
                        ),
                        border: Border.all(color: VyseColors.accent.withValues(alpha: .25)),
                      ),
                    ),
                  ),
                  Column(children: [
                    for (final item in items)
                      _RailItem(
                        key: ValueKey(item.id),
                        item: item,
                        height: itemH,
                        active: item.id == widget.selected,
                        open: _open,
                        onTap: () => widget.onSelect(item.id),
                        focusNode: widget.focusNodeFor?.call(item.id),
                      ),
                  ]),
                ]),
              ),
            ),
            _RailFloating(open: _open),
            _RailProfile(open: _open, onTap: widget.onProfile, focusNode: widget.focusNodeFor?.call('profile')),
            const SizedBox(height: 20),
          ]);
        }),
      ),
    );
  }
}

class _RailBrand extends StatelessWidget {
  const _RailBrand({required this.open});
  final bool open;

  static double get _mark => tvLook ? 28 : 34;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 44,
        child: Row(children: [
          if (tvLook) ...[
            const SizedBox(width: tvRailEdge),
            SizedBox(width: tvRailPill, child: Center(child: BijouMark(size: _mark))),
          ] else
            SizedBox(width: Layout.railCollapsed, child: Center(child: BijouMark(size: _mark))),
          Expanded(
            child: AnimatedOpacity(
              opacity: open ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: const VyseWordmark(fontSize: 24),
            ),
          ),
        ]),
      );
}

class _RailItem extends StatelessWidget {
  const _RailItem({
    super.key,
    required this.item,
    required this.height,
    required this.active,
    required this.open,
    required this.onTap,
    this.focusNode,
  });

  final NavItem item;
  final double height;
  final bool active;
  final bool open;
  final VoidCallback onTap;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => classicLook ? _vyse(context) : _newLook(context);

  Widget _newLook(BuildContext context) => tvLook
      ? tvRailEntry(
          context,
          onTap: onTap,
          focusNode: focusNode,
          height: height,
          selected: active,
          open: open,
          label: item.label,
          icon: (color) => NavIcon(item: item, active: active, color: color, size: 24),
        )
      : _m3(context);

  Widget _vyse(BuildContext context) => Pressable(
        onTap: onTap,
        focusNode: focusNode,
        focusRadius: 14,
        focusInset: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        builder: (context, hovered, pressed) {
          final color = active || hovered ? VyseColors.text : const Color(0xFF8B90A3);
          return SizedBox(
            height: height,
            child: Row(children: [
              SizedBox(
                width: Layout.railCollapsed,
                child: Center(
                  child: AnimatedScale(
                    scale: pressed ? .86 : 1,
                    duration: const Duration(milliseconds: 120),
                    child: NavIcon(item: item, active: active, color: active ? VyseColors.accent : color, size: 25),
                  ),
                ),
              ),
              Expanded(
                child: AnimatedOpacity(
                  opacity: open ? 1 : 0,
                  duration: Duration(milliseconds: open ? 240 : 100),
                  child: AnimatedSlide(
                    offset: Offset(open ? 0 : -.2, 0),
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeOutCubic,
                    child: Text(
                      item.label,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.clip,
                      style: TextStyle(
                        color: color,
                        fontSize: 18,
                        letterSpacing: -.2,
                        fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ]),
          );
        },
      );

  Widget _m3(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final pill = (height - 8).clamp(32.0, 56.0);
    return Pressable(
      onTap: onTap,
      focusNode: focusNode,
      focusRadius: open ? pill / 2 : 16,
      focusInset: open
          ? EdgeInsets.symmetric(horizontal: 12, vertical: (height - pill) / 2)
          : EdgeInsets.fromLTRB((Layout.railCollapsed - 56) / 2, (height - 32) / 2, 0, (height - 32) / 2),
      builder: (context, hovered, pressed) {
        final fg = active ? s.onSecondaryContainer : s.onSurfaceVariant;
        final layer = s.onSurface.withValues(alpha: pressed ? .10 : (hovered ? .08 : 0));
        final fill = active ? Color.alphaBlend(layer, s.secondaryContainer) : layer;
        return SizedBox(
          height: height,
          child: LayoutBuilder(builder: (context, c) => Stack(children: [
            AnimatedPositioned(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              left: open ? 12 : (Layout.railCollapsed - 56) / 2,
              width: open ? (c.maxWidth - 24).clamp(56.0, double.infinity) : 56,
              top: (height - (open ? pill : 32)) / 2,
              height: open ? pill : 32,
              child: DecoratedBox(decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(open ? pill / 2 : 16))),
            ),
            Row(children: [
              SizedBox(width: Layout.railCollapsed, child: Center(child: NavIcon(item: item, active: active, color: fg, size: 24))),
              Expanded(
                child: AnimatedOpacity(
                  opacity: open ? 1 : 0,
                  duration: Duration(milliseconds: open ? 200 : 80),
                  child: Text(
                    item.label,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.clip,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(color: fg, fontWeight: active ? FontWeight.w700 : FontWeight.w500),
                  ),
                ),
              ),
            ]),
          ])),
        );
      },
    );
  }
}

class _RailProfile extends StatelessWidget {
  const _RailProfile({required this.open, required this.onTap, this.focusNode});
  final bool open;
  final VoidCallback onTap;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => classicLook ? _vyse(context) : _m3(context);

  Widget _m3(BuildContext context) => tvLook
      ? tvRailEntry(
          context,
          onTap: onTap,
          focusNode: focusNode,
          height: 56,
          open: open,
          label: AppSettings.displayName.value,
          icon: (_) => const Avatar(size: 32),
        )
      : Pressable(
        onTap: onTap,
        focusNode: focusNode,
        focusRadius: 14,
        focusInset: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        builder: (context, hovered, _) => SizedBox(
          height: 56,
          child: Row(children: [
            const SizedBox(width: Layout.railCollapsed, child: Center(child: Avatar(size: 32))),
            Expanded(
              child: AnimatedOpacity(
                opacity: open ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: ValueListenableBuilder(
                  valueListenable: AppSettings.displayName,
                  builder: (context, name, _) => Text(name,
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                        color: hovered ? VyseColors.text : VyseColors.textDim,
                      )),
                ),
              ),
            ),
          ]),
        ),
      );

  Widget _vyse(BuildContext context) => Pressable(
        onTap: onTap,
        focusNode: focusNode,
        focusRadius: 14,
        focusInset: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        builder: (context, hovered, _) => SizedBox(
          height: 56,
          child: Row(children: [
            const SizedBox(width: Layout.railCollapsed, child: Center(child: Avatar(size: 32))),
            Expanded(
              child: AnimatedOpacity(
                opacity: open ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: ValueListenableBuilder(
                  valueListenable: AppSettings.displayName,
                  builder: (context, name, _) => Text(name,
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                        color: hovered ? VyseColors.text : VyseColors.textDim,
                      )),
                ),
              ),
            ),
          ]),
        ),
      );
}

class _RailFloating extends StatelessWidget {
  const _RailFloating({required this.open});
  final bool open;

  @override
  Widget build(BuildContext context) {
    if (!InputModeTracker.isKeyboardMode(context)) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: FloatingLayer.changes,
      builder: (context, _) {
        if (!FloatingLayer.showing) return const SizedBox.shrink();
        if (tvLook) {
          return tvRailEntry(
            context,
            onTap: FloatingLayer.enter,
            height: 56,
            open: open,
            label: 'Mini player',
            icon: (color) => Icon(Icons.picture_in_picture_alt_rounded, size: 24, color: color),
          );
        }
        return Pressable(
          onTap: FloatingLayer.enter,
          focusRadius: 14,
          focusInset: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          builder: (context, hovered, _) => SizedBox(
            height: 56,
            child: Row(children: [
              SizedBox(
                width: Layout.railCollapsed,
                child: Center(
                  child: Icon(Icons.picture_in_picture_alt_rounded, size: 23, color: hovered ? VyseColors.text : VyseColors.textDim),
                ),
              ),
              Expanded(
                child: AnimatedOpacity(
                  opacity: open ? 1 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: Text(
                    'Mini player',
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: hovered ? VyseColors.text : VyseColors.textDim),
                  ),
                ),
              ),
            ]),
          ),
        );
      },
    );
  }
}

class NavIcon extends StatelessWidget {
  const NavIcon({super.key, required this.item, required this.active, required this.color, this.size = 19});
  final NavItem item;
  final bool active;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return item.glyph != null
        ? Text(item.glyph!,
            style: TextStyle(fontSize: size * .9, height: 1, color: color, fontWeight: active ? FontWeight.w700 : FontWeight.w400))
        : Icon(active ? item.activeIcon : item.icon, size: size, color: color);
  }
}

class Avatar extends StatelessWidget {
  const Avatar({super.key, this.size = 26});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(1.5),
        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: VyseColors.ink.withValues(alpha: .35))),
        child: ProfileAvatar(size: size - 3),
      );
}
