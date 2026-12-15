import 'dart:async';



import 'package:flutter/material.dart';

import '../../../core/theme.dart';
import '../../../core/tv_theme.dart';
import '../../../data/app_settings.dart';
import '../../../dpad/dpad_traversal.dart';
import '../../../dpad/dpad_root.dart' show DpadBackScope, backBindings;
import '../../../dpad/input_mode_tracker.dart' show InputMode, InputModeTracker;
import '../../../widgets/common.dart';
import '../../../widgets/m3.dart';
import '../../../widgets/tv.dart';

Color get settingsCard => VyseColors.surface;

const settingsDanger = Color(0xFFF26B6B);

class SettingsSmallButton extends StatelessWidget {
  const SettingsSmallButton({super.key, required this.label, required this.onTap, this.icon, this.primary = false, this.danger = false});
  final String label;
  final IconData? icon;
  final VoidCallback onTap;
  final bool primary;
  final bool danger;

  // the main one filled; the rest outlined (TV) or tonal (phone and PC)
  // VyseTV's own look (Settings > Appearance > Style); Material 3's, or the TV look's, in _m3
  @override
  Widget build(BuildContext context) => classicLook ? _vyse(context) : _m3(context);

  Widget _m3(BuildContext context) => tvLook
      ? primary
          ? TvButton(icon: icon, label: label, onTap: onTap)
          : TvButton.outlined(icon: icon, label: label, onTap: onTap)
      : M3Button(icon: icon, label: label, onTap: onTap, danger: danger, kind: primary ? M3Kind.filled : M3Kind.tonal);

  Widget _vyse(BuildContext context) => Pressable(
    onTap: onTap,
    builder: (context, hovered, pressed) {
      final fg = primary ? VyseColors.onPill : (danger ? settingsDanger : VyseColors.text);
      return AnimatedScale(
        scale: pressed ? .95 : 1,
        duration: const Duration(milliseconds: 120),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: EdgeInsets.fromLTRB(icon == null ? 18 : 14, 11, 18, 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            color: primary
                ? VyseColors.pill(hovered, rest: const Color(0xFFF1F1F5), lit: Colors.white)
                : danger
                ? settingsDanger.withValues(alpha: hovered ? .2 : .1)
                : VyseColors.ink.withValues(alpha: hovered ? .14 : .07),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 16, color: fg), const SizedBox(width: 7)],
              Text(
                label,
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: fg),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Titled group of rows on a flat card.
class SettingsSection extends StatelessWidget {
  const SettingsSection({super.key, required this.title, required this.children, this.subtitle});
  final String title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 34),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title,
            style: tvLook
                ? Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600)
                : const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -.4)),
        if (subtitle != null) ...[const SizedBox(height: 5), Text(subtitle!, style: TextStyle(fontSize: 13, color: VyseColors.textDim))],
        const SizedBox(height: 14),
        Container(
          decoration: BoxDecoration(
            color: settingsCard,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: VyseColors.stroke),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: Column(
            children: [
              for (var i = 0; i < children.length; i++) ...[if (i > 0) Divider(height: 1, thickness: 1, color: VyseColors.stroke), children[i]],
            ],
          ),
        ),
      ],
    ),
  );
}

/// Title + description on the left, a control on the right (or below, for wide controls).
class SettingsRow extends StatelessWidget {
  const SettingsRow({super.key, required this.title, this.subtitle, this.subtitleWidget, this.trailing, this.below, this.leading});
  final String title;

  /// A logo or icon before the title (connected services).
  final Widget? leading;
  final String? subtitle;

  /// Shown instead of [subtitle] when set (e.g. live status).
  final Widget? subtitleWidget;
  final Widget? trailing;
  final Widget? below;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 14)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  if (subtitleWidget != null || subtitle != null) ...[
                    const SizedBox(height: 4),
                    subtitleWidget ?? Text(subtitle!, style: TextStyle(fontSize: 13, color: VyseColors.textDim, height: 1.35)),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 16), trailing!],
          ],
        ),
        if (below != null) ...[const SizedBox(height: 14), below!],
      ],
    ),
  );
}

class SettingsToggle extends StatelessWidget {
  const SettingsToggle(this.setting, {super.key});
  final Setting<bool> setting;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: setting,
    builder: (context, on, _) => SettingsSwitch(value: on, onChanged: setting.set),
  );
}

class SettingsSwitch extends StatelessWidget {
  const SettingsSwitch({super.key, required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool> onChanged;

  // VyseTV's own look (Settings > Appearance > Style); Material 3's, or the TV look's, in _m3
  @override
  Widget build(BuildContext context) => classicLook ? _vyse(context) : _m3(context);

  Widget _m3(BuildContext context) => M3Switch(value: value, onChanged: onChanged);

  Widget _vyse(BuildContext context) {
    final on = value;
    return Pressable(
      onTap: () => onChanged(!on),
      builder: (context, hovered, _) => AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        width: 50,
        height: 28,
        padding: const EdgeInsets.all(3),
        alignment: on ? Alignment.centerRight : Alignment.centerLeft,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: on ? VyseColors.accent : VyseColors.ink.withValues(alpha: hovered ? .2 : .12),
        ),
        child: Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(color: on ? VyseColors.onAccent : Colors.white, shape: BoxShape.circle),
        ),
      ),
    );
  }
}

/// Row of options in a dark tray, the selected one lifted.
class SettingsSegmented<T> extends StatelessWidget {
  const SettingsSegmented({super.key, required this.setting, required this.options, required this.label});
  final Setting<T> setting;
  final List<T> options;
  final String Function(T) label;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<T>(
    valueListenable: setting,
    builder: (context, value, _) => SettingsChoice<T>(value: value, options: options, label: label, onChanged: setting.set),
  );
}

class SettingsChoice<T> extends StatelessWidget {
  const SettingsChoice({super.key, required this.value, required this.options, required this.label, required this.onChanged});
  final T value;
  final List<T> options;
  final String Function(T) label;
  final ValueChanged<T> onChanged;

  // VyseTV's own look (Settings > Appearance > Style); Material 3's, or the TV look's, in _m3
  @override
  Widget build(BuildContext context) => classicLook ? _vyse(context) : _m3(context);

  Widget _m3(BuildContext context) => M3Segments<T>(value: value, options: options, label: label, onChanged: onChanged);

  Widget _vyse(BuildContext context) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(color: VyseColors.ink.withValues(alpha: .05), borderRadius: BorderRadius.circular(10)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final o in options)
          Pressable(
            onTap: () => onChanged(o),
            builder: (context, hovered, _) => AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(7),
                color: o == value ? VyseColors.ink.withValues(alpha: .16) : VyseColors.ink.withValues(alpha: hovered ? .06 : 0),
              ),
              child: Text(
                label(o),
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: o == value ? VyseColors.text : VyseColors.textDim),
              ),
            ),
          ),
      ],
    ),
  );
}

/// One part of a long tab (Settings > Playback, Appearance): a row in the tab's list that opens
/// its settings on their own.
class SettingsPart {
  const SettingsPart(this.title, this.blurb, this.icon, this.build);
  final String title;
  final String blurb;
  final IconData icon;
  final Widget Function(BuildContext context) build;
}

/// A tab as a short list of parts you open one at a time, instead of every setting in one long
/// page. An open part has a Back link above it; Back (Escape, a remote's Back, a controller's B)
/// closes it and puts focus back on its row.
class SettingsParts extends StatefulWidget {
  const SettingsParts({super.key, required this.tab, required this.parts, this.open});

  /// The tab's name, for "Back to …".
  final String tab;
  final List<SettingsPart> parts;

  /// A part to open, asked for from outside ([n] changes with each ask); no part: the list.
  final ({String? part, int n})? open;

  @override
  State<SettingsParts> createState() => _PartsState();
}

class _PartsState extends State<SettingsParts> {
  late String? _open = widget.open?.part;

  @override
  void didUpdateWidget(SettingsParts old) {
    super.didUpdateWidget(old);
    final ask = widget.open;
    if (ask == null || ask.n == old.open?.n) return;
    final part = ask.part;
    // (its tab picked again: back to the list, the ring staying on the tab)
    part == null ? _close(refocus: false) : _show(part);
  }
  final _rows = <String, FocusNode>{};
  final _back = FocusNode(debugLabel: 'Settings part: back');
  final _inside = FocusNode(debugLabel: 'Settings part: its settings', canRequestFocus: false, skipTraversal: true);

  FocusNode _row(String title) => _rows.putIfAbsent(title, () => FocusNode(debugLabel: 'Settings part: $title'));

  @override
  void dispose() {
    for (final n in _rows.values) {
      n.dispose();
    }
    _back.dispose();
    _inside.dispose();
    super.dispose();
  }

  bool get _dpad => InputModeTracker.currentMode == InputMode.keyboard;

  /// Opened with a remote: the ring goes onto the part's first setting (Up from it is Back).
  /// Once the part is built, and again a moment later should it have been put elsewhere.
  void _show(String title) {
    setState(() => _open = title);
    if (!_dpad) return;
    void land() {
      if (!mounted || _open != title) return;
      final f = FocusManager.instance.primaryFocus;
      if (f != null && f != _back && _inside.hasFocus) return; // (already on one of its settings)
      if (!_back.canRequestFocus) return;
      _back.requestFocus();
      _back.focusInDirection(TraversalDirection.down);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      land();
      Timer(const Duration(milliseconds: 80), land);
    });
  }

  void _close({bool refocus = true}) {
    final was = _open;
    if (was == null) return;
    setState(() => _open = null);
    if (!_dpad || !refocus) return;
    // (once the list is back; and again a moment later, should the ring have been put
    // somewhere else as the part's controls went)
    void land() {
      final n = _row(was);
      if (mounted && !n.hasFocus && n.canRequestFocus) n.requestFocus();
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      land();
      Timer(const Duration(milliseconds: 80), land);
    });
  }

  @override
  Widget build(BuildContext context) {
    final part = widget.parts.where((p) => p.title == _open).firstOrNull;
    if (part == null) {
      return Container(
        margin: const EdgeInsets.only(bottom: 34),
        decoration: BoxDecoration(color: settingsCard, borderRadius: BorderRadius.circular(14), border: Border.all(color: VyseColors.stroke)),
        child: DpadRail(
          axis: Axis.vertical,
          child: Column(children: [
            for (var i = 0; i < widget.parts.length; i++) ...[
              if (i > 0) Divider(height: 1, thickness: 1, color: VyseColors.stroke),
              _PartRow(part: widget.parts[i], focusNode: _row(widget.parts[i].title), onTap: () => _show(widget.parts[i].title)),
            ],
          ]),
        ),
      );
    }
    return DpadBackScope(
      onBack: () {
        if (_open == null) return false;
        _close();
        return true;
      },
      child: CallbackShortcuts(
        bindings: backBindings(_close), // Escape, a remote's Back, a controller's B
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Transform.translate(offset: const Offset(-8, 0), child: _PartBack(label: 'Back to ${widget.tab}', focusNode: _back, onTap: _close)),
          const SizedBox(height: 10),
          Row(children: [
            Icon(part.icon, size: 22, color: VyseColors.accent),
            const SizedBox(width: 10),
            Text(part.title,
                style: tvLook
                    ? Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)
                    : const TextStyle(fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -.4)),
          ]),
          const SizedBox(height: 4),
          Text(part.blurb, style: TextStyle(fontSize: 13, color: VyseColors.textDim)),
          const SizedBox(height: 20),
            Focus(focusNode: _inside, child: part.build(context)),
          ],
        ),
      ),
    );
  }
}

class _PartRow extends StatelessWidget {
  const _PartRow({required this.part, required this.focusNode, required this.onTap});
  final SettingsPart part;
  final FocusNode focusNode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    focusNode: focusNode,
    focusRadius: 12,
    builder: (context, hovered, _) => AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        color: hovered ? VyseColors.ink.withValues(alpha: .05) : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(children: [
        Icon(part.icon, size: 22, color: hovered ? VyseColors.accent : VyseColors.textDim),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(part.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            const SizedBox(height: 3),
            Text(part.blurb, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: VyseColors.textDim, height: 1.3)),
          ]),
        ),
        const SizedBox(width: 10),
        Icon(Icons.chevron_right_rounded, color: VyseColors.textFaint),
      ]),
    ),
  );
}

/// "Back to Playback": a back link that can be given focus (the part's first stop for a remote).
class _PartBack extends StatelessWidget {
  const _PartBack({required this.label, required this.focusNode, required this.onTap});
  final String label;
  final FocusNode focusNode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    focusNode: focusNode,
    focusRadius: 8,
    builder: (context, hovered, _) => AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: const EdgeInsets.fromLTRB(6, 5, 12, 5),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), color: hovered ? VyseColors.ink.withValues(alpha: .1) : Colors.transparent),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.chevron_left_rounded, size: 20, color: hovered ? VyseColors.text : VyseColors.textDim),
        Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: hovered ? VyseColors.text : VyseColors.textDim)),
      ]),
    ),
  );
}

/// A pick from a list that is too long for a row of segments (a quality, a language).
class SettingsDropdown<T> extends StatelessWidget {
  const SettingsDropdown({super.key, required Setting<T> this.setting, required this.options, required this.label}) : value = null, onChanged = null;

  /// For a value that isn't one [Setting] as it is (the settings catalogue's entries).
  const SettingsDropdown.of({super.key, required T this.value, required ValueChanged<T> this.onChanged, required this.options, required this.label}) : setting = null;
  final Setting<T>? setting;
  final T? value;
  final ValueChanged<T>? onChanged;
  final List<T> options;
  final String Function(T) label;

  @override
  Widget build(BuildContext context) {
    final s = setting;
    if (s == null) return _menu(value as T, onChanged!);
    return ValueListenableBuilder<T>(valueListenable: s, builder: (context, value, _) => _menu(value, s.set));
  }

  Widget _menu(T value, ValueChanged<T> onSelected) => PopupMenuButton<T>(
    tooltip: '',
    color: VyseColors.surfaceHi,
    initialValue: value,
    onSelected: onSelected,
    itemBuilder: (_) => [for (final o in options) PopupMenuItem(value: o, height: 38, child: Text(label(o)))],
    child: Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
      decoration: BoxDecoration(color: VyseColors.ink.withValues(alpha: .07), borderRadius: BorderRadius.circular(10)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(label(value), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
        const SizedBox(width: 6),
        Icon(Icons.expand_more_rounded, size: 18, color: VyseColors.textDim),
      ]),
    ),
  );
}

class SettingsKind extends StatelessWidget {
  const SettingsKind(this.label, this.icon, {super.key, this.accent = false});
  final String label;
  final IconData icon;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final fg = accent ? VyseColors.accent : VyseColors.textDim;
    final bg = accent ? VyseColors.accent.withValues(alpha: .16) : VyseColors.ink.withValues(alpha: .07);
    return Container(
      padding: const EdgeInsets.fromLTRB(7, 3, 9, 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: fg),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg)),
        ],
      ),
    );
  }
}

class SettingsIconAction extends StatelessWidget {
  const SettingsIconAction({super.key, required this.icon, required this.tooltip, required this.onTap, this.danger = false});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Pressable(
      onTap: onTap ?? () {},
      builder: (context, hovered, _) => Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(9),
          color: onTap != null && hovered ? (danger ? settingsDanger.withValues(alpha: .14) : VyseColors.ink.withValues(alpha: .08)) : Colors.transparent,
        ),
        child: Icon(
          icon,
          size: 18,
          color: onTap == null ? VyseColors.textFaint.withValues(alpha: .4) : (danger && hovered ? settingsDanger : VyseColors.textDim),
        ),
      ),
    ),
  );
}
