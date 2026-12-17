import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/theme.dart';
import '../../core/tv_theme.dart';
import '../../data/lan_sync/lan_bubble_sync.dart';
import '../../data/lan_sync/lan_sync_models.dart';
import '../../dpad/dpad_traversal.dart' show DpadStart;
import '../../widgets/common.dart';

class PinAndQrShareDialog extends StatelessWidget {
  const PinAndQrShareDialog({super.key, required this.node, required this.initialSession, required this.onCopyLink});
  final LanBubbleNode node;
  final LanPairPinSession initialSession;
  final VoidCallback onCopyLink;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<LanPairPinSession?>(
    valueListenable: node.activePairPin,
    builder: (ctx, live, _) {
      final session = live ?? initialSession;
      return Dialog(
        backgroundColor: VyseColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: LayoutBuilder(
              builder: (_, box) {
                final wide = box.maxWidth >= 460;
                final joinHost = session.token.host;
                final joinUrl = (joinHost != null && joinHost.isNotEmpty)
                    ? 'http://$joinHost:${session.token.port ?? LanBubbleNode.defaultHttpPort}/join?c=${session.pin}'
                    : session.token.encode();
                final qr = Container(
                  width: 170,
                  height: 170,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
                  child: QrImageView(
                    data: joinUrl,
                    errorCorrectionLevel: QrErrorCorrectLevel.M,
                    padding: EdgeInsets.zero,
                    backgroundColor: Colors.white,
                  ),
                );
                final info = Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Pair Another Device', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 8),
                    Text(
                      'Scan the QR with your phone camera to join in one tap, or enter this code inside Bijou:',
                      style: TextStyle(fontSize: 13.5, color: VyseColors.textDim, height: 1.4),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      session.formattedPin,
                      style: const TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 4,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Host: ${session.token.host ?? 'LAN'}:${session.token.port ?? LanBubbleNode.defaultHttpPort} · ${session.remainingAttempts} tries left',
                      style: TextStyle(fontSize: 12.5, color: VyseColors.textDim),
                    ),
                    const SizedBox(height: 18),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        if (!tvLook) PillButton(label: 'Copy Link', icon: Icons.copy_rounded, onTap: onCopyLink),
                        DpadStart(
                          child: PillButton(
                            label: 'Done',
                            icon: Icons.check_rounded,
                            primary: true,
                            onTap: () => Navigator.of(ctx).pop(),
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
    },
  );
}

class TvWebQrDialog extends StatelessWidget {
  const TvWebQrDialog({super.key, required this.node, required this.session});
  final LanBubbleNode node;
  final WebPairSession session;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([node.config, node.activeWebPair]),
    builder: (ctx, _) {
      final paired = node.config.value.paired;
      return Dialog(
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
                    Text(
                      paired ? 'Connected!' : 'Scan with your phone camera',
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      paired
                          ? 'This TV has joined your household bubble (${node.config.value.bubbleId}).'
                          : 'Scan it, then in Bijou on that phone copy the bubble invite, paste it into the page that opened and tap Pair. Nothing to type on the TV.',
                      style: TextStyle(fontSize: 13.5, color: VyseColors.textDim, height: 1.4),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      session.url,
                      style: TextStyle(fontSize: 12.5, color: VyseColors.textSoft, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 18),
                    DpadStart(
                      child: PillButton(
                        label: paired ? 'Done' : 'Close',
                        icon: Icons.check_rounded,
                        primary: true,
                        onTap: () => Navigator.of(ctx).pop(),
                      ),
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
    },
  );
}

class QrScannerDialog extends StatefulWidget {
  const QrScannerDialog({super.key, required this.node});
  final LanBubbleNode node;

  @override
  State<QrScannerDialog> createState() => _QrScannerDialogState();
}

class _QrScannerDialogState extends State<QrScannerDialog> {
  final _controller = MobileScannerController(formats: const [BarcodeFormat.qrCode]);
  bool _handling = false;
  bool _torchOn = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_handling) return;
    final raw = capture.barcodes.map((b) => b.rawValue).whereType<String>().firstWhere((s) => s.trim().isNotEmpty, orElse: () => '');
    if (raw.isEmpty) return;
    setState(() {
      _handling = true;
      _error = null;
    });
    try {
      final msg = await widget.node.pairFromScannedQr(raw);
      if (!mounted) return;
      Navigator.of(context).pop(msg);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _handling = false;
        _error = '$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: VyseColors.surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    insetPadding: const EdgeInsets.all(20),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Scan Bijou QR Code', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Text(
              'Point your camera at "Code & QR" on a paired PC/phone or "Phone QR" on a TV.',
              style: TextStyle(fontSize: 13, color: VyseColors.textDim, height: 1.35),
            ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: AspectRatio(
                aspectRatio: 1.0,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    MobileScanner(
                      controller: _controller,
                      onDetect: _onDetect,
                      errorBuilder: (_, error) => Container(
                        color: VyseColors.bg,
                        padding: const EdgeInsets.all(20),
                        alignment: Alignment.center,
                        child: Text(
                          'Camera unavailable (${error.errorCode.name}). Use 6-Digit Code or Paste Link instead.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: VyseColors.textDim, fontSize: 13),
                        ),
                      ),
                    ),
                    if (_handling)
                      Container(
                        color: Colors.black.withValues(alpha: .55),
                        alignment: Alignment.center,
                        child: const CircularProgressIndicator(),
                      ),
                  ],
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: Color(0xFFFF6B6B), fontSize: 12.5)),
            ],
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                PillButton(
                  label: _torchOn ? 'Flash Off' : 'Flashlight',
                  icon: _torchOn ? Icons.flash_off_rounded : Icons.flash_on_rounded,
                  onTap: () async {
                    try {
                      await _controller.toggleTorch();
                      if (mounted) setState(() => _torchOn = !_torchOn);
                    } catch (_) {}
                  },
                ),
                const SizedBox(width: 10),
                DpadStart(
                  child: PillButton(
                    label: 'Cancel',
                    icon: Icons.close_rounded,
                    primary: true,
                    onTap: () => Navigator.of(context).pop(),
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
