part of 'my_list_page.dart';

class _PickForMe extends StatefulWidget {
  const _PickForMe({required this.pool, required this.progress, required this.onPlay, required this.onDetails});
  final List<SavedTitle> pool;
  final Map<String, WatchEntry> progress;
  final void Function(Media media, WatchEntry? progress) onPlay;
  final ValueChanged<Media> onDetails;

  @override
  State<_PickForMe> createState() => _PickForMeState();
}

class _PickForMeState extends State<_PickForMe> {
  final _rand = math.Random();
  late int _i = _rand.nextInt(widget.pool.length);
  bool _spinning = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _spin();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _spin() {
    setState(() => _spinning = true);
    var step = 0;
    const steps = 16;
    void tick() {
      if (!mounted) return;
      setState(() => _i = widget.pool.length == 1 ? 0 : (_i + 1 + _rand.nextInt(widget.pool.length - 1)) % widget.pool.length);
      step++;
      if (step >= steps) {
        setState(() => _spinning = false);
        return;
      }
      _timer = Timer(Duration(milliseconds: 55 + (step * step * 2.4).round()), tick);
    }

    tick();
  }

  VoidCallback _settled(VoidCallback action) => () {
        if (!_spinning) action();
      };

  @override
  Widget build(BuildContext context) {
    final phone = Layout.isPhone(context);
    final s = widget.pool[_i];
    final m = s.media;
    final p = widget.progress[m.key];
    final posterW = phone ? 170.0 : 210.0;
    return Center(
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: phone ? MediaQuery.sizeOf(context).width - 40 : 420,
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 22),
          decoration: BoxDecoration(
            color: VyseColors.bg.withValues(alpha: 0.97),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: VyseColors.ink.withValues(alpha: .08)),
            boxShadow: Lean.weak ? null : [BoxShadow(color: VyseColors.accent.withValues(alpha: _spinning ? .1 : .25), blurRadius: 40)],
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(
              _spinning ? 'Picking…' : 'Tonight, watch',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.4, color: VyseColors.accent),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: posterW,
              height: posterW * 1.5,
              child: AnimatedSwitcher(
                duration: Duration(milliseconds: _spinning ? 90 : 300),
                transitionBuilder: (child, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(position: Tween(begin: const Offset(0, .06), end: Offset.zero).animate(a), child: child),
                ),
                child: ClipRRect(
                  key: ValueKey(_i),
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox.expand(child: _img(m.poster())),
                ),
              ),
            ),
            const SizedBox(height: 16),
            AnimatedOpacity(
              opacity: _spinning ? .35 : 1,
              duration: const Duration(milliseconds: 200),
              child: Column(children: [
                Text(m.title, textAlign: TextAlign.center, maxLines: 2, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900, letterSpacing: -.3)),
                const SizedBox(height: 4),
                Text(
                  [m.kind, if (m.year != null) m.year!, if (m.rating > 0) '★ ${m.rating.toStringAsFixed(1)}', if (p != null) _left(p.left)].join('  ·  '),
                  style: TextStyle(fontSize: 12.5, color: VyseColors.textDim),
                ),
              ]),
            ),
            const SizedBox(height: 18),
            // IgnorePointer stops taps only; focus stays on these buttons through the spin, so OK is
            // dropped by _settled until the pick lands (else it plays whichever title is passing).
            IgnorePointer(
              ignoring: _spinning,
              child: AnimatedOpacity(
                opacity: _spinning ? .3 : 1,
                duration: const Duration(milliseconds: 200),
                child: Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
                  _DialogButton(
                    icon: Icons.play_arrow_rounded,
                    label: p == null ? 'Play' : 'Resume',
                    primary: true,
                    onTap: _settled(() => widget.onPlay(m, p)),
                  ),
                  _DialogButton(
                    icon: Icons.info_outline_rounded,
                    label: 'Details',
                    onTap: _settled(() => widget.onDetails(m)),
                  ),
                  if (widget.pool.length > 1) _DialogButton(icon: Icons.casino_rounded, label: 'Spin again', onTap: _settled(_spin)),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _DialogButton extends StatelessWidget {
  const _DialogButton({required this.icon, required this.label, required this.onTap, this.primary = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    builder: (context, hovered, pressed) => AnimatedScale(
      scale: pressed ? .95 : 1,
      duration: const Duration(milliseconds: 120),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          color: primary ? (hovered ? Colors.white : VyseColors.ink.withValues(alpha: .92)) : VyseColors.ink.withValues(alpha: hovered ? .14 : .08),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 18, color: primary ? Colors.black : Colors.white),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: primary ? Colors.black : Colors.white)),
        ]),
      ),
    ),
  );
}
