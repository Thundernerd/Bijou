part of 'anime_page.dart';

/// Browse | Seasonal, at the Anime tab's root.
class _ViewSwitch extends StatelessWidget {
  const _ViewSwitch({required this.view, required this.onChanged});
  final AnimeView view;
  final ValueChanged<AnimeView> onChanged;

  static const _labels = {AnimeView.browse: 'Browse', AnimeView.seasonal: 'Seasonal'};

  // (neither form is where the page starts: that stays the selected sort, as on Browse before)
  @override
  Widget build(BuildContext context) => tvLook
      ? TvTabRow(
          tabs: [for (final v in AnimeView.values) _labels[v]!],
          selected: view.index,
          onSelect: (i) => onChanged(AnimeView.values[i]),
          selectOnFocus: false,
          startsPage: false,
        )
      : Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: VyseColors.ink.withValues(alpha: .05),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: VyseColors.ink.withValues(alpha: .06)),
          ),
          child: DpadRail(
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              for (final v in AnimeView.values)
                Semantics(
                  selected: v == view,
                  button: true,
                  child: Pressable(
                    onTap: () => onChanged(v),
                    railEntry: v == view,
                    builder: (context, hovered, pressed) {
                      final on = v == view;
                      return AnimatedContainer(
                        duration: Lean.time(const Duration(milliseconds: 220)),
                        curve: Curves.easeOutCubic,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(9),
                          color: on ? VyseColors.surfaceHi : VyseColors.ink.withValues(alpha: hovered ? .05 : 0),
                          boxShadow: on && !Lean.weak ? [BoxShadow(color: Colors.black.withValues(alpha: .35), blurRadius: 10, offset: const Offset(0, 3))] : null,
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          AnimatedContainer(
                            duration: Lean.time(const Duration(milliseconds: 220)),
                            width: on ? 6 : 0,
                            height: 6,
                            margin: EdgeInsets.only(right: on ? 7 : 0),
                            decoration: BoxDecoration(color: VyseColors.accent, shape: BoxShape.circle),
                          ),
                          Text(
                            _labels[v]!,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: on ? FontWeight.w700 : FontWeight.w600,
                              color: on || hovered ? VyseColors.text : VyseColors.textDim,
                            ),
                          ),
                        ]),
                      );
                    },
                  ),
                ),
            ]),
          ),
        );
}

/// ‹ Fall 2026 ›  and This season when another season shows. An arrow at its limit stays in place, dimmed.
class _SeasonStepper extends StatelessWidget {
  const _SeasonStepper({
    required this.season,
    required this.onStep,
    required this.onThisSeason,
    required this.prevFocus,
    required this.nextFocus,
    required this.thisFocus,
  });
  final AnimeSeason season;
  final ValueChanged<AnimeSeason> onStep;
  final VoidCallback onThisSeason;
  final FocusNode prevFocus, nextFocus, thisFocus;

  static const _dim = .35;

  @override
  Widget build(BuildContext context) {
    final style = tvLook
        ? Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()])
        : const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()]);
    // (as wide as the widest label, so the arrows don't move as it changes)
    final widest = TextPainter(
      text: TextSpan(text: 'Summer 8888', style: style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final label = Semantics(
      liveRegion: true,
      child: Container(
        constraints: BoxConstraints(minWidth: widest.width.ceilToDouble()),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.center,
        child: Text(season.label, style: style, maxLines: 1),
      ),
    );
    widest.dispose();
    Widget arrow({required bool back}) {
      final can = back ? season.hasPrevious : season.hasNext;
      final to = back ? season.previous : season.next;
      final name = back ? 'Previous season' : 'Next season';
      final icon = back ? Icons.chevron_left_rounded : Icons.chevron_right_rounded;
      final tap = can ? () => onStep(to) : null;
      return AnimatedOpacity(
        opacity: can ? 1 : _dim,
        duration: Lean.time(const Duration(milliseconds: 160)),
        child: tvLook
            ? TvIconButton(icon: icon, label: name, focusNode: back ? prevFocus : nextFocus, onTap: tap)
            : _RoundButton(icon: icon, tooltip: name, focusNode: back ? prevFocus : nextFocus, onTap: tap),
      );
    }

    final steps = Row(mainAxisSize: MainAxisSize.min, children: [arrow(back: true), label, arrow(back: false)]);
    // On a TV it sits at the right, under the views, so Down from Seasonal comes to it and then to Filters: This
    // season goes first there, so the arrows stay put. Off a TV it follows the views, and This season goes under the
    // arrows where a phone has no room beside them.
    return DpadRail(
      child: tvLook
          ? Row(mainAxisSize: MainAxisSize.min, children: [
              if (!season.isCurrent) ...[
                TvButton.outlined(icon: Icons.today_rounded, label: 'This season', focusNode: thisFocus, onTap: onThisSeason),
                const SizedBox(width: 12),
              ],
              steps,
            ])
          : Wrap(spacing: 12, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
              steps,
              if (!season.isCurrent) _ThisSeasonButton(focusNode: thisFocus, onTap: onThisSeason),
            ]),
    );
  }
}

class _ThisSeasonButton extends StatelessWidget {
  const _ThisSeasonButton({required this.focusNode, required this.onTap});
  final FocusNode focusNode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        focusNode: focusNode,
        builder: (context, hovered, pressed) => AnimatedScale(
          scale: pressed ? .94 : 1,
          duration: const Duration(milliseconds: 120),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              color: VyseColors.ink.withValues(alpha: hovered ? .14 : .07),
              border: Border.all(color: VyseColors.stroke),
            ),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.today_rounded, size: 16),
              SizedBox(width: 6),
              Text('This season', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      );
}
