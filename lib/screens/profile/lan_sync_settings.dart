import 'dart:async';
import 'dart:io' show HttpException, Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData, KeyDownEvent, LogicalKeyboardKey;

import '../../core/platform/apple_tv.dart';
import '../../core/platform/platform_detector.dart';
import '../../core/platform/tizen_tv.dart';
import '../../core/platform/webos.dart';
import '../../core/theme.dart';
import '../../core/tv_theme.dart';
import '../../data/lan_sync/lan_bubble_sync.dart';
import '../../data/lan_sync/lan_sync_models.dart';
import '../../dpad/dpad_traversal.dart' show DpadStart;
import '../../widgets/common.dart';
import 'lan_bubble_offer.dart';
import 'lan_sync_qr_dialogs.dart';
import 'panel_kit.dart';

export 'lan_bubble_offer.dart' show showBubbleOfferDialogIfPending;

class LanSyncSettingsView extends StatefulWidget {
  const LanSyncSettingsView({super.key, this.node, this.canScanQrOverride});

  final LanBubbleNode? node;
  final bool? canScanQrOverride;

  @override
  State<LanSyncSettingsView> createState() => _LanSyncSettingsViewState();
}

class _LanSyncSettingsViewState extends State<LanSyncSettingsView> {
  late final LanBubbleNode _sync = widget.node ?? LanBubbleSync.instance;
  final _nameCtrl = TextEditingController();
  final _tokenCtrl = TextEditingController();
  final _manualCtrl = TextEditingController();
  String? _localIp;
  String? _feedback;
  bool _busy = false;
  bool _showManualLink = false;
  String? _lastOfferSeenKey;

  @override
  void initState() {
    super.initState();
    _nameCtrl.text = _sync.identity.value.deviceName;
    _sync.pendingPairOffer.addListener(_onPendingOfferChanged);
    unawaited(_refreshLocalIp());
    WidgetsBinding.instance.addPostFrameCallback((_) => _onPendingOfferChanged());
  }

  @override
  void dispose() {
    _sync.pendingPairOffer.removeListener(_onPendingOfferChanged);
    _nameCtrl.dispose();
    _tokenCtrl.dispose();
    _manualCtrl.dispose();
    super.dispose();
  }

  void _onPendingOfferChanged() {
    final offer = _sync.pendingPairOffer.value;
    if (offer == null || !mounted) return;
    final key = '${offer.senderDeviceId}:${offer.confirmCode}';
    if (_lastOfferSeenKey == key) return;
    _lastOfferSeenKey = key;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(showBubbleOfferDialogIfPending(context, _sync));
    });
  }

  Future<void> _refreshLocalIp() async {
    final ip = await LanBubbleNode.firstLocalIPv4();
    if (mounted) setState(() => _localIp = ip);
  }

  Future<void> _createBubble() async {
    setState(() {
      _busy = true;
      _feedback = null;
    });
    try {
      await _sync.createBubble();
      if (!mounted) return;
      setState(() => _feedback = 'Bubble made. Add devices with Code & QR, or invite a TV nearby below.');
    } catch (e) {
      if (mounted) setState(() => _feedback = plainError(e, "Couldn't make the bubble. Check this device is on your home network and try again."));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyInvite() async {
    final token = await _sync.buildInviteToken();
    if (token == null) return;
    await Clipboard.setData(ClipboardData(text: token.encode()));
    if (mounted) setState(() => _feedback = 'Invite link copied.');
  }

  Future<void> _openPinShareDialog() async {
    try {
      final session = await _sync.openPairPinWindow();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        useRootNavigator: true,
        barrierColor: Colors.black.withValues(alpha: .65),
        builder: (ctx) => PinAndQrShareDialog(node: _sync, initialSession: session, onCopyLink: _copyInvite),
      );
      _sync.closePairPinWindow();
    } catch (e) {
      if (mounted) setState(() => _feedback = plainError(e, "Couldn't show a pairing code. Check this device is on your home network and try again."));
    }
  }

  Future<void> _openWebQrPairDialog() async {
    try {
      final session = await _sync.openWebPairSession();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        useRootNavigator: true,
        barrierColor: Colors.black.withValues(alpha: .65),
        builder: (ctx) => TvWebQrDialog(node: _sync, session: session),
      );
      _sync.closeWebPairSession();
    } catch (e) {
      if (mounted) setState(() => _feedback = plainError(e, "Couldn't start phone pairing. Check this device is on your home network and try again."));
    }
  }

  bool get _canScanQr =>
      widget.canScanQrOverride ??
      (!kIsWeb &&
          (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) &&
          !PlatformDetector.isTV() &&
          !AppleTv.isTv &&
          !TizenTv.isTv &&
          !WebOS.isTv);

  Future<void> _openQrScanner() async {
    if (!_canScanQr) return;
    final result = await showDialog<String>(
      context: context,
      useRootNavigator: true,
      barrierColor: Colors.black.withValues(alpha: .78),
      builder: (_) => QrScannerDialog(node: _sync),
    );
    if (!mounted || result == null) return;
    setState(() => _feedback = result);
  }

  Future<void> _promptPinForPeer({NearbyBubbleBeacon? beacon}) async {
    final hostCtrl = TextEditingController(text: beacon?.endpoint ?? '');
    var digits = '';
    String? dialogErr;
    var submitting = false;

    try {
      final joined = await showDialog<bool>(
        context: context,
        useRootNavigator: true,
        barrierColor: Colors.black.withValues(alpha: .65),
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDlgState) {
            Future<void> submit() async {
              final target = LanBubbleNode.splitHostPort(hostCtrl.text);
              if (target == null) {
                setDlgState(() => dialogErr = 'Enter peer host or host:port (e.g. 192.168.1.20)');
                return;
              }
              if (digits.length != 6) {
                setDlgState(() => dialogErr = 'Enter all 6 digits shown on your phone or PC');
                return;
              }
              setDlgState(() {
                submitting = true;
                dialogErr = null;
              });
              try {
                await _sync.joinWithPin(host: target.$1, port: target.$2, pin: digits);
                if (ctx.mounted) Navigator.of(ctx).pop(true);
              } catch (e) {
                if (ctx.mounted) {
                  setDlgState(() {
                    submitting = false;
                    // the other device's own words when it turned the code down; otherwise what to check
                    dialogErr = e is HttpException ? e.message : plainError(e, "Couldn't reach that device. Check the address and code, and that both are on the same network.");
                  });
                }
              }
            }

            void pressDigit(String d) {
              if (submitting || digits.length >= 6) return;
              setDlgState(() {
                digits += d;
                dialogErr = null;
              });
            }

            void backspace() {
              if (submitting || digits.isEmpty) return;
              setDlgState(() => digits = digits.substring(0, digits.length - 1));
            }

            return Focus(
              autofocus: beacon != null,
              onKeyEvent: (_, event) {
                if (event is! KeyDownEvent) return KeyEventResult.ignored;
                final ch = event.character;
                if (ch != null && ch.length == 1 && ch.codeUnitAt(0) >= 48 && ch.codeUnitAt(0) <= 57) {
                  pressDigit(ch);
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.backspace) {
                  backspace();
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.enter && digits.length == 6) {
                  unawaited(submit());
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: Dialog(
                backgroundColor: VyseColors.surface,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                insetPadding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          beacon != null ? 'Join ${beacon.deviceName}' : 'Pair with a 6-digit code',
                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Press Code & QR on a phone or computer already in the bubble, then enter the 6 digits it shows.',
                          style: TextStyle(fontSize: 13, color: VyseColors.textDim, height: 1.35),
                        ),
                        if (beacon == null) ...[
                          const SizedBox(height: 14),
                          TextField(
                            controller: hostCtrl,
                            keyboardType: TextInputType.url,
                            autocorrect: false,
                            decoration: _lanField('Its address (192.168.1.25, or host:port)'),
                          ),
                        ],
                        const SizedBox(height: 16),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
                          decoration: BoxDecoration(
                            color: VyseColors.bg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: VyseColors.stroke),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              _formatSixSlots(digits),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 6,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        // a phone keypad, three across, so Up and Down keep the column
                        Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final (i, row) in [
                                [for (var n = 1; n <= 3; n++) _PadDigitButton(label: '$n', onTap: () => pressDigit('$n'))],
                                [for (var n = 4; n <= 6; n++) _PadDigitButton(label: '$n', onTap: () => pressDigit('$n'))],
                                [for (var n = 7; n <= 9; n++) _PadDigitButton(label: '$n', onTap: () => pressDigit('$n'))],
                                [
                                  _PadDigitButton(label: 'Clear', onTap: () => setDlgState(() => digits = '')),
                                  _PadDigitButton(label: '0', onTap: () => pressDigit('0')),
                                  _PadDigitButton(label: '⌫', semantics: 'Delete last digit', onTap: backspace),
                                ],
                              ].indexed) ...[
                                if (i > 0) const SizedBox(height: 6),
                                Row(mainAxisSize: MainAxisSize.min, children: [row[0], const SizedBox(width: 8), row[1], const SizedBox(width: 8), row[2]]),
                              ],
                            ],
                          ),
                        ),
                        if (dialogErr != null) ...[
                          const SizedBox(height: 12),
                          Text(dialogErr!, style: const TextStyle(color: Color(0xFFFF6B6B), fontSize: 12.5)),
                        ],
                        const SizedBox(height: 18),
                        Align(
                          alignment: Alignment.centerRight,
                          child: Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            alignment: WrapAlignment.end,
                            children: [
                              PillButton(
                                label: 'Cancel',
                                icon: Icons.close_rounded,
                                onTap: submitting ? () {} : () => Navigator.of(ctx).pop(false),
                              ),
                              // without a beacon the address comes first: the field takes the first focus
                              DpadStart(
                                start: beacon != null,
                                child: PillButton(
                                  label: submitting ? 'Joining…' : 'Join bubble',
                                  icon: Icons.login_rounded,
                                  primary: true,
                                  onTap: submitting ? () {} : submit,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      );
      if (joined == true && mounted) {
        setState(() => _feedback = 'Joined household bubble.');
      }
    } finally {
      hostCtrl.dispose();
    }
  }

  static String _formatSixSlots(String digits) {
    final buf = StringBuffer();
    for (var i = 0; i < 6; i++) {
      if (i == 3) buf.write(' ');
      buf.write(i < digits.length ? digits[i] : '•');
    }
    return buf.toString();
  }

  Future<void> _sendOffer(UnpairedLanDevice target) async {
    setState(() {
      _busy = true;
      _feedback = null;
    });
    try {
      final code = await _sync.sendPairOfferToDevice(target);
      if (mounted) {
        setState(() => _feedback = 'Sent invite to ${target.deviceName} — press Join on that screen (Code $code).');
      }
    } catch (e) {
      if (mounted) setState(() => _feedback = plainError(e, "Couldn't invite ${target.deviceName}. Check it is on and on the same network, then try again."));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _joinWithToken() async {
    final parsed = LanPairingToken.parse(_tokenCtrl.text);
    if (parsed == null) {
      setState(() => _feedback = 'Invalid pairing link. Paste a bijou://bubble?... invite.');
      return;
    }
    setState(() {
      _busy = true;
      _feedback = null;
    });
    try {
      await _sync.joinBubble(parsed);
      _tokenCtrl.clear();
      if (mounted) setState(() => _feedback = 'Joined bubble ${parsed.bubbleId}.');
    } catch (e) {
      if (mounted) setState(() => _feedback = plainError(e, "Couldn't join the bubble. Check the link is a whole bijou://bubble invite and both devices are on the same network."));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addManualPeer() async {
    try {
      await _sync.addManualPeer(_manualCtrl.text);
      _manualCtrl.clear();
      if (mounted) setState(() => _feedback = 'Saved manual peer endpoint.');
    } catch (e) {
      if (mounted) setState(() => _feedback = plainError(e, "Couldn't save that address. Enter it as host:port, for example 192.168.1.40:47832."));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        _sync.config,
        _sync.identity,
        _sync.peers,
        _sync.nearbyBubbles,
        _sync.nearbyUnpairedDevices,
        _sync.pendingPairOffer,
        _sync.status,
        _sync.lastSyncMs,
      ]),
      builder: (context, _) {
        final cfg = _sync.config.value;
        final id = _sync.identity.value;
        final peers = _sync.peers.value;
        final nearbyBubbles = _sync.nearbyBubbles.value;
        final unpaired = _sync.nearbyUnpairedDevices.value;
        final offer = _sync.pendingPairOffer.value;
        final now = DateTime.now().millisecondsSinceEpoch;
        final listenPort = _sync.httpPort > 0 ? _sync.httpPort : cfg.preferredPort;
        final localEndpoint = _localIp != null ? '$_localIp:$listenPort' : 'Port $listenPort';

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PanelSection(
              title: 'LAN Bubble Sync',
              subtitle:
                  'Keeps what you watch, your lists and your settings the same on every Bijou at home, with no server. A device away from home works as usual and catches up when it is back.',
              children: [
                PanelRow(
                  title: 'Sync over the home network',
                  subtitle: _sync.status.value,
                  trailing: PanelSwitch(value: cfg.enabled, onChanged: (v) => unawaited(_sync.setEnabled(v))),
                ),
                PanelRow(
                  title: 'Find devices on the Wi-Fi',
                  subtitle:
                      'Looks for bubbles and TVs nearby (UDP port ${LanBubbleNode.defaultDiscoveryPort}). Off, QR codes and addresses still work.',
                  trailing: PanelSwitch(value: cfg.autoDiscovery, onChanged: (v) => unawaited(_sync.setAutoDiscovery(v))),
                ),
                PanelRow(
                  title: 'This device',
                  subtitle: '${id.deviceName} · ${id.platform} · $localEndpoint',
                  below: Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 240,
                        child: TextField(
                          controller: _nameCtrl,
                          decoration: _lanField('Device name'),
                        ),
                      ),
                      PanelButton(
                        label: 'Save name',
                        icon: Icons.check_rounded,
                        onTap: () => unawaited(_sync.setDeviceName(_nameCtrl.text)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (offer != null && !offer.isExpired(now))
              PanelSection(
                title: 'An invite to a bubble',
                subtitle: 'Join it with one press, no typing.',
                children: [
                  PanelRow(
                    title: '${offer.senderDeviceName} (${offer.senderPlatform})',
                    subtitle: 'Bubble ${offer.token.bubbleId} · Match code ${offer.confirmCode}',
                    below: Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        PanelButton(
                          label: 'Join bubble',
                          icon: Icons.check_rounded,
                          primary: true,
                          onTap: () => unawaited(_sync.acceptPendingPairOffer()),
                        ),
                        PanelButton(
                          label: 'Decline',
                          icon: Icons.close_rounded,
                          onTap: _sync.declinePendingPairOffer,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            PanelSection(
              title: cfg.paired ? 'Your bubble (${cfg.bubbleId})' : 'Join or start a bubble',
              subtitle: cfg.paired
                  ? 'Add a TV, phone or computer with one press, a 6-digit code or a QR code.'
                  : 'Accept an invite from a phone or computer already in one, scan its QR code, or enter its 6-digit code.',
              children: [
                if (!cfg.paired) ...[
                  PanelRow(
                    title: 'Pair with another device',
                    subtitle: cfg.enabled
                        ? (_canScanQr
                            ? 'Others on the Wi-Fi see this device as "${id.deviceName}". Send it an invite from a phone or computer, or scan a QR code.'
                            : 'Others on the Wi-Fi see this device as "${id.deviceName}". Use Phone QR, a 6-digit code, or accept an invite.')
                        : 'Turn on Sync over the home network above to find bubbles nearby or accept an invite.',
                    below: Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        if (_canScanQr)
                          PanelButton(
                            label: 'Scan QR',
                            icon: Icons.qr_code_scanner_rounded,
                            primary: true,
                            onTap: _busy ? null : _openQrScanner,
                          ),
                        PanelButton(
                          label: 'Phone QR',
                          icon: Icons.qr_code_2_rounded,
                          primary: !_canScanQr,
                          onTap: _busy ? null : _openWebQrPairDialog,
                        ),
                        PanelButton(
                          label: '6-Digit Code',
                          icon: Icons.pin_outlined,
                          onTap: _busy ? null : () => unawaited(_promptPinForPeer()),
                        ),
                        PanelButton(
                          label: 'Create Bubble',
                          icon: Icons.add_link_rounded,
                          onTap: _busy ? null : _createBubble,
                        ),
                      ],
                    ),
                  ),
                  if (nearbyBubbles.isNotEmpty)
                    for (final b in nearbyBubbles)
                      PanelRow(
                        title: 'Nearby: ${b.deviceName} (${b.platform})',
                        subtitle: 'Bubble ${b.bubbleId} · ${b.endpoint}${b.inviteOpen ? ' · 6-digit code ready' : ''}',
                        below: PanelButton(
                          label: 'Enter its code',
                          icon: Icons.dialpad_rounded,
                          primary: b.inviteOpen,
                          onTap: _busy ? null : () => unawaited(_promptPinForPeer(beacon: b)),
                        ),
                      ),
                ] else ...[
                  PanelRow(
                    title: 'Add a TV, phone or computer',
                    subtitle: 'Show a 6-digit code and QR code for it, or invite a TV nearby (below).',
                    below: Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        PanelButton(
                          label: 'Code & QR',
                          icon: Icons.qr_code_2_rounded,
                          primary: true,
                          onTap: _openPinShareDialog,
                        ),
                        if (_canScanQr)
                          PanelButton(
                            label: 'Scan QR',
                            icon: Icons.qr_code_scanner_rounded,
                            onTap: _busy ? null : _openQrScanner,
                          ),
                        if (!tvLook)
                          PanelButton(
                            label: 'Copy invite link',
                            icon: Icons.copy_rounded,
                            onTap: _copyInvite,
                          ),
                        PanelButton(
                          label: 'Sync now',
                          icon: Icons.sync_rounded,
                          onTap: () => unawaited(_sync.syncAllPeers()),
                        ),
                        PanelButton(
                          label: 'Leave the bubble',
                          icon: Icons.link_off_rounded,
                          onTap: () => unawaited(_sync.leaveBubble()),
                        ),
                      ],
                    ),
                  ),
                  for (final dev in unpaired)
                    PanelRow(
                      title: '${dev.deviceName} (${dev.platform}), not in the bubble',
                      subtitle: '${dev.endpoint} · Ready for an invite',
                      below: PanelButton(
                        label: 'Send an invite',
                        icon: Icons.send_to_mobile_rounded,
                        primary: true,
                        onTap: _busy ? null : () => unawaited(_sendOffer(dev)),
                      ),
                    ),
                ],
                // A TV has no clipboard to paste a link from, and typing one is no way in: it
                // joins by Phone QR, a 6-digit code or an invite (above).
                if (!tvLook)
                  PanelRow(
                    title: _showManualLink ? 'An invite link' : 'Have a bijou://bubble link?',
                    subtitle: _showManualLink
                        ? 'Only needed where finding devices and QR codes cannot work.'
                        : 'Paste one here to join that bubble.',
                    below: Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        PanelButton(
                          label: _showManualLink ? 'Hide' : 'Paste a link',
                          icon: _showManualLink ? Icons.expand_less_rounded : Icons.link_rounded,
                          onTap: () => setState(() => _showManualLink = !_showManualLink),
                        ),
                        if (_showManualLink) ...[
                          SizedBox(
                            width: 240,
                            child: TextField(
                              controller: _tokenCtrl,
                              autocorrect: false,
                              decoration: _lanField('bijou://bubble?… invite link'),
                            ),
                          ),
                          PanelButton(
                            label: 'Join bubble',
                            icon: Icons.login_rounded,
                            onTap: _busy ? null : _joinWithToken,
                          ),
                        ],
                      ],
                    ),
                  ),
                if (_feedback != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Text(_feedback!, style: TextStyle(color: VyseColors.textSoft, fontSize: 12.5)),
                  ),
              ],
            ),
            PanelSection(
              title: 'What this device syncs',
              subtitle: 'Downloads, saved data and device and profile names always stay here. Turning one off keeps what this device already has.',
              children: [
                for (final cat in LanSyncCategories.all)
                  PanelRow(
                    title: cat.title,
                    subtitle: cat.subtitle,
                    trailing: PanelSwitch(
                      value: !cfg.disabledCategories.contains(cat.id),
                      onChanged: (on) => unawaited(_sync.setCategoryEnabled(cat.id, on)),
                    ),
                  ),
              ],
            ),
            PanelSection(
              title: 'Devices in the bubble (${peers.length})',
              subtitle: 'Add one by its address if your TV or router stops devices finding each other.',
              children: [
                if (peers.isEmpty)
                  const PanelRow(
                    title: 'None found yet',
                    subtitle: 'Open Bijou on another device in the bubble on the same Wi-Fi, or add its address below.',
                  )
                else
                  for (final p in peers)
                    PanelRow(
                      title: '${p.deviceName} (${p.platform})',
                      subtitle: '${p.endpoint} · ${p.isOnline(now) ? 'Here now' : 'Away'}',
                      below: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          PanelButton(
                            label: 'Sync',
                            icon: Icons.sync_rounded,
                            onTap: () => unawaited(_sync.syncWithPeer(p)),
                          ),
                          if (p.manual)
                            PanelButton(
                              label: 'Remove',
                              icon: Icons.close_rounded,
                              onTap: () => unawaited(_sync.removeManualPeer(p.endpoint)),
                            ),
                        ],
                      ),
                    ),
                PanelRow(
                  title: 'Add a device by its address',
                  below: Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 240,
                        child: TextField(
                          controller: _manualCtrl,
                          keyboardType: TextInputType.url,
                          autocorrect: false,
                          decoration: _lanField('host:port (192.168.1.50:47832)'),
                        ),
                      ),
                      PanelButton(
                        label: 'Add and sync',
                        icon: Icons.add_rounded,
                        onTap: _addManualPeer,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _PadDigitButton extends StatelessWidget {
  const _PadDigitButton({required this.label, required this.onTap, this.semantics});
  final String label;
  final VoidCallback onTap;

  /// For a key whose label is a symbol.
  final String? semantics;

  @override
  Widget build(BuildContext context) {
    final key = _key(context);
    return semantics == null ? key : Semantics(label: semantics, button: true, excludeSemantics: true, child: key);
  }

  Widget _key(BuildContext context) => Pressable(
    onTap: onTap,
    focusRadius: 10,
    builder: (_, hovered, focused) => Container(
      width: 68,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: hovered || focused ? VyseColors.ink.withValues(alpha: .2) : VyseColors.bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: focused ? VyseColors.accent : VyseColors.stroke),
      ),
      child: Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
    ),
  );
}

InputDecoration _lanField(String label) => InputDecoration(
  labelText: label,
  isDense: true,
  filled: true,
  fillColor: VyseColors.ink.withValues(alpha: .05),
  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
);

