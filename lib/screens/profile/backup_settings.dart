import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/theme.dart';
import '../../core/tv_theme.dart';
import '../../data/account/account_sync.dart' show SyncSource;
import '../../data/account/settings_backup.dart';
import '../../data/lan_sync/lan_bubble_sync.dart';
import '../../dpad/dpad_traversal.dart' show DpadRail, DpadStart;
import '../../widgets/common.dart';
import '../../widgets/section_chrome.dart' show FilterChipPill;
import 'panel_kit.dart';

part 'backup_dialogs.dart';

class BackupSettingsView extends StatefulWidget {
  const BackupSettingsView({
    super.key,
    this.service,
    this.lanNode,
    this.sources,
  });

  final VyseBackupService? service;
  final LanBubbleNode? lanNode;
  final List<SyncSource>? sources;

  @override
  State<BackupSettingsView> createState() => _BackupSettingsViewState();
}

class _BackupSettingsViewState extends State<BackupSettingsView> {
  VyseBackupService get _svc => widget.service ?? VyseBackupService.instance;
  LanBubbleNode get _node => widget.lanNode ?? LanBubbleSync.instance;

  Set<String> _exportScopes = Set<String>.from(VyseBackupScopes.fullNoCredentialsPreset);
  List<VyseBackupFileInfo> _files = const [];
  String _folderPath = '';
  bool _loadingFiles = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _svc.revision.addListener(_refreshFiles);
    unawaited(_refreshFiles());
  }

  @override
  void dispose() {
    _svc.revision.removeListener(_refreshFiles);
    super.dispose();
  }

  Future<void> _refreshFiles() async {
    try {
      final dir = await _svc.backupDirectory();
      final list = await _svc.listLocalBackups();
      if (!mounted) return;
      setState(() {
        _folderPath = dir.path;
        _files = list;
        _loadingFiles = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingFiles = false);
    }
  }

  void _toast(String msg, {IconData icon = Icons.check_circle_outline_rounded}) {
    if (!mounted) return;
    showToast(context, Text(msg, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: icon);
  }

  void _applyPreset(Set<String> preset) {
    setState(() => _exportScopes = Set<String>.from(preset));
  }

  Future<VyseBackupDocument> _buildExportDoc() {
    if (_exportScopes.isEmpty) {
      throw const FormatException('Select at least one category to back up.');
    }
    return _svc.exportDocument(
      scopes: _exportScopes,
      sources: widget.sources,
      lanNode: _node,
    );
  }

  Future<void> _saveBackupFile({bool askCustomPath = false}) async {
    if (_busy) return;
    if (_exportScopes.isEmpty) {
      _toast('Select at least one scope below first.', icon: Icons.info_outline_rounded);
      return;
    }

    String? customPath;
    if (askCustomPath) {
      final stamp = _formatStamp(DateTime.now());
      final sep = Platform.pathSeparator;
      final suggested = _folderPath.isNotEmpty ? '$_folderPath${sep}bijou-backup-$stamp.json' : 'bijou-backup-$stamp.json';
      customPath = await _promptPathDialog(
        title: 'Save backup as',
        subtitle: 'Enter the full destination path for your .json backup file.',
        initialValue: suggested,
        confirmLabel: 'Save',
      );
      if (customPath == null || customPath.trim().isEmpty) return;
    }

    setState(() => _busy = true);
    try {
      final doc = await _buildExportDoc();
      final saved = await _svc.saveToFile(doc, customPath: customPath);
      await _refreshFiles();
      final p = doc.preview();
      _toast('Saved ${p.totalItems} items to ${saved.path}');
    } catch (e) {
      _toast(plainError(e, "Couldn't save the backup. Check the folder can be written to and try again."), icon: Icons.error_outline_rounded);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyBackupJson() async {
    if (_busy) return;
    if (_exportScopes.isEmpty) {
      _toast('Select at least one scope below first.', icon: Icons.info_outline_rounded);
      return;
    }
    setState(() => _busy = true);
    try {
      final doc = await _buildExportDoc();
      final jsonText = doc.encode(pretty: true);
      await Clipboard.setData(ClipboardData(text: jsonText));
      final kb = (jsonText.length / 1024).toStringAsFixed(1);
      _toast('Copied ${doc.preview().totalItems} items ($kb KB JSON) to clipboard');
    } catch (e) {
      _toast(plainError(e, "Couldn't copy the backup. Try again, or save it to a file."), icon: Icons.error_outline_rounded);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pasteJsonImport() async {
    try {
      final clip = await Clipboard.getData(Clipboard.kTextPlain);
      final raw = clip?.text?.trim() ?? '';
      if (raw.isEmpty) {
        final manual = await _promptPathDialog(
          title: 'Paste Backup JSON',
          subtitle: 'Clipboard is empty. Paste Bijou backup JSON below:',
          initialValue: '',
          confirmLabel: 'Inspect',
          multiline: true,
        );
        if (manual == null || manual.trim().isEmpty) return;
        final doc = VyseBackupDocument.parseJsonOrThrow(manual);
        await _openImportPreview(doc, sourceLabel: 'Pasted JSON');
        return;
      }
      final doc = VyseBackupDocument.parseJsonOrThrow(raw);
      await _openImportPreview(doc, sourceLabel: 'Clipboard JSON');
    } catch (e) {
      _toast(plainError(e, "That isn't a Bijou backup. Copy the whole backup file and try again."), icon: Icons.error_outline_rounded);
    }
  }

  Future<void> _importFromFilePath() async {
    final sep = Platform.pathSeparator;
    final initial = _folderPath.isNotEmpty ? '$_folderPath$sep' : '';
    final path = await _promptPathDialog(
      title: 'Import Backup File',
      subtitle: 'Enter the full path to a Bijou .json backup file:',
      initialValue: initial,
      confirmLabel: 'Open',
    );
    if (path == null || path.trim().isEmpty) return;
    try {
      final doc = await _svc.readBackupFile(File(path.trim()));
      await _openImportPreview(doc, sourceLabel: path.trim());
    } catch (e) {
      _toast(plainError(e, "Couldn't open that file as a Bijou backup. Check the path and try again."), icon: Icons.error_outline_rounded);
    }
  }

  Future<void> _openWebBridge() async {
    if (_exportScopes.isEmpty) {
      _toast('Select at least one category first.', icon: Icons.info_outline_rounded);
      return;
    }
    late final VyseBackupDocument snapshotDoc;
    try {
      snapshotDoc = await _buildExportDoc();
    } catch (e) {
      _toast(plainError(e, "Couldn't put the backup together. Try again."), icon: Icons.error_outline_rounded);
      return;
    }

    VyseBackupDocument? uploadedDoc;
    final bridge = BackupWebBridge(
      buildDocument: () => snapshotDoc,
      onUploaded: (doc) async {
        uploadedDoc = doc;
        if (mounted && Navigator.of(context, rootNavigator: true).canPop()) {
          Navigator.of(context, rootNavigator: true).pop();
        }
      },
    );

    try {
      final session = await bridge.start();
      if (!mounted) {
        await bridge.stop();
        return;
      }
      await showDialog<void>(
        context: context,
        useRootNavigator: true,
        barrierColor: Colors.black.withValues(alpha: .65),
        builder: (ctx) => _WebBridgeDialog(session: session, preview: snapshotDoc.preview()),
      );
    } catch (e) {
      _toast(plainError(e, "Couldn't start the browser transfer. Check this device is on your home network and try again."), icon: Icons.error_outline_rounded);
    } finally {
      await bridge.stop();
    }

    if (uploadedDoc != null && mounted) {
      await _openImportPreview(uploadedDoc!, sourceLabel: 'Browser Upload');
    }
  }

  Future<void> _restoreSavedFile(VyseBackupFileInfo info) async {
    try {
      final doc = await _svc.readBackupFile(info.file);
      await _openImportPreview(doc, sourceLabel: info.fileName);
    } catch (e) {
      _toast(plainError(e, "Couldn't read ${info.fileName}. It may be damaged, or not a Bijou backup."), icon: Icons.error_outline_rounded);
    }
  }

  Future<void> _copySavedFile(VyseBackupFileInfo info) async {
    try {
      final text = await info.file.readAsString();
      await Clipboard.setData(ClipboardData(text: text));
      _toast('Copied ${info.fileName} to clipboard');
    } catch (e) {
      _toast(plainError(e, "Couldn't copy ${info.fileName}. Try again."), icon: Icons.error_outline_rounded);
    }
  }

  Future<void> _deleteSavedFile(VyseBackupFileInfo info) async {
    final yes =
        await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: VyseColors.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Text('Delete Backup?', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            content: Text('Delete ${info.fileName} from this device?', style: TextStyle(color: VyseColors.textDim)),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Delete', style: TextStyle(color: Color(0xFFF26B6B), fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ) ??
        false;
    if (!yes) return;
    await _svc.deleteBackupFile(info.file);
    await _refreshFiles();
    _toast('Deleted ${info.fileName}', icon: Icons.delete_outline_rounded);
  }

  Future<void> _openImportPreview(VyseBackupDocument doc, {required String sourceLabel}) async {
    final preview = doc.preview();
    if (preview.availableScopes.isEmpty) {
      _toast('This backup contains no restorable sections.', icon: Icons.info_outline_rounded);
      return;
    }
    final decision = await showDialog<_ImportDecision>(
      context: context,
      useRootNavigator: true,
      barrierColor: Colors.black.withValues(alpha: .65),
      builder: (_) => _ImportPreviewDialog(doc: doc, preview: preview, sourceLabel: sourceLabel),
    );
    if (decision == null || decision.scopes.isEmpty) return;

    setState(() => _busy = true);
    try {
      final res = await _svc.applyDocument(
        doc,
        scopes: decision.scopes,
        replaceExisting: decision.replaceExisting,
        createSafetySnapshot: decision.createSafetySnapshot,
        sources: widget.sources,
        lanNode: _node,
      );
      await _refreshFiles();
      final removedPart = res.removedItems > 0 ? ', ${res.removedItems} removed' : '';
      final warnPart = res.warnings.isNotEmpty ? ' (${res.warnings.length} note${res.warnings.length == 1 ? '' : 's'})' : '';
      _toast('Restored ${res.appliedItems} items across ${res.appliedScopes.length} sections$removedPart$warnPart');
    } catch (e) {
      _toast(plainError(e, "Couldn't restore the backup. Check it is a whole Bijou backup and try again."), icon: Icons.error_outline_rounded);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _promptPathDialog({
    required String title,
    required String subtitle,
    required String initialValue,
    required String confirmLabel,
    bool multiline = false,
  }) async {
    final ctrl = TextEditingController(text: initialValue);
    try {
      return await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: VyseColors.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(subtitle, style: TextStyle(fontSize: 13, color: VyseColors.textDim)),
                const SizedBox(height: 12),
                TextField(
                  controller: ctrl,
                  maxLines: multiline ? 6 : 2,
                  minLines: multiline ? 4 : 1,
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: VyseColors.ink.withValues(alpha: .05),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            TextButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text),
              child: Text(confirmLabel, style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      );
    } finally {
      ctrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final presetSettingsSelected =
        _exportScopes.length == VyseBackupScopes.settingsOnlyPreset.length &&
        _exportScopes.containsAll(VyseBackupScopes.settingsOnlyPreset);
    final presetFullSelected =
        _exportScopes.length == VyseBackupScopes.fullNoCredentialsPreset.length &&
        _exportScopes.containsAll(VyseBackupScopes.fullNoCredentialsPreset);
    final presetAllKeysSelected =
        _exportScopes.length == VyseBackupScopes.completeWithCredentialsPreset.length &&
        _exportScopes.containsAll(VyseBackupScopes.completeWithCredentialsPreset);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PanelSection(
          title: 'Export backup',
          subtitle: 'Your setup, lists and preferences in one .json file, to keep or to move to another device.',
          children: [
            PanelRow(
              title: 'What goes in',
              subtitle: '${_exportScopes.length} of ${VyseBackupScopes.all.length} parts, picked one by one at the foot of this page',
              below: DpadRail(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilterChipPill(
                      label: 'Settings',
                      icon: Icons.tune_rounded,
                      selected: presetSettingsSelected,
                      onTap: () => _applyPreset(VyseBackupScopes.settingsOnlyPreset),
                    ),
                    FilterChipPill(
                      label: 'Full (No Keys)',
                      icon: Icons.layers_outlined,
                      selected: presetFullSelected,
                      onTap: () => _applyPreset(VyseBackupScopes.fullNoCredentialsPreset),
                    ),
                    FilterChipPill(
                      label: 'All + Keys',
                      icon: Icons.vpn_key_outlined,
                      selected: presetAllKeysSelected,
                      onTap: () => _applyPreset(VyseBackupScopes.completeWithCredentialsPreset),
                    ),
                  ],
                ),
              ),
            ),
            // A TV has no clipboard to speak of and no file picker (Save As asks for a whole path to
            // be typed): there a phone or computer takes the backup through Browser QR, or it is
            // saved here.
            PanelRow(
              title: 'Save or send it',
              subtitle: _folderPath.isNotEmpty
                  ? 'Saved in $_folderPath'
                  : tvLook
                  ? 'To a phone or computer through its browser (scan Browser QR), or to a file on this TV.'
                  : 'To a file here, the clipboard, or another device through its browser.',
              below: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (tvLook)
                    PanelButton(
                      label: 'Browser QR',
                      icon: Icons.qr_code_2_rounded,
                      primary: true,
                      onTap: _busy ? null : () => unawaited(_openWebBridge()),
                    ),
                  PanelButton(
                    label: 'Save Backup',
                    icon: Icons.save_alt_rounded,
                    primary: !tvLook,
                    onTap: _busy ? null : () => unawaited(_saveBackupFile()),
                  ),
                  if (!tvLook) ...[
                    PanelButton(
                      label: 'Save As...',
                      icon: Icons.drive_file_rename_outline_rounded,
                      onTap: _busy ? null : () => unawaited(_saveBackupFile(askCustomPath: true)),
                    ),
                    PanelButton(
                      label: 'Copy JSON',
                      icon: Icons.copy_all_rounded,
                      onTap: _busy ? null : () => unawaited(_copyBackupJson()),
                    ),
                    PanelButton(
                      label: 'Browser QR',
                      icon: Icons.qr_code_2_rounded,
                      onTap: _busy ? null : () => unawaited(_openWebBridge()),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        PanelSection(
          title: 'Import & Restore',
          subtitle: 'You see what a backup holds before anything changes, and a safety backup of this device is saved first.',
          children: [
            PanelRow(
              title: 'Restore from somewhere else',
              subtitle: tvLook
                  ? 'A backup sent from a phone or computer\'s browser: scan Receive QR with it. Backups saved on this TV are below.'
                  : 'A .json file, JSON on the clipboard, or a file sent from a phone or computer\'s browser.',
              below: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (!tvLook) ...[
                    PanelButton(
                      label: 'Paste JSON',
                      icon: Icons.content_paste_go_rounded,
                      onTap: _busy ? null : () => unawaited(_pasteJsonImport()),
                    ),
                    PanelButton(
                      label: 'Open File',
                      icon: Icons.folder_open_rounded,
                      onTap: _busy ? null : () => unawaited(_importFromFilePath()),
                    ),
                  ],
                  PanelButton(
                    label: 'Receive QR',
                    icon: Icons.upload_file_rounded,
                    primary: tvLook,
                    onTap: _busy ? null : () => unawaited(_openWebBridge()),
                  ),
                ],
              ),
            ),
            if (_loadingFiles)
              const PanelRow(title: 'Looking for backups…', subtitle: 'In the Bijou Backups and Downloads folders.')
            else if (_files.isEmpty)
              PanelRow(
                title: 'No backups on this device yet',
                subtitle: 'Press Save Backup above, or put a Bijou .json backup in $_folderPath.',
                trailing: PanelButton(
                  label: 'Refresh',
                  icon: Icons.refresh_rounded,
                  onTap: () => unawaited(_refreshFiles()),
                ),
              )
            else ...[
              PanelRow(
                title: 'Backups on this device (${_files.length})',
                subtitle: 'Restore shows what one holds, then merges it or replaces what is here.',
                trailing: PanelButton(
                  label: 'Refresh',
                  icon: Icons.refresh_rounded,
                  onTap: () => unawaited(_refreshFiles()),
                ),
              ),
              for (final f in _files)
                PanelRow(
                  title: f.fileName,
                  subtitle:
                      '${_formatReadableDate(f.preview.exportedAt)} · ${f.preview.deviceName} · ${f.preview.totalItems} items · ${(f.sizeBytes / 1024).toStringAsFixed(1)} KB'
                      '${f.isSafetySnapshot ? ' · Pre-import safety snapshot' : ''}'
                      '${f.preview.containsCredentials ? ' · Includes API keys' : ''}',
                  below: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      PanelButton(
                        label: 'Restore...',
                        icon: Icons.restore_rounded,
                        primary: true,
                        onTap: _busy ? null : () => unawaited(_restoreSavedFile(f)),
                      ),
                      if (!tvLook)
                        PanelButton(
                          label: 'Copy JSON',
                          icon: Icons.copy_rounded,
                          onTap: _busy ? null : () => unawaited(_copySavedFile(f)),
                        ),
                      PanelButton(
                        label: 'Delete',
                        icon: Icons.delete_outline_rounded,
                        onTap: _busy ? null : () => unawaited(_deleteSavedFile(f)),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
        PanelSection(
          title: 'The parts of a backup',
          subtitle: 'Which lists, settings and keys go into the backups you save or send.',
          children: [
            for (final scope in VyseBackupScopes.all)
              PanelRow(
                title: scope.isCredential ? '${scope.title} (Sensitive)' : scope.title,
                subtitle: scope.subtitle,
                trailing: PanelSwitch(
                  value: _exportScopes.contains(scope.id),
                  onChanged: (on) => setState(() {
                    if (on) {
                      _exportScopes.add(scope.id);
                    } else {
                      _exportScopes.remove(scope.id);
                    }
                  }),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

String _formatStamp(DateTime dt) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${dt.year}${two(dt.month)}${two(dt.day)}-${two(dt.hour)}${two(dt.minute)}${two(dt.second)}';
}

String _formatReadableDate(DateTime dt) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
}
