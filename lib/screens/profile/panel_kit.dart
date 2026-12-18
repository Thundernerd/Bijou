import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../core/tv_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/m3.dart';
import '../../widgets/tv.dart' show TvButton;

/// What went wrong, said for the viewer: a message already written for people is kept; anything else (an exception's
/// own text) goes to the log, and [fallback] says what happened and what to do.
String plainError(Object e, String fallback) {
  if (e is String && e.isNotEmpty) return e;
  debugPrint('$fallback ($e)');
  return fallback;
}

class PanelSection extends StatelessWidget {
  const PanelSection({super.key, required this.title, required this.children, this.subtitle});
  final String title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 34),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: tvLook
              ? Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600)
              : const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -.4),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 5),
          Text(subtitle!, style: TextStyle(fontSize: 13, color: VyseColors.textDim)),
        ],
        const SizedBox(height: 14),
        Container(
          decoration: BoxDecoration(
            color: VyseColors.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: VyseColors.stroke),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) Divider(height: 1, thickness: 1, color: VyseColors.stroke),
                children[i],
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

class PanelRow extends StatelessWidget {
  const PanelRow({super.key, required this.title, this.subtitle, this.trailing, this.below});
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget? below;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  if (subtitle != null) ...[
                    const SizedBox(height: 4),
                    Text(subtitle!, style: TextStyle(fontSize: 13, color: VyseColors.textDim, height: 1.35)),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 14), trailing!],
          ],
        ),
        if (below != null) ...[const SizedBox(height: 12), below!],
      ],
    ),
  );
}

class PanelButton extends StatelessWidget {
  const PanelButton({super.key, required this.label, required this.icon, required this.onTap, this.primary = false});
  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final tap = onTap ?? () {};
    if (!classicLook) {
      if (tvLook) return primary ? TvButton(icon: icon, label: label, onTap: tap) : TvButton.outlined(icon: icon, label: label, onTap: tap);
      return M3Button(icon: icon, label: label, onTap: tap, kind: primary ? M3Kind.filled : M3Kind.tonal);
    }
    final idle = onTap == null;
    return Pressable(
      onTap: tap,
      builder: (context, hovered, pressed) {
        final fg = primary ? VyseColors.onPill : (idle ? VyseColors.textDim : VyseColors.text);
        return AnimatedScale(
          scale: pressed ? .95 : 1,
          duration: const Duration(milliseconds: 120),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.fromLTRB(14, 11, 18, 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              color: primary ? VyseColors.pill(hovered, rest: const Color(0xFFF1F1F5), lit: Colors.white) : VyseColors.ink.withValues(alpha: hovered ? .14 : .07),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 16, color: fg),
              const SizedBox(width: 7),
              Text(label, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: fg)),
            ]),
          ),
        );
      },
    );
  }
}

class PanelSwitch extends StatelessWidget {
  const PanelSwitch({super.key, required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => classicLook
      ? Pressable(
          onTap: () => onChanged(!value),
          activated: value,
          builder: (context, hovered, _) => AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: 48,
            height: 28,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: value ? VyseColors.accent : VyseColors.ink.withValues(alpha: hovered ? .22 : .14),
            ),
            child: AnimatedAlign(
              duration: const Duration(milliseconds: 200),
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                width: 22,
                height: 22,
                decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
              ),
            ),
          ),
        )
      : M3Switch(value: value, onChanged: onChanged);
}
