import 'dart:async';


import '../../../data/net.dart' show EncryptedDns;
import '../../../core/platform/tizen_tv.dart';
import '../../../data/playback/player_engine.dart';

import 'package:flutter/material.dart';

import '../../../core/theme.dart';
import '../../../data/app_settings.dart';
import '../../../widgets/common.dart';
import 'settings_kit.dart';

/// Settings → Playback → Network: Encrypted DNS (EncryptedDns, data/net.dart), for this device.
/// A preset applies at once; Custom asks for its server's address first, unless one was saved.
class NetworkSection extends StatelessWidget {
  const NetworkSection({super.key});

  Future<void> _pick(BuildContext context, String choice) async {
    if (choice != EncryptedDns.custom || EncryptedDns.parseAddress(AppSettings.dnsUrl.value) != null) {
      AppSettings.dns.set(choice);
      return;
    }
    await _ask(context);
  }

  Future<void> _ask(BuildContext context) async {
    final saved = await showDialog<bool>(context: context, builder: (_) => const _DnsAddressDialog());
    if (saved != true || !context.mounted) return;
    showToast(context, const Text('Names are looked up with your server now', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.check_circle_rounded);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([AppSettings.dns, AppSettings.dnsUrl]),
    builder: (context, _) {
      final choice = EncryptedDns.choice;
      return SettingsSection(
        title: 'Network',
        children: [
          SettingsRow(
            title: 'Encrypted DNS',
            subtitle: "Look up the sites Bijou uses over HTTPS with the service you pick, instead of your network's DNS. "
                "It gets past DNS blocks and keeps the lookups private. Off: your network's DNS",
            below: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal, // five options don't fit a phone's width
                  child: SettingsChoice<String>(
                    value: choice,
                    options: EncryptedDns.choices,
                    label: (c) => c == EncryptedDns.custom ? 'Custom…' : EncryptedDns.label(c),
                    onChanged: (c) => _pick(context, c),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  EncryptedDns.coverage(media3: PlayerEngine.isMedia3, tvPlayer: LinuxTv.isTv),
                  style: TextStyle(fontSize: 12.5, color: VyseColors.textFaint, height: 1.4),
                ),
              ],
            ),
          ),
          if (choice == EncryptedDns.custom)
            SettingsRow(
              title: 'Your server',
              subtitle: EncryptedDns.server?.toString() ?? "No address saved, so your network's DNS is used",
              trailing: SettingsSmallButton(label: 'Change', icon: Icons.edit_outlined, onTap: () => _ask(context)),
            ),
        ],
      );
    },
  );
}

/// The box a DNS-over-HTTPS server's address is typed into. "Check and save" asks it for a name
/// first: an address that doesn't answer stays in the box with the reason under it, and nothing
/// is saved.
class _DnsAddressDialog extends StatefulWidget {
  const _DnsAddressDialog();

  @override
  State<_DnsAddressDialog> createState() => _DnsAddressDialogState();
}

class _DnsAddressDialogState extends State<_DnsAddressDialog> {
  final _address = TextEditingController(text: AppSettings.dnsUrl.value);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final text = _address.text.trim();
    if (_busy || text.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final problem = await EncryptedDns.chooseCustom(text);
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
    title: const Text('DNS over HTTPS address', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "Your DNS service's DNS-over-HTTPS address. An IP address alone becomes https://<that address>/dns-query.",
            style: TextStyle(color: VyseColors.textDim, height: 1.35),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _address,
            autofocus: true,
            enabled: !_busy,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: TextInputType.url,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _check(),
            cursorColor: VyseColors.accent,
            style: const TextStyle(fontSize: 14),
            decoration: InputDecoration(
              hintText: 'https://dns.example.com/dns-query',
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
        onPressed: _busy || _address.text.trim().isEmpty ? null : _check,
        child: Text(_busy ? 'Checking…' : 'Check and save', style: const TextStyle(fontWeight: FontWeight.w700)),
      ),
    ],
  );
}
