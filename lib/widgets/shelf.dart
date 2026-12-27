import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../core/layout.dart';
import '../core/theme.dart';
import '../core/tv_theme.dart';
import '../data/catalog/tmdb_reach.dart';
import '../dpad/dpad_reveal.dart';
import '../dpad/dpad_traversal.dart';
import 'common.dart';
import 'media_rows.dart';

/// TV M3's room around a card: 20 dp between cards, and 5 % of a card's height above and below, as
/// much as it grows under focus, so the row's clip never cuts it.
const tvRowGap = 20.0;
double tvRowRoom(double cardHeight) => (cardHeight * .05).ceilToDouble() + 2;

class Shelf<T> extends StatefulWidget {
  const Shelf({
    super.key,
    required this.title,
    required this.load,
    required this.itemWidth,
    required this.itemHeight,
    required this.itemBuilder,
    this.spacing = 10,
    this.maxItems = 20,
    this.titleWidget,
    this.hideOnError = false,
    this.headed = true,
  });

  final bool hideOnError;

  /// Shows [title] over the row; false where a selected tab already names it (off a TV the header stays, for its
  /// paging arrows).
  final bool headed;

  final String title;

  final Widget? titleWidget;
  final Future<List<T>> Function() load;
  final double itemWidth;
  final double itemHeight;
  final double spacing;
  final int maxItems;
  final Widget Function(BuildContext context, T item, int index) itemBuilder;

  @override
  State<Shelf<T>> createState() => _ShelfState<T>();
}

class _ShelfState<T> extends State<Shelf<T>> {
  final _scroll = ScrollController();
  late Future<List<T>> _future = _ask();

  bool _failed = false;

  Future<List<T>> _ask() {
    _failed = false;
    final f = TmdbReach.again(widget.load);
    f.then((_) {}, onError: (Object _) {
      _failed = true;
    }).ignore();
    return f;
  }

  void _onReach() {
    if (!mounted || !_failed) return;
    setState(() => _future = _ask());
  }

  @override
  void initState() {
    super.initState();
    TmdbReach.retry.addListener(_onReach);
  }

  @override
  void dispose() {
    TmdbReach.retry.removeListener(_onReach);
    _scroll.dispose();
    super.dispose();
  }

  void _page(int dir) {
    if (!_scroll.hasClients) return;
    final p = _scroll.position;
    final target = (p.pixels + dir * p.viewportDimension * .8).clamp(0.0, p.maxScrollExtent);
    _scroll.animateTo(target, duration: const Duration(milliseconds: 600), curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<T>>(
    future: _future,
    builder: (context, snap) {
      if ((snap.data?.isEmpty ?? false) || (snap.hasError && widget.hideOnError)) return const SizedBox.shrink();
      return _row(context, snap);
    },
  );

  Widget _row(BuildContext context, AsyncSnapshot<List<T>> snap) {
    final inset = Layout.inset(context);
    final phone = Layout.isPhone(context);
    final tv = tvLook;
    final room = tv ? tvRowRoom(widget.itemHeight) : 4.0;

    return DpadRevealBlock(
      child: Padding(
      padding: EdgeInsets.only(bottom: phone ? 22 : (tv ? 18 : 30)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.headed || !tv) ShelfHeader(title: widget.title, titleWidget: widget.titleWidget, onPrev: phone ? null : () => _page(-1), onNext: phone ? null : () => _page(1)),
          SizedBox(
            // vertical room so the hover outline (on a TV: the focused card, grown) isn't clipped
            height: widget.itemHeight + room * 2,
            child: Builder(
              builder: (context) {
                if (snap.hasError) {
                  return _RowError(
                    onRetry: () => setState(() {
                      _future = _ask();
                    }),
                  );
                }
                final data = snap.data;
                final count = data == null ? 10 : math.min(data.length, widget.maxItems);
                return ScrollConfiguration(
                  behavior: ScrollConfiguration.of(context).copyWith(
                    dragDevices: {PointerDeviceKind.touch, PointerDeviceKind.mouse, PointerDeviceKind.trackpad, PointerDeviceKind.stylus},
                  ),
                  child: DpadRail(
                    child: ListView.separated(
                    controller: _scroll,
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.fromLTRB(inset, room, phone ? 16 : 40, room),
                    itemCount: count,
                    separatorBuilder: (_, _) => SizedBox(width: tv ? tvRowGap : widget.spacing),
                    itemBuilder: (context, i) => SizedBox(
                      width: widget.itemWidth,
                      child: data == null
                          ? Shimmer(
                              child: SkeletonBox(width: widget.itemWidth, height: widget.itemHeight, radius: cardRadius),
                            )
                          : FadeSlideIn(
                              delay: Duration(milliseconds: 35 * math.min(i, 10)),
                              offset: 10,
                              child: widget.itemBuilder(context, data[i], i),
                            ),
                    ),
                  ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
      ),
    );
  }
}

class ShelfHeader extends StatelessWidget {
  const ShelfHeader({super.key, required this.title, this.titleWidget, this.onPrev, this.onNext});
  final String title;
  final Widget? titleWidget;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final phone = Layout.isPhone(context);
    if (tvLook) {
      return Padding(
        padding: EdgeInsets.only(left: Layout.inset(context), right: 40, bottom: 2),
        child: DefaultTextStyle.merge(
          style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          child: titleWidget ?? Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.only(left: Layout.inset(context), right: phone ? 16 : 40, bottom: 8),
      child: Row(
        children: [
          Container(
            width: 3,
            height: 15,
            margin: const EdgeInsets.only(right: 9),
            decoration: BoxDecoration(color: VyseColors.accent, borderRadius: BorderRadius.circular(2)),
          ),
          Expanded(
            child: DefaultTextStyle.merge(
              style: TextStyle(fontSize: phone ? 15 : 16, fontWeight: FontWeight.w700, letterSpacing: -.2),
              child: titleWidget ?? Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
          if (onPrev != null) _Chevron(icon: Icons.chevron_left_rounded, onTap: onPrev!),
          if (onNext != null) ...[const SizedBox(width: 4), _Chevron(icon: Icons.chevron_right_rounded, onTap: onNext!)],
        ],
      ),
    );
  }
}

class _Chevron extends StatelessWidget {
  const _Chevron({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  // Paging arrows are for a mouse. A D-pad pages a row by moving along it, so it passes these
  // over: two fewer stops above every row.
  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    focusable: false,
    builder: (context, hovered, pressed) => AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      width: 26,
      height: 26,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        color: hovered ? VyseColors.ink.withValues(alpha: .1) : Colors.transparent,
      ),
      child: Icon(icon, size: 18, color: hovered ? VyseColors.text : Color.lerp(VyseColors.textDim, VyseColors.textFaint, .5)),
    ),
  );
}

class _RowError extends StatelessWidget {
  const _RowError({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(left: Layout.inset(context)),
    child: Row(
      children: [
        Icon(Icons.wifi_off_rounded, size: 18, color: VyseColors.textFaint),
        const SizedBox(width: 10),
        Text("Couldn't load this row.", style: TextStyle(color: VyseColors.textDim, fontSize: 13)),
        const SizedBox(width: 8),
        TextButton(onPressed: onRetry, child: const Text('Retry')),
      ],
    ),
  );
}
