import 'dart:async';

import 'package:url_launcher/url_launcher.dart';

import '../../data/sources/addons.dart';
import '../../data/sources/plugins/js_plugins.dart' show PluginEntry, PluginLog, PluginRepoInfo, PluginRepos;
import '../../data/sources/plugins/plugin_catalogs.dart' show PluginCatalogs;
import 'plugin_index_page.dart';
import '../../core/nav.dart' show ShellRoute;
import '../../data/catalog/meta_addons.dart' show MetaAddons;
import '../../data/catalog/tmdb_key.dart' show TmdbKey;
import '../home/addon_home.dart' show AddonHome;
import '../../data/account/account.dart';
import '../../core/platform/platform_detector.dart' show PlatformDetector;
import '../../data/phone_edit/phone_session.dart';
import 'account_sheet.dart';
import 'server_setup.dart' show showServerSheet;
import 'phone_edit_dialog.dart';

import 'package:cached_network_image/cached_network_image.dart';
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
                SettingsPart('Addons', 'Stremio addons and plugins for catalogs, sources and subtitles. Synced with your account', Icons.extension_outlined, (_) => const _AddonsTab()),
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

class _AddonsTab extends StatefulWidget {
  const _AddonsTab();

  @override
  State<_AddonsTab> createState() => _AddonsTabState();
}

class _AddonsTabState extends State<_AddonsTab> {
  final _link = TextEditingController();
  bool _busy = false;
  String? _message;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    Addons.start();
  }

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _install() async {
    final text = _link.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final a = await Addons.install(text);
      _link.clear();
      _failed = false;
      final gives = [if (a.catalogs.isNotEmpty) 'catalogs', if (a.meta) 'details', if (a.streams) 'sources', if (a.subtitles) 'subtitles'];
      final what = gives.length < 2 ? gives.join() : '${gives.take(gives.length - 1).join(', ')} and ${gives.last}';
      _message = a.plugins
          ? '${a.name} is installed (${a.description}). Their sources show with your other addons.'
          : '${a.name} is installed ($what).${a.catalogs.isNotEmpty ? ' Its catalogs are on Home, Discover and search.' : ''}';
    } catch (e) {
      _failed = true;
      _message = '$e';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SettingsSection(
        title: 'Add an addon',
        subtitle: 'Paste a Stremio addon link, or a plugin repository (a repo.json or a scraper list). Metadata addons add their catalogs to Home, Discover and search; '
            'stream addons and plugins fill the sources screen; subtitle addons add their files to every video.',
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
                        controller: _link,
                        enabled: !_busy,
                        onSubmitted: (_) => _install(),
                        style: const TextStyle(fontSize: 14),
                        decoration: InputDecoration(
                          hintText: 'https://…/manifest.json,  stremio://…  or a repo.json',
                          hintStyle: TextStyle(color: VyseColors.textFaint),
                          isDense: true,
                          filled: true,
                          fillColor: VyseColors.ink.withValues(alpha: .05),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                          prefixIcon: Icon(Icons.link_rounded, size: 18, color: VyseColors.textDim),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: VyseColors.stroke)),
                          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: VyseColors.stroke)),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: VyseColors.accent.withValues(alpha: .7)),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    _busy
                        ? const SizedBox(width: 92, child: Center(child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))))
                        : SettingsSmallButton(label: 'Install', icon: Icons.add_rounded, primary: true, onTap: _install),
                  ],
                ),
                // a plugin repository's scripts coming down
                if (_busy)
                  ValueListenableBuilder(
                    valueListenable: PluginRepos.installing,
                    builder: (context, i, _) => i == null || i.total == 0
                        ? const SizedBox.shrink()
                        : Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: Text('Downloading its plugins: ${i.done} of ${i.total}', style: TextStyle(fontSize: 13, color: VyseColors.textDim)),
                          ),
                  ),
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
        title: 'Find plugins',
        subtitle: 'Scraper repositories from the community, checked every day. Search them and add one with a press.',
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Align(
              alignment: Alignment.centerLeft,
              child: SettingsSmallButton(
                label: 'Browse plugins',
                icon: Icons.travel_explore_rounded,
                primary: true,
                onTap: () => Navigator.of(context).push(ShellRoute<void>(child: const PluginIndexPage())),
              ),
            ),
          ),
        ],
      ),
      const _TmdbKeySection(),
      SettingsSection(
        title: 'Content visibility',
        children: [
          SettingsRow(
            title: 'Show 18+ extension rows on Home',
            subtitle: 'Off keeps 18+ extensions out of Home while leaving them in Search and Discover',
            trailing: SettingsToggle(AppSettings.showAdultHomeCatalogs),
          ),
        ],
      ),
      ValueListenableBuilder<List<Addon>>(
        valueListenable: Addons.list,
        builder: (context, list, _) => SettingsSection(
          title: 'Your addons',
          subtitle: list.isEmpty
              ? null
              : 'Home rows and sources follow this order. Torrent results play with P2P streaming (Playback) or your debrid service (Debrid).',
          children: [
            SettingsRow(
              title: 'Auto-update addons & repos on launch',
              subtitle: 'Checks installed addon manifests and plugin repositories once a day automatically',
              trailing: SettingsToggle(AppSettings.addonsAutoUpdate),
            ),
            if (list.any((a) => !a.builtIn))
              SettingsRow(
                title: 'Addon health & updates',
                subtitle: 'Refresh manifests and check whether each remote addon responds',
                trailing: SettingsSmallButton(
                  label: 'Check updates now',
                  icon: Icons.refresh_rounded,
                  onTap: () => unawaited(Addons.refresh(force: true)),
                ),
              ),
            if (list.isEmpty)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 22),
                child: Text('No addons yet. Paste one above.', style: TextStyle(fontSize: 13.5, color: VyseColors.textDim)),
              )
            else
              for (final (i, a) in list.indexed) _AddonRow(addon: a, first: i == 0, last: i == list.length - 1),
          ],
        ),
      ),
      const _AddonLists(),
    ],
  );
}

/// Settings → Addons → TMDB key, above Your addons: your own key from themoviedb.org, used for
/// everything VyseTV asks TMDB instead of VyseTV's. TMDB checks it; it is kept in the keychain.
class _TmdbKeySection extends StatelessWidget {
  const _TmdbKeySection();

  Future<void> _ask(BuildContext context) async {
    final saved = await showDialog<bool>(context: context, builder: (_) => const _TmdbKeyDialog());
    if (saved != true || !context.mounted) return;
    showToast(context, const Text('Your TMDB key is used now', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.check_circle_rounded);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([TmdbKey.own, TmdbKey.stale]),
    builder: (context, _) {
      final own = TmdbKey.own.value;
      final stale = TmdbKey.stale.value;
      return SettingsSection(
        title: 'TMDB key',
        subtitle: "Use your own key from themoviedb.org (Settings > API) instead of Bijou's. It stays in this device's keychain and never goes to your Bijou account.",
        children: [
          SettingsRow(
            title: !own ? "Bijou's key is used" : (stale ? 'Key not accepted' : 'Your key'),
            subtitle: !own
                ? 'Add yours to use it instead'
                : (stale ? "TMDB no longer accepts your key, so Bijou's is used. Add a new one" : 'TMDB is asked with your key'),
            trailing: own ? null : SettingsSmallButton(label: 'Add your key', icon: Icons.key_rounded, primary: true, onTap: () => _ask(context)),
            below: !own
                ? null
                : Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      SettingsSmallButton(label: 'Change key', icon: Icons.key_rounded, onTap: () => _ask(context)),
                      SettingsSmallButton(label: 'Remove', icon: Icons.delete_outline_rounded, danger: true, onTap: TmdbKey.remove),
                    ],
                  ),
          ),
        ],
      );
    },
  );
}

/// The box a TMDB key is pasted into. "Check and save" asks TMDB: a key TMDB doesn't take stays
/// in the box with the reason under it, and nothing is saved.
class _TmdbKeyDialog extends StatefulWidget {
  const _TmdbKeyDialog();

  @override
  State<_TmdbKeyDialog> createState() => _TmdbKeyDialogState();
}

class _TmdbKeyDialogState extends State<_TmdbKeyDialog> {
  final _key = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final text = _key.text.trim();
    if (_busy || text.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    var saved = false;
    var problem = "TMDB didn't accept that key. Check you copied all of it";
    try {
      saved = await TmdbKey.save(text);
    } catch (_) {
      problem = "Couldn't reach TMDB. Try again in a moment";
    }
    if (!mounted) return;
    if (saved) return Navigator.pop(context, true);
    setState(() {
      _busy = false;
      _error = problem;
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: VyseColors.surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    title: const Text('TMDB key', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Sign in at themoviedb.org, open Settings > API, and copy your API key or your API Read Access Token.',
            style: TextStyle(color: VyseColors.textDim, height: 1.35),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _key,
            autofocus: true,
            enabled: !_busy,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _check(),
            cursorColor: VyseColors.accent,
            style: const TextStyle(fontSize: 14),
            decoration: InputDecoration(
              hintText: 'Paste your API key or API Read Access Token',
              hintStyle: TextStyle(color: VyseColors.textFaint, fontSize: 14),
              errorText: _error,
              errorMaxLines: 3,
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
      TextButton(
        onPressed: _busy || _key.text.trim().isEmpty ? null : _check,
        child: Text(_busy ? 'Checking…' : 'Check and save', style: const TextStyle(fontWeight: FontWeight.w700)),
      ),
    ],
  );
}

/// Addons to install from the lists your addons offer (Stremio's addon catalogs: Cinemeta has
/// an Official and a Community list). Shown when one of yours has a list.
class _AddonLists extends StatefulWidget {
  const _AddonLists();

  @override
  State<_AddonLists> createState() => _AddonListsState();
}

class _AddonListsState extends State<_AddonLists> {
  static const _first = 20; // shown before "Show all"
  final _search = TextEditingController();
  String _query = '';
  String? _picked; // the list on show (its key)
  Future<List<Addon>>? _future;
  String? _futureOf;
  bool _all = false;
  final _busy = <String>{};
  final _failed = <String, String>{};

  @override
  void initState() {
    super.initState();
    _search.addListener(() {
      final q = _search.text.trim();
      if (q != _query) setState(() => _query = q);
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  static String _key((Addon, AddonCatalog) l) => '${l.$1.manifestUrl}|${l.$2.id}';

  /// One per list (a list offered for each kind is the same list: its "all kinds" copy, or the
  /// first), from your addons that are on.
  static List<(Addon, AddonCatalog)> _lists(List<Addon> installed) {
    final out = <String, (Addon, AddonCatalog)>{};
    for (final a in installed) {
      if (!a.enabled || a.builtIn) continue;
      for (final c in a.addonCatalogs) {
        final k = _key((a, c));
        if (out[k] == null || c.type == 'all') out[k] = (a, c);
      }
    }
    return out.values.toList();
  }

  Future<void> _install(Addon a) async {
    setState(() {
      _busy.add(a.manifestUrl);
      _failed.remove(a.manifestUrl);
    });
    try {
      await Addons.install(a.manifestUrl);
    } catch (e) {
      _failed[a.manifestUrl] = '$e';
    }
    if (mounted) setState(() => _busy.remove(a.manifestUrl));
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<List<Addon>>(
    valueListenable: Addons.list,
    builder: (context, installed, _) {
      final lists = _lists(installed);
      if (lists.isEmpty) return const SizedBox.shrink();
      final picked = lists.where((l) => _key(l) == _picked).firstOrNull ?? lists.first;
      if (_futureOf != _key(picked)) {
        _futureOf = _key(picked);
        _future = MetaAddons.addonList(picked.$1, picked.$2);
      }
      bool has(Addon a) => installed.any((x) => x.manifestUrl == a.manifestUrl || x.id == a.id);
      return SettingsSection(
        title: 'Find addons',
        subtitle: 'From the lists your addons offer. Installing one adds it to Your addons.',
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final l in lists)
                  SettingsSmallButton(
                    label: '${l.$2.name} · ${l.$1.name}',
                    primary: _key(l) == _key(picked),
                    onTap: () => setState(() {
                      _picked = _key(l);
                      _all = false;
                    }),
                  ),
              ],
            ),
          ),
          FutureBuilder<List<Addon>>(
            future: _future,
            builder: (context, snap) {
              if (snap.hasError) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Text("Couldn't load this list from ${picked.$1.name}.", style: TextStyle(fontSize: 13.5, color: VyseColors.textDim)),
                );
              }
              final found = snap.data;
              if (found == null) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))),
                );
              }
              if (found.isEmpty) {
                return Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Text('This list is empty.', style: TextStyle(fontSize: 13.5, color: VyseColors.textDim)),
                );
              }
              final q = _query.toLowerCase();
              final filtered = q.isEmpty
                  ? found
                  : [
                      for (final a in found)
                        if (a.name.toLowerCase().contains(q) || a.description.toLowerCase().contains(q)) a,
                    ];
              final shown = (_all || q.isNotEmpty) ? filtered : filtered.take(_first).toList();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: TextField(
                      controller: _search,
                      autocorrect: false,
                      enableSuggestions: false,
                      cursorColor: VyseColors.accent,
                      style: const TextStyle(fontSize: 14),
                      decoration: InputDecoration(
                        hintText: 'Search ${picked.$2.name} (${found.length} addons)',
                        hintStyle: TextStyle(color: VyseColors.textFaint, fontSize: 13.5),
                        prefixIcon: Icon(Icons.search_rounded, size: 18, color: VyseColors.textDim),
                        suffixIcon: _query.isEmpty
                            ? null
                            : IconButton(
                                icon: Icon(Icons.close_rounded, size: 18, color: VyseColors.textDim),
                                onPressed: () => _search.clear(),
                              ),
                        isDense: true,
                        filled: true,
                        fillColor: VyseColors.bg,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: VyseColors.stroke),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: VyseColors.stroke),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: VyseColors.accent),
                        ),
                      ),
                    ),
                  ),
                  if (filtered.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Text('No addons match "$_query".', style: TextStyle(fontSize: 13.5, color: VyseColors.textDim)),
                    ),
                  for (final (i, a) in shown.indexed) ...[
                    if (i > 0) Divider(height: 1, thickness: 1, color: VyseColors.stroke),
                    _ListedAddon(
                      addon: a,
                      installed: has(a),
                      busy: _busy.contains(a.manifestUrl),
                      error: _failed[a.manifestUrl],
                      onInstall: () => _install(a),
                    ),
                  ],
                  if (q.isEmpty && shown.length < filtered.length) ...[
                    Divider(height: 1, thickness: 1, color: VyseColors.stroke),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: SettingsSmallButton(label: 'Show all ${filtered.length}', onTap: () => setState(() => _all = true)),
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ],
      );
    },
  );
}

/// An addon in one of those lists: what it gives, and Install (Set up, for one that needs it
/// first; Installed, once it is yours).
class _ListedAddon extends StatelessWidget {
  const _ListedAddon({required this.addon, required this.installed, required this.busy, required this.onInstall, this.error});
  final Addon addon;
  final bool installed;
  final bool busy;
  final String? error;
  final VoidCallback onInstall;

  @override
  Widget build(BuildContext context) {
    final a = addon;
    final phone = Layout.isPhone(context);
    final logo = ClipRRect(
      borderRadius: BorderRadius.circular(11),
      child: SizedBox.square(
        dimension: 42,
        child: a.logo == null ? _Initial(a.name) : CachedNetworkImage(imageUrl: a.logo!, fit: BoxFit.cover, errorWidget: (_, _, _) => _Initial(a.name)),
      ),
    );
    final Widget action = installed
        ? const SettingsKind('Installed', Icons.check_rounded)
        : busy
        ? const SizedBox(width: 92, child: Center(child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))))
        : a.needsSetup
        ? SettingsSmallButton(
            label: 'Set up',
            icon: Icons.tune_rounded,
            onTap: () => launchUrl(Uri.parse(a.configureUrl ?? '${a.base}/configure'), mode: LaunchMode.externalApplication),
          )
        : SettingsSmallButton(label: 'Install', icon: Icons.add_rounded, primary: true, onTap: onInstall);
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(a.name, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
            if (a.version.isNotEmpty) Text('v${a.version}', style: TextStyle(fontSize: 12, color: VyseColors.textFaint)),
            if (a.catalogs.isNotEmpty) const SettingsKind('Catalogs', Icons.view_carousel_outlined),
            if (a.meta) const SettingsKind('Details', Icons.info_outline_rounded),
            if (a.streams) const SettingsKind('Sources', Icons.play_circle_outline_rounded),
            if (a.subtitles) const SettingsKind('Subtitles', Icons.closed_caption_outlined),
          ],
        ),
        if (a.description.isNotEmpty) ...[
          const SizedBox(height: 5),
          Text(a.description, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: VyseColors.textDim, height: 1.35)),
        ],
        if (error != null) ...[
          const SizedBox(height: 6),
          Text(error!, style: const TextStyle(fontSize: 12.5, color: settingsDanger, height: 1.35)),
        ],
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: phone
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [logo, const SizedBox(width: 14), Expanded(child: info)]),
                const SizedBox(height: 10),
                Align(alignment: Alignment.centerRight, child: action),
              ],
            )
          : Row(children: [logo, const SizedBox(width: 16), Expanded(child: info), const SizedBox(width: 16), action]),
    );
  }
}

/// What the plugins said on their last runs, newest at the bottom: what they found, their own
/// lines, what failed.
Future<void> _showPluginLog(BuildContext context) => showDialog<void>(
  context: context,
  builder: (ctx) => AlertDialog(
    backgroundColor: VyseColors.surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    title: const Text('Plugin log', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
    content: SizedBox(
      width: double.maxFinite,
      height: 360,
      child: ValueListenableBuilder<List<String>>(
        valueListenable: PluginLog.lines,
        builder: (context, lines, _) => lines.isEmpty
            ? Center(
                child: Text('Nothing yet. Plugins write here when they look for a title.', textAlign: TextAlign.center, style: TextStyle(color: VyseColors.textDim)),
              )
            : ListView(
                reverse: true, // (opens on the newest)
                children: [
                  for (final l in lines.reversed)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(l, style: TextStyle(fontSize: 12, height: 1.35, fontFamily: 'monospace', color: VyseColors.textDim)),
                    ),
                ],
              ),
      ),
    ),
    actions: [
      SettingsSmallButton(label: 'Clear', icon: Icons.delete_sweep_outlined, onTap: PluginLog.clear),
      SettingsSmallButton(label: 'Close', icon: Icons.close_rounded, primary: true, onTap: () => Navigator.pop(ctx)),
    ],
  ),
);

/// A plugin repository's plugins that list titles to browse, each on or off: those on put their
/// catalogs on Home, Discover and search, and their titles' pages come from them.
Future<void> _showPluginCatalogs(BuildContext context, Addon a) => showDialog<void>(
  context: context,
  builder: (ctx) => AlertDialog(
    backgroundColor: VyseColors.surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    title: const Text('Catalogs to browse', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
    content: SizedBox(width: double.maxFinite, height: 420, child: _PluginCatalogList(addon: a)),
    actions: [SettingsSmallButton(label: 'Done', icon: Icons.check_rounded, primary: true, onTap: () => Navigator.pop(ctx))],
  ),
);

class _PluginCatalogList extends StatefulWidget {
  const _PluginCatalogList({required this.addon});
  final Addon addon;

  @override
  State<_PluginCatalogList> createState() => _PluginCatalogListState();
}

class _PluginCatalogListState extends State<_PluginCatalogList> {
  late final Future<PluginRepoInfo> _info = _read();
  late final Set<String> _on = {...?widget.addon.browse};

  /// The repository as this device has it; read again when the copy here predates its plugins'
  /// catalogs (a Vega provider's come down again with them).
  Future<PluginRepoInfo> _read() async {
    final url = widget.addon.manifestUrl;
    var info = await PluginRepos.local(url) ?? await PluginRepos.install(url);
    final stale = info.plugins.any((p) => p.stale);
    if (stale) info = await PluginRepos.install(url);
    // none picked yet (added before catalogs were read): a scraper list's that list titles are on
    final unpicked = widget.addon.browse == null;
    if (unpicked) _on.addAll([for (final p in info.plugins) if (!p.vega && p.catalogs.isNotEmpty) p.id]);
    if (stale || unpicked) await Addons.setBrowse(widget.addon, [..._on]);
    return info;
  }

  bool _isOn(PluginEntry p) => _on.contains(p.id);

  void _flip(PluginEntry p) {
    setState(() {
      _on.contains(p.id) ? _on.remove(p.id) : _on.add(p.id);
    });
    unawaited(Addons.setBrowse(widget.addon, [..._on]));
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<PluginRepoInfo>(
    future: _info,
    builder: (context, snap) {
      if (snap.hasError) {
        return Center(
          child: Text("Couldn't read its plugins: ${snap.error}", textAlign: TextAlign.center, style: TextStyle(color: VyseColors.textDim)),
        );
      }
      final info = snap.data;
      if (info == null) {
        return Center(
          child: ValueListenableBuilder(
            valueListenable: PluginRepos.installing,
            builder: (context, i, _) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(height: 14),
                Text(
                  i == null || i.total == 0 ? 'Reading its plugins…' : 'Reading its plugins: ${i.done} of ${i.total}',
                  style: TextStyle(fontSize: 13, color: VyseColors.textDim),
                ),
              ],
            ),
          ),
        );
      }
      final listing = [for (final p in info.plugins) if (p.catalogs.isNotEmpty) p];
      if (listing.isEmpty) {
        return Center(
          child: Text(
            "None of its plugins lists titles to browse. They still find sources for what you play.",
            textAlign: TextAlign.center,
            style: TextStyle(color: VyseColors.textDim, height: 1.35),
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "Turned on, a plugin's catalogs show on Home, Discover and search, and its titles open on their own pages.",
            style: TextStyle(fontSize: 13, color: VyseColors.textDim, height: 1.35),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: ListView(
              children: [
                for (final (i, p) in listing.indexed)
                  _PluginBrowseRow(plugin: p, on: _isOn(p), first: i == 0, onTap: () => _flip(p)),
              ],
            ),
          ),
        ],
      );
    },
  );
}

/// One plugin in [_PluginCatalogList]: its name, its catalogs, and whether they show. The whole
/// row is the switch (one stop for a remote).
class _PluginBrowseRow extends StatelessWidget {
  const _PluginBrowseRow({required this.plugin, required this.on, required this.first, required this.onTap});
  final PluginEntry plugin;
  final bool on;
  final bool first;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final names = [for (final c in plugin.catalogs) if (!c.searchOnly) c.name];
    final what = [
      if (names.isNotEmpty) '${names.length} catalog${names.length == 1 ? '' : 's'}: ${names.take(4).join(', ')}${names.length > 4 ? '…' : ''}',
      if (plugin.catalogs.any((c) => c.search)) 'search',
    ].join(' · ');
    return Pressable(
      onTap: onTap,
      autofocus: first,
      builder: (context, hovered, _) => AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), color: Colors.white.withValues(alpha: hovered ? .08 : .04)),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(PluginCatalogs.plainName(plugin.name), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                  if (what.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(what, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: VyseColors.textDim, height: 1.3)),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            // (the row is what a press or OK turns: this only shows it)
            ExcludeFocus(child: IgnorePointer(child: SettingsSwitch(value: on, onChanged: (_) {}))),
          ],
        ),
      ),
    );
  }
}

/// A Stremio addon's catalogs, each on or off: those on are its rows on Home (the first five;
/// the rest are cards under "More from …") and its lists on Discover. The same as a plugin
/// repository's "Catalogs to browse", for the user, 2026-11-27: "make the same happen for stremio
/// addons".
Future<void> _showAddonCatalogs(BuildContext context, Addon a) => showDialog<void>(
  context: context,
  builder: (ctx) => AlertDialog(
    backgroundColor: VyseColors.surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    title: Text('Rows on Home · ${a.name}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
    content: SizedBox(width: double.maxFinite, height: 420, child: _AddonCatalogList(addon: a)),
    actions: [SettingsSmallButton(label: 'Done', icon: Icons.check_rounded, primary: true, onTap: () => Navigator.pop(ctx))],
  ),
);

class _AddonCatalogList extends StatefulWidget {
  const _AddonCatalogList({required this.addon});
  final Addon addon;

  /// The catalogs of [a] that can be on Home or Discover (not those only a search answers).
  static List<AddonCatalog> listed(Addon a) => [for (final c in a.catalogs) if (c.board || c.browsable) c];

  @override
  State<_AddonCatalogList> createState() => _AddonCatalogListState();
}

class _AddonCatalogListState extends State<_AddonCatalogList> {
  late final Set<String> _off = {...widget.addon.catalogsOff};

  void _flip(AddonCatalog c) {
    final key = Addon.catalogKey(c);
    setState(() => _off.contains(key) ? _off.remove(key) : _off.add(key));
    Addons.setCatalogsOff(widget.addon, [..._off]);
  }

  @override
  Widget build(BuildContext context) {
    final all = _AddonCatalogList.listed(widget.addon);
    // where each one that is on lands: the first rows on Home, then cards
    var rows = 0;
    String where(AddonCatalog c) {
      if (_off.contains(Addon.catalogKey(c))) return 'Off';
      if (c.board && rows < AddonHome.rows) {
        rows++;
        return 'A row on Home';
      }
      return 'A card under "More from ${widget.addon.name}", and on Discover';
    }

    final rowsOf = [for (final c in all.where((c) => c.board)) (c, where(c)), for (final c in all.where((c) => !c.board)) (c, where(c))];
    final order = {for (final r in rowsOf) r.$1: r.$2};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Turned off, a catalog leaves Home and Discover, and the next one takes its place. Search still asks it.',
          style: TextStyle(fontSize: 13, color: VyseColors.textDim, height: 1.35),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: ListView(
            children: [
              for (final (i, c) in all.indexed)
                _CatalogSwitchRow(
                  name: MetaAddons.catalogTitle(c),
                  what: order[c] ?? '',
                  on: !_off.contains(Addon.catalogKey(c)),
                  first: i == 0,
                  onTap: () => _flip(c),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// One catalog in [_AddonCatalogList]: its name, where it shows, and the switch. The whole row is
/// the switch (one stop for a remote), as a plugin's in "Catalogs to browse".
class _CatalogSwitchRow extends StatelessWidget {
  const _CatalogSwitchRow({required this.name, required this.what, required this.on, required this.first, required this.onTap});
  final String name;
  final String what;
  final bool on;
  final bool first;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    autofocus: first,
    builder: (context, hovered, _) => AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), color: Colors.white.withValues(alpha: hovered ? .08 : .04)),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                if (what.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(what, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: VyseColors.textDim, height: 1.3)),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          // (the row is what a press or OK turns: this only shows it)
          ExcludeFocus(child: IgnorePointer(child: SettingsSwitch(value: on, onChanged: (_) {}))),
        ],
      ),
    ),
  );
}

class _AddonRow extends StatelessWidget {
  const _AddonRow({required this.addon, required this.first, required this.last});
  final Addon addon;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final a = addon;
    final phone = Layout.isPhone(context);
    final logo = ClipRRect(
      borderRadius: BorderRadius.circular(11),
      child: SizedBox.square(
        dimension: 46,
        child: a.logo == null
            ? _Initial(a.name)
            : CachedNetworkImage(imageUrl: a.logo!, fit: BoxFit.cover, errorWidget: (_, _, _) => _Initial(a.name)),
      ),
    );
    final controls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SettingsIconAction(icon: Icons.arrow_upward_rounded, tooltip: 'Move up', onTap: first ? null : () => Addons.move(a, -1)),
        SettingsIconAction(icon: Icons.arrow_downward_rounded, tooltip: 'Move down', onTap: last ? null : () => Addons.move(a, 1)),
        if (a.configureUrl != null)
          SettingsIconAction(
            icon: Icons.tune_rounded,
            tooltip: 'Configure (then paste the new link above)',
            onTap: () => launchUrl(Uri.parse(a.configureUrl!), mode: LaunchMode.externalApplication),
          ),
        // which of its plugins' catalogs to browse, and what its plugins said (a TV has no log of
        // its own to read)
        if (a.plugins) SettingsIconAction(icon: Icons.view_carousel_outlined, tooltip: 'Catalogs to browse', onTap: () => _showPluginCatalogs(context, a)),
        // which of a Stremio addon's catalogs are rows on Home (as a plugin repository's, above)
        if (!a.plugins && !a.builtIn && _AddonCatalogList.listed(a).isNotEmpty)
          SettingsIconAction(icon: Icons.view_carousel_outlined, tooltip: 'Rows on Home', onTap: () => _showAddonCatalogs(context, a)),
        if (a.plugins) SettingsIconAction(icon: Icons.receipt_long_rounded, tooltip: 'Plugin log', onTap: () => _showPluginLog(context)),
        // a built-in addon is part of the app: it is turned off, not removed
        if (!a.builtIn) SettingsIconAction(icon: Icons.delete_outline_rounded, tooltip: 'Remove', danger: true, onTap: () => Addons.remove(a)),
        const SizedBox(width: 8),
        SettingsSwitch(value: a.enabled, onChanged: (on) => Addons.setEnabled(a, on)),
      ],
    );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(a.name, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: a.enabled ? VyseColors.text : VyseColors.textDim)),
            if (a.version.isNotEmpty) Text('v${a.version}', style: TextStyle(fontSize: 12, color: VyseColors.textFaint)),
            for (final tag in a.categoryTags) SettingsKind(tag.label, _categoryIcon(tag.label), accent: tag.adult),
            if (!a.builtIn)
              ValueListenableBuilder<Map<String, AddonHealth>>(
                valueListenable: Addons.health,
                builder: (context, map, _) {
                  final status = map[a.manifestUrl] ?? AddonHealth.unknown;
                  if (status == AddonHealth.unknown) return const SizedBox.shrink();
                  final ok = status == AddonHealth.ok;
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(shape: BoxShape.circle, color: ok ? const Color(0xFF3DDC97) : const Color(0xFFFF6B6B)),
                      ),
                      const SizedBox(width: 4),
                      Text(ok ? 'Reachable' : 'Unreachable', style: TextStyle(fontSize: 11.5, color: ok ? const Color(0xFF3DDC97) : const Color(0xFFFF6B6B), fontWeight: FontWeight.w600)),
                    ],
                  );
                },
              ),
            if (a.builtIn) const SettingsKind('Built in', Icons.verified_outlined),
            if (a.plugins) const SettingsKind('Plugins', Icons.code_rounded),
            if (a.catalogs.isNotEmpty || a.manifestUrl == Addon.tmdb.manifestUrl) const SettingsKind('Catalogs', Icons.view_carousel_outlined),
            if (a.meta) const SettingsKind('Details', Icons.info_outline_rounded),
            if (a.streams) const SettingsKind('Sources', Icons.play_circle_outline_rounded),
            if (a.subtitles) const SettingsKind('Subtitles', Icons.closed_caption_outlined),
          ],
        ),
        if (a.description.isNotEmpty) ...[
          const SizedBox(height: 5),
          Text(a.description, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: VyseColors.textDim, height: 1.35)),
        ],
        // TMDB off with nothing in its place: say what that leaves
        if (a.manifestUrl == Addon.tmdb.manifestUrl && !a.enabled && Addons.catalogAddons.isEmpty) ...[
          const SizedBox(height: 6),
          const Text(
            'With TMDB off and no metadata addon on, Home, Discover and search have nothing to show.',
            style: TextStyle(fontSize: 12.5, color: settingsDanger, height: 1.35),
          ),
        ],
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: phone
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [logo, const SizedBox(width: 14), Expanded(child: info)]),
                const SizedBox(height: 10),
                Align(alignment: Alignment.centerRight, child: controls),
              ],
            )
          : Row(
              children: [
                logo,
                const SizedBox(width: 16),
                Expanded(child: info),
                const SizedBox(width: 16),
                controls,
              ],
            ),
    );
  }
}

class _Initial extends StatelessWidget {
  const _Initial(this.name);
  final String name;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: VyseColors.accent.withValues(alpha: .18),
    child: Center(
      child: Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
    ),
  );
}

IconData _categoryIcon(String label) => switch (label) {
  '18+' => Icons.local_fire_department_rounded,
  'Anime' => Icons.auto_awesome_rounded,
  'Asian Drama' => Icons.theaters_rounded,
  'Movies' => Icons.movie_outlined,
  'Series' => Icons.tv_rounded,
  _ => Icons.category_outlined,
};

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
