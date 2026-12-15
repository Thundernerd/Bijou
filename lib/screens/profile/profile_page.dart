import 'dart:async';

import 'package:url_launcher/url_launcher.dart';

import '../../data/account/account.dart';
import '../../core/platform/platform_detector.dart' show PlatformDetector;
import '../../data/phone_edit/phone_session.dart';
import 'account_sheet.dart';
import 'server_setup.dart' show showServerSheet;
import 'phone_edit_dialog.dart';

import 'package:flutter/material.dart';

import '../../core/layout.dart';
import '../../core/theme.dart';
import '../../core/lean.dart';
import '../../core/tv_theme.dart';
import '../../data/app_settings.dart';
import '../../data/updates/updater.dart';
import '../../data/usage/usage_count.dart';
import '../../widgets/dialogs/update_dialog.dart';
import '../../data/sources/debrid/debrid.dart';
import '../../dpad/dpad_traversal.dart';
import '../../widgets/common.dart';
import '../../widgets/page_scrollbar.dart';
import '../../widgets/section_chrome.dart';
import '../../widgets/m3.dart';
import '../../widgets/tv.dart';
import 'avatar_picker.dart';
import 'backup_settings.dart';
import 'lan_sync_settings.dart';
import 'profile_avatar.dart';
import 'settings/settings_kit.dart';
import 'settings/account_tab.dart';
import 'settings/appearance_tab.dart';
import 'settings/playback_tab.dart';
import 'settings/addons_tab.dart';

export 'profile_avatar.dart' show ProfileAvatar;

/// Settings' tabs: seven (2026-12-11, the user: Settings "feel overwhelming, its cluttered"; it
/// had fifteen). Each opens to a short list of parts (SettingsParts); every setting is still there.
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

/// Profile & settings, opened from the avatar at the bottom of the rail.
class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key, this.addons = false, this.backup = false});
  static const route = 'profile';

  /// Open on Sources > Addons.
  final bool addons;


  /// Open on Devices & backup > Backup & Restore.
  final bool backup;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  static _Tab _last = _Tab.account;
  late _Tab _tab = _asked?.tab ?? _last;

  /// A part to open, asked for from outside (a page's link here, another part's button): its tab,
  /// its title, and a number that changes with each ask (the same part may be asked for again).
  /// No part: the tab's list of parts (its tab picked).
  late ({_Tab tab, String? part, int n})? _asked = widget.backup
      ? (tab: _Tab.devices, part: 'Backup & Restore', n: 0)
      : widget.addons
          ? (tab: _Tab.sources, part: 'Addons', n: 0)
          : null;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    if (_asked != null) _last = _tab;
  }

  ({String? part, int n})? _askedOf(_Tab tab) => _asked?.tab == tab ? (part: _asked!.part, n: _asked!.n) : null;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  // A tab picked opens on its list of parts, whatever was asked for before; the tab already
  // showing, picked again, goes back to its list from a part.
  void _pick(_Tab t) => setState(() {
        _tab = _last = t;
        _asked = (tab: t, part: null, n: (_asked?.n ?? 0) + 1);
      });

  // (lean: the tab just changes, with no cross-fade of two pages of settings)
  Widget _content() => AnimatedSwitcher(
    duration: Lean.on ? Duration.zero : const Duration(milliseconds: 220),
    child: KeyedSubtree(
      key: ValueKey(_tab),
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
                SettingsPart('Debrid', 'Stream torrents from a debrid service instead of peer to peer. Saved on this device', Icons.cloud_download_outlined, (_) => const _DebridTab()),
              ]),
            _Tab.devices => SettingsParts(tab: 'Devices & backup', open: _askedOf(_Tab.devices), parts: [
                SettingsPart('LAN Sync', 'Watch history, lists and settings in step across your home network, no cloud', Icons.devices_rounded, (_) => const LanSyncSettingsView()),
                SettingsPart('Backup & Restore', 'Your settings, libraries and addons to a file, the clipboard or a browser, and back', Icons.settings_backup_restore_rounded, (_) => const BackupSettingsView()),
              ]),
            _Tab.about => SettingsParts(tab: 'About', open: _askedOf(_Tab.about), parts: [
                SettingsPart('About Bijou', 'Its version, updates and where to find us', Icons.info_outline_rounded, (_) => const _AboutTab()),
                SettingsPart('Danger zone', "Resets that can't be undone", Icons.warning_amber_rounded, (_) => const _DangerTab()),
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
                    // One layer for the page: it is a single scrolled child (not a list, whose
                    // rows each get a layer), so without this every frame of a scroll drew the
                    // header and all the tabs' names again.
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
                                // the tabs: one row to a D-pad, entered on the tab that is showing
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
                                    // the tabs: one list to a D-pad, entered on the tab that is showing
                                    child: DpadRail(
                                      axis: Axis.vertical,
                                      child: Column(
                                        children: [for (final t in _Tab.values) _SideItem(tab: t, selected: _tab == t, onTap: () => _pick(t))],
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

// ───────────────────────── Header ─────────────────────────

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

    final actions = ListenableBuilder(
      listenable: Listenable.merge([Account.user, AccountServer.address]),
      builder: (context, _) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          // On a TV: change everything here from a phone instead of with the remote.
          if (PlatformDetector.isTV() && PhoneSession.available)
            SettingsSmallButton(label: 'Edit on your phone', icon: Icons.qr_code_2_rounded, onTap: () => showPhoneEditDialog(context)),
          if (Account.user.value == null && !Account.hasServer)
            SettingsSmallButton(label: 'Connect a server', icon: Icons.dns_rounded, onTap: () => showServerSheet(context))
          else if (Account.user.value == null) ...[
            SettingsSmallButton(label: 'Create account', onTap: () => showAccountSheet(context, register: true)),
            SettingsSmallButton(label: 'Sign in', onTap: () => showAccountSheet(context), primary: true),
          ] else
            SettingsSmallButton(label: 'Sign out', icon: Icons.logout_rounded, onTap: Account.signOut),
        ],
      ),
    );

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
          actions,
        ],
      );
    }
    return Row(
      children: [
        avatar,
        const SizedBox(width: 30),
        Expanded(child: info),
        actions,
      ],
    );
  }
}

/// Settings category in the left column: icon + label, a lit bar and tint when selected.
class _SideItem extends StatelessWidget {
  const _SideItem({required this.tab, required this.selected, required this.onTap});
  final _Tab tab;
  final bool selected;
  final VoidCallback onTap;

  // with a D-pad, settings start on the tab that is showing, and Left from what it shows comes
  // back to it (autofocusFallback). TV M3's list item, or M3's navigation drawer item.
  // VyseTV's own look (Settings > Appearance > Style); Material 3's, or the TV look's, in _m3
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
      // with a D-pad, settings start on the tab that is showing, and Left from what it shows
      // comes back to it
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

class _AboutTab extends StatelessWidget {
  const _AboutTab();

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ListenableBuilder(
        listenable: Updater.instance,
        builder: (context, _) {
          final up = Updater.instance;
          final newer = up.newer;
          return SettingsSection(
            title: 'Bijou',
            children: [
              SettingsRow(
                title: 'Version',
                trailing: Text(
                  up.current.isEmpty ? '…' : up.current,
                  style: TextStyle(fontWeight: FontWeight.w700, color: VyseColors.textDim),
                ),
              ),
              SettingsRow(
                title: 'Updates',
                subtitle: switch (up.stage) {
                  UpdateStage.checking => 'Checking…',
                  UpdateStage.failed => up.error ?? "Couldn't check for updates.",
                  _ when newer != null => 'Version ${newer.version} is ready',
                  UpdateStage.upToDate => "You're on the newest version",
                  _ => 'Not checked yet',
                },
                trailing: SettingsSmallButton(
                  label: newer != null ? 'Update' : 'Check now',
                  icon: newer != null ? Icons.system_update_alt_rounded : Icons.refresh_rounded,
                  primary: newer != null,
                  onTap: () async {
                    if (up.busy) return;
                    if (up.newer == null) await up.check();
                    if (up.newer != null && context.mounted) await showUpdateDialog(context);
                  },
                ),
              ),
              SettingsRow(
                title: 'Check automatically',
                subtitle: 'Looks for a new version when Bijou starts, and tells you',
                trailing: SettingsToggle(AppSettings.updateAuto),
              ),
              // (only where there is a server to count: a build of someone else's has none)
              if (UsageCount.available)
                SettingsRow(
                  title: 'Count this device',
                  subtitle: 'Lets Bijou know how many devices use it: a random number, the kind of device and the version. No account, nothing you watch',
                  trailing: SettingsToggle(AppSettings.usageCount),
                ),
              const SettingsRow(title: 'Movies, TV Shows and Anime', subtitle: 'Everything you watch in one place.'),
            ],
          );
        },
      ),
      SettingsSection(
        title: 'Community',
        children: [
          SettingsRow(
            title: 'Discord',
            subtitle: 'News, help and a place to say what you want next.',
            trailing: SettingsSmallButton(label: 'Join', icon: Icons.open_in_new_rounded, onTap: () => openDiscord(context)),
          ),
        ],
      ),
    ],
  );
}

class _DangerTab extends StatelessWidget {
  const _DangerTab();

  Future<bool> _confirm(BuildContext context, String title, String body, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: VyseColors.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          content: Text(body, style: TextStyle(color: VyseColors.textDim)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(action, style: const TextStyle(color: settingsDanger, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ) ??
      false;

  static void _done(BuildContext context, String message, IconData icon) {
    if (context.mounted) showToast(context, Text(message, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: icon);
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SettingsSection(
        title: 'Reset',
        children: [
          SettingsRow(
            title: 'Reset preferences',
            subtitle: 'Appearance, home, playback, subtitle and sync settings go back to defaults. Your name, avatar and addons stay.',
            trailing: SettingsSmallButton(
              label: 'Reset',
              danger: true,
              onTap: () async {
                if (!await _confirm(context, 'Reset preferences?', 'Every setting goes back to its default. Your name, avatar and addons stay.', 'Reset')) return;
                AppSettings.resetPreferences();
                if (context.mounted) _done(context, 'Preferences reset', Icons.restart_alt_rounded);
              },
            ),
          ),
        ],
      ),
      ValueListenableBuilder(
        valueListenable: Account.user,
        builder: (context, u, _) => u == null
            ? const SizedBox.shrink()
            : SettingsSection(
                title: 'Account',
                children: [
                  SettingsRow(
                    title: 'Delete account',
                    subtitle: 'Deletes @${u.username} with your profile and synced data. This can\'t be undone.',
                    trailing: SettingsSmallButton(
                      label: 'Delete',
                      danger: true,
                      onTap: () async {
                        final gone = await showDialog<bool>(context: context, builder: (_) => const _DeleteAccountDialog());
                        if (gone == true && context.mounted) _done(context, 'Account deleted', Icons.person_off_rounded);
                      },
                    ),
                  ),
                ],
              ),
      ),
    ],
  );
}

/// Asks for the password before the account is deleted for good.
class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog();

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (_busy || _password.text.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final problem = await Account.deleteAccount(_password.text);
    if (!mounted) return;
    if (problem == null) return Navigator.pop(context, true);
    setState(() {
      _busy = false;
      _error = problem;
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: VyseColors.surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    title: const Text('Delete your account?', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
    content: SizedBox(
      width: 380,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "Your profile and everything synced to your account are deleted from the server. What's saved on this device stays.",
            style: TextStyle(color: VyseColors.textDim, height: 1.35),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _password,
            obscureText: true,
            autofocus: true,
            enabled: !_busy,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _delete(),
            cursorColor: VyseColors.accent,
            decoration: InputDecoration(
              hintText: 'Your password',
              hintStyle: TextStyle(color: VyseColors.textFaint, fontSize: 14),
              errorText: _error,
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
      TextButton(
        onPressed: _busy || _password.text.isEmpty ? null : _delete,
        child: Text(
          _busy ? 'Deleting…' : 'Delete for good',
          style: TextStyle(color: _busy || _password.text.isEmpty ? VyseColors.textFaint : settingsDanger, fontWeight: FontWeight.w700),
        ),
      ),
    ],
  );
}

// ───────────────────────── Addons ─────────────────────────

/// Settings → Debrid: pick a service, paste its key (checked with the service, kept in the
/// keychain), and torrents play from its servers instead of peer to peer.
class _DebridTab extends StatefulWidget {
  const _DebridTab();

  @override
  State<_DebridTab> createState() => _DebridTabState();
}

class _DebridTabState extends State<_DebridTab> {
  final _key = TextEditingController();
  bool _show = false;
  bool _busy = false;
  String? _message;
  bool _failed = false;
  String? _account; // who the saved key belongs to

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final p = Debrid.provider;
    _key.clear();
    _account = null;
    _message = null;
    if (p == null) {
      if (mounted) setState(() {});
      return;
    }
    final k = await Debrid.keyOf(p) ?? '';
    if (!mounted || Debrid.provider != p) return;
    setState(() => _key.text = k);
    if (k.isEmpty) return;
    final user = await Debrid.verify(p, k);
    if (!mounted || Debrid.provider != p) return;
    setState(() {
      _account = user == null ? null : Debrid.describe(user);
      _failed = user == null;
      _message = user == null ? "${p.label} didn't accept the saved key. Paste a new one." : null;
    });
  }

  void _pick(DebridProvider? p) {
    AppSettings.debridProvider.set(p?.id ?? '');
    _load();
  }

  Future<void> _save() async {
    final p = Debrid.provider;
    final k = _key.text.trim();
    if (p == null || _busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    if (k.isEmpty) {
      await Debrid.saveKey(p, '');
      _account = null;
      _failed = false;
      _message = 'Key removed.';
    } else {
      final user = await Debrid.verify(p, k);
      if (user == null) {
        _failed = true;
        _message = "${p.label} didn't accept that key. Check you copied all of it.";
      } else {
        await Debrid.saveKey(p, k);
        _failed = false;
        _account = Debrid.describe(user);
        _message = 'Connected to ${p.label}.';
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([AppSettings.debridProvider, AppSettings.debridOn, Debrid.keyed]),
    builder: (context, _) {
      final p = Debrid.provider;
      return Column(
        children: [
          SettingsSection(
            title: 'Service',
            subtitle: 'A debrid service downloads the torrent on its own servers and streams it to you over HTTPS. Nothing is shared peer to peer from your device.',
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final o in <DebridProvider?>[null, ...DebridProvider.values])
                      Pressable(
                        onTap: () => _pick(o),
                        builder: (context, hovered, _) {
                          final on = o == p;
                          return AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              color: on ? VyseColors.ink.withValues(alpha: .16) : VyseColors.ink.withValues(alpha: hovered ? .08 : .04),
                              border: Border.all(color: on ? VyseColors.accent.withValues(alpha: .6) : VyseColors.stroke),
                            ),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Text(o?.label ?? 'None', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: on ? VyseColors.text : VyseColors.textDim)),
                              if (o != null && Debrid.keyed.value.contains(o)) ...[
                                const SizedBox(width: 8),
                                const Icon(Icons.check_circle_rounded, size: 15, color: Color(0xFF3DDC97)),
                              ],
                            ]),
                          );
                        },
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (p != null)
            SettingsSection(
              title: '${p.label} key',
              subtitle: "Kept in this device's keychain. It never goes to your Bijou account.",
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _key,
                              enabled: !_busy,
                              obscureText: !_show,
                              onSubmitted: (_) => _save(),
                              onChanged: (_) => setState(() {}),
                              style: const TextStyle(fontSize: 14),
                              decoration: InputDecoration(
                                hintText: 'Paste your ${p.label} API key',
                                hintStyle: TextStyle(color: VyseColors.textFaint),
                                isDense: true,
                                filled: true,
                                fillColor: VyseColors.ink.withValues(alpha: .05),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                                prefixIcon: Icon(Icons.key_rounded, size: 18, color: VyseColors.textDim),
                                suffixIcon: IconButton(
                                  tooltip: _show ? 'Hide' : 'Show',
                                  iconSize: 18,
                                  color: VyseColors.textDim,
                                  onPressed: () => setState(() => _show = !_show),
                                  icon: Icon(_show ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                                ),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: VyseColors.stroke)),
                                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: VyseColors.stroke)),
                                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: VyseColors.accent.withValues(alpha: .7))),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          _busy
                              ? const SizedBox(width: 92, child: Center(child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))))
                              : SettingsSmallButton(
                                  label: _key.text.trim().isEmpty && Debrid.keyed.value.contains(p) ? 'Remove' : 'Save',
                                  icon: Icons.check_rounded,
                                  primary: true,
                                  onTap: _save,
                                ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(children: [
                        Pressable(
                          onTap: () => launchUrl(Uri.parse(p.keyPage), mode: LaunchMode.externalApplication),
                          builder: (context, hovered, _) => Text(
                            'Get your key from ${p.label} ↗',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: hovered ? VyseColors.text : VyseColors.accent),
                          ),
                        ),
                        const Spacer(),
                        if (_account != null)
                          Row(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.verified_rounded, size: 16, color: Color(0xFF3DDC97)),
                            const SizedBox(width: 6),
                            Text(_account!, style: TextStyle(fontSize: 13, color: VyseColors.textDim)),
                          ]),
                      ]),
                      if (_message != null) ...[
                        const SizedBox(height: 10),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(_failed ? Icons.error_outline_rounded : Icons.check_circle_rounded, size: 16, color: _failed ? settingsDanger : const Color(0xFF3DDC97)),
                            const SizedBox(width: 8),
                            Expanded(child: Text(_message!, style: TextStyle(fontSize: 13, color: _failed ? settingsDanger : VyseColors.textDim, height: 1.35))),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          SettingsSection(
            title: 'Streaming',
            children: [
              SettingsRow(
                title: 'Play torrents through debrid',
                subtitle: Debrid.active
                    ? 'On: torrents play from ${Debrid.name} instead of peer to peer.'
                    : p == null
                    ? 'Pick a service and save its key first.'
                    : !Debrid.keyed.value.contains(p)
                    ? 'Save your ${p.label} key first.'
                    : 'Off: torrents play peer to peer (when P2P streaming is allowed in Playback).',
                trailing: SettingsToggle(AppSettings.debridOn),
              ),
              SettingsRow(
                title: 'Sync debrid keys across my devices',
                subtitle: 'Opt-in: saves your debrid API keys to your Bijou account so other signed-in devices receive them automatically',
                trailing: ValueListenableBuilder<bool>(
                  valueListenable: AppSettings.syncDebridKeys,
                  builder: (context, v, _) => SettingsSwitch(
                    value: v,
                    onChanged: (next) {
                      AppSettings.syncDebridKeys.set(next);
                      if (next) Debrid.syncRevision.value++;
                    },
                  ),
                ),
              ),
            ],
          ),
        ],
      );
    },
  );
}
