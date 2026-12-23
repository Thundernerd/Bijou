import 'dart:math' as math;

import '../../data/account/account.dart';
import '../../core/platform/platform_detector.dart' show PlatformDetector;
import '../../data/phone_edit/phone_session.dart';
import 'account_sheet.dart';
import 'server_setup.dart' show showServerSheet;
import 'phone_edit_dialog.dart';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../core/layout.dart';
import '../../core/theme.dart';
import '../../core/lean.dart';
import '../../core/tv_theme.dart';
import '../../data/app_settings.dart';
import '../../data/profiles/profiles.dart';
import '../../dpad/dpad_traversal.dart';
import '../../widgets/common.dart';
import '../../widgets/page_scrollbar.dart';
import '../../widgets/section_chrome.dart';
import '../../widgets/m3.dart';
import '../../widgets/tv.dart';
import '../profiles/profiles_page.dart' show openProfiles;
import 'avatar_picker.dart';
import 'backup_settings.dart';
import 'lan_sync_settings.dart';
import 'profile_avatar.dart';
import 'settings/settings_kit.dart';
import 'settings/account_tab.dart';
import 'settings/appearance_tab.dart';
import 'settings/playback_tab.dart';
import 'settings/addons_tab.dart';
import 'settings/debrid_tab.dart';
import 'settings/about_tab.dart';
import 'settings/danger_tab.dart';

export 'profile_avatar.dart' show ProfileAvatar;

enum _Tab {
  account('Account', 'Signing in, your profiles and sync.', Icons.person_outline_rounded),
  appearance('Appearance', 'How Bijou looks: the style, Home, title pages, the player and the navbar.', Icons.palette_outlined),
  playback('Playback', 'How videos play, and their subtitles. Saved on this device.', Icons.play_circle_outline_rounded),
  sources('Sources', 'Where films and shows come from: your addons, plugins and debrid services.', Icons.dns_outlined),
  devices('Devices & backup', 'Your other devices on this network, and backups of your settings and libraries.', Icons.devices_rounded),
  about('About', 'Bijou, its version and where to find us, and resets.', Icons.info_outline_rounded);

  const _Tab(this.label, this.blurb, this.icon);
  final String label;
  final String blurb;
  final IconData icon;
}

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key, this.addons = false, this.backup = false});
  static const route = 'profile';

  final bool addons;


  final bool backup;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  static _Tab _last = _Tab.account;
  late _Tab _tab = _asked?.tab ?? _last;

  late ({_Tab tab, String? part, int n})? _asked = widget.backup
      ? (tab: _Tab.devices, part: 'Backup & Restore', n: 0)
      : widget.addons
          ? (tab: _Tab.sources, part: 'Addons', n: 0)
          : null;
  final _scroll = ScrollController();

  /// Each tab's content, to find its first stop when Right comes from the rail.
  final _contents = <_Tab, FocusNode>{};

  @override
  void initState() {
    super.initState();
    if (_asked != null) _last = _tab;
  }

  ({String? part, int n})? _askedOf(_Tab tab) => _asked?.tab == tab ? (part: _asked!.part, n: _asked!.n) : null;

  @override
  void dispose() {
    _scroll.dispose();
    for (final n in _contents.values) {
      n.dispose();
    }
    super.dispose();
  }

  void _pick(_Tab t) => setState(() {
        _tab = _last = t;
        _asked = (tab: t, part: null, n: (_asked?.n ?? 0) + 1);
      });

  /// The tabs select on OK, so on a TV Right from a focused tab that isn't the selected one would go into the
  /// selected tab's content: it selects that tab, then goes into its content.
  KeyEventResult _rightFrom(_Tab t, KeyEvent event) {
    if (!tvLook || t == _tab || event is! KeyDownEvent || event.logicalKey != LogicalKeyboardKey.arrowRight) return KeyEventResult.ignored;
    _pick(t);
    _enter(t);
    return KeyEventResult.handled;
  }

  void _enter(_Tab t, [int tries = 0]) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || _tab != t) return;
    final content = _contents[t];
    final scope = content?.nearestScope;
    final stop = content == null || scope == null ? null : Dpad.firstStop(scope, where: (n) => n.ancestors.contains(content));
    if (stop != null) return stop.requestFocus();
    if (tries < 5) _enter(t, tries + 1);
  });

  Widget _content() => AnimatedSwitcher(
    duration: Lean.on ? Duration.zero : const Duration(milliseconds: 220),
    child: Focus(
      key: ValueKey(_tab),
      focusNode: _contents.putIfAbsent(_tab, () => FocusNode(debugLabel: 'settings ${_tab.label}', canRequestFocus: false, skipTraversal: true)),
      canRequestFocus: false,
      skipTraversal: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_tab.label,
              style: tvLook
                  ? Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)
                  : const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -.8)),
          const SizedBox(height: 6),
          Text(_tab.blurb, style: TextStyle(fontSize: 13, color: VyseColors.textDim)),
          const SizedBox(height: 26),
          switch (_tab) {
            _Tab.account => SettingsParts(tab: 'Account', open: _askedOf(_Tab.account), parts: [
                SettingsPart('Profile and sign-in', 'Your name and avatar, profiles, signing in, Discord and connected services', Icons.person_outline_rounded, (_) => const AccountTab()),
              ]),
            _Tab.appearance => AppearanceTab(open: _askedOf(_Tab.appearance)),
            _Tab.playback => PlaybackTab(open: _askedOf(_Tab.playback)),
            _Tab.sources => SettingsParts(tab: 'Sources', open: _askedOf(_Tab.sources), parts: [
                SettingsPart('Addons', 'Stremio addons and plugins for catalogs, sources and subtitles. Synced with your account', Icons.extension_outlined, (_) => const AddonsTab()),
                SettingsPart('Debrid', 'Stream torrents from a debrid service instead of peer to peer. Saved on this device', Icons.cloud_download_outlined, (_) => const DebridTab()),
              ]),
            _Tab.devices => SettingsParts(tab: 'Devices & backup', open: _askedOf(_Tab.devices), parts: [
                SettingsPart('LAN Sync', 'Watch history, lists and settings in step across your home network, no cloud', Icons.devices_rounded, (_) => const LanSyncSettingsView()),
                SettingsPart('Backup & Restore', tvLook ? 'Your settings, libraries and addons to a phone or computer by QR code, or saved on this TV, and back' : 'Your settings, libraries and addons to a file, the clipboard or a browser, and back', Icons.settings_backup_restore_rounded, (_) => const BackupSettingsView()),
              ]),
            _Tab.about => SettingsParts(tab: 'About', open: _askedOf(_Tab.about), parts: [
                SettingsPart('About Bijou', 'Its version, updates and where to find us', Icons.info_outline_rounded, (_) => const AboutTab()),
                SettingsPart('Danger zone', "Resets that can't be undone", Icons.warning_amber_rounded, (_) => const DangerTab()),
              ]),
          },
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final phone = Layout.isPhone(context);
    final inset = Layout.inset(context);
    final right = pageRight(context);
    final top = Layout.topChrome(context) + (phone ? 12 : 30);

    return Material(
      color: VyseColors.bg,
      child: Stack(
        children: [
          const Positioned(top: -220, right: -160, child: PageGlow()),
          PageScrollbar(
            controller: _scroll,
            child: CustomScrollView(
              controller: _scroll,
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(inset, top, right, 0),
                  sliver: SliverToBoxAdapter(
                    // One layer for the whole scrolled page: without it every scroll frame redrew the header and
                    // all the tabs' names.
                    child: RepaintBoundary(
                      child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1100),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (Navigator.of(context).canPop()) ...[
                              Transform.translate(
                                offset: const Offset(-8, 0),
                                child: BackLink(onTap: () => Navigator.of(context).maybePop()),
                              ),
                              const SizedBox(height: 14),
                            ],
                            const _Header(),
                            const SizedBox(height: 34),
                            if (phone) ...[
                              SizedBox(
                                height: 40,
                                child: DpadRail(
                                  child: ListView(
                                    scrollDirection: Axis.horizontal,
                                    children: [
                                      for (final t in _Tab.values)
                                        Padding(
                                          padding: const EdgeInsets.only(right: 6),
                                          child: FilterChipPill(label: t.label, selected: _tab == t, tab: true, onTap: () => _pick(t)),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 20),
                              _content(),
                            ] else
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SizedBox(
                                    width: 220,
                                    child: DpadRail(
                                      axis: Axis.vertical,
                                      child: Column(
                                        children: [
                                          for (final t in _Tab.values)
                                            Focus(
                                              canRequestFocus: false,
                                              skipTraversal: true,
                                              onKeyEvent: (_, event) => _rightFrom(t, event),
                                              child: _SideItem(tab: t, selected: _tab == t, onTap: () => _pick(t)),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 40),
                                  Expanded(child: _content()),
                                ],
                              ),
                          ],
                        ),
                      ),
                      ),
                    ),
                  ),
                ),
                SliverToBoxAdapter(child: SizedBox(height: pageBottom(context))),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Wide layouts: when the header's buttons, all on one line, would leave the name column narrower
/// than its longest word, they wrap beside a name column of at least this much instead.
const _minInfo = 240.0;

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    final phone = Layout.isPhone(context);
    final size = phone ? 84.0 : 116.0;
    final avatar = Pressable(
      tooltip: 'Change avatar',
      onTap: () => showAvatarPicker(context),
      builder: (context, hovered, _) => Stack(
        clipBehavior: Clip.none,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: VyseColors.ink.withValues(alpha: hovered ? 1 : .85), width: 2),
            ),
            child: ProfileAvatar(size: size - 10),
          ),
          Positioned(
            right: 2,
            bottom: 2,
            child: Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: VyseColors.bg, width: 3),
              ),
              child: const Icon(Icons.edit_rounded, size: 13, color: Colors.black),
            ),
          ),
        ],
      ),
    );

    final info = ListenableBuilder(
      listenable: Listenable.merge([AppSettings.displayName, Account.user]),
      builder: (context, _) {
        final u = Account.user.value;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              AppSettings.displayName.value,
              style: TextStyle(fontSize: phone ? 28 : 40, fontWeight: FontWeight.w800, letterSpacing: -1.2, height: 1.05),
            ),
            const SizedBox(height: 8),
            Text(u == null ? 'Local profile  ·  not signed in' : '@${u.username}', style: TextStyle(fontSize: 14, color: VyseColors.textDim)),
            const SizedBox(height: 3),
            Text(u == null ? 'Sign in to use your profile on every device' : u.email, style: TextStyle(fontSize: 12.5, color: VyseColors.textFaint)),
          ],
        );
      },
    );

    final changes = Listenable.merge([Account.user, AccountServer.address, Profiles.list]);
    // keyed: Switch profile comes and goes at the front, and the others keep their own state and focus
    List<Widget> buttons(BuildContext context) => [
      if (Profiles.canSwitch)
        SettingsSmallButton(
          key: const ValueKey('switch profile'),
          label: 'Switch profile',
          icon: Icons.switch_account_rounded,
          onTap: () => openProfiles(context),
        ),
      if (PlatformDetector.isTV() && PhoneSession.available)
        SettingsSmallButton(
          key: const ValueKey('edit on phone'),
          label: 'Edit on your phone',
          icon: Icons.qr_code_2_rounded,
          onTap: () => showPhoneEditDialog(context),
        ),
      if (Account.user.value == null && !Account.hasServer)
        SettingsSmallButton(
          key: const ValueKey('connect server'),
          label: 'Connect a server',
          icon: Icons.dns_rounded,
          onTap: () => showServerSheet(context),
        )
      else if (Account.user.value == null) ...[
        SettingsSmallButton(key: const ValueKey('create account'), label: 'Create account', onTap: () => showAccountSheet(context, register: true)),
        SettingsSmallButton(key: const ValueKey('sign in'), label: 'Sign in', onTap: () => showAccountSheet(context), primary: true),
      ] else
        SettingsSmallButton(key: const ValueKey('sign out'), label: 'Sign out', icon: Icons.logout_rounded, onTap: Account.signOut),
    ];

    if (phone) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              avatar,
              const SizedBox(width: 18),
              Expanded(child: info),
            ],
          ),
          const SizedBox(height: 16),
          ListenableBuilder(
            listenable: changes,
            builder: (context, _) => Wrap(spacing: 8, runSpacing: 8, children: buttons(context)),
          ),
        ],
      );
    }
    return ListenableBuilder(
      listenable: changes,
      builder: (context, _) => _WideHeader(children: [avatar, info, ...buttons(context)]),
    );
  }
}

/// The header on wider screens: the avatar, the name column, then the buttons. Where the buttons go
/// depends on how wide they really are, which differs with the look, on a TV, and with the Interface
/// size:
/// - all on one line at the right end, as the header always was, while that leaves the name column
///   its longest word;
/// - else wrapped, right-aligned, beside a name column of at least [_minInfo], as long as that keeps
///   them no taller than the avatar;
/// - else under the avatar row, as on a phone.
class _WideHeader extends MultiChildRenderObjectWidget {
  const _WideHeader({required super.children});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderWideHeader();
}

class _WideHeaderSlot extends ContainerBoxParentData<RenderBox> {}

class _RenderWideHeader extends RenderBox
    with ContainerRenderObjectMixin<RenderBox, _WideHeaderSlot>, RenderBoxContainerDefaultsMixin<RenderBox, _WideHeaderSlot> {
  /// Beside the avatar, between the buttons, and above the buttons when they go under it.
  static const _gap = 30.0, _spacing = 8.0, _below = 16.0;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _WideHeaderSlot) child.parentData = _WideHeaderSlot();
  }

  /// The buttons' widths in lines no wider than [max], filled in order as a Wrap fills them; null when
  /// one of them is wider than that on its own and [strict].
  static List<List<int>>? _lines(List<double> widths, double max, {bool strict = true}) {
    final lines = <List<int>>[];
    var used = 0.0;
    for (var i = 0; i < widths.length; i++) {
      if (strict && widths[i] > max) return null;
      if (lines.isEmpty || used + _spacing + widths[i] > max) {
        lines.add([i]);
        used = widths[i];
      } else {
        lines.last.add(i);
        used += _spacing + widths[i];
      }
    }
    return lines;
  }

  @override
  void performLayout() {
    assert(constraints.hasBoundedWidth, 'the header is laid out in a page of bounded width');
    final w = constraints.maxWidth;
    final loose = BoxConstraints(maxWidth: w, maxHeight: constraints.maxHeight);
    final avatar = firstChild!;
    final info = childAfter(avatar)!;
    final buttons = [for (var b = childAfter(info); b != null; b = childAfter(b)) b];
    avatar.layout(loose, parentUsesSize: true);
    for (final b in buttons) {
      b.layout(loose, parentUsesSize: true);
    }
    final widths = [for (final b in buttons) b.size.width];
    double lineWidth(List<int> line) => line.fold(-_spacing, (sum, i) => sum + _spacing + widths[i]);
    double lineHeight(List<int> line) => line.fold(0.0, (most, i) => math.max(most, buttons[i].size.height));
    double height(List<List<int>> lines) => lines.fold(-_spacing, (sum, l) => sum + _spacing + lineHeight(l));

    final beside = w - avatar.size.width - _gap;
    final word = info.getMinIntrinsicWidth(double.infinity);
    final all = [for (var i = 0; i < buttons.length; i++) i];
    List<List<int>>? lines;
    if (buttons.isEmpty || beside - lineWidth(all) >= word) {
      lines = [all];
    } else {
      lines = _lines(widths, beside - math.max(_minInfo, word));
      if (lines != null && height(lines) > avatar.size.height) lines = null;
    }

    void place(List<List<int>> lines, double right, double top, {required bool end}) {
      for (final line in lines) {
        var x = end ? right - lineWidth(line) : 0.0;
        for (final i in line) {
          (buttons[i].parentData! as _WideHeaderSlot).offset = Offset(x, top);
          x += widths[i] + _spacing;
        }
        top += lineHeight(line) + _spacing;
      }
    }

    void besideAvatar(double infoWidth, double rowHeight) {
      info.layout(BoxConstraints.tightFor(width: math.max(0.0, infoWidth)).copyWith(maxHeight: constraints.maxHeight), parentUsesSize: true);
      final h = math.max(rowHeight, math.max(avatar.size.height, info.size.height));
      (avatar.parentData! as _WideHeaderSlot).offset = Offset(0, (h - avatar.size.height) / 2);
      (info.parentData! as _WideHeaderSlot).offset = Offset(avatar.size.width + _gap, (h - info.size.height) / 2);
    }

    if (lines != null) {
      // a Row: the avatar, the name column taking what is left, and the buttons, centred on one another
      final block = Size(lines.map(lineWidth).fold(0.0, math.max), buttons.isEmpty ? 0 : height(lines));
      besideAvatar(beside - block.width, block.height);
      final h = math.max(block.height, math.max(avatar.size.height, info.size.height));
      size = constraints.constrain(Size(w, h));
      place(lines, w, (size.height - block.height) / 2, end: true);
    } else {
      // as on a phone: the avatar row, and the buttons under it from the left
      lines = _lines(widths, w, strict: false)!;
      besideAvatar(beside, 0);
      final row = math.max(avatar.size.height, info.size.height);
      size = constraints.constrain(Size(w, row + _below + height(lines)));
      place(lines, w, row + _below, end: false);
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => defaultHitTestChildren(result, position: position);
}

class _SideItem extends StatelessWidget {
  const _SideItem({required this.tab, required this.selected, required this.onTap});
  final _Tab tab;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => classicLook ? _vyse(context) : _m3(context);

  Widget _m3(BuildContext context) {
    const pad = EdgeInsets.only(bottom: 4);
    if (tvLook) {
      return Padding(
        padding: pad,
        child: TvListItem(
          headline: tab.label,
          leading: Icon(tab.icon),
          selected: selected,
          dense: true,
          autofocusFallback: selected,
          content: selected ? null : Theme.of(context).colorScheme.onSurfaceVariant,
          onTap: onTap,
        ),
      );
    }
    return Padding(
      padding: pad,
      child: M3NavPill(
        label: tab.label,
        icon: Icon(tab.icon),
        selected: selected,
        autofocusFallback: selected,
        onTap: onTap,
      ),
    );
  }

  Widget _vyse(BuildContext context) {
    final fg = selected ? VyseColors.text : VyseColors.textDim;
    return Pressable(
      onTap: onTap,
      autofocusFallback: selected,
      builder: (context, hovered, _) => AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: selected ? VyseColors.ink.withValues(alpha: .08) : VyseColors.ink.withValues(alpha: hovered ? .04 : 0),
        ),
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: 3,
              height: selected ? 18 : 0,
              margin: const EdgeInsets.only(right: 10),
              decoration: BoxDecoration(color: VyseColors.accent, borderRadius: BorderRadius.circular(2)),
            ),
            Icon(tab.icon, size: 19, color: fg),
            const SizedBox(width: 12),
            Text(
              tab.label,
              style: TextStyle(fontSize: 14, fontWeight: selected ? FontWeight.w700 : FontWeight.w600, color: hovered ? VyseColors.text : fg),
            ),
          ],
        ),
      ),
    );
  }
}
