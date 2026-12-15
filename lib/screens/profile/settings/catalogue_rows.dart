import 'package:flutter/material.dart';

import '../../../core/theme.dart';
import '../../../data/settings_catalogue.dart';
import '../../../widgets/common.dart';
import 'settings_kit.dart';

/// The settings catalogue (data/settings_catalogue.dart) drawn for Settings: one entry as a
/// [SettingsRow], its words and its control from the catalogue. The tab files say which entries
/// go where, and how wide a row's control is laid out ([inline], [scroll], [valueWidth]); what an
/// entry says and does is the catalogue's.
///
/// Groups and custom entries have no row of their own here: a tab draws those its own way, with
/// the entry's words.
class CatalogueRow extends StatelessWidget {
  const CatalogueRow(this.entry, {super.key, this.inline = false, this.scroll = false, this.valueWidth = 70});
  final CatalogueEntry entry;

  /// A choice's segments beside the title instead of under it (two short options).
  final bool inline;

  /// A choice's segments slide sideways when they don't fit (a phone's width).
  final bool scroll;

  /// How wide a range's value is between − and +.
  final double valueWidth;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    assert(e is! GroupEntry && e is! CustomEntry, '${e.id} is drawn by its tab');
    return ListenableBuilder(
      listenable: Listenable.merge(e.watched),
      builder: (context, _) => switch (e) {
        ToggleEntry() => SettingsRow(
          title: e.title,
          subtitle: e.subtitle,
          trailing: SettingsSwitch(value: e.read(), onChanged: e.write),
        ),
        ChoiceEntry() => e.typed(<V>(c) => _choice<V>(c)),
        RangeEntry() => SettingsRow(
          title: e.title,
          subtitle: e.subtitle,
          trailing: CatalogueStepper(entry: e, valueWidth: valueWidth),
        ),
        TextEntry() => SettingsRow(
          title: e.title,
          subtitle: e.read().isEmpty ? e.subtitle : e.read(),
          trailing: SettingsSmallButton(label: 'Edit', icon: Icons.edit_outlined, onTap: () => _editText(context, e)),
        ),
        ActionEntry() => SettingsRow(
          title: e.title,
          subtitle: e.subtitle,
          trailing: SettingsSmallButton(label: e.button, icon: Icons.restart_alt_rounded, onTap: e.run),
        ),
        GroupEntry() || CustomEntry() => const SizedBox.shrink(),
      },
    );
  }

  Widget _choice<V>(ChoiceEntry<V> e) {
    final value = e.read();
    switch (e.look) {
      case ChoiceLook.list:
        return SettingsRow(
          title: e.title,
          subtitle: e.subtitle,
          trailing: SettingsDropdown<V>.of(value: value, onChanged: e.write, options: e.options, label: e.label),
        );
      case ChoiceLook.colors:
        return SettingsRow(
          title: e.title,
          subtitle: e.subtitle,
          trailing: CatalogueSwatches(value: value as int, colors: [for (final o in e.options) e.color!(o)], onPick: (c) => e.write(c as V)),
        );
      case ChoiceLook.segments:
        Widget control = SettingsChoice<V>(value: value, options: e.options, label: e.label, onChanged: e.write);
        if (scroll) control = SingleChildScrollView(scrollDirection: Axis.horizontal, child: control);
        return SettingsRow(title: e.title, subtitle: e.subtitle, trailing: inline ? control : null, below: inline ? null : control);
    }
  }

  static Future<void> _editText(BuildContext context, TextEntry e) async {
    final c = TextEditingController(text: e.read());
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: VyseColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(e.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        content: TextField(
          controller: c,
          autofocus: true,
          maxLength: e.max,
          decoration: InputDecoration(hintText: e.placeholder),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Save')),
        ],
      ),
    );
    c.dispose();
    final t = text?.trim() ?? '';
    if (t.isNotEmpty && t.length <= e.max) e.write(t);
  }
}

/// − value + for a range entry.
class CatalogueStepper extends StatelessWidget {
  const CatalogueStepper({super.key, required this.entry, this.valueWidth = 70});
  final RangeEntry entry;
  final double valueWidth;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final v = e.read();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _RoundIcon(icon: Icons.remove_rounded, onTap: v > e.min ? () => e.write((v - e.step).clamp(e.min, e.max)) : null),
        SizedBox(
          width: valueWidth,
          child: Text(e.label(v), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
        _RoundIcon(icon: Icons.add_rounded, onTap: v < e.max ? () => e.write((v + e.step).clamp(e.min, e.max)) : null),
      ],
    );
  }
}

/// A row of colour dots for a colour choice.
class CatalogueSwatches extends StatelessWidget {
  const CatalogueSwatches({super.key, required this.value, required this.colors, required this.onPick});
  final int value;
  final List<int> colors;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final c in colors)
        Pressable(
          onTap: () => onPick(c),
          builder: (context, hovered, _) => AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            margin: const EdgeInsets.only(left: 8),
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: Color(c),
              shape: BoxShape.circle,
              border: Border.all(
                color: c == value ? VyseColors.accent : VyseColors.ink.withValues(alpha: hovered ? .5 : .14),
                width: c == value ? 3 : 1.5,
              ),
            ),
          ),
        ),
    ],
  );
}

class _RoundIcon extends StatelessWidget {
  const _RoundIcon({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    builder: (context, hovered, _) => Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: VyseColors.ink.withValues(alpha: onTap == null ? .03 : (hovered ? .16 : .08)),
      ),
      child: Icon(icon, size: 18, color: onTap == null ? VyseColors.textFaint : VyseColors.text),
    ),
  );
}
