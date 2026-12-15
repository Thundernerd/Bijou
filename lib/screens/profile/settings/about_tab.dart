


import 'package:flutter/material.dart';

import '../../../core/theme.dart';
import '../../../data/app_settings.dart';
import '../../../data/updates/updater.dart';
import '../../../data/usage/usage_count.dart';
import '../../../widgets/dialogs/update_dialog.dart';
import '../../../widgets/common.dart';
import 'settings_kit.dart';

class AboutTab extends StatelessWidget {
  const AboutTab({super.key});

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
