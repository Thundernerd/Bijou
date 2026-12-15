import 'dart:async';


import '../../../data/account/account_sync.dart';
import '../../../data/discord/discord_presence.dart' show DiscordPresence;
import '../../../data/discord/discord_status.dart' show DiscordStatus;
import '../../../data/account/account.dart';
import '../account_sheet.dart';
import '../server_setup.dart' show showServerSheet;

import 'package:flutter/material.dart';

import '../../../core/theme.dart';
import '../../../data/app_settings.dart';
import '../../../data/trackers/tracker.dart';
import '../../../data/trackers/tracker_hub.dart';
import '../../../widgets/trackers/import_dialog.dart';
import '../../../widgets/trackers/tracker_signin.dart';
import '../../../widgets/service_logos.dart';
import '../avatar_picker.dart';
import '../../../data/profiles/profiles.dart';
import '../../profiles/profiles_page.dart' show openProfiles;
import '../profile_avatar.dart';
import 'settings_kit.dart';

class AccountTab extends StatelessWidget {
  const AccountTab({super.key});

  Future<void> _rename(BuildContext context) async {
    final c = TextEditingController(text: AppSettings.displayName.value);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: VyseColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Display name', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        content: SizedBox(
          width: 360,
          child: TextField(
            controller: c,
            autofocus: true,
            maxLength: 24,
            onSubmitted: (v) => Navigator.pop(ctx, v),
            decoration: const InputDecoration(hintText: 'Your name'),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Save')),
        ],
      ),
    );
    c.dispose();
    if (name != null && name.trim().isNotEmpty) AppSettings.displayName.set(name.trim());
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SettingsSection(
        title: 'Profile',
        children: [
          ValueListenableBuilder(
            valueListenable: AppSettings.avatarLabel,
            builder: (context, label, _) => SettingsRow(
              title: 'Avatar',
              subtitle: label ?? 'Default',
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const ProfileAvatar(size: 44),
                  const SizedBox(width: 12),
                  SettingsSmallButton(label: 'Change avatar', onTap: () => showAvatarPicker(context)),
                ],
              ),
            ),
          ),
          ValueListenableBuilder(
            valueListenable: AppSettings.displayName,
            builder: (context, name, _) => SettingsRow(
              title: 'Display name',
              subtitle: name,
              trailing: SettingsSmallButton(label: 'Rename', onTap: () => _rename(context)),
            ),
          ),
          // Who's watching? (profiles/profiles_page.dart)
          ValueListenableBuilder<List<Profile>>(
            valueListenable: Profiles.list,
            builder: (context, list, _) => SettingsRow(
              title: 'Profiles',
              subtitle: list.isEmpty
                  ? 'Up to ${Profiles.most} people, each with their own Continue watching, lists, settings and Trakt, Simkl and AniList'
                  : 'Watching as ${Profiles.current?.name ?? 'you'} · ${list.length} of ${Profiles.most} profiles',
              trailing: SettingsSmallButton(label: list.isEmpty ? 'Add a profile' : 'Switch', onTap: () => openProfiles(context)),
            ),
          ),
        ],
      ),
      ListenableBuilder(
        listenable: Listenable.merge([Account.user, AccountServer.address]),
        builder: (context, _) {
          final u = Account.user.value;
          final server = AccountServer.address.value;
          return SettingsSection(
            title: 'Account',
            subtitle: server.isEmpty
                ? 'Connect an account server to keep My List and history on all your devices.'
                : u == null
                    ? 'Sign in to keep My List and history on all your devices.'
                    : 'Your profile follows this account to every device.',
            children: [
              SettingsRow(
                title: 'Server',
                subtitle: server.isEmpty ? 'None · everything stays on this device' : server,
                trailing: SettingsSmallButton(label: server.isEmpty ? 'Connect' : 'Change', onTap: () => showServerSheet(context)),
              ),
            if (server.isNotEmpty && u == null)
              SettingsRow(
                title: 'Not signed in',
                subtitle: 'Everything is saved on this device for now.',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SettingsSmallButton(label: 'Create account', onTap: () => showAccountSheet(context, register: true)),
                    const SizedBox(width: 8),
                    SettingsSmallButton(label: 'Sign in', primary: true, onTap: () => showAccountSheet(context)),
                  ],
                ),
              )
            else if (u != null)
              SettingsRow(
                title: '@${u.username}',
                subtitleWidget: ValueListenableBuilder<String>(
                  valueListenable: AccountSync.status,
                  builder: (context, s, _) =>
                      Text(s.isEmpty ? u.email : '${u.email}  ·  $s', style: TextStyle(fontSize: 12.5, color: VyseColors.textDim)),
                ),
                subtitle: u.email,
                trailing: SettingsSmallButton(label: 'Sign out', icon: Icons.logout_rounded, onTap: Account.signOut),
              ),
            ],
          );
        },
      ),
      ListenableBuilder(
        listenable: Listenable.merge([Account.user, AccountServer.address]),
        builder: (context, _) {
          final u = Account.user.value;
          if (u == null && !Account.hasServer) return const SizedBox.shrink();
          return SettingsSection(
          title: 'Password',
          children: [
            SettingsRow(
              title: 'Change password',
              subtitle: u == null ? 'Sign in to change your password.' : 'Your other devices get signed out when you change it.',
              trailing: u == null
                  ? SettingsSmallButton(label: 'Sign in', onTap: () => showAccountSheet(context))
                  : SettingsSmallButton(label: 'Change', onTap: () => showAccountSheet(context, changePassword: true)),
            ),
          ],
          );
        },
      ),
      const _ConnectedServices(),
      if (DiscordStatus.here) const _DiscordSection(),
    ],
  );
}

/// A computer: your Discord status says what you're doing here (data/discord). Phones and TVs
/// have no way to set one, so they have no such section.
class _DiscordSection extends StatelessWidget {
  const _DiscordSection();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: AppSettings.discord,
    builder: (context, on, _) => SettingsSection(
      title: 'Discord',
      subtitle: 'Your Discord status shows what you watch and listen to here while the Discord app is open on this computer. '
          'Saved on this device.',
      children: [
        SettingsRow(
          title: 'Show on Discord',
          subtitleWidget: ValueListenableBuilder<bool>(
            valueListenable: DiscordPresence.connected,
            builder: (context, linked, _) => Text(
              !on ? 'Off: nothing from Bijou on your status' : (linked ? 'Connected to Discord' : 'Waiting for the Discord app'),
              style: TextStyle(fontSize: 13, color: VyseColors.textDim, height: 1.35),
            ),
          ),
          trailing: SettingsToggle(AppSettings.discord),
        ),
        if (on)
          SettingsRow(
            title: 'Show titles',
            subtitle: 'Names and posters of films and shows. Off: only "Watching a movie" and the like',
            trailing: SettingsToggle(AppSettings.discordTitles),
          ),
      ],
    ),
  );
}

/// AniList, Simkl and Trakt: what you watch here keeps your lists there up to
/// date. Each sign-in stays on this device.
class _ConnectedServices extends StatelessWidget {
  const _ConnectedServices();

  static String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'just now';
    if (d.inHours < 1) return '${d.inMinutes} min ago';
    if (d.inDays < 1) return '${d.inHours} h ago';
    return '${d.inDays} d ago';
  }

  static String _status(TrackerState s) {
    if (!s.configured) return 'Not set up yet';
    if (!s.connected) return 'Not connected';
    if (s.reconnect) return 'Sign in again to keep it updated${s.pending > 0 ? ' · ${s.pending} waiting' : ''}';
    return [
      s.userName.isEmpty ? 'Connected' : 'Connected as ${s.userName}',
      if (s.expiresSoon) 'sign-in ends soon',
      if (s.pending > 0) '${s.pending} waiting' else if (s.lastSync != null) 'updated ${_ago(s.lastSync!)}',
      if (s.note != null && s.pending > 0) s.note!,
      if (s.unmatched > 0) '${s.unmatched} not found there',
      if (s.problem != null) "last update didn't go through: ${s.problem}",
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Map<TrackerId, TrackerState>>(
    valueListenable: TrackerHub.states,
    builder: (context, states, _) {
      final anime = states[TrackerId.anilist]?.connected ?? false;
      return SettingsSection(
        title: 'Connected services',
        subtitle: 'What you watch in Bijou keeps your lists there up to date. Signing in stays on this device.',
        children: [
          for (final id in TrackerId.values) ...[
            if (states[id] case final s?) ...[
              SettingsRow(
                leading: ServiceLogo(switch (id) {
                  TrackerId.anilist => Service.anilist,
                  TrackerId.simkl => Service.simkl,
                  TrackerId.trakt => Service.trakt,
                }, size: 38),
                title: id.label,
                subtitle: _status(s),
                trailing: !s.configured
                    ? null
                    : !s.connected
                    ? SettingsSmallButton(label: 'Connect', onTap: () => connectTracker(context, id))
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (s.reconnect || s.expiresSoon) ...[
                            SettingsSmallButton(label: 'Reconnect', primary: true, onTap: () => connectTracker(context, id)),
                            const SizedBox(width: 8),
                          ],
                          SettingsSmallButton(label: 'Disconnect', onTap: () => TrackerHub.disconnect(id)),
                        ],
                      ),
              ),
              if (s.connected && !s.reconnect)
                SettingsRow(
                  title: 'Import from ${id.label}',
                  subtitle: id == TrackerId.simkl
                      ? 'Plan to watch, watching and on hold into My List; every film and episode you watched ticked in History'
                      : 'Your watchlist into My List, what you watched into History',
                  trailing: SettingsSmallButton(label: 'Import', onTap: () => importFromTracker(context, id)),
                ),
              if (s.connected && id == TrackerId.anilist)
                SettingsRow(
                  title: 'Update ${id.label} progress',
                  subtitle: 'Anime episodes you finish here count there',
                  trailing: SettingsToggle(AppSettings.trackAniList),
                ),
              if (s.connected && id == TrackerId.simkl) ...[
                SettingsRow(title: 'Scrobble what I watch', subtitle: 'Films, shows and anime, as you play them', trailing: SettingsToggle(AppSettings.simklScrobble)),
                SettingsRow(title: 'Sync My List', subtitle: 'Adding here puts it on your Simkl plan to watch', trailing: SettingsToggle(AppSettings.simklList)),
                SettingsRow(
                  title: 'History removals reach Simkl',
                  subtitle: 'Removing a title from History here also clears its watch history on Simkl',
                  trailing: SettingsToggle(AppSettings.simklHistory),
                ),
              ],
              if (s.connected && id == TrackerId.trakt) ...[
                SettingsRow(title: 'Scrobble what I watch', subtitle: 'Films, shows and anime, as you play them', trailing: SettingsToggle(AppSettings.traktScrobble)),
                SettingsRow(title: 'Sync My List', subtitle: 'Adding here puts it on your Trakt watchlist', trailing: SettingsToggle(AppSettings.traktList)),
                SettingsRow(
                  title: 'History removals reach Trakt',
                  subtitle: 'Removing a title from History here also removes the plays Bijou sent to Trakt',
                  trailing: SettingsToggle(AppSettings.traktHistory),
                ),
              ],
            ],
          ],
          if (anime)
            SettingsRow(
              title: 'Count rewatches',
              subtitle: 'Finishing episode 1 of something you completed starts a rewatch there',
              trailing: SettingsToggle(AppSettings.trackRewatches),
            ),
        ],
      );
    },
  );
}
