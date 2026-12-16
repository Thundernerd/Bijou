part of 'search_page.dart';

class _SearchBar extends StatefulWidget {
  const _SearchBar({
    required this.controller,
    required this.focus,
    required this.busy,
    required this.onClear,
    required this.onSubmit,
  });

  final TextEditingController controller;
  final FocusNode focus;
  final bool busy;
  final VoidCallback onClear;
  final ValueChanged<String> onSubmit;

  @override
  State<_SearchBar> createState() => _SearchBarState();
}

class _SearchBarState extends State<_SearchBar> {
  final _fieldKey = GlobalKey();
  bool _focused = false;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    widget.focus.addListener(_onFocus);
  }

  @override
  void dispose() {
    widget.focus.removeListener(_onFocus);
    super.dispose();
  }

  void _onFocus() => setState(() => _focused = widget.focus.hasFocus);

  Widget _field({required double size, required String hint, required Color cursor, required Color ink, required Color faint, required bool hasText}) =>
      CallbackShortcuts(
        bindings: backBindings(() {
          if (hasText) {
            widget.onClear();
          } else if (InputModeTracker.currentMode != InputMode.keyboard || !Dpad.stepOut(widget.focus)) {
            widget.focus.unfocus();
          }
        }),
        child: TextField(
          key: _fieldKey,
          controller: widget.controller,
          focusNode: widget.focus,
          textInputAction: TextInputAction.search,
          onSubmitted: widget.onSubmit,
          cursorColor: cursor,
          cursorWidth: 2,
          cursorRadius: const Radius.circular(2),
          style: TextStyle(fontSize: size, fontWeight: FontWeight.w500, color: ink),
          decoration: InputDecoration.collapsed(
            hintText: hint,
            hintMaxLines: 1,
            hintStyle: TextStyle(fontSize: size, color: faint),
          ),
        ),
      );

  Widget _tvBar(BuildContext context, bool hasText) {
    final scheme = Theme.of(context).colorScheme;
    final tv = TvTheme.maybeOf(context);
    return GestureDetector(
      onTap: widget.focus.requestFocus,
      child: AnimatedContainer(
        duration: TvTheme.colourChange,
        height: 56,
        padding: const EdgeInsets.only(left: 20, right: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          color: _focused ? scheme.surfaceContainerHighest : scheme.surfaceContainerHigh,
          border: Border.all(color: _focused ? (tv?.border ?? scheme.onSurface) : scheme.surfaceContainerHigh, width: tv?.borderWidth ?? 2),
        ),
        child: Row(children: [
          if (widget.busy)
            SizedBox.square(dimension: 22, child: Padding(padding: const EdgeInsets.all(2), child: CircularProgressIndicator(strokeWidth: 2, color: scheme.primary)))
          else
            Icon(Icons.search_rounded, size: 24, color: _focused ? scheme.onSurface : scheme.onSurfaceVariant),
          const SizedBox(width: 16),
          Expanded(
            child: _field(
              size: 18,
              hint: 'Movies, shows and people, or paste a magnet or stream link',
              cursor: scheme.primary,
              ink: scheme.onSurface,
              faint: scheme.onSurfaceVariant,
              hasText: hasText,
            ),
          ),
          const SizedBox(width: 8),
          IgnorePointer(
            ignoring: !hasText,
            child: ExcludeFocus(
              excluding: !hasText,
              child: AnimatedOpacity(
                opacity: hasText ? 1 : 0,
                duration: const Duration(milliseconds: 120),
                child: TvIconButton(icon: Icons.close_rounded, label: 'Clear', onTap: widget.onClear, size: 36),
              ),
            ),
          ),
          if (VoiceSearch.offered) ...[
            const SizedBox(width: 8),
            VoiceSearchButton(controller: widget.controller, onHeard: widget.onSubmit, prompt: 'Movies, shows and people', size: 36),
          ],
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => classicLook ? _vyse(context) : _m3(context);

  Widget _m3(BuildContext context) {
    final phone = Layout.isPhone(context);
    final hasText = widget.controller.text.isNotEmpty;
    if (tvLook) return _tvBar(context, hasText);

    final s = Theme.of(context).colorScheme;
    return MouseRegion(
      cursor: SystemMouseCursors.text,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.focus.requestFocus,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: 56,
          padding: const EdgeInsets.only(left: 16, right: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            color: Color.alphaBlend(s.onSurface.withValues(alpha: _hovered && !_focused ? .08 : 0), s.surfaceContainerHigh),
            border: Border.all(color: _focused ? s.primary : Colors.transparent, width: 2),
          ),
          child: Row(children: [
            if (widget.busy)
              SizedBox.square(dimension: 24, child: Padding(padding: const EdgeInsets.all(3), child: CircularProgressIndicator(strokeWidth: 2, color: s.primary)))
            else
              Icon(Icons.search_rounded, size: 24, color: s.onSurface),
            const SizedBox(width: 16),
            Expanded(
              child: _field(
                size: 16,
                hint: phone ? 'Search, or paste a link or magnet' : 'Movies, shows and people, or paste a magnet or stream link',
                cursor: s.primary,
                ink: s.onSurface,
                faint: s.onSurfaceVariant,
                hasText: hasText,
              ),
            ),
            AnimatedScale(
              scale: hasText ? 1 : 0,
              duration: const Duration(milliseconds: 150),
              child: M3IconButton(icon: Icons.close_rounded, tooltip: 'Clear (Esc)', onTap: widget.onClear),
            ),
            if (VoiceSearch.offered) ...[
              const SizedBox(width: 4),
              VoiceSearchButton(controller: widget.controller, onHeard: widget.onSubmit, prompt: 'Movies, shows and people', size: 40),
            ],
          ]),
        ),
      ),
    );
  }

  Widget _vyse(BuildContext context) {
    final phone = Layout.isPhone(context);
    final hasText = widget.controller.text.isNotEmpty;

    return MouseRegion(
      cursor: SystemMouseCursors.text,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.focus.requestFocus,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          height: phone ? 52 : 60,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(phone ? 16 : 20),
            color: VyseColors.ink.withValues(alpha: _focused ? .09 : (_hovered ? .07 : .05)),
            border: Border.all(
              color: _focused ? VyseColors.accent.withValues(alpha: .55) : VyseColors.ink.withValues(alpha: _hovered ? .14 : .08),
              width: _focused ? 1.5 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: _focused ? VyseColors.accent.withValues(alpha: .18) : Colors.black.withValues(alpha: .25),
                blurRadius: _focused ? 36 : 20,
                spreadRadius: _focused ? 2 : 0,
                offset: Offset(0, _focused ? 0 : 8),
              ),
            ],
          ),
          child: Row(children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: widget.busy
                  ? SizedBox.square(
                      key: ValueKey('busy'),
                      dimension: 20,
                      child: Padding(
                        padding: EdgeInsets.all(2),
                        child: CircularProgressIndicator(strokeWidth: 2, color: VyseColors.accent),
                      ),
                    )
                  : Icon(Icons.search_rounded,
                      key: const ValueKey('icon'),
                      size: 22,
                      color: _focused ? VyseColors.accent : VyseColors.textDim),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: CallbackShortcuts(
                bindings: backBindings(() {
                  if (hasText) {
                    widget.onClear();
                  } else if (InputModeTracker.currentMode != InputMode.keyboard || !Dpad.stepOut(widget.focus)) {
                    widget.focus.unfocus();
                  }
                }),
                child: TextField(
                  controller: widget.controller,
                  focusNode: widget.focus,
                  textInputAction: TextInputAction.search,
                  onSubmitted: widget.onSubmit,
                  cursorColor: VyseColors.accent,
                  cursorWidth: 2,
                  cursorRadius: const Radius.circular(2),
                  style: TextStyle(fontSize: phone ? 15.5 : 17, fontWeight: FontWeight.w500, color: VyseColors.text),
                  decoration: InputDecoration.collapsed(
                    hintText: phone ? 'Search, or paste a link or magnet' : 'Movies, shows and people, or paste a magnet or stream link',
                    hintMaxLines: 1,
                    hintStyle: TextStyle(fontSize: phone ? 15.5 : 17, color: VyseColors.textFaint),
                  ),
                ),
              ),
            ),
            AnimatedScale(
              scale: hasText ? 1 : 0,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutBack,
              child: Pressable(
                onTap: widget.onClear,
                tooltip: 'Clear (Esc)',
                builder: (context, hovered, _) => AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: VyseColors.ink.withValues(alpha: hovered ? .2 : .1),
                  ),
                  child: const Icon(Icons.close_rounded, size: 16),
                ),
              ),
            ),
            if (VoiceSearch.offered) ...[
              const SizedBox(width: 10),
              VoiceSearchButton(controller: widget.controller, onHeard: widget.onSubmit, prompt: 'Movies, shows and people', size: 34),
            ],
          ]),
        ),
      ),
    );
  }
}
