part of 'person_page.dart';

class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.media, required this.scroll});
  final Media? media;
  final ScrollController scroll;

  @override
  Widget build(BuildContext context) {
    final bg = VyseColors.bg;
    return Stack(fit: StackFit.expand, children: [
      ScrollVeil(
        scroll: scroll,
        base: .7,
        builder: (context, dim) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 900),
        child: media?.backdrop() == null
            ? const SizedBox.expand(key: ValueKey('none'))
            : CachedNetworkImage(
                key: ValueKey(media!.key),
                imageUrl: media!.backdrop()!,
                fit: BoxFit.cover,
                alignment: const Alignment(.4, -.3),
                memCacheWidth: screenDecodeWidth(context),
                fadeInDuration: const Duration(milliseconds: 600),
                // Dimmed through the picture's colour filter rather than one more full-screen layer to blend.
                color: dim,
                colorBlendMode: BlendMode.srcOver,
              ),
      ),
      ),
      Scrim.left(alphas: [.8, .25, 0], stops: [0, .5, .85]),
      Scrim.bottom(alphas: [1, .6, 0], stops: [0, .35, .7]),
      if (!Lean.on)
        IgnorePointer(
        child: ListenableBuilder(
          listenable: scroll,
          builder: (context, _) {
            final t = scroll.hasClients ? (scroll.offset / 500).clamp(0.0, 1.0) : 0.0;
            return ColoredBox(color: bg.withValues(alpha: .55 * t));
          },
        ),
      ),
    ]);
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.person, required this.details, required this.heroTag, this.facts = true});
  final Person person;
  final PersonDetails? details;
  final String? heroTag;

  /// Off on a TV, where the page puts the facts below Known for.
  final bool facts;

  @override
  Widget build(BuildContext context) {
    final ff = Layout.of(context);
    final info = _Info(person: person, details: details);
    final facts = this.facts ? _Facts(details: details) : null;
    switch (ff) {
      case FormFactor.desktop:
        final w = MediaQuery.sizeOf(context).width;
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _Portrait(person: person, heroTag: heroTag, width: (w * .15).clamp(190.0, 250.0)),
          const SizedBox(width: 32),
          Expanded(child: info),
          const SizedBox(width: 32),
          if (facts != null) SizedBox(width: (w * .23).clamp(270.0, 340.0), child: facts),
        ]);
      case FormFactor.tablet:
        final top = Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // (a little smaller on a TV, so the name and Known for under it fit one screen)
          _Portrait(person: person, heroTag: heroTag, width: tvLook ? 140 : 170),
          const SizedBox(width: 26),
          Expanded(child: info),
        ]);
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // (on a TV, Read more shows the photo and name with it: centred on its own, the page
          // scrolled the top of them away on landing)
          if (tvLook) DpadRevealBlock(child: top) else top,
          if (facts != null) ...[const SizedBox(height: 26), facts],
        ]);
      case FormFactor.phone:
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            _Portrait(person: person, heroTag: heroTag, width: 118),
            const SizedBox(width: 16),
            Expanded(child: _NameBlock(person: person, details: details, compact: true)),
          ]),
          const SizedBox(height: 16),
          _Bio(details: details),
          const SizedBox(height: 16),
          _Links(person: person, details: details),
          if (facts != null) ...[const SizedBox(height: 22), facts],
        ]);
    }
  }
}

class _Portrait extends StatelessWidget {
  const _Portrait({required this.person, required this.heroTag, required this.width});
  final Person person;
  final String? heroTag;
  final double width;

  @override
  Widget build(BuildContext context) {
    final small = person.photo;
    final portrait = Container(
      width: width,
      height: width * 1.5,
      decoration: BoxDecoration(
        color: VyseColors.surfaceHi,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .55), blurRadius: 34, offset: const Offset(0, 16))],
      ),
      clipBehavior: Clip.antiAlias,
      child: person.photoLarge == null
          ? Icon(Icons.person_rounded, size: width * .4, color: VyseColors.textFaint)
          : CachedNetworkImage(
              imageUrl: person.photoLarge!,
              fit: BoxFit.cover,
              memCacheWidth: decodeWidth(context, width),
              fadeInDuration: Duration.zero,
              // The search / cast tile already cached the small copy.
              placeholder: (_, _) => small == null ? const SizedBox() : Image(image: NetImage.copyFor(context, small, width), fit: BoxFit.cover),
            ),
    );
    if (heroTag == null) return FadeSlideIn(offset: 14, child: portrait);
    return Hero(tag: heroTag!, child: portrait);
  }
}

class _Info extends StatelessWidget {
  const _Info({required this.person, required this.details});
  final Person person;
  final PersonDetails? details;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _NameBlock(person: person, details: details),
        const SizedBox(height: 18),
        _Bio(details: details),
        // (not on a TV: with no browser there, IMDb and the socials only answered "You don't have
        // an app that can do this", and a copied link has nowhere to go)
        if (!tvLook) ...[
          const SizedBox(height: 20),
          _Links(person: person, details: details),
        ],
      ]);
}

class _NameBlock extends StatelessWidget {
  const _NameBlock({required this.person, required this.details, this.compact = false});
  final Person person;
  final PersonDetails? details;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final d = details;
    final dim = TextStyle(color: VyseColors.textSoft, fontSize: 13);
    final bits = <String>[
      if (d != null && d.person.department.isNotEmpty) d.person.department,
      if (d?.age != null) d!.deathday != null ? '${d.birthday!.year} – ${d.deathday!.year} (${d.age})' : 'Age ${d.age}',
      if (d?.birthplace != null && !compact) d!.birthplace!,
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      FadeSlideIn(
        delay: const Duration(milliseconds: 60),
        offset: 12,
        child: Text(person.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: compact ? 26 : 38,
              height: 1.05,
              fontWeight: FontWeight.w800,
              letterSpacing: compact ? -.6 : -1.2,
              shadows: const [Shadow(color: Colors.black45, blurRadius: 20)],
            )),
      ),
      const SizedBox(height: 10),
      AnimatedSize(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topLeft,
        child: bits.isEmpty
            ? const SizedBox(width: double.infinity, height: 18)
            : FadeSlideIn(
                offset: 8,
                child: Wrap(spacing: 8, runSpacing: 6, children: [
                  for (var i = 0; i < bits.length; i++) ...[
                    if (i > 0) Text('·', style: TextStyle(color: VyseColors.textFaint, fontSize: 13)),
                    Text(bits[i], style: dim),
                  ],
                ]),
              ),
      ),
      if (d != null) ...[
        const SizedBox(height: 12),
        FadeSlideIn(
          offset: 6,
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            _Stat(icon: Icons.movie_filter_outlined, label: '${d.creditCount} credits'),
            if (d.knownFor.isNotEmpty) _Stat(icon: Icons.local_fire_department_outlined, label: d.knownFor.first.title),
          ]),
        ),
      ],
    ]);
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), color: VyseColors.ink.withValues(alpha: .08)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 13, color: VyseColors.accent),
          const SizedBox(width: 5),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220),
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: tvLook ? 12 : 11.5, fontWeight: FontWeight.w600, color: VyseColors.textDim)),
          ),
        ]),
      );
}

class _Bio extends StatefulWidget {
  const _Bio({required this.details});
  final PersonDetails? details;

  @override
  State<_Bio> createState() => _BioState();
}

class _BioState extends State<_Bio> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final d = widget.details;
    if (d == null) {
      return Shimmer(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final w in const [1.0, .96, .9, .7])
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: FractionallySizedBox(widthFactor: w, child: const SkeletonBox(width: double.infinity, height: 11, radius: 4)),
            ),
        ]),
      );
    }
    final text = d.biography.isEmpty ? 'No biography yet.' : d.biography;
    final style = TextStyle(color: VyseColors.textSoft, fontSize: 14, height: 1.65);
    return FadeSlideIn(
      offset: 10,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 700),
        child: LayoutBuilder(builder: (context, c) {
          final painter = TextPainter(
            text: TextSpan(text: text, style: style),
            maxLines: 5,
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: c.maxWidth);
          final long = painter.didExceedMaxLines;
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            AnimatedSize(
              duration: const Duration(milliseconds: 380),
              curve: Curves.easeInOutCubic,
              alignment: Alignment.topLeft,
              child: Text(text, style: style, maxLines: _open ? null : 5, overflow: _open ? null : TextOverflow.fade),
            ),
            if (long)
              // On a TV the page starts here, with the name and photo still in view (without a
              // long biography it starts on Known for, below).
              DpadStart(
                start: tvLook,
                child: Pressable(
                  onTap: () => setState(() => _open = !_open),
                  // The ring round the words evenly, not round the gap above them.
                  focusInset: const EdgeInsets.fromLTRB(-8, 2, -6, -4),
                  builder: (context, hovered, _) => Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(_open ? 'Show less' : 'Read more',
                          style: TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.w700, color: hovered ? VyseColors.text : VyseColors.accent)),
                      AnimatedRotation(
                        turns: _open ? .5 : 0,
                        duration: const Duration(milliseconds: 300),
                        child: Icon(Icons.expand_more_rounded, size: 18, color: hovered ? VyseColors.text : VyseColors.accent),
                      ),
                    ]),
                  ),
                ),
              ),
          ]);
        }),
      ),
    );
  }
}

class _Links extends StatelessWidget {
  const _Links({required this.person, required this.details});
  final Person person;
  final PersonDetails? details;

  @override
  Widget build(BuildContext context) {
    final d = details;
    return FadeSlideIn(
      delay: const Duration(milliseconds: 160),
      offset: 8,
      child: Wrap(spacing: 8, runSpacing: 8, children: [
        if (d?.imdbId != null) _LinkPill(label: 'IMDb', icon: Icons.open_in_new_rounded, url: 'https://www.imdb.com/name/${d!.imdbId}'),
        if (d?.instagram != null)
          _LinkPill(label: 'Instagram', icon: Icons.camera_alt_outlined, url: 'https://instagram.com/${d!.instagram}'),
        if (d?.twitter != null) _LinkPill(label: 'X', icon: Icons.alternate_email_rounded, url: 'https://x.com/${d!.twitter}'),
        if (d?.tiktok != null) _LinkPill(label: 'TikTok', icon: Icons.music_note_rounded, url: 'https://www.tiktok.com/@${d!.tiktok}'),
        _LinkPill(
          label: 'Share',
          icon: Icons.ios_share_rounded,
          onTap: () {
            Clipboard.setData(ClipboardData(text: person.tmdbUrl));
            showToast(context, const Text('Link copied to clipboard', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                icon: Icons.link_rounded);
          },
        ),
      ]),
    );
  }
}

class _LinkPill extends StatelessWidget {
  const _LinkPill({required this.label, required this.icon, this.url, this.onTap});
  final String label;
  final IconData icon;
  final String? url;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap ?? () => launchUrl(Uri.parse(url!), mode: LaunchMode.externalApplication),
        builder: (context, hovered, pressed) => AnimatedScale(
          scale: pressed ? .95 : 1,
          duration: const Duration(milliseconds: 120),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 13),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              color: VyseColors.ink.withValues(alpha: hovered ? .14 : .06),
              border: Border.all(color: VyseColors.ink.withValues(alpha: hovered ? .22 : .08)),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 15, color: VyseColors.text),
              const SizedBox(width: 6),
              Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5)),
            ]),
          ),
        ),
      );
}

class _Facts extends StatelessWidget {
  const _Facts({required this.details});
  final PersonDetails? details;

  @override
  Widget build(BuildContext context) {
    final d = details;
    final rows = d == null
        ? const <(String, String)>[]
        : [
            if (d.person.department.isNotEmpty) ('Known for', d.person.department),
            if (d.birthday != null) ('Born', fmtDate(d.birthday!)),
            if (d.deathday != null) ('Died', fmtDate(d.deathday!)),
            if (d.birthplace != null) ('Birthplace', d.birthplace!),
            ('Credits', '${d.creditCount}'),
            if (d.alsoKnownAs.isNotEmpty) ('Also known as', d.alsoKnownAs.join(', ')),
          ];
    return FadeSlideIn(
      delay: const Duration(milliseconds: 150),
      offset: 0,
      dx: Layout.of(context) == FormFactor.desktop ? 24 : 0,
      child: Glass(
        radius: 14,
        opacity: .5,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: d == null
              ? Shimmer(
                  child: Column(children: [
                    for (var i = 0; i < 5; i++)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        child: Row(children: [
                          const SkeletonBox(width: 60, height: 10, radius: 4),
                          const Spacer(),
                          SkeletonBox(width: 80.0 + (i % 3) * 20, height: 10, radius: 4),
                        ]),
                      ),
                  ]),
                )
              : Column(children: [
                  for (final (i, row) in rows.indexed)
                    FadeSlideIn(
                      delay: Duration(milliseconds: 25 * i),
                      offset: 6,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6.5),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          SizedBox(
                            width: 96,
                            child: Text(row.$1, style: TextStyle(fontSize: 12, color: VyseColors.textFaint)),
                          ),
                          Expanded(child: _FactValue(label: row.$1, text: row.$2)),
                        ]),
                      ),
                    ),
                ]),
        ),
      ),
    );
  }
}

/// A fact cut at three lines. On a TV, when it is cut, it is a stop that opens the whole of it
/// (a long Also known as had nowhere else to be read).
class _FactValue extends StatelessWidget {
  const _FactValue({required this.label, required this.text});
  final String label;
  final String text;

  static const _lines = 3;
  static const _style = TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600);

  @override
  Widget build(BuildContext context) {
    final shown = Text(text, textAlign: TextAlign.right, maxLines: _lines, overflow: TextOverflow.ellipsis, style: _style);
    if (!tvLook) return shown;
    return LayoutBuilder(builder: (context, box) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: DefaultTextStyle.of(context).style.merge(_style)),
        maxLines: _lines,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: box.maxWidth);
      final cut = painter.didExceedMaxLines;
      painter.dispose();
      if (!cut) return shown;
      return Pressable(
        onTap: () => showFullText(context, label, text),
        tooltip: 'Read all of $label',
        focusRadius: 8,
        focusInset: const EdgeInsets.fromLTRB(-8, -4, -8, -4),
        builder: (context, _, _) => shown,
      );
    });
  }
}
