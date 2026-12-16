part of 'player_page.dart';

class _MiniPlayer extends StatefulWidget {
  const _MiniPlayer({required this.video, required this.playing, required this.onTogglePause, required this.onExpand});
  final Widget video;
  final bool playing;
  final VoidCallback onTogglePause;
  final Future<void> Function() onExpand;

  @override
  State<_MiniPlayer> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends State<_MiniPlayer> {
  bool _hover = false;

  final _within = FocusNode(debugLabel: 'small player', canRequestFocus: false, skipTraversal: true);

  @override
  void dispose() {
    _within.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shown = _hover || (_within.hasFocus && InputModeTracker.isKeyboardMode(context));
    return Focus(
      focusNode: _within,
      onFocusChange: (_) => setState(() {}),
      child: _face(shown),
    );
  }

  Widget _face(bool shown) => MouseRegion(
    onEnter: (_) => setState(() => _hover = true),
    onExit: (_) => setState(() => _hover = false),
    child: Stack(
      fit: StackFit.expand,
      children: [
        widget.video,
        DragToMoveArea(
          child: GestureDetector(behavior: HitTestBehavior.translucent, onDoubleTap: widget.onExpand, child: const SizedBox.expand()),
        ),
        IgnorePointer(
          ignoring: !shown,
          child: AnimatedOpacity(
            opacity: shown ? 1 : 0,
            duration: const Duration(milliseconds: 160),
            child: Stack(
              children: [
                const Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.center, colors: [Color(0x99000000), Color(0x00000000)]),
                    ),
                  ),
                ),
                Positioned(
                  top: 6,
                  right: 6,
                  child: Row(
                    children: [
                      _MiniButton(icon: widget.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, tip: widget.playing ? 'Pause' : 'Play', onTap: widget.onTogglePause),
                      const SizedBox(width: 4),
                      _MiniButton(icon: Icons.open_in_full_rounded, tip: 'Back to the full window', onTap: () => widget.onExpand()),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class _MiniButton extends StatelessWidget {
  const _MiniButton({required this.icon, required this.tip, required this.onTap, this.size = 34, this.start = false});
  final IconData icon;
  final String tip;
  final VoidCallback onTap;
  final double size;

  final bool start;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tip,
    child: Pressable(
      onTap: onTap,
      autofocus: start,
      builder: (context, hovered, _) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: hovered ? .7 : .5)),
        child: Icon(icon, size: size * .56, color: Colors.white),
      ),
    ),
  );
}

class _MiniWindow extends StatefulWidget {
  const _MiniWindow({
    required this.video,
    required this.busy,
    required this.playing,
    required this.position,
    required this.duration,
    required this.onTogglePause,
    required this.onRestore,
    required this.onClose,
    this.cover,
    this.error,
    this.next,
  });
  final Widget video;
  final Widget? cover;
  final bool busy;
  final String? error;
  final bool playing;
  final ValueListenable<Duration> position;
  final ValueListenable<Duration> duration;
  final VoidCallback onTogglePause;
  final VoidCallback onRestore;
  final VoidCallback onClose;
  final Widget? next;

  @override
  State<_MiniWindow> createState() => _MiniWindowState();
}

class _MiniWindowState extends State<_MiniWindow> {
  bool _show = false;
  Timer? _hide;

  final _within = FocusNode(debugLabel: 'mini player', canRequestFocus: false, skipTraversal: true);
  bool get _held => _within.hasFocus && InputModeTracker.currentMode == InputMode.keyboard;

  void _onFocus(bool inside) {
    if (_held) {
      _hide?.cancel();
      if (!_show) setState(() => _show = true);
    } else if (!inside) {
      _conceal();
    }
  }

  void _reveal() {
    _hide?.cancel();
    if (!_show) setState(() => _show = true);
    _hide = Timer(const Duration(seconds: 3), _conceal);
  }

  void _conceal() {
    _hide?.cancel();
    if (_held) return;
    if (mounted && _show) setState(() => _show = false);
  }

  @override
  void dispose() {
    _hide?.cancel();
    _within.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _within,
    onFocusChange: _onFocus,
    child: _window(context),
  );

  Widget _window(BuildContext context) => MouseRegion(
    onEnter: (_) => _reveal(),
    onHover: (_) => _reveal(),
    onExit: (_) => _conceal(),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _show ? _conceal() : _reveal(),
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.video,
          ?widget.cover,
          if (widget.busy)
            const Center(
              child: SizedBox.square(dimension: 26, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white, strokeCap: StrokeCap.round)),
            )
          else if (widget.error != null)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  widget.error!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 11.5, color: VyseDark.textDim),
                ),
              ),
            ),
          // only the buttons fade: a fade over the picture itself would hide it (see VyseVideo)
          IgnorePointer(
            ignoring: !_show,
            child: AnimatedOpacity(
              opacity: _show ? 1 : 0,
              duration: const Duration(milliseconds: 160),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const ColoredBox(color: Color(0x73000000)),
                  Positioned(top: 6, left: 6, child: _MiniButton(icon: Icons.open_in_full_rounded, tip: 'Back to full size', onTap: widget.onRestore)),
                  Positioned(top: 6, right: 6, child: _MiniButton(icon: Icons.close_rounded, tip: 'Close', onTap: widget.onClose)),
                  Center(
                    child: _MiniButton(
                      icon: widget.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      tip: widget.playing ? 'Pause' : 'Play',
                      size: 44,
                      start: true,
                      onTap: () {
                        widget.onTogglePause();
                        _reveal();
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (widget.next != null) Positioned(right: 6, bottom: 8, child: widget.next!),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              child: ValueListenableBuilder<Duration>(
                valueListenable: widget.position,
                builder: (context, p, _) {
                  final d = widget.duration.value.inMilliseconds;
                  return LinearProgressIndicator(
                    value: d <= 0 ? 0 : (p.inMilliseconds / d).clamp(0.0, 1.0),
                    minHeight: 2.5,
                    color: VyseColors.accent,
                    backgroundColor: const Color(0x33FFFFFF),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _MiniNext extends StatefulWidget {
  const _MiniNext({super.key, required this.label, required this.auto, required this.onPlay});
  final String label;
  final bool auto;
  final VoidCallback onPlay;

  @override
  State<_MiniNext> createState() => _MiniNextState();
}

class _MiniNextState extends State<_MiniNext> with SingleTickerProviderStateMixin {
  // a clock, not a flourish: it keeps its length where animations are cut short (core/lean.dart)
  late final _timer = AnimationController(vsync: this, duration: upNextWait, animationBehavior: AnimationBehavior.preserve);

  @override
  void initState() {
    super.initState();
    _timer.addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.onPlay();
    });
    if (widget.auto) _timer.forward();
  }

  @override
  void didUpdateWidget(_MiniNext old) {
    super.didUpdateWidget(old);
    if (widget.auto && !old.auto) _timer.forward(from: 0);
    if (!widget.auto && old.auto) _timer.reset();
  }

  @override
  void dispose() {
    _timer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Pressable(
    tooltip: 'Play the next episode',
    onTap: widget.onPlay,
    builder: (context, hovered, _) => Container(
      padding: const EdgeInsets.fromLTRB(6, 5, 10, 5),
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: hovered ? .88 : .72), borderRadius: BorderRadius.circular(16)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: 20,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (widget.auto)
                  AnimatedBuilder(
                    animation: _timer,
                    builder: (context, _) => CircularProgressIndicator(value: _timer.value, strokeWidth: 2, color: VyseColors.accent, backgroundColor: const Color(0x33FFFFFF)),
                  ),
                const Icon(Icons.skip_next_rounded, size: 14, color: Colors.white),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Text(widget.label, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Colors.white)),
        ],
      ),
    ),
  );
}
