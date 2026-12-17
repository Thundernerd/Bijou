import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../data/app_settings.dart';
import '../../data/subtitles/subtitle_style.dart';
import '../../data/subtitles/subtitles.dart' as sub;
import '../../widgets/common.dart';
import 'tv_menus.dart';
import 'menu_kit.dart';
import 'player_menus.dart' show PanelFit;

class SubtitlesPane extends StatefulWidget {
  const SubtitlesPane({
    super.key,
    required this.fit,
    required this.offset,
    required this.tracks,
    required this.loading,
    required this.active,
    required this.onTrack,
    required this.onSync,
    this.art,
    this.autoSync = false,
    this.autoSyncNote,
    this.onAutoSync,
    this.onSyncNow,
    this.onUndoSync,
    this.onLoadLocal,
    this.secondaryActive,
    this.onSecondaryTrack,
  });
  final PanelFit fit;
  final double offset;
  final List<sub.SubtitleTrack> tracks;
  final bool loading;
  final sub.SubtitleTrack? active;
  final ValueChanged<sub.SubtitleTrack?> onTrack;
  final VoidCallback onSync;
  final String? art;

  final bool autoSync;
  final String? autoSyncNote;
  final ValueChanged<bool>? onAutoSync;

  final VoidCallback? onSyncNow;
  final VoidCallback? onUndoSync;
  final VoidCallback? onLoadLocal;
  final sub.SubtitleTrack? secondaryActive;
  final ValueChanged<sub.SubtitleTrack?>? onSecondaryTrack;

  @override
  State<SubtitlesPane> createState() => _SubtitlesPaneState();
}

class _SubtitlesPaneState extends State<SubtitlesPane> {
  static const _dualKey = '__dual__';
  bool _style = false;
  String? _open; // the language being browsed (or [_dualKey] for dual subtitles)
  bool _onOff = false; // a TV: the ring is on Off, so no language's subtitles show beside it

  @override
  Widget build(BuildContext context) {
    if (widget.fit.tv) return _tvRails();
    final list = MenuSlide(
      index: _open == null ? 0 : (_open == _dualKey ? 2 : 1),
      child: _open == null ? _languages() : (_open == _dualKey ? _dualFiles() : _files(_open!)),
    );
    if (!widget.fit.narrow) {
      return SizedBox(
        height: widget.fit.maxBody,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: list),
            Container(width: 1, margin: const EdgeInsets.symmetric(vertical: 12), color: MenuInk.hair),
            SizedBox(width: 244, child: _SubtitleStyle(art: widget.art)),
          ],
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(10, shortMenus(context) ? 6 : 8, 10, 0),
          child: MenuSegments<bool>(
            value: _style,
            height: shortMenus(context) ? 30 : 32,
            fontSize: 12,
            options: const [(false, 'Tracks'), (true, 'Appearance')],
            onChanged: (v) => setState(() => _style = v),
          ),
        ),
        Flexible(
          child: MenuSlide(index: _style ? 1 : 0, child: _style ? _SubtitleStyle(art: widget.art) : list),
        ),
      ],
    );
  }

  Map<String, List<sub.SubtitleTrack>> get _groups {
    final groups = <String, List<sub.SubtitleTrack>>{};
    for (final t in widget.tracks) {
      (groups[t.language] ??= []).add(t);
    }
    return groups;
  }

  Widget _languages() {
    final groups = _groups;
    final real = groups.entries.where((e) => e.value.any((t) => !t.translated)).toList();
    final made = groups.entries.where((e) => e.value.every((t) => t.translated)).toList();
    var i = 0;
    return MenuScroll(
      children: [
        Rise(
          index: i++,
          child: MenuOnward(
            title: 'Sync subtitles',
            detail: widget.offset == 0 ? 'Line them up with the dialogue' : 'Offset ${widget.offset > 0 ? '+' : ''}${widget.offset}s',
            onTap: widget.onSync,
          ),
        ),
        if (widget.onAutoSync case final onAutoSync?)
          Rise(
            index: i++,
            child: MenuRow(title: 'Sync automatically', detail: widget.autoSyncNote, detailLines: 2, value: widget.autoSync ? 'On' : 'Off', onTap: () => onAutoSync(!widget.autoSync)),
          ),
        if (widget.onSyncNow case final now?)
          Rise(
            index: i++,
            child: MenuRow(title: 'Sync now', detail: 'Times this file again, from the start', onTap: now),
          ),
        if (widget.onUndoSync case final undo?)
          Rise(
            index: i++,
            child: MenuRow(title: 'Undo automatic timing', detail: 'Back to the timing it had before', onTap: undo),
          ),
        Rise(
          index: i++,
          child: MenuRow(title: 'Off', selected: widget.active == null, onTap: () => widget.onTrack(null)),
        ),
        if (widget.onLoadLocal case final onLoadLocal?)
          Rise(
            index: i++,
            child: MenuOnward(title: 'Load local file…', detail: 'Load .srt, .vtt or .ass from this device', onTap: onLoadLocal),
          ),
        if (widget.onSecondaryTrack != null && widget.tracks.isNotEmpty)
          Rise(
            index: i++,
            child: MenuOnward(
              title: 'Dual subtitles',
              detail: widget.secondaryActive == null ? 'Off · show a second language alongside' : '${widget.secondaryActive!.language} · ${_name(widget.secondaryActive!, widget.tracks)}',
              onTap: () => setState(() => _open = _dualKey),
            ),
          ),
        if (widget.loading)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))),
          )
        else if (groups.isEmpty)
          const Padding(
            padding: EdgeInsets.all(14),
            child: Text('No subtitles found for this one', style: TextStyle(fontSize: 12.5, color: MenuInk.dim)),
          )
        else ...[
          for (final e in real) Rise(index: i++, child: _language(e.key, e.value)),
          if (made.isNotEmpty) ...[
            const MenuCaption('AUTO-TRANSLATED'),
            for (final e in made) Rise(index: i++, child: _language(e.key, e.value)),
          ],
        ],
      ],
    );
  }

  Widget _language(String lang, List<sub.SubtitleTrack> list) {
    final real = list.where((t) => !t.translated).length;
    final on = widget.active?.language == lang;
    return MenuRow(
      title: lang,
      detail: [
        if (real > 0) '$real ${real == 1 ? 'file' : 'files'}' else 'Translated on demand',
        if (on) _name(widget.active!, list),
      ].join(' · '),
      chevron: true,
      selected: on,
      onTap: () => setState(() => _open = lang),
    );
  }

  /// Timed to a camera copy in a cinema: off against a Blu-ray or web release.
  static bool _cam(sub.SubtitleTrack t) => RegExp(r'(^|[^a-z0-9])(hd-?cam|cam(rip)?|hd-?ts|telesync|ts|tc|telecine|hdtc)([^a-z0-9]|$)', caseSensitive: false).hasMatch(t.release);

  static bool _extra(sub.SubtitleTrack t) =>
      RegExp(r'making[ ._-]?of|behind[ ._-]?the[ ._-]?scenes|featurette|trailer|teaser|bonus|extras|the[ ._-]?asylums?[ ._-]', caseSensitive: false).hasMatch(t.release);

  List<sub.SubtitleTrack> _ordered(String lang) {
    final all = _groups[lang] ?? const <sub.SubtitleTrack>[];
    return [...all.where((t) => !_cam(t) && !_extra(t)), ...all.where((t) => _cam(t) && !_extra(t)), ...all.where(_extra)];
  }

  Widget _fileRow(sub.SubtitleTrack t, List<sub.SubtitleTrack> list, {bool entry = false}) => MenuRow(
    title: _name(t, list),
    titleLines: 2,
    selected: t.id == widget.active?.id,
    entry: entry,
    tags: [
      if (t.provider == 'Built in') const MenuTag('Built in', strong: true),
      if (t.translated) const MenuTag('Auto-translated'),
      if (t.hearingImpaired) const MenuTag('SDH'),
      if (_extra(t)) const MenuTag('Maybe not this film') else if (_cam(t)) const MenuTag('Cam copy timing'),
      MenuTag(t.format.toUpperCase()),
    ],
    onTap: () => widget.onTrack(t),
  );

  static Widget _onRing(VoidCallback arrived, Widget child) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onFocusChange: (has) {
      if (has) arrived();
    },
    child: child,
  );

  void _browse(String? lang) {
    final off = lang == null;
    if (_onOff == off && (off || _open == lang)) return;
    setState(() {
      _onOff = off;
      if (!off) _open = lang;
    });
  }

  Widget _tvRails() {
    final groups = _groups;
    final real = groups.entries.where((e) => e.value.any((t) => !t.translated)).toList();
    final made = groups.entries.where((e) => e.value.every((t) => t.translated)).toList();
    final active = widget.active;
    final using = active != null && groups.containsKey(active.language) ? active.language : null;
    final open = _onOff ? null : (_open == _dualKey ? _dualKey : (_open != null && groups.containsKey(_open) ? _open : using));
    final files = open == null || open == _dualKey ? const <sub.SubtitleTrack>[] : _ordered(open);
    final first = files.any((t) => t.id == active?.id) ? null : files.firstOrNull;

    Widget language(String lang, List<sub.SubtitleTrack> list) {
      final count = list.where((t) => !t.translated).length;
      return _onRing(
        () => _browse(lang),
        MenuRow(
          title: lang,
          detail: count == 0 ? 'Translated on demand' : null,
          selected: using == lang,
          start: false,
          entry: open == lang,
          trailing: count == 0 ? null : TvCount(count, lit: using == lang),
          onTap: () {
            _browse(lang);
            stepRightSoon(this);
          },
        ),
      );
    }

    return TvRails([
      TvRail(
        title: 'Languages',
        width: 200,
        children: [
          _onRing(
            () => _browse(null),
            MenuRow(title: 'Off', selected: active == null, entry: open == null, onTap: () => widget.onTrack(null)),
          ),
          if (widget.onLoadLocal case final onLoadLocal?)
            MenuRow(title: 'Load local file…', detail: '.srt / .vtt / .ass', onTap: onLoadLocal),
          if (widget.onSecondaryTrack != null && widget.tracks.isNotEmpty)
            _onRing(
              () => _browse(_dualKey),
              MenuRow(
                title: 'Dual subtitles',
                detail: widget.secondaryActive?.language ?? 'Off',
                selected: widget.secondaryActive != null,
                entry: open == _dualKey,
                onTap: () {
                  _browse(_dualKey);
                  stepRightSoon(this);
                },
              ),
            ),
          if (widget.loading) const TvNote('Looking…', busy: true),
          for (final e in real) language(e.key, e.value),
          if (made.isNotEmpty) ...[
            const MenuCaption('AUTO-TRANSLATED'),
            for (final e in made) language(e.key, e.value),
          ],
        ],
      ),
      TvRail(
        title: open == _dualKey ? 'Dual subtitles' : (open ?? 'Subtitles'),
        width: 330,
        count: open == _dualKey ? widget.tracks.length : (files.isEmpty ? null : files.length),
        children: [
          if (open == _dualKey && widget.onSecondaryTrack != null) ...[
            MenuRow(title: 'Off', selected: widget.secondaryActive == null, entry: widget.secondaryActive == null, onTap: () => widget.onSecondaryTrack!(null)),
            for (final t in widget.tracks)
              MenuRow(
                title: '${t.language} · ${_name(t, widget.tracks)}',
                titleLines: 2,
                selected: t.id == widget.secondaryActive?.id,
                entry: t.id == widget.secondaryActive?.id,
                tags: [MenuTag(t.format.toUpperCase())],
                onTap: () => widget.onSecondaryTrack!(t),
              ),
          ] else if (open != null && open != _dualKey)
            for (final t in files) _fileRow(t, files, entry: t.id == active?.id || identical(t, first))
          else if (widget.loading && groups.isEmpty)
            const TvNote('Looking for subtitles…', busy: true)
          else if (groups.isEmpty)
            const TvNote('No subtitles found for this one')
          else
            TvNote(active == null ? 'Subtitles are off. Pick a language to see what it has.' : 'Off turns subtitles off.'),
        ],
      ),
      _SubtitleStyle(
        art: widget.art,
        tv: true,
        offset: widget.offset,
        onSync: widget.onSync,
        autoSync: widget.autoSync,
        autoSyncNote: widget.autoSyncNote,
        onAutoSync: widget.onAutoSync,
        onSyncNow: widget.onSyncNow,
        onUndoSync: widget.onUndoSync,
      ),
    ]);
  }

  Widget _files(String lang) {
    final list = _ordered(lang);
    return MenuScroll(
      children: [
        Pressable(
          onTap: () => setState(() => _open = null),
          builder: (context, hovered, _) => Padding(
            padding: const EdgeInsets.fromLTRB(6, 4, 12, 6),
            child: Row(
              children: [
                Icon(Icons.chevron_left_rounded, size: 23, color: hovered ? Colors.white : MenuInk.dim),
                const SizedBox(width: 3),
                Expanded(
                  child: Text(lang, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, letterSpacing: -.15, color: MenuInk.title)),
                ),
                const SizedBox(width: 8),
                Text('${list.length}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: MenuInk.faint)),
              ],
            ),
          ),
        ),
        for (var i = 0; i < list.length; i++) Rise(index: i, child: _fileRow(list[i], list)),
      ],
    );
  }

  Widget _dualFiles() {
    final list = widget.tracks;
    return MenuScroll(
      children: [
        Pressable(
          onTap: () => setState(() => _open = null),
          builder: (context, hovered, _) => Padding(
            padding: const EdgeInsets.fromLTRB(6, 4, 12, 6),
            child: Row(
              children: [
                Icon(Icons.chevron_left_rounded, size: 23, color: hovered ? Colors.white : MenuInk.dim),
                const SizedBox(width: 3),
                const Expanded(
                  child: Text('Dual subtitles', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, letterSpacing: -.15, color: MenuInk.title)),
                ),
                const SizedBox(width: 8),
                Text('${list.length}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: MenuInk.faint)),
              ],
            ),
          ),
        ),
        MenuRow(title: 'Off', selected: widget.secondaryActive == null, onTap: () => widget.onSecondaryTrack?.call(null)),
        for (var i = 0; i < list.length; i++)
          Rise(
            index: i,
            child: MenuRow(
              title: '${list[i].language} · ${_name(list[i], list)}',
              titleLines: 2,
              selected: list[i].id == widget.secondaryActive?.id,
              tags: [MenuTag(list[i].format.toUpperCase())],
              onTap: () => widget.onSecondaryTrack?.call(list[i]),
            ),
          ),
      ],
    );
  }

  static String _name(sub.SubtitleTrack t, List<sub.SubtitleTrack> list) {
    final r = t.release.replaceAll(RegExp(r'\.(srt|vtt|ass|ssa|sub)$', caseSensitive: false), '').trim();
    if (r.isNotEmpty && r.toLowerCase() != t.language.toLowerCase()) return r;
    return '${t.language} ${list.indexOf(t) + 1}';
  }
}

class _SubtitleStyle extends StatelessWidget {
  const _SubtitleStyle({
    this.art,
    this.tv = false,
    this.offset = 0,
    this.onSync,
    this.autoSync = false,
    this.autoSyncNote,
    this.onAutoSync,
    this.onSyncNow,
    this.onUndoSync,
  });
  final String? art;

  final bool tv;
  final double offset;
  final VoidCallback? onSync;
  final bool autoSync;
  final String? autoSyncNote;
  final ValueChanged<bool>? onAutoSync;
  final VoidCallback? onSyncNow;
  final VoidCallback? onUndoSync;

  static const _label = TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: MenuInk.dim);

  static String _tenths(int v) => (v / 10).toStringAsFixed(v % 10 == 0 ? 0 : 1);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      AppSettings.subtitleSize,
      AppSettings.subtitleColor,
      AppSettings.subtitleBackground,
      AppSettings.subtitleBold,
      AppSettings.subtitleItalic,
      AppSettings.subtitleOutline,
      AppSettings.subtitleTop,
      AppSettings.subtitleLift,
    ]),
    builder: (context, _) {
      final size = AppSettings.subtitleSize.value;
      final color = AppSettings.subtitleColor.value;
      final back = AppSettings.subtitleBackground.value;
      final bold = AppSettings.subtitleBold.value;
      final italic = AppSettings.subtitleItalic.value;
      final outline = AppSettings.subtitleOutline.value;
      final lift = AppSettings.subtitleLift.value;
      // A box strength from the old Soft preset (40) lights the nearest of today's steps.
      final box = captionBoxLevels.reduce((a, b) => (a - back).abs() <= (b - back).abs() ? a : b);
      final preview = Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                height: 92,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (art != null)
                      CachedNetworkImage(imageUrl: art!, fit: BoxFit.cover, memCacheWidth: 520, fadeInDuration: const Duration(milliseconds: 220))
                    else
                      const ColoredBox(color: Color(0xFF14151D)),
                    const ColoredBox(color: Color(0x40000000)),
                    Align(
                      alignment: const Alignment(0, .72),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        curve: MenuInk.ease,
                        padding: EdgeInsets.symmetric(horizontal: size * .26, vertical: size * .05),
                        decoration: BoxDecoration(color: Colors.black.withValues(alpha: back / 100), borderRadius: BorderRadius.circular(size * .14)),
                        child: Text(
                          'Subtitle preview',
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: size * .52,
                            height: 1.25,
                            fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                            fontStyle: italic ? FontStyle.italic : FontStyle.normal,
                            color: Color(color),
                            shadows: back == 0 ? const [Shadow(blurRadius: 3, color: Colors.black), Shadow(offset: Offset(1, 1), blurRadius: 2, color: Colors.black)] : null,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
      final controls = <Widget>[
          MenuStepper(
            title: 'Text size',
            label: '${size}px',
            changed: size != AppSettings.subtitleSize.fallback,
            onMinus: () => size > captionSizeMin ? AppSettings.subtitleSize.set(size - captionSizeStep) : null,
            onPlus: () => size < captionSizeMax ? AppSettings.subtitleSize.set(size + captionSizeStep) : null,
            onReset: () => AppSettings.subtitleSize.set(AppSettings.subtitleSize.fallback),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 6, 8, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Colour', style: _label),
                const SizedBox(height: 8),
                Wrap(
                  runSpacing: 8,
                  children: [
                    for (final c in captionColors) _Swatch(color: Color(c), selected: color == c, onTap: () => AppSettings.subtitleColor.set(c)),
                  ],
                ),
              ],
            ),
          ),
          MenuToggle(title: 'Bold', value: bold, onChanged: AppSettings.subtitleBold.set),
          MenuToggle(title: 'Italic', value: italic, onChanged: AppSettings.subtitleItalic.set),
          MenuChoice<int>(
            title: 'Box',
            detail: 'Behind the text',
            value: box,
            options: [for (final v in captionBoxLevels) (v, v == 0 ? 'None' : '$v%')],
            onChanged: AppSettings.subtitleBackground.set,
          ),
          if (back == 0)
            MenuStepper(
              title: 'Outline',
              label: outline == 0 ? 'None' : _tenths(outline),
              changed: outline != AppSettings.subtitleOutline.fallback,
              onMinus: () => outline > 0 ? AppSettings.subtitleOutline.set(outline - 5) : null,
              onPlus: () => outline < 80 ? AppSettings.subtitleOutline.set(outline + 5) : null,
              onReset: () => AppSettings.subtitleOutline.set(AppSettings.subtitleOutline.fallback),
            ),
          MenuChoice<bool>(
            title: 'Place at',
            value: AppSettings.subtitleTop.value,
            options: const [(false, 'Bottom'), (true, 'Top')],
            onChanged: AppSettings.subtitleTop.set,
          ),
          MenuStepper(
            title: 'From the edge',
            label: lift == 0 ? 'Edge' : '$lift%',
            changed: lift != AppSettings.subtitleLift.fallback,
            onMinus: () => lift > 0 ? AppSettings.subtitleLift.set(lift - 1) : null,
            onPlus: () => lift < 45 ? AppSettings.subtitleLift.set(lift + 1) : null,
            onReset: () => AppSettings.subtitleLift.set(AppSettings.subtitleLift.fallback),
          ),
      ];
      if (tv) {
        return TvRail(
          title: 'Style',
          width: 300,
          children: [
            if (onSync != null)
              MenuOnward(
                title: 'Sync subtitles',
                detail: offset == 0 ? 'Line them up with the dialogue' : 'Offset ${offset > 0 ? '+' : ''}${offset}s',
                onTap: onSync!,
              ),
            if (onAutoSync case final onAutoSync?) MenuToggle(title: 'Sync automatically', detail: autoSyncNote, detailLines: 2, value: autoSync, onChanged: onAutoSync),
            if (onSyncNow case final now?) MenuOnward(title: 'Sync now', detail: 'Times this file again, from the start', onTap: now),
            if (onUndoSync case final undo?) MenuOnward(title: 'Undo automatic timing', detail: 'Back to the timing it had before', onTap: undo),
            ...controls,
          ],
        );
      }
      return MenuScroll(children: [preview, ...controls]);
    },
  );
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.color, required this.selected, required this.onTap});
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  // Said by TalkBack; the swatch itself shows no name.
  static const _names = {0xFFFFFFFF: 'White', 0xFFFFE14D: 'Yellow', 0xFF4DE1FF: 'Cyan', 0xFF5BE37D: 'Green', 0xFFFF6FB5: 'Pink'};

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: Semantics(
      label: _names[color.toARGB32()] ?? 'Colour',
      selected: selected,
      button: true,
      child: Pressable(
        onTap: onTap,
        // The accent ring is focus; the chosen colour shows a tick instead.
        builder: (context, hovered, _) => AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: MenuInk.ease,
          width: 30,
          height: 30,
          padding: EdgeInsets.all(selected ? 3.5 : 6),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white.withValues(alpha: selected ? .7 : (hovered ? .3 : .12)), width: 1.5),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(shape: BoxShape.circle, color: color),
            child: selected
                ? Icon(Icons.check_rounded, size: 15, color: color.computeLuminance() > .4 ? Colors.black : Colors.white)
                : null,
          ),
        ),
      ),
    ),
  );
}
