import 'dart:ui';

import 'package:flutter/material.dart';

import '../../core/nav_sections.dart';
import '../../core/theme.dart';
import '../../data/app_settings.dart';
import '../../widgets/common.dart';
import 'side_rail.dart';

const _profileItem = NavItem('profile', 'Profile', Icons.person_outline_rounded, Icons.person_rounded);

const _moreItem = NavItem('more', 'More', Icons.more_horiz_rounded, Icons.more_horiz_rounded);

class BottomBar extends StatefulWidget {
  const BottomBar({super.key, required this.items, required this.selected, required this.onSelect, required this.onProfile, this.focusNodeFor});

  final FocusNode Function(String id)? focusNodeFor;

  final List<NavItem> items;

  final String selected;
  final ValueChanged<String> onSelect;
  final VoidCallback onProfile;

  static const most = 5;

  @override
  State<BottomBar> createState() => _BottomBarState();
}

class _BottomBarState extends State<BottomBar> {
  static const _itemW = 74.0;
  final _scroll = ScrollController();

  static int _place(BottomBar w) => w.items.indexWhere((s) => s.id == w.selected);

  bool get _sliding => AppSettings.phoneNav.value != 'more';

  @override
  void initState() {
    super.initState();
    AppSettings.phoneNav.addListener(_restyled);
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(animate: false));
  }

  @override
  void didUpdateWidget(BottomBar old) {
    super.didUpdateWidget(old);
    if (_place(old) != _place(widget)) WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
  }

  @override
  void dispose() {
    AppSettings.phoneNav.removeListener(_restyled);
    _scroll.dispose();
    super.dispose();
  }

  void _restyled() {
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(animate: false));
  }

  void _reveal({bool animate = true}) {
    if (!mounted || !_sliding || !_scroll.hasClients) return;
    final at = _place(widget);
    if (at < 0) return;
    final p = _scroll.position;
    final target = (at * _itemW - (p.viewportDimension - _itemW) / 2).clamp(0.0, p.maxScrollExtent);
    if (animate) {
      _scroll.animateTo(target, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);
    } else {
      _scroll.jumpTo(target);
    }
  }

  List<NavItem> get _shown {
    final all = widget.items;
    return all.length <= BottomBar.most - 1 ? all : all.take(BottomBar.most - 2).toList();
  }

  List<NavItem> get _more => widget.items.skip(_shown.length).toList();

  void _openMore() {
    final more = _more;
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      builder: (sheet) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          child: Wrap(children: [
            for (final (i, item) in more.indexed)
              FractionallySizedBox(
                widthFactor: .25,
                child: _BottomItem(
                  item: item,
                  active: widget.selected == item.id,
                  autofocusFallback: widget.selected == item.id || (i == 0 && !more.any((m) => m.id == widget.selected)),
                  onTap: () {
                    Navigator.of(sheet).pop();
                    widget.onSelect(item.id);
                  },
                ),
              ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bar = _sliding ? _slidingBar(context) : _moreBar(context);
    // Android: a solid bar instead of blurring the scrolling page behind it every frame
    if (lightEffects) return bar;
    return ClipRect(child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20), child: bar));
  }

  Widget _slidingBar(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Container(
      padding: EdgeInsets.only(bottom: bottom),
      decoration: BoxDecoration(
        color: VyseColors.bg.withValues(alpha: lightEffects ? .97 : .82),
        border: Border(top: BorderSide(color: VyseColors.stroke)),
      ),
      child: SizedBox(
        height: 60,
        child: ListView.builder(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          itemExtent: _itemW,
          itemCount: widget.items.length + 1,
          itemBuilder: (context, i) {
            if (i == widget.items.length) {
              return _SlideItem(item: _profileItem, active: false, onTap: widget.onProfile, focusNode: widget.focusNodeFor?.call('profile'));
            }
            final item = widget.items[i];
            return _SlideItem(item: item, active: widget.selected == item.id, onTap: () => widget.onSelect(item.id), focusNode: widget.focusNodeFor?.call(item.id));
          },
        ),
      ),
    );
  }

  Widget _moreBar(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final shown = _shown;
    final more = _more;
    return Container(
      padding: EdgeInsets.only(bottom: bottom),
      color: Theme.of(context).colorScheme.surfaceContainer.withValues(alpha: lightEffects ? 1 : .9),
      child: SizedBox(
        height: 80,
        child: Row(children: [
          for (final item in shown)
            Expanded(
              child: _BottomItem(item: item, active: widget.selected == item.id, onTap: () => widget.onSelect(item.id), focusNode: widget.focusNodeFor?.call(item.id)),
            ),
          if (more.isNotEmpty)
            Expanded(
              child: _BottomItem(
                item: _moreItem,
                active: more.any((m) => m.id == widget.selected),
                onTap: _openMore,
                focusNode: widget.focusNodeFor?.call('more'),
              ),
            ),
          Expanded(child: _BottomItem(item: _profileItem, active: false, onTap: widget.onProfile, focusNode: widget.focusNodeFor?.call('profile'))),
        ]),
      ),
    );
  }
}

class _SlideItem extends StatelessWidget {
  const _SlideItem({required this.item, required this.active, required this.onTap, this.focusNode});
  final NavItem item;
  final bool active;
  final VoidCallback onTap;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        focusNode: focusNode,
        focusRadius: 12,
        focusInset: const EdgeInsets.all(3),
        builder: (context, _, pressed) => AnimatedScale(
          scale: pressed ? .88 : 1,
          duration: const Duration(milliseconds: 120),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutCubic,
              width: active ? 18 : 0,
              height: 3,
              margin: const EdgeInsets.only(bottom: 6),
              decoration: BoxDecoration(color: VyseColors.accent, borderRadius: BorderRadius.circular(2)),
            ),
            NavIcon(item: item, active: active, color: active ? VyseColors.text : Color.lerp(VyseColors.textDim, VyseColors.textFaint, .5)!, size: 21),
            const SizedBox(height: 4),
            Text(item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: active ? VyseColors.text : VyseColors.textFaint,
                )),
          ]),
        ),
      );
}

class _BottomItem extends StatelessWidget {
  const _BottomItem({required this.item, required this.active, required this.onTap, this.focusNode, this.autofocusFallback = false});
  final NavItem item;
  final bool active;
  final VoidCallback onTap;
  final FocusNode? focusNode;
  final bool autofocusFallback;

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return Pressable(
      onTap: onTap,
      focusNode: focusNode,
      autofocusFallback: autofocusFallback,
      focusRadius: 16,
      focusInset: const EdgeInsets.fromLTRB(5, 12, 5, 36),
      builder: (context, hovered, pressed) {
        final layer = s.onSurface.withValues(alpha: pressed ? .10 : (hovered ? .08 : 0));
        return SizedBox(
          height: 80,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 64,
              height: 32,
              decoration: BoxDecoration(
                color: active ? Color.alphaBlend(layer, s.secondaryContainer) : layer,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Center(child: NavIcon(item: item, active: active, color: active ? s.onSecondaryContainer : s.onSurfaceVariant, size: 24)),
            ),
            const SizedBox(height: 4),
            Text(item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      color: active ? s.onSurface : s.onSurfaceVariant,
                    )),
          ]),
        );
      },
    );
  }
}
