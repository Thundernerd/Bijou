import 'dart:async';


import '../../../core/platform/tizen_tv.dart';
import '../../../data/playback/player_engine.dart';

import 'package:flutter/material.dart';

import '../../../core/theme.dart';
import '../../../data/app_settings.dart';
import '../../../data/subtitles/subtitle_style.dart';
import '../../../widgets/common.dart';
import '../../../widgets/voice_search.dart';
import 'settings_kit.dart';

const _captionColors = captionColors;

class SubtitlesTab extends StatelessWidget {
  const SubtitlesTab({super.key});

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: PlayerEngine.changes, builder: (context, _) => _body(context, PlayerEngine.isMedia3));

  /// [m3]: Media3 is the engine, so the parts of the look only mpv draws
  /// (SubtitleStyle.media3Skips) are left out. They are back when the engine is mpv.
  Widget _body(BuildContext context, bool m3) => Column(
    children: [
      SettingsSection(
        title: 'Language',
        children: [
          SettingsRow(
            title: 'Default language',
            subtitle: "If a video doesn't have it, no subtitles are loaded. Off: every video starts without subtitles",
            trailing: ListenableBuilder(
              listenable: Listenable.merge([AppSettings.subtitleLanguage, AppSettings.autoSubtitles]),
              builder: (context, _) {
                final lang = AppSettings.subtitlesEnabled ? AppSettings.subtitleLanguage.value : 'Off';
                return PopupMenuButton<String>(
                tooltip: '',
                color: VyseColors.surfaceHi,
                initialValue: lang,
                onSelected: (l) {
                  // Off is Auto-enable subtitles off; a language turns it back on
                  AppSettings.autoSubtitles.set(l != 'Off');
                  if (l != 'Off') AppSettings.subtitleLanguage.set(l);
                },
                itemBuilder: (_) => [for (final l in ['Off', ...subtitleLanguages]) PopupMenuItem(value: l, height: 38, child: Text(l == 'Off' ? 'None (Off)' : l))],
                child: Container(
                  padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
                  decoration: BoxDecoration(color: VyseColors.ink.withValues(alpha: .07), borderRadius: BorderRadius.circular(10)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(lang, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                      const SizedBox(width: 6),
                      Icon(Icons.expand_more_rounded, size: 18, color: VyseColors.textDim),
                    ],
                  ),
                ),
              );
              },
            ),
          ),
        ],
      ),
      SettingsSection(
        title: 'Timing',
        children: [
          SettingsRow(
            title: 'Sync automatically',
            subtitle: "Lines downloaded subtitles up with the video's own, or with the voices in it",
            trailing: SettingsToggle(AppSettings.autoSyncSubtitles),
          ),
        ],
      ),
      SettingsSection(
        title: 'Caption style',
        subtitle: m3 || LinuxTv.isTv
            ? 'Drawn by the player, so the preview is close but not exact.'
            : "Drawn by the player's subtitle engine (libass), so the preview is close but not exact.",
        children: [
          const Padding(padding: EdgeInsets.only(top: 18, bottom: 4), child: _SubtitlePreview()),
          if (!m3)
            SettingsRow(
              title: 'Font',
              subtitle: 'Go Noto covers every language. Other fonts fall back to it for letters they lack.',
              trailing: const _FontButton(),
            ),
          SettingsRow(title: 'Bold', trailing: SettingsToggle(AppSettings.subtitleBold)),
          SettingsRow(title: 'Italic', trailing: SettingsToggle(AppSettings.subtitleItalic)),
          ValueListenableBuilder(
            valueListenable: AppSettings.subtitleSize,
            builder: (context, size, _) => SettingsRow(
              title: 'Text size',
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _RoundIcon(icon: Icons.remove_rounded, onTap: size > captionSizeMin ? () => AppSettings.subtitleSize.set(size - captionSizeStep) : null),
                  SizedBox(
                    width: 62,
                    child: Text(
                      '${size}px',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  _RoundIcon(icon: Icons.add_rounded, onTap: size < captionSizeMax ? () => AppSettings.subtitleSize.set(size + captionSizeStep) : null),
                ],
              ),
            ),
          ),
          SettingsRow(title: 'Text colour', trailing: _Swatches(setting: AppSettings.subtitleColor, colors: _captionColors)),
          if (!m3)
            SettingsRow(
              title: 'Letter spacing',
              trailing: _Stepper(setting: AppSettings.subtitleSpacing, min: -20, max: 50, step: 5, label: (v) => v == 0 ? 'Normal' : _tenths(v)),
            ),
        ],
      ),
      SettingsSection(
        title: 'Background box',
        children: [
          SettingsRow(
            title: 'Box',
            subtitle: m3 ? 'A box behind the text. With no box, the outline below is used.' : 'A box behind the text. With no box, the outline and shadow below are used.',
            below: SettingsSegmented<int>(setting: AppSettings.subtitleBackground, options: captionBoxLevels, label: (v) => v == 0 ? 'None' : '$v%'),
          ),
          SettingsRow(title: 'Box colour', trailing: _Swatches(setting: AppSettings.subtitleBackColor, colors: captionBoxColors)),
        ],
      ),
      ValueListenableBuilder(
        valueListenable: AppSettings.subtitleBackground,
        builder: (context, back, _) => SettingsSection(
          title: m3 ? 'Outline' : 'Outline & shadow',
          subtitle: back > 0 ? (m3 ? 'Turn the background box off to use it.' : 'Turn the background box off to use these.') : null,
          children: [
            SettingsRow(
              title: 'Outline',
              subtitle: m3 ? 'On or off: Media3 draws it at one thickness' : null,
              trailing: _Stepper(setting: AppSettings.subtitleOutline, min: 0, max: 80, step: 5, label: (v) => v == 0 ? 'None' : (m3 ? 'On' : _tenths(v))),
            ),
            SettingsRow(title: 'Outline colour', trailing: _Swatches(setting: AppSettings.subtitleOutlineColor, colors: captionOutlineColors)),
            if (!m3) ...[
              SettingsRow(
                title: 'Shadow',
                trailing: _Stepper(setting: AppSettings.subtitleShadow, min: 0, max: 60, step: 5, label: (v) => v == 0 ? 'None' : _tenths(v)),
              ),
              SettingsRow(
                title: 'Shadow strength',
                below: SettingsSegmented<int>(
                  setting: AppSettings.subtitleShadowColor,
                  options: const [0x60000000, 0xA0000000, 0xFF000000],
                  label: (v) => switch (v) { 0x60000000 => 'Soft', 0xA0000000 => 'Medium', _ => 'Strong' },
                ),
              ),
              SettingsRow(
                title: 'Soft edges',
                subtitle: 'Blurs the outline a little',
                trailing: _Stepper(setting: AppSettings.subtitleBlur, min: 0, max: 30, step: 5, label: (v) => v == 0 ? 'Off' : _tenths(v)),
              ),
            ],
          ],
        ),
      ),
      SettingsSection(
        title: 'Position',
        children: [
          SettingsRow(
            title: 'Place at',
            trailing: SettingsSegmented<bool>(setting: AppSettings.subtitleTop, options: const [false, true], label: (v) => v ? 'Top' : 'Bottom'),
          ),
          SettingsRow(
            title: 'Distance from the edge',
            subtitle: "Of the screen's height. Bottom subtitles still move up while the controls show.",
            trailing: _Stepper(setting: AppSettings.subtitleLift, min: 0, max: 45, step: 1, label: (v) => v == 0 ? 'Edge' : '$v%'),
          ),
          SettingsRow(
            title: 'Keep on the picture',
            subtitle: "Never put subtitles in a film's black bars",
            trailing: SettingsToggle(AppSettings.subtitleOnPicture),
          ),
        ],
      ),
      // (Media3 leaves styled subtitles as their makers styled them: nothing to choose)
      // (an LG or a Samsung TV's player reads styled subtitles as plain text: nothing to choose there)
      if (!m3 && !LinuxTv.isTv) ValueListenableBuilder(
        valueListenable: AppSettings.subtitleAss,
        builder: (context, mode, _) => SettingsSection(
          title: 'Styled subtitles',
          subtitle: 'Anime fansubs (ASS/SSA) often bring their own fonts, colours, signs and karaoke.',
          children: [
            SettingsRow(
              title: 'Show them',
              subtitle: switch (mode) {
                'force' => 'Your font and colours on everything. Signs and karaoke can look wrong.',
                'strip' => 'Plain text in your style: no signs, karaoke or positions.',
                _ => 'As their makers styled them, only scaled to the screen.',
              },
              below: SettingsSegmented<String>(
                setting: AppSettings.subtitleAss,
                options: const ['scale', 'force', 'strip'],
                label: (v) => switch (v) { 'force' => 'Use my style', 'strip' => 'Plain', _ => 'Keep as made' },
              ),
            ),
          ],
        ),
      ),
      SettingsSection(
        title: 'Reset',
        children: [
          SettingsRow(
            title: 'Caption style',
            subtitle: 'Back to how Bijou draws subtitles out of the box',
            trailing: SettingsSmallButton(label: 'Reset', icon: Icons.restart_alt_rounded, onTap: SubtitleStyle.resetCaption),
          ),
        ],
      ),
    ],
  );
}

String _tenths(int v) => (v / 10).toStringAsFixed(v % 10 == 0 ? 0 : 1);

/// A row of colour dots for a colour setting.
class _Swatches extends StatelessWidget {
  const _Swatches({required this.setting, required this.colors});
  final Setting<int> setting;
  final List<int> colors;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: setting,
    builder: (context, value, _) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final c in colors)
          Pressable(
            onTap: () => setting.set(c),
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
    ),
  );
}

/// − value + for an int setting.
class _Stepper extends StatelessWidget {
  const _Stepper({required this.setting, required this.min, required this.max, required this.step, required this.label});
  final Setting<int> setting;
  final int min, max, step;
  final String Function(int) label;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: setting,
    builder: (context, v, _) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _RoundIcon(icon: Icons.remove_rounded, onTap: v > min ? () => setting.set((v - step).clamp(min, max)) : null),
        SizedBox(
          width: 70,
          child: Text(label(v), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
        _RoundIcon(icon: Icons.add_rounded, onTap: v < max ? () => setting.set((v + step).clamp(min, max)) : null),
      ],
    ),
  );
}

/// How the subtitles will look, drawn by Flutter from the same settings libass gets.
class _SubtitlePreview extends StatelessWidget {
  const _SubtitlePreview();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([...SubtitleStyle.settings, PlayerEngine.changes]),
    builder: (context, _) {
      const h = 190.0;
      // (Media3 draws its own font, one outline thickness, no shadow or blur: SubtitleStyle.media3Skips)
      final m3 = PlayerEngine.isMedia3;
      final size = AppSettings.subtitleSize.value * .8;
      final back = AppSettings.subtitleBackground.value;
      final box = back > 0;
      final top = AppSettings.subtitleTop.value;
      final edge = 14 + AppSettings.subtitleLift.value / 100 * h;
      final outline = box ? 0.0 : (m3 ? (AppSettings.subtitleOutline.value > 0 ? 1.6 : 0.0) : AppSettings.subtitleOutline.value / 10 * 1.2);
      final shadow = box || m3 ? 0.0 : AppSettings.subtitleShadow.value / 10 * 1.2;
      final blur = m3 ? 0.0 : AppSettings.subtitleBlur.value / 10 * 1.5;
      final base = TextStyle(
        fontFamily: m3 ? null : SubtitleStyle.choiceFor(AppSettings.subtitleFont.value).preview,
        fontSize: size,
        height: 1.25,
        fontWeight: AppSettings.subtitleBold.value ? FontWeight.w700 : FontWeight.w400,
        fontStyle: AppSettings.subtitleItalic.value ? FontStyle.italic : FontStyle.normal,
        letterSpacing: m3 ? 0 : AppSettings.subtitleSpacing.value / 10 * 1.2,
      );
      const sample = 'This is how subtitles will look';
      Widget text = Stack(
        children: [
          if (outline > 0)
            Text(
              sample,
              textAlign: TextAlign.center,
              style: base.copyWith(
                foreground: Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = outline * 2
                  ..strokeJoin = StrokeJoin.round
                  ..color = Color(AppSettings.subtitleOutlineColor.value)
                  ..maskFilter = blur > 0 ? MaskFilter.blur(BlurStyle.normal, blur) : null,
              ),
            ),
          Text(
            sample,
            textAlign: TextAlign.center,
            style: base.copyWith(
              color: Color(AppSettings.subtitleColor.value),
              shadows: shadow > 0 ? [Shadow(offset: Offset(shadow, shadow), blurRadius: blur, color: Color(AppSettings.subtitleShadowColor.value))] : null,
            ),
          ),
        ],
      );
      if (box) {
        text = Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: Color(AppSettings.subtitleBackColor.value).withValues(alpha: back / 100),
            borderRadius: BorderRadius.circular(6),
          ),
          child: text,
        );
      }
      return Container(
        height: h,
        alignment: top ? Alignment.topCenter : Alignment.bottomCenter,
        padding: EdgeInsets.only(top: top ? edge : 0, bottom: top ? 0 : edge, left: 16, right: 16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          gradient: const LinearGradient(colors: [Color(0xFF2A1F3D), Color(0xFF16263A), Color(0xFF3A1F1F)]),
        ),
        child: text,
      );
    },
  );
}

/// The current font; opens the font list.
class _FontButton extends StatelessWidget {
  const _FontButton();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: AppSettings.subtitleFont,
    builder: (context, family, _) {
      final choice = SubtitleStyle.choiceFor(family);
      return Pressable(
        onTap: () => _pickFont(context),
        builder: (context, hovered, _) => Container(
          constraints: const BoxConstraints(maxWidth: 240),
          padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
          decoration: BoxDecoration(color: VyseColors.ink.withValues(alpha: hovered ? .11 : .07), borderRadius: BorderRadius.circular(10)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  choice.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontFamily: choice.preview, fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.expand_more_rounded, size: 18, color: VyseColors.textDim),
            ],
          ),
        ),
      );
    },
  );

  static Future<void> _pickFont(BuildContext context) async {
    final picked = await showDialog<String>(context: context, builder: (_) => const _FontDialog());
    if (picked == null) return;
    AppSettings.subtitleFont.set(picked == SubtitleStyle.defaultFamily ? '' : picked);
  }
}

class _FontDialog extends StatefulWidget {
  const _FontDialog();

  @override
  State<_FontDialog> createState() => _FontDialogState();
}

class _FontDialogState extends State<_FontDialog> {
  final _search = TextEditingController();
  late final Future<List<SubtitleFontChoice>> _fonts = SubtitleStyle.available();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final current = SubtitleStyle.family;
    return Dialog(
      backgroundColor: VyseColors.surfaceHi,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: VyseColors.stroke)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460, maxHeight: 560),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Subtitle font', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              TextField(
                controller: _search,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(fontSize: 14),
                decoration: InputDecoration(
                  hintText: 'Search fonts',
                  isDense: true,
                  prefixIcon: const Icon(Icons.search_rounded, size: 18),
                  suffixIcon: withVoiceSearch(null, controller: _search, onHeard: (_) => setState(() {}), prompt: 'Search fonts'), // (a TV only)
                  filled: true,
                  fillColor: VyseColors.ink.withValues(alpha: .06),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: FutureBuilder<List<SubtitleFontChoice>>(
                  future: _fonts,
                  builder: (context, snap) {
                    final q = _search.text.trim().toLowerCase();
                    final list = [for (final f in snap.data ?? const <SubtitleFontChoice>[]) if (q.isEmpty || f.name.toLowerCase().contains(q)) f];
                    if (!snap.hasData) return const Center(child: CircularProgressIndicator(strokeWidth: 2));
                    return ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (context, i) {
                        final f = list[i];
                        final on = f.family == current;
                        return Pressable(
                          onTap: () => Navigator.of(context).pop(f.family),
                          builder: (context, hovered, _) => Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                            decoration: BoxDecoration(
                              color: on ? VyseColors.accent.withValues(alpha: .14) : VyseColors.ink.withValues(alpha: hovered ? .06 : 0),
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    f.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontFamily: f.preview, fontSize: 15, fontWeight: on ? FontWeight.w700 : FontWeight.w500),
                                  ),
                                ),
                                if (on) Icon(Icons.check_rounded, size: 18, color: VyseColors.accent),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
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
