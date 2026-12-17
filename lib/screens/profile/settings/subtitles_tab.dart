import 'dart:async';


import '../../../core/platform/tizen_tv.dart';
import '../../../data/playback/player_engine.dart';

import 'package:flutter/material.dart';

import '../../../core/theme.dart';
import '../../../core/tv_theme.dart' show tvLook;
import '../../../dpad/dpad_traversal.dart' show DpadLoading;
import '../../../data/app_settings.dart';
import '../../../data/subtitles/subtitle_style.dart';
import '../../../widgets/common.dart';
import '../../../widgets/voice_search.dart';
import '../../../data/settings_catalogue.dart';
import 'catalogue_rows.dart';
import 'settings_kit.dart';

typedef _C = SettingsCatalogue;

class SubtitlesTab extends StatelessWidget {
  const SubtitlesTab({super.key});

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: PlayerEngine.changes, builder: (context, _) => _body(context, PlayerEngine.isMedia3));

  /// [m3]: Media3 is the engine, so style parts only mpv draws (SubtitleStyle.media3Skips) are hidden.
  Widget _body(BuildContext context, bool m3) => Column(
    children: [
      SettingsSection(title: 'Language', children: [CatalogueRow(_C.subtitleLanguage)]),
      SettingsSection(title: 'Timing', children: [CatalogueRow(_C.autoSyncSubtitles)]),
      SettingsSection(
        title: _C.captionStyle.title,
        subtitle: m3 || LinuxTv.isTv
            ? 'Drawn by the player, so the preview is close but not exact.'
            : "Drawn by the player's subtitle engine (libass), so the preview is close but not exact.",
        children: [
          const Padding(padding: EdgeInsets.only(top: 18, bottom: 4), child: _SubtitlePreview()),
          if (_C.subtitleFont.available) SettingsRow(title: _C.subtitleFont.title, subtitle: _C.subtitleFont.subtitle, trailing: const _FontButton()),
          CatalogueRow(_C.subtitleBold),
          CatalogueRow(_C.subtitleItalic),
          CatalogueRow(_C.subtitleSize, valueWidth: 62),
          CatalogueRow(_C.subtitleColor),
          if (_C.subtitleSpacing.available) CatalogueRow(_C.subtitleSpacing),
        ],
      ),
      SettingsSection(
        title: _C.backgroundBox.title,
        children: [CatalogueRow(_C.subtitleBackground), CatalogueRow(_C.subtitleBackColor)],
      ),
      ValueListenableBuilder(
        valueListenable: AppSettings.subtitleBackground,
        builder: (context, back, _) => SettingsSection(
          title: m3 ? 'Outline' : 'Outline & shadow',
          subtitle: back > 0 ? (m3 ? 'Turn the background box off to use it.' : 'Turn the background box off to use these.') : null,
          children: [
            CatalogueRow(_C.subtitleOutline),
            CatalogueRow(_C.subtitleOutlineColor),
            if (_C.subtitleShadow.available) CatalogueRow(_C.subtitleShadow),
            if (_C.subtitleShadowColor.available) CatalogueRow(_C.subtitleShadowColor),
            if (_C.subtitleBlur.available) CatalogueRow(_C.subtitleBlur),
          ],
        ),
      ),
      SettingsSection(
        title: _C.position.title,
        children: [CatalogueRow(_C.subtitleTop, inline: true), CatalogueRow(_C.subtitleLift), CatalogueRow(_C.subtitleOnPicture)],
      ),
      if (_C.styledSubtitles.available)
        SettingsSection(title: _C.styledSubtitles.title, subtitle: _C.styledSubtitles.subtitle, children: [CatalogueRow(_C.subtitleAss)]),
      SettingsSection(title: 'Reset', children: [CatalogueRow(_C.resetCaption)]),
    ],
  );
}

class _SubtitlePreview extends StatelessWidget {
  const _SubtitlePreview();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([...SubtitleStyle.settings, PlayerEngine.changes]),
    builder: (context, _) {
      const h = 190.0;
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
    _C.subtitleFont.take(picked);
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
                // on a TV the dialog starts on the current font, not on a field that opens the keyboard
                autofocus: !tvLook,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(fontSize: 14),
                decoration: InputDecoration(
                  hintText: 'Search fonts',
                  isDense: true,
                  prefixIcon: const Icon(Icons.search_rounded, size: 18),
                  suffixIcon: withVoiceSearch(null, controller: _search, onHeard: (_) => setState(() {}), prompt: 'Search fonts'),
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
                    if (!snap.hasData) return const DpadLoading(child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
                    if (list.isEmpty) {
                      return Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.search_off_rounded, size: 28, color: VyseColors.textDim),
                            const SizedBox(height: 10),
                            Text('No fonts match "${_search.text.trim()}"', textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 4),
                            Text('Try another name, or clear the search.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: VyseColors.textDim)),
                          ],
                        ),
                      );
                    }
                    return ListView.builder(
                      itemCount: list.length,
                      // (on a TV every row is built, so the current font can take the first focus wherever it is)
                      cacheExtent: tvLook ? 100000 : null,
                      itemBuilder: (context, i) {
                        final f = list[i];
                        final on = f.family == current;
                        return Pressable(
                          autofocus: tvLook && on && q.isEmpty,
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
