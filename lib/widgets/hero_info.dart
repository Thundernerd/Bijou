part of 'hero_carousel.dart';

class _FoldingPoster extends StatelessWidget {
  const _FoldingPoster({
    required this.media,
    required this.width,
    required this.gap,
    required this.visible,
  });
  final Media media;
  final double width;
  final double gap;
  final bool visible;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: _morph,
    curve: _ease,
    width: visible ? width + gap : 0,
    height: width * 1.5,
    child: ClipRect(
      child: OverflowBox(
        alignment: Alignment.centerLeft,
        minWidth: width + gap,
        maxWidth: width + gap,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: Duration(milliseconds: visible ? 600 : 300),
          child: Padding(
            padding: EdgeInsets.only(right: gap),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 600),
              child: Container(
                key: ValueKey(media.id),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: .55),
                      blurRadius: 30,
                      offset: const Offset(0, 14),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: media.poster('w500') == null
                    ? ColoredBox(color: VyseColors.surface)
                    : CachedNetworkImage(
                        imageUrl: media.poster('w500')!,
                        httpHeaders: NetImage.effectiveHeaders(media.poster('w500')!),
                        fit: BoxFit.cover,
                        // (decoded as wide as it is drawn: an addon's poster can be 2000 pixels wide)
                        memCacheWidth: NetImage.decodeWidthFor(context, width),
                      ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _InfoBlock extends StatelessWidget {
  const _InfoBlock({
    required this.media,
    required this.width,
    required this.centered,
    required this.compact,
    required this.index,
    required this.count,
    required this.onDot,
  });

  final Media media;
  final double width;
  final bool centered;
  final bool compact;
  final int index;
  final int count;
  final ValueChanged<int> onDot;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: _morph,
    curve: _ease,
    width: width,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (Lean.on)
          _Details(key: ValueKey('${media.id}-$centered'), media: media, centered: centered, compact: compact)
        else
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 520),
          switchInCurve: Curves.easeOut,
          switchOutCurve: Curves.easeIn,
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.bottomCenter,
            children: [...previous, ?current],
          ),
          child: _Details(
            key: ValueKey('${media.id}-$centered'),
            media: media,
            centered: centered,
            compact: compact,
          ),
        ),
        const SizedBox(height: 20),
        AnimatedAlign(
          duration: _morph,
          curve: _ease,
          alignment: centered ? Alignment.center : Alignment.centerLeft,
          child: _Actions(media: media, expandPlay: compact),
        ),
        if (count > 0) ...[
          SizedBox(height: compact ? 22 : 30),
          _Dots(count: count, index: index, onTap: onDot),
        ],
      ],
    ),
  );
}

class _Details extends StatelessWidget {
  const _Details({
    super.key,
    required this.media,
    required this.centered,
    required this.compact,
  });
  final Media media;
  final bool centered;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final align = centered
        ? CrossAxisAlignment.center
        : CrossAxisAlignment.start;
    final textAlign = centered ? TextAlign.center : TextAlign.start;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: align,
      children: [
        _Title(media: media, centered: centered, compact: compact),
        const SizedBox(height: 14),
        _Meta(media: media),
        const SizedBox(height: 12),
        ValueListenableBuilder<bool>(
          valueListenable: AppSettings.hideSpoilers,
          builder: (context, hide, _) => Text(
            hide ? 'Synopsis hidden (Spoiler guard)' : media.overview,
            maxLines: centered || tvLook ? 2 : 3,
            overflow: TextOverflow.ellipsis,
            textAlign: textAlign,
            style: TextStyle(
              color: tvLook ? Theme.of(context).colorScheme.onSurfaceVariant : VyseColors.textDim,
              fontSize: compact ? 13 : 14,
              height: tvLook ? 1.45 : 1.6,
              shadows: const [Shadow(color: Colors.black54, blurRadius: 12)],
            ),
          ),
        ),
      ],
    );
  }
}

class _Title extends StatelessWidget {
  const _Title({
    required this.media,
    required this.centered,
    required this.compact,
  });
  final Media media;
  final bool centered;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      media.title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: centered ? TextAlign.center : TextAlign.start,
      style: TextStyle(
        fontSize: compact ? 32 : (tvLook ? 36 : (centered ? 46 : 48)),
        height: tvLook ? 1.12 : 1.04,
        fontWeight: tvLook ? FontWeight.w700 : FontWeight.w800,
        letterSpacing: compact ? -.9 : (tvLook ? -.5 : -1.4),
        shadows: const [Shadow(color: Colors.black45, blurRadius: 24)],
      ),
    );
    if (!centered) return text;

    return FutureBuilder<String?>(
      future: HomeFeed.instance.logo(media),
      builder: (context, snap) {
        final url = snap.data;
        if (url == null) return text;
        final maxWidth = compact ? 280.0 : 460.0;
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: compact ? 96 : 150,
            maxWidth: maxWidth,
          ),
          child: CachedNetworkImage(
            imageUrl: url,
            fit: BoxFit.contain,
            memCacheWidth: NetImage.decodeWidthFor(context, maxWidth),
            fadeInDuration: const Duration(milliseconds: 300),
            placeholder: (_, _) => text,
            errorWidget: (_, _, _) => text,
          ),
        );
      },
    );
  }
}

class _Meta extends StatelessWidget {
  const _Meta({required this.media});
  final Media media;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: AppSettings.hideSpoilers,
    builder: (context, hide, _) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!hide) ...[
          const Icon(Icons.star_rounded, color: VyseColors.star, size: 15),
          const SizedBox(width: 3),
          Text(
            media.rating.toStringAsFixed(1),
            style: const TextStyle(
              color: VyseColors.star,
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
        ],
        if (media.year != null) ...[
          if (!hide) const SizedBox(width: 12),
          Text(
            media.year!,
            style: TextStyle(color: VyseColors.textDim, fontSize: 13),
        ),
      ],
      const SizedBox(width: 12),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: VyseColors.ink.withValues(alpha: .3)),
        ),
        child: Text(
          media.kind,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: VyseColors.textDim,
          ),
        ),
      ),
      ],
    ),
  );
}
