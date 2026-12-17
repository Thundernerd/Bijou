part of 'backup_settings.dart';

class _ImportDecision {
  const _ImportDecision({
    required this.scopes,
    required this.replaceExisting,
    required this.createSafetySnapshot,
  });

  final Set<String> scopes;
  final bool replaceExisting;
  final bool createSafetySnapshot;
}

class _ImportPreviewDialog extends StatefulWidget {
  const _ImportPreviewDialog({
    required this.doc,
    required this.preview,
    required this.sourceLabel,
  });

  final VyseBackupDocument doc;
  final VyseBackupPreview preview;
  final String sourceLabel;

  @override
  State<_ImportPreviewDialog> createState() => _ImportPreviewDialogState();
}

class _ImportPreviewDialogState extends State<_ImportPreviewDialog> {
  late final Set<String> _selected = Set<String>.from(widget.preview.availableScopes);
  bool _replaceExisting = false;
  bool _createSafetySnapshot = true;

  @override
  Widget build(BuildContext context) {
    final p = widget.preview;
    return Dialog(
      backgroundColor: VyseColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 680),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Review Backup Before Restoring', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text(
                'From ${p.deviceName} (${p.platform}) · Profile: ${p.profileName} · ${_formatReadableDate(p.exportedAt)}',
                style: TextStyle(fontSize: 13, color: VyseColors.textDim),
              ),
              Text(
                'Source: ${widget.sourceLabel}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: VyseColors.textSoft),
              ),
              if (p.containsCredentials) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: VyseColors.accent.withValues(alpha: .14),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: VyseColors.accent.withValues(alpha: .4)),
                  ),
                  child: const Text(
                    'This backup includes API keys. Uncheck "API Keys" below if you want to skip restoring keys.',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final scopeId in VyseBackupScopes.all.map((e) => e.id).where(p.availableScopes.contains))
                        _CheckRow(
                          title: VyseBackupScopes.titleFor(scopeId),
                          subtitle: '${p.scopeCounts[scopeId] ?? 0} item${(p.scopeCounts[scopeId] ?? 0) == 1 ? '' : 's'}',
                          value: _selected.contains(scopeId),
                          onChanged: (v) => setState(() {
                            if (v) {
                              _selected.add(scopeId);
                            } else {
                              _selected.remove(scopeId);
                            }
                          }),
                        ),
                      Divider(height: 18, color: VyseColors.stroke),
                      _CheckRow(
                        title: 'Replace what is here',
                        subtitle: 'Off: merged with what this device has. On: what this backup lacks is removed from the lists picked above.',
                        value: _replaceExisting,
                        onChanged: (v) => setState(() => _replaceExisting = v),
                      ),
                      _CheckRow(
                        title: 'Save a safety backup first',
                        subtitle: 'A dated snapshot of this device, to go back to.',
                        value: _createSafetySnapshot,
                        onChanged: (v) => setState(() => _createSafetySnapshot = v),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  PillButton(
                    label: 'Cancel',
                    icon: Icons.close_rounded,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 10),
                  DpadStart(
                    child: PillButton(
                      label: 'Restore (${_selected.length})',
                      icon: Icons.restore_rounded,
                      primary: true,
                      onTap: _selected.isEmpty
                          ? () {}
                          : () => Navigator.of(context).pop(
                                _ImportDecision(
                                  scopes: Set<String>.from(_selected),
                                  replaceExisting: _replaceExisting,
                                  createSafetySnapshot: _createSafetySnapshot,
                                ),
                              ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WebBridgeDialog extends StatelessWidget {
  const _WebBridgeDialog({required this.session, required this.preview});

  final BackupWebBridgeSession session;
  final VyseBackupPreview preview;

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: VyseColors.surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    insetPadding: const EdgeInsets.all(24),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 660),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: LayoutBuilder(
          builder: (_, box) {
            final wide = box.maxWidth >= 460;
            final qr = Container(
              width: 180,
              height: 180,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
              child: QrImageView(
                data: session.url,
                errorCorrectionLevel: QrErrorCorrectLevel.M,
                padding: EdgeInsets.zero,
                backgroundColor: Colors.white,
              ),
            );
            final info = Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Browser Backup & Restore', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                Text(
                  'Scan this QR code or open the address in any browser on the same Wi-Fi/LAN to download this backup (${preview.totalItems} items) or upload a .json backup file to this device.',
                  style: TextStyle(fontSize: 13.5, color: VyseColors.textDim, height: 1.4),
                ),
                const SizedBox(height: 12),
                SelectableText(
                  session.url,
                  style: TextStyle(fontSize: 12.5, color: VyseColors.textSoft, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    // (a TV has no clipboard to paste it from: the QR code is its way across)
                    if (!tvLook)
                      PillButton(
                        label: 'Copy URL',
                        icon: Icons.copy_rounded,
                        onTap: () => unawaited(Clipboard.setData(ClipboardData(text: session.url))),
                      ),
                    DpadStart(
                      child: PillButton(
                        label: 'Close',
                        icon: Icons.close_rounded,
                        primary: true,
                        onTap: () => Navigator.of(context).pop(),
                      ),
                    ),
                  ],
                ),
              ],
            );
            if (wide) {
              return Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [qr, const SizedBox(width: 24), Expanded(child: info)],
              );
            }
            return Column(mainAxisSize: MainAxisSize.min, children: [qr, const SizedBox(height: 18), info]);
          },
        ),
      ),
    ),
  );
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({required this.title, required this.subtitle, required this.value, required this.onChanged});
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Pressable(
      onTap: () => onChanged(!value),
      focusRadius: 10,
      builder: (context, hovered, _) => AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), color: VyseColors.ink.withValues(alpha: hovered ? .06 : 0)),
        child: Row(children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              color: value ? VyseColors.accent : Colors.transparent,
              border: Border.all(color: value ? VyseColors.accent : VyseColors.textFaint, width: 1.6),
            ),
            child: value ? Icon(Icons.check_rounded, size: 16, color: VyseColors.onAccent) : null,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(subtitle, style: TextStyle(fontSize: 12, color: VyseColors.textDim, height: 1.3)),
            ]),
          ),
        ]),
      ),
    ),
  );
}
