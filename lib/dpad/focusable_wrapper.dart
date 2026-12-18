// From upstream (lib/focus/focusable_wrapper.dart, GPL-3.0). Kept as upstream wrote it so the two
// can be compared; anything changed for VyseTV is marked "VyseTV".
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../core/platform/device_performance.dart';
import '../core/tv_theme.dart';
import 'dpad_navigator.dart';
import 'dpad_reveal.dart';
import 'dpad_select_long_press_controller.dart';
import 'dpad_traversal.dart';
import 'focus_chrome.dart';
import 'focus_theme.dart';
import 'input_mode_tracker.dart';
import 'owned_focus_node_binding.dart';
import 'key_event_utils.dart';

class FocusableWrapper extends StatefulWidget {
  final Widget child;

  final VoidCallback? onSelect;

  final VoidCallback? onLongPress;

  final ValueChanged<bool>? onFocusChange;

  final VoidCallback? onNavigateUp;

  final VoidCallback? onNavigateDown;

  final VoidCallback? onNavigateLeft;

  final VoidCallback? onNavigateRight;

  final VoidCallback? onBack;

  final bool autofocus;

  /// Where a D-pad lands when nothing on the page is [autofocus]; never takes focus by itself.
  final bool autofocusFallback;

  /// Where focus lands when entering this control's rail from across it; unlike [autofocusFallback] not a page start.
  final bool railEntry;

  final FocusNode? focusNode;

  final double borderRadius;

  final BorderRadius? borderRadii;

  final bool autoScroll;

  final double scrollAlignment;

  /// Only scroll if the item is outside the middle 60%.
  final bool useComfortableZone;

  final String? semanticLabel;

  final String? semanticValue;

  /// Set false only for non-interactive child content: a child with its own role or actions would conflict.
  final bool excludeChildSemantics;

  final bool? checked;

  final bool canRequestFocus;

  final KeyEventResult Function(FocusNode node, KeyEvent event)? onKeyEvent;

  /// Holding SELECT for 500ms triggers [onLongPress]; a short press [onSelect].
  final bool enableLongPress;

  final bool useBackgroundFocus;

  final Color? focusColor;

  final double? focusBorderWidth;

  final bool disableScale;

  final double focusScale;

  final bool useFocusGlow;

  /// Take the ring's corners from what the child draws; [borderRadius] is then only the fallback.
  final bool matchChildShape;

  final EdgeInsets focusInset;

  /// The ring's corners follow the control's curve out to [focusInset] (see [FocusChrome.concentric]).
  final bool concentricRing;

  /// Set false when the child has its own Focus (e.g. buttons) that would compete with this one.
  final bool descendantsAreFocusable;

  /// Keep enabled unless an equivalent child semantic action remains.
  final bool includeFocusSemantics;

  /// Wears the focus look with a D-pad though focus rests elsewhere: the control OK presses from there.
  final bool lit;

  const FocusableWrapper({
    super.key,
    required this.child,
    this.onSelect,
    this.onLongPress,
    this.onFocusChange,
    this.onNavigateUp,
    this.onNavigateDown,
    this.onNavigateLeft,
    this.onNavigateRight,
    this.onBack,
    this.autofocus = false,
    this.autofocusFallback = false,
    this.railEntry = false,
    this.focusNode,
    this.borderRadius = FocusTheme.defaultBorderRadius,
    this.borderRadii,
    this.autoScroll = true,
    this.scrollAlignment = 0.5,
    this.useComfortableZone = false,
    this.semanticLabel,
    this.semanticValue,
    this.excludeChildSemantics = true,
    this.checked,
    this.canRequestFocus = true,
    this.onKeyEvent,
    this.enableLongPress = false,
    this.useBackgroundFocus = false,
    this.focusColor,
    this.focusBorderWidth,
    this.disableScale = false,
    this.focusScale = FocusTheme.focusScale,
    this.useFocusGlow = false,
    this.matchChildShape = false,
    this.focusInset = EdgeInsets.zero,
    this.concentricRing = false,
    this.descendantsAreFocusable = true,
    this.includeFocusSemantics = true,
    this.lit = false,
  });

  @override
  State<FocusableWrapper> createState() => _FocusableWrapperState();
}

class _FocusableWrapperState extends State<FocusableWrapper> with SingleTickerProviderStateMixin {
  final OwnedFocusNodeBinding _focusNodeBinding = OwnedFocusNodeBinding();
  FocusNode get _focusNode => _focusNodeBinding.node;
  bool _isFocused = false;

  // Only the primary focus gets the look: a card whose own button had focus drew two misaligned rings.
  // [_isFocused] still covers focus anywhere inside.
  bool _primary = false;
  FocusNode? _watched;

  void _watchNode() {
    final node = _focusNode;
    if (identical(node, _watched)) return;
    _watched?.removeListener(_onNode);
    _watched = node..addListener(_onNode);
    _primary = node.hasPrimaryFocus;
  }

  void _onNode() {
    final primary = _focusNode.hasPrimaryFocus;
    if (primary == _primary || !mounted) return;
    // Rebuilt: the first time it shows, the animation is created here and must be handed to the chrome.
    setState(() => _primary = primary);
    _syncChrome();
  }

  // Lazy: touch scrolling builds hundreds of these and must not pay for a Ticker each.
  AnimationController? _animationController;

  final LayerLink _glowLink = LayerLink();
  final FocusShape _shape = FocusShape();
  OverlayEntry? _glowEntry;
  bool _glowInserted = false;
  bool _keyboardMode = false;

  final _selectLongPress = DpadSelectLongPressController();

  @override
  void initState() {
    super.initState();
    _bindFocusNode();
    if (widget.autofocus) {
      _announceStart();
    } else {
      Dpad.stopArrived(_focusNode);
    }
  }

  static bool _insideAControl(BuildContext context) {
    var at = context;
    for (var i = 0; i < 64; i++) {
      final node = Focus.maybeOf(at, scopeOk: true, createDependency: false);
      final next = node?.context;
      if (node == null || next == null || node is FocusScopeNode) return false;
      if ((DpadReveal.ownerReveals[node] ?? false) && node.canRequestFocus && !node.skipTraversal) return true;
      at = next;
    }
    return false;
  }

  void _announceStart() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && widget.autofocus && InputModeTracker.currentMode == InputMode.keyboard) Dpad.startArrived(_focusNode);
  });

  void _bindFocusNode() {
    _focusNodeBinding.bind(externalNode: widget.focusNode, debugLabel: widget.semanticLabel ?? 'FocusableWrapper');
    _focusNode.canRequestFocus = widget.canRequestFocus;
    DpadReveal.ownerReveals[_focusNode] = true;
    DpadReveal.startsPage[_focusNode] = widget.autofocus;
    DpadReveal.startsPageElse[_focusNode] = widget.autofocusFallback;
    DpadReveal.entersRail[_focusNode] = widget.railEntry;
    _watchNode();
  }

  AnimationController _ensureAnimationController() {
    final existing = _animationController;
    if (existing != null) return existing;
    // Not shortened by core/lean.dart: the ring is what the eye follows.
    final controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 150), animationBehavior: AnimationBehavior.preserve);
    controller.addStatusListener(_onChromeStatus);
    _animationController = controller;
    return controller;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _keyboardMode = InputModeTracker.isKeyboardMode(context);
    _syncChrome();
  }

  @override
  void didUpdateWidget(FocusableWrapper oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.focusNode != oldWidget.focusNode) {
      _bindFocusNode();
    }

    if (widget.canRequestFocus != oldWidget.canRequestFocus) {
      _focusNode.canRequestFocus = widget.canRequestFocus;
      _syncChrome();
    }

    if (widget.autofocus != oldWidget.autofocus) {
      DpadReveal.startsPage[_focusNode] = widget.autofocus;
      if (widget.autofocus) _announceStart();
    }
    if (widget.autofocusFallback != oldWidget.autofocusFallback) {
      DpadReveal.startsPageElse[_focusNode] = widget.autofocusFallback;
    }
    if (widget.railEntry != oldWidget.railEntry) {
      DpadReveal.entersRail[_focusNode] = widget.railEntry;
    }
    if (widget.lit != oldWidget.lit) _syncChrome();
  }

  @override
  void dispose() {
    _selectLongPress.dispose();
    _removeGlow();
    _animationController?.dispose();
    _watched?.removeListener(_onNode);
    _focusNodeBinding.dispose();
    super.dispose();
  }

  // A wrapper that cannot take focus itself isn't a control (a player's tile once it fills the window).
  bool get _showFocus => (_primary || widget.lit) && _keyboardMode && widget.canRequestFocus;

  void _syncChrome() {
    if (_showFocus) {
      final controller = _ensureAnimationController();
      final duration = FocusTheme.getAnimationDuration(context);
      if (controller.duration != duration) controller.duration = duration;
      controller.forward();
      if (widget.useFocusGlow && !DevicePerformance.isReduced && TvTheme.maybeOf(context) == null) _showGlow();
    } else {
      final controller = _animationController;
      if (controller == null) return;
      if (controller.isDismissed) {
        _removeGlow();
      } else {
        controller.reverse();
      }
    }
  }

  void _onChromeStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed) _removeGlow();
  }

  void _showGlow() {
    if (_glowEntry != null) return;
    final overlay = Overlay.maybeOf(context);
    if (overlay == null) return;
    final color = widget.focusColor ?? FocusTheme.getFocusBorderColor(context);
    final progress = CurvedAnimation(parent: _animationController!, curve: Curves.easeOutCubic);
    final entry = _glowEntry = OverlayEntry(
      builder: (_) => FocusGlow(link: _glowLink, progress: progress, color: color, shape: _shape),
    );
    void insert() {
      if (!mounted || !identical(_glowEntry, entry) || !overlay.mounted) return;
      overlay.insert(entry);
      _glowInserted = true;
      setState(() {});
    }

    // An overlay cannot take an entry while the frame is being built (a mode flip rebuilds us).
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => insert());
    } else {
      insert();
    }
  }

  void _removeGlow() {
    final entry = _glowEntry;
    if (entry == null) return;
    _glowEntry = null;
    if (_glowInserted) entry.remove();
    _glowInserted = false;
    entry.dispose();
    if (mounted && SchedulerBinding.instance.schedulerPhase != SchedulerPhase.persistentCallbacks) setState(() {});
  }

  BorderRadius get _radius => widget.borderRadii ?? BorderRadius.circular(widget.borderRadius);

  void _handleFocusChange(bool hasFocus) {
    if (_isFocused != hasFocus) {
      setState(() {
        _isFocused = hasFocus;
      });

      if (!hasFocus) {
        _selectLongPress.reset();
      }

      _syncChrome();

      // Keyboard sessions only: pointer-mode focus is invisible and parked programmatically, so revealing it
      // would yank the viewport away from where the user scrolled (#2031).
      if (hasFocus && widget.autoScroll && InputModeTracker.currentMode == InputMode.keyboard) {
        _scrollIntoView();
      }

      widget.onFocusChange?.call(hasFocus);
    }
  }

  void _scrollIntoView() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_isFocused) return;
      DpadReveal.reveal(context, alignment: widget.scrollAlignment, comfortable: widget.useComfortableZone);
    });
    // addPostFrameCallback does not request a frame, and a key press may not otherwise produce one.
    WidgetsBinding.instance.scheduleFrame();
  }

  // Kept separate from FocusableChipStateMixin.handleChipKeyEvent: this always consumes the context-menu key
  // and passes unmapped arrows through, the opposite of a chip.
  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    KeyEventResult finish(KeyEventResult result, String reason) => result;

    if (SelectKeyUpSuppressor.consumeIfSuppressed(event)) {
      if (event is KeyUpEvent && key.isSelectKey) {
        _selectLongPress.reset();
      }
      return finish(KeyEventResult.handled, 'select-key-up-suppressed');
    }

    if (widget.onKeyEvent != null) {
      final result = widget.onKeyEvent!(node, event);
      if (result != KeyEventResult.ignored) {
        return finish(result, 'custom-onKeyEvent');
      }
    }

    if (widget.onBack != null) {
      final backResult = handleBackKeyAction(event, widget.onBack!);
      if (backResult != KeyEventResult.ignored) {
        return finish(backResult, 'onBack');
      }
    }

    if (key.isSelectKey) {
      // When a button inside this one has primary focus, OK passes through on its way to Flutter's shortcuts,
      // which press that button; this one must not answer for it.
      if (!node.hasPrimaryFocus && !isTextEditingFocused()) {
        _selectLongPress.reset();
        return finish(KeyEventResult.ignored, 'select-belongs-to-a-control-inside');
      }
      // With a pointer in charge the focus isn't drawn, so OK must not press something the user can't see.
      if (InputModeTracker.currentMode != InputMode.keyboard) {
        _selectLongPress.reset();
        return finish(KeyEventResult.ignored, 'select-in-pointer-mode');
      }
      if (widget.enableLongPress) {
        final result = _selectLongPress.handleKeyEvent(
          event,
          isOwnerActive: () => mounted,
          onShortPress: () => widget.onSelect?.call(),
          onLongPress: () => widget.onLongPress?.call(),
        );
        if (result != KeyEventResult.ignored) {
          return finish(result, 'select-long-press');
        }
      } else if (widget.onSelect != null) {
        return finish(handleOneShotSelect(event, widget.onSelect!), 'one-shot-select');
      }
    }

    if (!event.isActionable) {
      return finish(KeyEventResult.ignored, 'non-actionable');
    }

    if (key.isContextMenuKey) {
      _selectLongPress.reset();
      widget.onLongPress?.call();
      return finish(KeyEventResult.handled, 'context-menu');
    }

    if (key == LogicalKeyboardKey.arrowUp && widget.onNavigateUp != null) {
      widget.onNavigateUp!();
      return finish(KeyEventResult.handled, 'onNavigateUp');
    }

    if (key == LogicalKeyboardKey.arrowDown && widget.onNavigateDown != null) {
      widget.onNavigateDown!();
      return finish(KeyEventResult.handled, 'onNavigateDown');
    }

    if (key == LogicalKeyboardKey.arrowLeft && widget.onNavigateLeft != null) {
      widget.onNavigateLeft!();
      return finish(KeyEventResult.handled, 'onNavigateLeft');
    }

    if (key == LogicalKeyboardKey.arrowRight && widget.onNavigateRight != null) {
      widget.onNavigateRight!();
      return finish(KeyEventResult.handled, 'onNavigateRight');
    }

    return finish(KeyEventResult.ignored, 'fall-through');
  }

  @override
  Widget build(BuildContext context) {
    // The chrome is always in the tree so the child keeps its state when the input mode changes.
    final controller = _animationController;
    // Inside a region or another control, autofocus is only a mark the kit honours on entry; Flutter's own
    // autofocus would pull focus into a menu as soon as it is built.
    final markOnly = widget.autofocus && (FocusScope.of(context) is DpadRegionNode || _insideAControl(context));
    Widget result = Focus(
      focusNode: _focusNode,
      autofocus: widget.autofocus && !markOnly,
      includeSemantics: widget.includeFocusSemantics,
      descendantsAreFocusable: widget.descendantsAreFocusable,
      onFocusChange: _handleFocusChange,
      onKeyEvent: _handleKeyEvent,
      child: FocusChrome(
        progress: controller,
        color: widget.focusColor ?? (controller == null ? const Color(0x00000000) : FocusTheme.getFocusBorderColor(context)),
        radius: widget.matchChildShape && widget.borderRadii == null ? null : _radius,
        fallbackRadius: _radius,
        shape: _shape,
        scale: widget.disableScale ? 1 : widget.focusScale,
        width: widget.focusBorderWidth ?? TvTheme.maybeOf(context)?.borderWidth ?? FocusTheme.focusBorderWidth,
        inset: widget.focusInset,
        concentric: widget.concentricRing,
        fill: widget.useBackgroundFocus,
        link: _glowInserted ? _glowLink : null,
        child: widget.child,
      ),
    );

    if (widget.semanticLabel != null) {
      result = Semantics(
        label: widget.semanticLabel,
        value: widget.semanticValue,
        button: true,
        enabled: widget.onSelect != null,
        checked: widget.checked,
        onTap: widget.onSelect,
        onLongPress: widget.onLongPress,
        excludeSemantics: widget.excludeChildSemantics,
        child: result,
      );
    }

    return result;
  }
}
