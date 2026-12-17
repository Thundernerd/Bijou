import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../data/lan_sync/lan_bubble_sync.dart';
import '../../data/lan_sync/lan_sync_models.dart';
import '../../dpad/dpad_traversal.dart' show DpadStart;
import '../../widgets/common.dart';

String? _activeOfferDialogKey;

Future<void> showBubbleOfferDialogIfPending(BuildContext context, LanBubbleNode node) async {
  final offer = node.pendingPairOffer.value;
  if (offer == null || offer.isExpired(DateTime.now().millisecondsSinceEpoch)) return;
  final key = '${offer.senderDeviceId}:${offer.confirmCode}';
  if (_activeOfferDialogKey == key) return;
  _activeOfferDialogKey = key;
  try {
    await showDialog<void>(
      context: context,
      useRootNavigator: true,
      barrierColor: Colors.black.withValues(alpha: .65),
      builder: (ctx) => _BubbleOfferDialog(node: node, offer: offer),
    );
  } finally {
    if (_activeOfferDialogKey == key) _activeOfferDialogKey = null;
  }
}

class _BubbleOfferDialog extends StatefulWidget {
  const _BubbleOfferDialog({required this.node, required this.offer});
  final LanBubbleNode node;
  final PendingBubbleOffer offer;

  @override
  State<_BubbleOfferDialog> createState() => _BubbleOfferDialogState();
}

class _BubbleOfferDialogState extends State<_BubbleOfferDialog> {
  bool _busy = false;
  String? _error;

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: VyseColors.surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    insetPadding: const EdgeInsets.all(24),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: Padding(
        padding: const EdgeInsets.all(26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Household bubble invite', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            Text(
              '${widget.offer.senderDeviceName} (${widget.offer.senderPlatform}) wants to add this device to Bubble ${widget.offer.token.bubbleId}.',
              style: TextStyle(fontSize: 14, color: VyseColors.textSoft, height: 1.4),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: VyseColors.bg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: VyseColors.stroke),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Match code: ', style: TextStyle(color: VyseColors.textDim, fontSize: 13)),
                  Text(
                    widget.offer.confirmCode,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 3,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: Color(0xFFFF6B6B), fontSize: 12.5)),
            ],
            const SizedBox(height: 22),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              children: [
                DpadStart(
                  child: PillButton(
                    label: _busy ? 'Joining…' : 'Join bubble',
                    icon: Icons.check_rounded,
                    primary: true,
                    onTap: _busy
                        ? () {}
                        : () async {
                            setState(() {
                              _busy = true;
                              _error = null;
                            });
                            try {
                              await widget.node.acceptPendingPairOffer();
                              if (context.mounted) Navigator.of(context).pop();
                            } catch (e) {
                              if (mounted) {
                                setState(() {
                                  _busy = false;
                                  _error = '$e';
                                });
                              }
                            }
                          },
                  ),
                ),
                PillButton(
                  label: 'Decline',
                  icon: Icons.close_rounded,
                  onTap: _busy
                      ? () {}
                      : () {
                          widget.node.declinePendingPairOffer();
                          Navigator.of(context).pop();
                        },
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
