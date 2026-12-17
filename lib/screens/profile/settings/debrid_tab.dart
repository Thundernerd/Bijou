import 'dart:async';

import 'package:url_launcher/url_launcher.dart';


import 'package:flutter/material.dart';

import '../../../core/theme.dart';
import '../../../data/app_settings.dart';
import '../../../data/sources/debrid/debrid.dart';
import '../../../widgets/common.dart';
import '../../../data/settings_catalogue.dart';
import 'catalogue_rows.dart';
import 'settings_kit.dart';
import '../../../core/tv_theme.dart' show tvLook;
import '../../../data/phone_edit/phone_session.dart' show PhoneSession;
import '../phone_edit_dialog.dart' show showPhoneEditDialog;

class DebridTab extends StatefulWidget {
  const DebridTab({super.key});

  @override
  State<DebridTab> createState() => _DebridTabState();
}

class _DebridTabState extends State<DebridTab> {
  final _key = TextEditingController();
  bool _show = false;
  bool _busy = false;
  String? _message;
  bool _failed = false;
  String? _account;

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

  static DebridKeyEntry get _entry => SettingsCatalogue.debridKey;

  Future<void> _load() async {
    final p = _entry.provider;
    _key.clear();
    _account = null;
    _message = null;
    if (p == null) {
      if (mounted) setState(() {});
      return;
    }
    final k = await _entry.keyOf(p);
    if (!mounted || _entry.provider != p) return;
    setState(() => _key.text = k);
    if (k.isEmpty) return;
    final account = await _entry.accountOf(p, k);
    if (!mounted || _entry.provider != p) return;
    setState(() {
      _account = account;
      _failed = account == null;
      _message = account == null ? '${_entry.savedRefused(p)}.' : null;
    });
  }

  void _pick(DebridProvider? p) {
    AppSettings.debridProvider.set(p?.id ?? '');
    _load();
  }

  Future<void> _save() async {
    final p = _entry.provider;
    if (p == null || _busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    final r = await _entry.take(_key.text);
    if (r.problem case final problem?) {
      _failed = true;
      _message = '$problem.';
    } else {
      _failed = false;
      _account = r.account;
      _message = r.account == null ? 'Key removed.' : 'Connected to ${p.label}.';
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
            title: SettingsCatalogue.debridProvider.title,
            subtitle: SettingsCatalogue.debridProvider.subtitle,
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
              title: SettingsCatalogue.debridKey.title,
              subtitle: SettingsCatalogue.debridKey.subtitle,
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
                                hintText: '${tvLook ? 'Type or paste' : 'Paste'} your ${p.label} API key',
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
                          // on a TV the button stays while it checks: swapped for a spinner, it took the ring with it
                          _busy && !tvLook
                              ? const SizedBox(width: 92, child: Center(child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))))
                              : SettingsSmallButton(
                                  label: _busy ? 'Saving…' : (_key.text.trim().isEmpty && Debrid.keyed.value.contains(p) ? 'Remove' : 'Save'),
                                  icon: Icons.check_rounded,
                                  primary: true,
                                  onTap: _busy ? () {} : _save,
                                ),
                        ],
                      ),
                      if (tvLook && PhoneSession.available) ...[
                        const SizedBox(height: 12),
                        SettingsSmallButton(label: 'Edit on your phone', icon: Icons.qr_code_2_rounded, onTap: () => showPhoneEditDialog(context)),
                      ],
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
            children: [CatalogueRow(SettingsCatalogue.debridOn), CatalogueRow(SettingsCatalogue.syncDebridKeys)],
          ),
        ],
      );
    },
  );
}
