part of 'sources_page.dart';

class _Kept extends StatelessWidget {
  const _Kept({required this.shown, required this.child});
  final bool shown;
  final Widget child;

  @override
  Widget build(BuildContext context) => Visibility(
    visible: shown,
    maintainSize: true,
    maintainAnimation: true,
    maintainState: true,
    child: ExcludeFocus(excluding: !shown, child: child),
  );
}

class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.on, required this.child});
  final bool on;
  final Widget child;

  @override
  Widget build(BuildContext context) => !on
      ? child
      : Stack(
          children: [
            Positioned.fill(
              // Dimmed only: the video is on its own surface a blur can't reach, and the blur cost an off-screen
              // copy of the screen every frame.
              child: Lean.on
                  ? const ColoredBox(color: Color(0xB8121212))
                  : ClipRect(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                  child: const ColoredBox(color: Color(0xB8121212)),
                ),
              ),
            ),
            Positioned.fill(child: child),
          ],
        );
}

/// Without masks (core/lean.dart): veils of the page's colour are plain draws where each mask is an
/// off-screen copy of two thirds of the screen.
class _LeanArt extends StatelessWidget {
  const _LeanArt({required this.url});
  final String? url;

  @override
  Widget build(BuildContext context) {
    const bg = VyseDark.bg;
    final u = url;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (u == null)
          ColoredBox(color: Color.lerp(bg, VyseDark.surface, .5)!)
        else
          LayoutBuilder(
            builder: (context, c) => CachedNetworkImage(
              imageUrl: u,
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
              memCacheWidth: _wideDecode(context, c),
              fadeInDuration: const Duration(milliseconds: 400),
              color: bg.withValues(alpha: .5),
              colorBlendMode: BlendMode.srcOver,
              placeholder: (_, _) => const ColoredBox(color: bg),
              errorWidget: (_, _, _) => const ColoredBox(color: bg),
            ),
          ),
        Scrim.left(alphas: [1, .4, 0], stops: [0, .35, .7]),
        Scrim.bottom(alphas: [1, 0], stops: [0, .45]),
      ],
    );
  }
}

class _Art extends StatelessWidget {
  const _Art({required this.url});
  final String? url;

  @override
  Widget build(BuildContext context) => url == null
      ? const ColoredBox(color: VyseDark.surface)
      : LayoutBuilder(
          builder: (context, c) => CachedNetworkImage(
            imageUrl: url!,
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
            memCacheWidth: _wideDecode(context, c),
            fadeInDuration: const Duration(milliseconds: 400),
            placeholder: (_, _) => const ColoredBox(color: VyseDark.bg),
            errorWidget: (_, _, _) => const ColoredBox(color: VyseDark.bg),
          ),
        );
}

/// In a box taller than 16:9 the backdrop is drawn wider than the box.
int? _wideDecode(BuildContext context, BoxConstraints c) =>
    NetImage.decodeWidthFor(context, math.max(c.maxWidth, c.maxHeight.isFinite ? c.maxHeight * 16 / 9 : 0), most: 3840);

class _Back extends StatelessWidget {
  const _Back({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    tooltip: 'Back',
    onTap: onTap,
    builder: (context, hovered, _) => AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white.withValues(alpha: hovered ? .14 : .07),
      ),
      child: const Icon(Icons.arrow_back_rounded, size: 20, color: VyseDark.text),
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading({required this.info, required this.logo, required this.compact});
  final _Info info;
  final Future<String?> logo;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final name = info.show.isNotEmpty ? info.show : info.title;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        FutureBuilder<String?>(
          future: logo,
          builder: (context, snap) => snap.data == null
              ? Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: compact ? 28 : 36, height: 1.05, fontWeight: FontWeight.w800, letterSpacing: -1),
                )
              : ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: compact ? 56 : 92, maxWidth: compact ? 240 : 360),
                  child: CachedNetworkImage(
                    imageUrl: snap.data!,
                    fit: BoxFit.contain,
                    alignment: Alignment.bottomLeft,
                    memCacheWidth: NetImage.decodeWidthFor(context, compact ? 240 : 360),
                    errorWidget: (_, _, _) => Text(name, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
                  ),
                ),
        ),
        if (info.episode != null) ...[
          SizedBox(height: compact ? 10 : 16),
          Text(
            info.episode!.toUpperCase(),
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.3, color: VyseDark.textDim),
          ),
          const SizedBox(height: 3),
          Text(
            info.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: compact ? 17 : 20, fontWeight: FontWeight.w700, letterSpacing: -.3),
          ),
        ],
        if (info.meta.isNotEmpty) ...[
          SizedBox(height: compact ? 6 : 10),
          Text(
            info.meta.join('   ·   '),
            style: const TextStyle(fontSize: 13, color: VyseDark.textDim, fontWeight: FontWeight.w600),
          ),
        ],
      ],
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({required this.label, required this.count, required this.loading, required this.selected, required this.onTap, this.error});
  final String label;
  final int count;
  final bool loading;

  /// Why this addon has nothing ("took too long"), shown beside its name: a remote has no hover for a tooltip.
  final String? error;
  final bool selected;
  final VoidCallback onTap;

  /// The name, then its count, a spinner, or why it has nothing.
  Widget _name(bool hovered) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        label,
        style: TextStyle(
          fontSize: 14.5,
          fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
          color: selected || hovered ? VyseDark.text : VyseDark.textDim,
        ),
      ),
      const SizedBox(width: 7),
      if (loading)
        const SizedBox.square(dimension: 10, child: CircularProgressIndicator(strokeWidth: 1.5, color: VyseDark.textFaint))
      else if (error != null) ...[
        const Icon(Icons.error_outline_rounded, size: 14, color: _failedRed),
        const SizedBox(width: 4),
        Text(error!, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _failedRed)),
      ]
      else
        Text(
          '$count',
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: VyseDark.textFaint, fontFeatures: [FontFeature.tabularFigures()]),
        ),
    ],
  );

  /// The accent line under the selected tab.
  Widget get _underline => AnimatedContainer(
    duration: const Duration(milliseconds: 200),
    curve: Curves.easeOutCubic,
    height: 2,
    width: selected ? 24 : 0,
    decoration: BoxDecoration(color: VyseColors.accent, borderRadius: BorderRadius.circular(1)),
  );

  // On a TV the ring goes evenly round the name alone; the line and the gap to the next tab sit
  // outside it, so the name is in the middle of its ring whether selected or not. The 16 each
  // side is what the row is pulled back by in the sources page.
  Widget _tv(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      Pressable(
        onTap: onTap,
        railEntry: selected,
        builder: (context, hovered, _) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: _name(hovered),
        ),
      ),
      const SizedBox(height: 4),
      _underline,
    ]),
  );

  @override
  Widget build(BuildContext context) => tvLook ? _tv(context) : Pressable(
    onTap: onTap,
    railEntry: selected,
    builder: (context, hovered, _) => Padding(
      padding: const EdgeInsets.only(right: 26),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [_name(hovered), const SizedBox(height: 9), _underline],
      ),
    ),
  );
}

const _failedRed = Color(0xFFF26B6B);

class _Dropdown<T> extends StatelessWidget {
  const _Dropdown({
    required this.label,
    required this.active,
    required this.value,
    required this.options,
    required this.onPick,
    this.icon,
    this.nullable = true,
  });
  final String label;
  final bool active;
  final T? value;
  final List<(T, String, int?)> options; // value, label, how many
  final ValueChanged<T?> onPick;
  final IconData? icon;
  final bool nullable;

  Future<void> _open(BuildContext context) async {
    final box = context.findRenderObject()! as RenderBox;
    final at = box.localToGlobal(Offset(0, box.size.height + 6));
    final picked = await showMenu<Object>(
      context: context,
      color: const Color(0xFF151827),
      elevation: 12,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: VyseDark.stroke),
      ),
      position: RelativeRect.fromLTRB(InterfaceScale.inApp(at).dx, InterfaceScale.inApp(at).dy, InterfaceScale.inApp(at).dx + 1, InterfaceScale.inApp(at).dy + 1),
      items: [
        if (nullable) _item('Any', null, value == null),
        for (final (v, l, n) in options) _item(l, n, v == value, value: v),
      ],
    );
    if (picked == null) return;
    onPick(picked is _Any ? null : picked as T);
  }

  PopupMenuItem<Object> _item(String label, int? count, bool on, {Object? value}) => PopupMenuItem<Object>(
    value: value ?? const _Any(),
    height: 38,
    child: SizedBox(
      width: 180,
      child: Row(
        children: [
          SizedBox(width: 22, child: on ? Icon(Icons.check_rounded, size: 16, color: VyseColors.accent) : null),
          Expanded(
            child: Text(label, style: TextStyle(fontSize: 13.5, fontWeight: on ? FontWeight.w700 : FontWeight.w500)),
          ),
          if (count != null) Text('$count', style: const TextStyle(fontSize: 12.5, color: VyseDark.textFaint, fontFeatures: [FontFeature.tabularFigures()])),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: () => _open(context),
    builder: (context, hovered, _) => AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      height: 34,
      padding: EdgeInsets.fromLTRB(icon == null ? 13 : 10, 0, 9, 0),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        color: active ? Colors.white.withValues(alpha: hovered ? .18 : .13) : Colors.white.withValues(alpha: hovered ? .08 : .04),
        border: Border.all(color: active ? Colors.white.withValues(alpha: .22) : VyseDark.stroke),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 16, color: active ? VyseDark.text : VyseDark.textDim), const SizedBox(width: 6)],
          Text(
            label,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: active ? VyseDark.text : VyseDark.textDim),
          ),
          const SizedBox(width: 3),
          Icon(Icons.expand_more_rounded, size: 17, color: active ? VyseDark.text : VyseDark.textFaint),
        ],
      ),
    ),
  );
}

class _Any {
  const _Any();
}

class _ClearButton extends StatelessWidget {
  const _ClearButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    builder: (context, hovered, _) => SizedBox(
      height: 34,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            'Clear',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: hovered ? VyseDark.text : VyseColors.accent),
          ),
        ),
      ),
    ),
  );
}

class _Primary extends StatelessWidget {
  const _Primary({required this.label, required this.onTap, this.icon = Icons.play_arrow_rounded, this.autofocus = false});
  final String label;
  final VoidCallback onTap;
  final IconData icon;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    autofocus: autofocus,
    builder: (context, hovered, pressed) => AnimatedScale(
      scale: pressed ? .97 : 1,
      duration: const Duration(milliseconds: 100),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        height: 42,
        padding: const EdgeInsets.fromLTRB(16, 0, 20, 0),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), color: hovered ? const Color(0xFFE6E7EE) : Colors.white),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 22, color: Colors.black),
            const SizedBox(width: 6),
            Text(
              label,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.black),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Secondary extends StatelessWidget {
  const _Secondary({required this.label, required this.onTap, this.autofocus = false});
  final String label;
  final VoidCallback onTap;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    autofocus: autofocus,
    builder: (context, hovered, pressed) => AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        color: Colors.white.withValues(alpha: hovered ? .16 : .09),
      ),
      child: Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
    ),
  );
}

class _Note extends StatelessWidget {
  const _Note({required this.title, required this.text, required this.actions});
  final String title;
  final String text;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Text(text, style: const TextStyle(fontSize: 13.5, color: VyseDark.textDim, height: 1.45)),
        const SizedBox(height: 16),
        Wrap(spacing: 10, runSpacing: 10, children: actions),
      ],
    ),
  );
}

class _Skeleton extends StatefulWidget {
  const _Skeleton();

  @override
  State<_Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<_Skeleton> with SingleTickerProviderStateMixin {
  late final _c = Lean.loop(AnimationController(vsync: this, duration: const Duration(milliseconds: 1000)), reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (context, _) {
      final a = .04 + .03 * Curves.easeInOut.transform(_c.value);
      Widget bar(double w, double h) => Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(4),
          color: Colors.white.withValues(alpha: a),
        ),
      );
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: const Color(0x0BFFFFFF)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              bar(120, 13),
              const SizedBox(height: 10),
              bar(260, 10),
              const SizedBox(height: 7),
              bar(200, 10),
              const SizedBox(height: 12),
              bar(170, 17),
            ],
          ),
        ),
      );
    },
  );
}
