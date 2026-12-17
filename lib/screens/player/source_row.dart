import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../../core/tv_theme.dart';
import '../../core/platform/apple_tv.dart' show AppleTv;
import '../../core/platform/platform_detector.dart' show PlatformDetector;
import '../../core/platform/tizen_tv.dart' show LinuxTv;
import '../../data/app_settings.dart';
import '../../data/sources/addons.dart';
import '../../data/sources/debrid/debrid.dart' show Debrid;
import '../../data/sources/badges.dart';
import '../../data/catalog/meta_addons.dart';
import '../../data/sources/torrents.dart';
import '../../widgets/common.dart';

class _Opens extends StatelessWidget {
  const _Opens({required this.link, this.notice = false});
  final String link;
  final bool notice;

  @override
  Widget build(BuildContext context) {
    final tv = PlatformDetector.isTV() || LinuxTv.isTv || AppleTv.isTv;
    final youTube = link.contains('youtube.com/') || link.contains('youtu.be/');
    final where = notice
        ? 'A message from the addon, not a source'
        : StremioLink.parse(link) != null
        ? 'Opens in Bijou'
        : (youTube && !LinuxTv.isTv && !AppleTv.isTv ? 'Opens on YouTube' : (tv ? 'Opens on your phone (QR code)' : 'Opens in your browser'));
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(notice ? Icons.info_outline_rounded : Icons.open_in_new_rounded, size: 14, color: VyseColors.accent),
        const SizedBox(width: 6),
        Flexible(
          child: Text(where, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: VyseColors.accent)),
        ),
      ],
    );
  }
}

class SourceRow extends StatelessWidget {
  const SourceRow({super.key, required this.stream, required this.phone, required this.onTap, this.playing = false, this.onReportBad, this.autofocus = false});
  final AddonStream stream;

  /// Where the page starts: the remote is moved here when it lists, unless a key has been pressed since the page opened.
  final bool autofocus;
  final bool phone;
  final VoidCallback onTap;
  final bool playing;
  final VoidCallback? onReportBad;

  static Widget get _now => Text(
    'NOW PLAYING',
    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: VyseColors.accent),
  );

  @override
  Widget build(BuildContext context) {
    final s = stream;
    final description = s.description;
    final bad = ReportedBadStreams.isBad(s);
    final badges = [
      if (bad) _tagBadge('Reported bad', 0xFFDC3545),
      if (s.isCam) _tagBadge('CAM / TS', 0xFFFD7E14),
      ...s.badges,
    ];
    // a torrent starts fetching its file list as soon as you point at it or press it
    void prepare() {
      if (s.torrent && !Debrid.active) Torrents.prepare(s.infoHash!, trackers: s.trackers, title: s.release);
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: MouseRegion(
        onEnter: (_) => prepare(),
        child: Listener(
          onPointerDown: (_) => prepare(),
          child: Pressable(
            onTap: onTap,
            autofocus: autofocus,
            builder: (context, hovered, pressed) => AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              padding: EdgeInsets.fromLTRB(phone ? 14 : 18, 14, phone ? 14 : 16, 14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: pressed ? const Color(0x1FFFFFFF) : (hovered ? const Color(0x14FFFFFF) : const Color(0x0BFFFFFF)),
                border: playing ? Border.all(color: VyseColors.accent.withValues(alpha: .55)) : null,
              ),
              child: phone
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (playing) ...[_now, const SizedBox(height: 8)],
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            AddonLogo(addon: s.addon, size: 34),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (description.isNotEmpty) Text(description, maxLines: 7, overflow: TextOverflow.ellipsis, style: _descStyle),
                                  if (!s.playable) ...[SizedBox(height: description.isEmpty ? 0 : 8), _Opens(link: s.external!, notice: s.notice)],
                                ],
                              ),
                            ),
                            if (s.torrent && !AppSettings.hideCopyAndDownload.value) ...[const SizedBox(width: 6), _CopyMagnet(stream: s)],
                            if (onReportBad != null) ...[const SizedBox(width: 4), _FlagBad(bad: bad, onTap: onReportBad!)],
                          ],
                        ),
                        if (badges.isNotEmpty) ...[const SizedBox(height: 12), BadgeRow(badges: badges)],
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AddonLogo(addon: s.addon, size: 44),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (playing) ...[_now, const SizedBox(height: 6)],
                              if (description.isNotEmpty) Text(description, maxLines: 7, overflow: TextOverflow.ellipsis, style: _descStyle),
                              if (!s.playable) ...[SizedBox(height: description.isEmpty ? 0 : 8), _Opens(link: s.external!, notice: s.notice)],
                              if (badges.isNotEmpty) ...[SizedBox(height: description.isEmpty ? 0 : 12), BadgeRow(badges: badges)],
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        AnimatedOpacity(
                          duration: const Duration(milliseconds: 140),
                          opacity: hovered || bad ? 1 : 0,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (onReportBad != null) ...[_FlagBad(bad: bad, onTap: onReportBad!), const SizedBox(width: 6)],
                              if (s.torrent && !AppSettings.hideCopyAndDownload.value) ...[_CopyMagnet(stream: s), const SizedBox(width: 6)],
                              const Padding(
                                padding: EdgeInsets.only(top: 2),
                                child: Icon(Icons.play_arrow_rounded, size: 22, color: VyseDark.text),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }

  static const _descStyle = TextStyle(fontSize: 13, height: 1.5, color: Color(0xFFB4B9D2));

  static final _never = RegExp(r'(?!)');

  static SourceBadge _tagBadge(String label, int color) => SourceBadge(
    id: 'flag:$label',
    group: 'flag',
    name: label,
    pattern: _never,
    tag: color,
    text: 0xFFFFFFFF,
  );

}

class _FlagBad extends StatelessWidget {
  const _FlagBad({required this.bad, required this.onTap});
  final bool bad;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _RowIcon(
    tooltip: bad ? 'Clear bad source flag' : 'Report wrong title / bad file',
    onTap: onTap,
    icon: bad ? Icons.flag_rounded : Icons.outlined_flag_rounded,
    color: bad ? const Color(0xFFFF6B6B) : VyseDark.textDim,
  );
}

class _CopyMagnet extends StatelessWidget {
  const _CopyMagnet({required this.stream});
  final AddonStream stream;

  @override
  Widget build(BuildContext context) => _RowIcon(
    tooltip: 'Copy magnet link',
    onTap: () {
      Clipboard.setData(ClipboardData(text: Torrents.magnet(stream.infoHash!, trackers: stream.trackers, title: stream.release)));
      showToast(context, const Text('Magnet link copied', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.link_rounded);
    },
    icon: Icons.link_rounded,
    color: VyseDark.textDim,
  );
}

/// A row's small icon action: a D-pad stop that wears the app's ring, like every other.
class _RowIcon extends StatelessWidget {
  const _RowIcon({required this.tooltip, required this.onTap, required this.icon, required this.color});
  final String tooltip;
  final VoidCallback onTap;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Pressable(
    tooltip: tooltip,
    onTap: onTap,
    focusRadius: 14,
    builder: (context, hovered, _) => AnimatedContainer(
      duration: TvTheme.colourChange,
      width: 28,
      height: 28,
      decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: hovered ? .1 : 0)),
      child: Icon(icon, size: 18, color: hovered && color == VyseDark.textDim ? VyseDark.text : color),
    ),
  );
}

class AddonLogo extends StatelessWidget {
  const AddonLogo({super.key, required this.addon, required this.size});
  final Addon addon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final letter = Container(
      color: const Color(0x1FFFFFFF),
      alignment: Alignment.center,
      child: Text(
        addon.name.isEmpty ? '?' : addon.name.characters.first.toUpperCase(),
        style: TextStyle(fontSize: size * .42, fontWeight: FontWeight.w800, color: VyseDark.textDim),
      ),
    );
    return Tooltip(
      message: addon.name,
      waitDuration: tooltipWait(const Duration(milliseconds: 400)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * .24),
        child: SizedBox.square(
          dimension: size,
          child: addon.logo == null
              ? letter
              : CachedNetworkImage(
                  imageUrl: addon.logo!,
                  fit: BoxFit.cover,
                  memCacheWidth: (size * 3).round(),
                  placeholder: (_, _) => const ColoredBox(color: Color(0x14FFFFFF)),
                  errorWidget: (_, _, _) => letter,
                ),
        ),
      ),
    );
  }
}

class BadgeRow extends StatelessWidget {
  const BadgeRow({super.key, required this.badges, this.height = 19});
  final List<SourceBadge> badges;
  final double height;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 7,
    runSpacing: 7,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [for (final b in badges) _BadgeView(badge: b, height: height)],
  );
}

class _BadgeView extends StatelessWidget {
  const _BadgeView({required this.badge, required this.height});
  final SourceBadge badge;
  final double height;

  static String _plain(String s) => s.replaceAll(RegExp(r'[^\x20-\x7E]'), '').trim();

  @override
  Widget build(BuildContext context) {
    final b = badge;
    final tag = Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        color: b.tag != null && (b.tag! >> 24) > 0 ? Color(b.tag!) : const Color(0x1AFFFFFF),
        border: b.border != null && (b.border! >> 24) > 0 ? Border.all(color: Color(b.border!)) : null,
      ),
      child: Center(
        widthFactor: 1,
        child: Text(
          _plain(b.name),
          style: TextStyle(
            fontSize: 12,
            height: 1, // (a 14-point row fits it)
            fontWeight: FontWeight.w800,
            letterSpacing: .3,
            color: b.text != null && (b.text! >> 24) > 0 ? Color(b.text!) : VyseDark.textDim,
          ),
        ),
      ),
    );
    if (b.image == null) return tag;
    return Tooltip(
      message: _plain(b.name),
      waitDuration: tooltipWait(const Duration(milliseconds: 500)),
      child: CachedNetworkImage(
        imageUrl: b.image!,
        height: height,
        fit: BoxFit.contain,
        memCacheHeight: (height * 3).round(), // some are 2000 px wide; keep them light
        fadeInDuration: const Duration(milliseconds: 150),
        placeholder: (_, _) => SizedBox(height: height, width: height * 2),
        errorWidget: (_, _, _) => tag,
      ),
    );
  }
}
