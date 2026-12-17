import 'dart:async';


import '../../../data/catalog/tmdb_key.dart' show TmdbKey;

import 'package:flutter/material.dart';

import '../../../core/theme.dart';
import '../../../data/settings_catalogue.dart';
import '../../../widgets/common.dart';
import 'settings_kit.dart';
import '../../../core/tv_theme.dart' show tvLook;
import '../../../data/phone_edit/phone_session.dart' show PhoneSession;
import '../phone_edit_dialog.dart' show showPhoneEditDialog;

class TmdbKeySection extends StatelessWidget {
  const TmdbKeySection({super.key});

  Future<void> _ask(BuildContext context) async {
    final saved = await showDialog<bool>(context: context, builder: (_) => const _TmdbKeyDialog());
    if (saved != true || !context.mounted) return;
    showToast(context, const Text('Your TMDB key is used now', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.check_circle_rounded);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([TmdbKey.own, TmdbKey.stale]),
    builder: (context, _) {
      final own = SettingsCatalogue.tmdbKey.saved;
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
                      SettingsSmallButton(label: 'Remove', icon: Icons.delete_outline_rounded, danger: true, onTap: SettingsCatalogue.tmdbKey.remove),
                    ],
                  ),
          ),
        ],
      );
    },
  );
}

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
    final problem = await SettingsCatalogue.tmdbKey.take(text);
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
              hintText: '${tvLook ? 'Type or paste' : 'Paste'} your API key or API Read Access Token',
              hintStyle: TextStyle(color: VyseColors.textFaint, fontSize: 14),
              errorText: _error,
              errorMaxLines: 3,
            ),
          ),
          if (tvLook && PhoneSession.available) ...[
            const SizedBox(height: 14),
            SettingsSmallButton(label: 'Edit on your phone', icon: Icons.qr_code_2_rounded, onTap: () => showPhoneEditDialog(context)),
          ],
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
