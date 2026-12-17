part of 'person_page.dart';

class _Filmography extends StatefulWidget {
  const _Filmography({required this.credits});
  final Map<String, List<Credit>> credits;

  @override
  State<_Filmography> createState() => _FilmographyState();
}

class _FilmographyState extends State<_Filmography> {
  static const _preview = 25;
  late String _dept = widget.credits.keys.first;
  bool _all = false;

  /// Each department chip's stop, so Back to top can return to the one in use.
  final _chips = <String, FocusNode>{};
  final _toggle = FocusNode(debugLabel: 'filmography show all');

  @override
  void dispose() {
    for (final n in _chips.values) {
      n.dispose();
    }
    _toggle.dispose();
    super.dispose();
  }

  FocusNode _chip(String dept) => _chips.putIfAbsent(dept, () => FocusNode(debugLabel: 'filmography $dept'));

  /// Show all and Show less move their own button far up or down the page: keep it in view once laid out.
  void _showAll(bool all) {
    setState(() => _all = all);
    if (!tvLook) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _toggle.context;
      if (c != null && c.mounted && _toggle.hasFocus) DpadReveal.reveal(c);
    });
  }

  void _toTop() {
    _chip(_dept).requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _chip(_dept).context;
      if (c != null && c.mounted) DpadReveal.reveal(c);
    });
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.credits[_dept]!;
    final shown = _all ? list : list.take(_preview).toList();
    final rows = Column(children: [
      for (final (i, c) in shown.indexed)
        FadeSlideIn(
          key: ValueKey('$_dept/${c.media.key}'),
          delay: Duration(milliseconds: 18 * (i % _preview).clamp(0, 14)),
          offset: 8,
          child: _CreditRow(
            credit: c,
            showYear: i == 0 || _year(shown[i - 1]) != _year(c),
            divider: i > 0 && _year(shown[i - 1]) != _year(c),
          ),
        ),
    ]);

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 980),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Filmography', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: -.2)),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          // One rail: coming up from the list or down from Photos lands on the department in use.
          child: DpadRail(child: Row(children: [
            for (final e in widget.credits.entries)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Pressable(
                  focusNode: _chip(e.key),
                  railEntry: e.key == _dept,
                  onTap: () => setState(() {
                    _dept = e.key;
                    _all = false;
                  }),
                  builder: (context, hovered, _) {
                    final on = e.key == _dept;
                    return AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        color: on ? Colors.white : VyseColors.ink.withValues(alpha: hovered ? .1 : .04),
                      ),
                      child: Text.rich(
                        TextSpan(children: [
                          TextSpan(text: e.key),
                          TextSpan(
                            text: '  ${e.value.length}',
                            style: TextStyle(color: on ? Colors.black54 : VyseColors.textFaint, fontWeight: FontWeight.w500),
                          ),
                        ]),
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: on ? Colors.black : (hovered ? VyseColors.text : VyseColors.textDim),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ])),
        ),
        const SizedBox(height: 14),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          switchInCurve: Curves.easeOutCubic,
          transitionBuilder: (c, a) => FadeTransition(opacity: a, child: c),
          layoutBuilder: (current, previous) => Stack(alignment: Alignment.topLeft, children: [...previous, ?current]),
          child: Container(
            key: ValueKey(_dept),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: VyseColors.ink.withValues(alpha: .025),
              border: Border.all(color: VyseColors.stroke),
            ),
            padding: const EdgeInsets.symmetric(vertical: 6),
            // (at once on a TV, so Show all and Show less can keep their button in view)
            child: tvLook ? rows : AnimatedSize(duration: const Duration(milliseconds: 420), curve: Curves.easeInOutCubic, alignment: Alignment.topCenter, child: rows),
          ),
        ),
        if (list.length > _preview) ...[
          const SizedBox(height: 12),
          Center(
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              _Toggle(label: _all ? 'Show less' : 'Show all ${list.length}', focusNode: _toggle, onTap: () => _showAll(!_all)),
              // On a TV, from the end of a long list, a way back up without holding Up through every row.
              if (_all && tvLook) ...[
                const SizedBox(width: 10),
                _Toggle(label: 'Back to top', icon: Icons.arrow_upward_rounded, onTap: _toTop),
              ],
            ]),
          ),
        ],
      ]),
    );
  }

  static String _year(Credit c) => c.media.year ?? 'Upcoming';
}

class _Toggle extends StatelessWidget {
  const _Toggle({required this.label, required this.onTap, this.icon, this.focusNode});
  final String label;
  final IconData? icon;
  final VoidCallback onTap;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        focusNode: focusNode,
        builder: (context, hovered, _) => AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            color: VyseColors.ink.withValues(alpha: hovered ? .14 : .06),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 16), const SizedBox(width: 6)],
            Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
          ]),
        ),
      );
}

class _CreditRow extends StatelessWidget {
  const _CreditRow({required this.credit, required this.showYear, required this.divider});
  final Credit credit;
  final bool showYear;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final m = credit.media;
    final phone = Layout.isPhone(context);
    final role = [
      if (credit.role.isNotEmpty) credit.role,
      if (credit.episodes > 0) '${credit.episodes} ep${credit.episodes == 1 ? '' : 's'}',
    ].join('  ·  ');

    return Column(children: [
      if (divider) Container(height: 1, margin: const EdgeInsets.symmetric(horizontal: 14), color: VyseColors.stroke),
      Pressable(
        onTap: () => openDetails(context, m),
        builder: (context, hovered, _) => AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            color: hovered ? VyseColors.ink.withValues(alpha: .06) : Colors.transparent,
          ),
          child: Row(children: [
            SizedBox(
              width: phone ? 44 : 64,
              child: Text(showYear ? (m.year ?? '—') : '',
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: m.year == null ? VyseColors.accent : VyseColors.textDim,
                      fontFeatures: const [FontFeature.tabularFigures()])),
            ),
            Container(
              width: 34,
              height: 51,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(5), color: VyseColors.surfaceHi),
              clipBehavior: Clip.antiAlias,
              child: m.poster('w92') == null
                  ? Icon(Icons.movie_outlined, size: 14, color: VyseColors.textFaint)
                  : CachedNetworkImage(imageUrl: m.poster('w92')!, fit: BoxFit.cover, memCacheWidth: decodeWidth(context, 34), placeholder: (_, _) => const SizedBox()),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(m.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 13.5, fontWeight: FontWeight.w700, color: hovered ? VyseColors.text : VyseColors.textSoft)),
                if (role.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(role,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: VyseColors.textFaint)),
                ],
              ]),
            ),
            if (!phone) ...[
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: VyseColors.ink.withValues(alpha: .18)),
                ),
                child: Text(m.kind, style: TextStyle(fontSize: tvLook ? 12 : 10, fontWeight: FontWeight.w600, color: VyseColors.textDim)),
              ),
            ],
            const SizedBox(width: 12),
            SizedBox(
              width: 44,
              child: m.rating > 0
                  ? Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                      const Icon(Icons.star_rounded, size: 13, color: VyseColors.star),
                      const SizedBox(width: 2),
                      Text(m.rating.toStringAsFixed(1), style: TextStyle(fontSize: 12, color: VyseColors.textDim)),
                    ])
                  : null,
            ),
            AnimatedOpacity(
              opacity: hovered ? 1 : 0,
              duration: const Duration(milliseconds: 150),
              child: Padding(
                padding: EdgeInsets.only(left: 6),
                child: Icon(Icons.chevron_right_rounded, size: 18, color: VyseColors.textDim),
              ),
            ),
          ]),
        ),
      ),
    ]);
  }
}

class _RowSkeleton extends StatelessWidget {
  const _RowSkeleton();

  @override
  Widget build(BuildContext context) => Shimmer(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SkeletonBox(width: 80, height: 14, radius: 4),
          const SizedBox(height: 14),
          // (as many tiles as fit the width, up to 7: seven run 970 wide, more than a TV or a laptop gives)
          LayoutBuilder(builder: (context, box) {
            final n = ((box.maxWidth + 10) / 140).floor().clamp(1, 7);
            return Row(children: [
              for (var i = 0; i < n; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                const SkeletonBox(width: 130, height: 195, radius: 7),
              ],
            ]);
          }),
        ]),
      );
}
