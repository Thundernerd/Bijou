part of 'hero_carousel.dart';

class _Actions extends StatelessWidget {
  const _Actions({required this.media, required this.expandPlay});
  final Media media;
  final bool expandPlay;

  @override
  Widget build(BuildContext context) => classicLook ? _vyse(context) : _m3(context);

  Widget _m3(BuildContext context) => tvLook
      ? _tv(context)
      : Row(mainAxisSize: MainAxisSize.min, children: [
          _PlayButton(media: media, width: expandPlay ? 170 : 134),
          const SizedBox(width: 8),
          ValueListenableBuilder<Set<String>>(
            valueListenable: MyList.saved,
            builder: (context, saved, _) {
              final on = saved.contains(media.key);
              return M3IconButton(
                icon: on ? Icons.check_rounded : Icons.add_rounded,
                tooltip: on ? 'Remove from My List' : 'Add to My List',
                kind: M3IconKind.tonal,
                onTap: () => TrackerHub.myListToggle(media),
              );
            },
          ),
          const SizedBox(width: 8),
          M3IconButton(icon: Icons.info_outline_rounded, tooltip: 'Details', kind: M3IconKind.tonal, onTap: () => openDetails(context, media)),
        ]);

  Widget _vyse(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _PlayButton(media: media, width: expandPlay ? 170 : 134),
      const SizedBox(width: 8),
      Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: VyseColors.ink.withValues(alpha: .08),
          borderRadius: BorderRadius.circular(21),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ValueListenableBuilder<Set<String>>(
              valueListenable: MyList.saved,
              builder: (context, saved, _) {
                final on = saved.contains(media.key);
                return SquareIconButton(
                  icon: on ? Icons.check_rounded : Icons.add_rounded,
                  label: on ? 'Remove from My List' : 'Add to My List',
                  onTap: () => TrackerHub.myListToggle(media),
                );
              },
            ),
            const SizedBox(width: 2),
            SquareIconButton(
              icon: Icons.info_outline_rounded,
              label: 'Details',
              onTap: () => openDetails(context, media),
            ),
          ],
        ),
      ),
    ],
  );
}

extension on _Actions {
  Widget _tv(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        TvButton(
          label: 'Play',
          icon: Icons.play_arrow_rounded,
          minWidth: 96,
          focusNode: context.findAncestorStateOfType<HeroCarouselState>()?._play,
          onTap: () => openPlayer(context, media, episode: media.isTv ? const PlayerEpisode(season: 1, number: 1) : null),
        ),
        const SizedBox(width: 12),
        ValueListenableBuilder<Set<String>>(
          valueListenable: MyList.saved,
          builder: (context, saved, _) {
            final on = saved.contains(media.key);
            return TvIconButton(
              icon: on ? Icons.check_rounded : Icons.add_rounded,
              label: on ? 'Remove from My List' : 'Add to My List',
              onTap: () => TrackerHub.myListToggle(media),
            );
          },
        ),
        const SizedBox(width: 12),
        TvIconButton(icon: Icons.info_outline_rounded, label: 'Details', onTap: () => openDetails(context, media)),
      ]);
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({required this.media, required this.width});
  final Media media;
  final double width;

  @override
  Widget build(BuildContext context) => classicLook ? _vyse(context) : _m3(context);

  Widget _m3(BuildContext context) => SizedBox(
        width: width,
        child: M3Button(
          label: 'Play',
          icon: Icons.play_arrow_rounded,
          expand: true,
          onTap: () => openPlayer(context, media, episode: media.isTv ? const PlayerEpisode(season: 1, number: 1) : null),
        ),
      );

  Widget _vyse(BuildContext context) => Pressable(
    onTap: () => openPlayer(context, media, episode: media.isTv ? const PlayerEpisode(season: 1, number: 1) : null),
    builder: (context, hovered, pressed) => AnimatedScale(
      scale: pressed ? .96 : 1,
      duration: const Duration(milliseconds: 120),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: width,
        height: 42,
        decoration: BoxDecoration(
          color: VyseColors.pill(hovered),
          borderRadius: BorderRadius.circular(21),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: .35),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.play_arrow_rounded, color: VyseColors.onPill, size: 20),
            SizedBox(width: 6),
            Text(
              'Play',
              style: TextStyle(
                color: VyseColors.onPill,
                fontWeight: FontWeight.w600,
                fontSize: 13.5,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class SquareIconButton extends StatelessWidget {
  const SquareIconButton({
    super.key,
    required this.icon,
    required this.label,
    this.onTap,
    this.size = 34,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final double size;

  @override
  Widget build(BuildContext context) => Pressable(
    tooltip: label,
    onTap: onTap ?? () => comingSoon(context, label),
    builder: (context, hovered, pressed) => AnimatedScale(
      scale: pressed ? .9 : 1,
      duration: const Duration(milliseconds: 120),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: hovered ? Colors.white : Colors.transparent,
          shape: BoxShape.circle,
        ),
        child: Icon(
          icon,
          size: size * .52,
          color: hovered ? Colors.black : VyseColors.text,
        ),
      ),
    ),
  );
}

class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.index, required this.onTap});
  final int count;
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      for (var i = 0; i < count; i++)
        Pressable(
          onTap: () => onTap(i),
          // No dots for a D-pad: eight 4-pixel stops would be in the way of every trip down the page;
          // slides are browsed in the spotlight instead.
          focusable: false,
          builder: (context, hovered, _) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2.5, vertical: 6),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 420),
              curve: Curves.easeOutCubic,
              width: i == index ? 20 : 4,
              height: 4,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(2),
                color: VyseColors.ink.withValues(
                  alpha: i == index ? 1 : (hovered ? .7 : .32),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

class _KeyHints extends StatelessWidget {
  const _KeyHints();

  @override
  Widget build(BuildContext context) {
    // A TV is read from the sofa: 13 px, and every key the spotlight answers to (OK plays the slide shown: the
    // spotlight puts focus on Play). Down brings the rows back, so "more", not "back".
    final tv = tvLook;
    final style = TextStyle(
      fontSize: tv ? 13 : 11,
      color: tv ? VyseColors.textDim : VyseColors.textFaint,
      fontWeight: FontWeight.w500,
    );
    if (!tv) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Key('←'),
          SizedBox(width: 3),
          _Key('→'),
          Text('  to browse', style: style),
          SizedBox(width: 16),
          _Key('↓'),
          Text('  to go back', style: style),
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Key('←', tv: true),
        SizedBox(width: 4),
        _Key('→', tv: true),
        Text('  browse', style: style),
        SizedBox(width: 20),
        _Key('OK', tv: true),
        Text('  play', style: style),
        SizedBox(width: 20),
        _Key('↓', tv: true),
        Text('  more', style: style),
      ],
    );
  }
}

class _Key extends StatelessWidget {
  const _Key(this.glyph, {this.tv = false});
  final String glyph;
  final bool tv;

  @override
  Widget build(BuildContext context) => Container(
    constraints: BoxConstraints(minWidth: tv ? 22 : 17),
    height: tv ? 22 : 17,
    padding: tv ? const EdgeInsets.symmetric(horizontal: 4) : null,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(tv ? 5 : 4),
      border: Border.all(color: VyseColors.strokeHi),
    ),
    child: Text(
      glyph,
      style: TextStyle(
        fontSize: tv ? 12 : 9.5,
        fontWeight: tv ? FontWeight.w600 : null,
        color: VyseColors.textDim,
        height: 1,
      ),
    ),
  );
}
