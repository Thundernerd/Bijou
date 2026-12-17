part of 'person_page.dart';

class _PhotoTile extends StatelessWidget {
  const _PhotoTile({required this.url, required this.onTap});
  final String url;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => OutlineCard(
        label: 'Photo',
        onTap: onTap,
        builder: (hovered) => AnimatedScale(
          scale: hovered ? 1.05 : 1,
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeOutCubic,
          // Decoded as is: TMDB's 632-tall copy is about the tile's size and is what the lightbox shows, so it opens loaded.
          child: CachedNetworkImage(
            imageUrl: url,
            fit: BoxFit.cover,
            fadeInDuration: const Duration(milliseconds: 300),
            placeholder: (_, _) => ColoredBox(color: VyseColors.surface),
          ),
        ),
      );
}

void _openLightbox(BuildContext context, List<String> photos, int start) {
  showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: .88),
    transitionDuration: const Duration(milliseconds: 320),
    transitionBuilder: (_, a, _, child) {
      final t = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: t,
        child: ScaleTransition(scale: Tween(begin: .96, end: 1.0).animate(t), child: child),
      );
    },
    pageBuilder: (_, _, _) => _Lightbox(photos: photos, start: start),
  );
}

class _Lightbox extends StatefulWidget {
  const _Lightbox({required this.photos, required this.start});
  final List<String> photos;
  final int start;

  @override
  State<_Lightbox> createState() => _LightboxState();
}

class _LightboxState extends State<_Lightbox> {
  late final _pages = PageController(initialPage: widget.start);
  late int _index = widget.start;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int i) {
    if (i < 0 || i >= widget.photos.length) return;
    _pages.animateToPage(i, duration: const Duration(milliseconds: 380), curve: Curves.easeOutCubic);
  }

  /// Previous or next. A hidden one is no stop (focus on it was a ring on nothing), and on a TV neither is one:
  /// Left and Right page there, so the remote only needs Close.
  Widget _chevron({required bool left, required bool shown}) {
    final button = AnimatedOpacity(
      opacity: shown ? 1 : 0,
      duration: const Duration(milliseconds: 200),
      child: _RoundButton(
        icon: left ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
        label: left ? 'Previous photo' : 'Next photo',
        focusable: shown,
        onTap: () => _go(_index + (left ? -1 : 1)),
      ),
    );
    final edge = tvLook ? 48.0 : 14.0;
    return Positioned(
      left: left ? edge : null,
      right: left ? null : edge,
      top: 0,
      bottom: 0,
      child: Center(child: tvLook ? ExcludeFocus(child: button) : button),
    );
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowRight): () => _go(_index + 1),
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _go(_index - 1),
          ...backBindings(() => Navigator.pop(context)),
        },
        child: Focus(
          autofocus: true,
          child: Stack(children: [
            PageView.builder(
              controller: _pages,
              itemCount: widget.photos.length,
              onPageChanged: (i) => setState(() => _index = i),
              itemBuilder: (_, i) => GestureDetector(
                onTap: () => Navigator.pop(context),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 56, horizontal: 70),
                  child: Center(
                    child: GestureDetector(
                      onTap: () {}, // taps on the photo itself don't close
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: CachedNetworkImage(imageUrl: widget.photos[i], fit: BoxFit.contain),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              // (on a TV inside the overscan margin)
              top: tvLook ? math.max(27.0, Layout.topChrome(context) + 14) : Layout.topChrome(context) + 14,
              right: tvLook ? 48 : 18,
              child: _RoundButton(icon: Icons.close_rounded, label: 'Close', onTap: () => Navigator.pop(context)),
            ),
            _chevron(left: true, shown: _index > 0),
            _chevron(left: false, shown: _index < widget.photos.length - 1),
            Positioned(
              bottom: 18,
              left: 0,
              right: 0,
              child: Center(
                child: Text('${_index + 1} / ${widget.photos.length}',
                    style: TextStyle(
                        color: VyseColors.textDim, fontSize: 12.5, fontWeight: FontWeight.w600, fontFeatures: const [FontFeature.tabularFigures()])),
              ),
            ),
          ]),
        ),
      );
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.label, required this.onTap, this.focusable = true});
  final IconData icon;

  /// What TalkBack reads for the icon.
  final String label;
  final VoidCallback onTap;
  final bool focusable;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: _button(context),
      );

  Widget _button(BuildContext context) => Pressable(
        onTap: onTap,
        focusable: focusable,
        builder: (context, hovered, pressed) => AnimatedScale(
          scale: pressed ? .9 : 1,
          duration: const Duration(milliseconds: 120),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: hovered ? Colors.white : VyseColors.ink.withValues(alpha: .12),
            ),
            child: Icon(icon, color: hovered ? Colors.black : Colors.white, size: 24),
          ),
        ),
      );
}
