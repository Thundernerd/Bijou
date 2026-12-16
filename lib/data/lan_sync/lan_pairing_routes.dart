part of 'lan_bubble_sync.dart';

extension _LanPairingRoutes on LanBubbleNode {
  Future<void> _handlePairClaim(HttpRequest req, List<int> bodyBytes) async {
    final cfg = config.value;
    if (!cfg.enabled || !cfg.paired) {
      await sendLanJson(req.response, HttpStatus.conflict, {'error': 'This device is not in a household bubble'});
      return;
    }
    final session = activePairPin.value;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (session == null || session.isExpired(now)) {
      activePairPin.value = null;
      await sendLanJson(req.response, HttpStatus.forbidden, {
        'error': 'No active 6-digit pairing code on this device. Open "Show 6-Digit TV Code" first.',
      });
      return;
    }
    Object? raw;
    try {
      raw = json.decode(utf8.decode(bodyBytes));
    } catch (_) {}
    if (raw is! Map) {
      await sendLanJson(req.response, HttpStatus.badRequest, {'error': 'Invalid pairing payload'});
      return;
    }
    final pin = '${raw['pin'] ?? ''}'.replaceAll(RegExp(r'\s+'), '');
    if (!LanSyncCrypto.constantTimeEquals(pin, session.pin)) {
      final remaining = session.remainingAttempts - 1;
      if (remaining <= 0) {
        activePairPin.value = null;
        _broadcastBeacon();
        await sendLanJson(req.response, HttpStatus.tooManyRequests, {
          'error': 'Too many wrong attempts. Generate a new 6-digit code.',
        });
      } else {
        activePairPin.value = session.copyWith(remainingAttempts: remaining);
        await sendLanJson(req.response, HttpStatus.forbidden, {
          'error': 'Wrong 6-digit code ($remaining attempts remaining)',
        });
      }
      return;
    }

    await sendLanJson(req.response, HttpStatus.ok, {
      'ok': true,
      'bubbleId': cfg.bubbleId,
      'deviceName': identity.value.deviceName,
      'token': session.token.encode(),
      'peers': _gossipPeersPayload(),
    });
    final claimHost = req.connectionInfo?.remoteAddress.address ?? '';
    final claimPort = (raw['httpPort'] as num?)?.toInt() ?? 0;
    if (claimHost.isNotEmpty && claimPort > 0 && claimPort <= 65535) {
      final ep = '$claimHost:$claimPort';
      _rememberManualEndpoint(ep);
      unawaited(Future<void>.delayed(const Duration(milliseconds: 500), () => _probeManualEndpoint(ep)));
    }
  }

  Future<void> _handlePairOffer(HttpRequest req, List<int> bodyBytes) async {
    final cfg = config.value;
    if (!cfg.enabled) {
      await sendLanJson(req.response, HttpStatus.serviceUnavailable, {'error': 'LAN Bubble Sync is disabled'});
      return;
    }
    if (cfg.paired) {
      await sendLanJson(req.response, HttpStatus.conflict, {'error': 'This device already belongs to a bubble'});
      return;
    }
    Object? raw;
    try {
      raw = json.decode(utf8.decode(bodyBytes));
    } catch (_) {}
    if (raw is! Map) {
      await sendLanJson(req.response, HttpStatus.badRequest, {'error': 'Invalid offer payload'});
      return;
    }
    final senderId = '${raw['senderDeviceId'] ?? ''}'.trim();
    final senderName = '${raw['senderDeviceName'] ?? 'Bijou Device'}'.trim();
    final senderPlatform = '${raw['senderPlatform'] ?? 'unknown'}'.trim();
    final confirmCode = '${raw['confirmCode'] ?? ''}'.trim();
    final token = LanPairingToken.parse('${raw['token'] ?? ''}');
    if (senderId.isEmpty || confirmCode.isEmpty || token == null) {
      await sendLanJson(req.response, HttpStatus.badRequest, {'error': 'Invalid bubble invite parameters'});
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final current = pendingPairOffer.value;
    if (current != null && !current.isExpired(now) && current.senderDeviceId != senderId) {
      await sendLanJson(req.response, HttpStatus.conflict, {'error': 'Another pairing prompt is already open on TV'});
      return;
    }
    final senderHost = req.connectionInfo?.remoteAddress.address ?? '';
    pendingPairOffer.value = PendingBubbleOffer(
      senderDeviceId: senderId,
      senderDeviceName: senderName.isEmpty ? 'Bijou Device' : senderName,
      senderPlatform: senderPlatform,
      senderHost: senderHost,
      confirmCode: confirmCode,
      token: token,
      expiresAtMs: now + const Duration(minutes: 3).inMilliseconds,
    );
    await sendLanJson(req.response, HttpStatus.ok, {'ok': true, 'confirmCode': confirmCode});
  }

  Future<void> _handleWebPair(HttpRequest req) async {
    final cfg = config.value;
    final now = DateTime.now().millisecondsSinceEpoch;
    final session = activeWebPair.value;
    if (!cfg.enabled || session == null || session.isExpired(now)) {
      if (session != null && session.isExpired(now)) activeWebPair.value = null;
      await sendLanHtml(
        req.response,
        HttpStatus.notFound,
        lanPairPageHtml(
          deviceName: identity.value.deviceName,
          code: '',
          error: 'No active QR pairing session on this TV. Re-open "Pair via Phone Camera (QR)" on the TV.',
        ),
      );
      return;
    }
    if (req.method == 'GET') {
      final qCode = (req.uri.queryParameters['c'] ?? '').trim();
      await sendLanHtml(
        req.response,
        HttpStatus.ok,
        lanPairPageHtml(deviceName: identity.value.deviceName, code: qCode),
      );
      return;
    }
    if (req.method == 'POST') {
      final bytes = await readLanBodyBytes(req);
      final rawText = utf8.decode(bytes);
      String code = '';
      String tokenText = '';
      final ct = req.headers.contentType?.mimeType ?? '';
      if (ct == 'application/json') {
        try {
          final j = json.decode(rawText);
          if (j is Map) {
            code = '${j['code'] ?? j['c'] ?? ''}'.trim();
            tokenText = '${j['token'] ?? ''}'.trim();
          }
        } catch (_) {}
      } else {
        final form = Uri.splitQueryString(rawText);
        code = (form['c'] ?? form['code'] ?? '').trim();
        tokenText = (form['token'] ?? '').trim();
      }
      final cleanCode = code.replaceAll(RegExp(r'\s+'), '');
      if (!LanSyncCrypto.constantTimeEquals(cleanCode, session.code)) {
        final remaining = session.remainingAttempts - 1;
        activeWebPair.value = remaining <= 0 ? null : session.copyWith(remainingAttempts: remaining);
        await sendLanHtml(
          req.response,
          HttpStatus.forbidden,
          lanPairPageHtml(
            deviceName: identity.value.deviceName,
            code: '',
            error: remaining <= 0
                ? 'Too many incorrect codes. Re-open QR pairing on the TV.'
                : 'Wrong 6-digit TV code ($remaining tries left).',
          ),
        );
        return;
      }
      final parsed = LanPairingToken.parse(tokenText);
      if (parsed == null) {
        await sendLanHtml(
          req.response,
          HttpStatus.badRequest,
          lanPairPageHtml(
            deviceName: identity.value.deviceName,
            code: cleanCode,
            error: 'Paste the full bijou://bubble?... invite link copied from Bijou.',
          ),
        );
        return;
      }
      activeWebPair.value = null;
      await sendLanHtml(
        req.response,
        HttpStatus.ok,
        lanPairPageHtml(deviceName: identity.value.deviceName, code: '', success: true),
      );
      unawaited(joinBubble(parsed));
      return;
    }
    await sendLanJson(req.response, HttpStatus.methodNotAllowed, {'error': 'Method not allowed'});
  }

  Future<void> _handleWebJoin(HttpRequest req) async {
    final cfg = config.value;
    final now = DateTime.now().millisecondsSinceEpoch;
    final session = activePairPin.value;
    if (!cfg.enabled || !cfg.paired || session == null || session.isExpired(now)) {
      if (session != null && session.isExpired(now)) activePairPin.value = null;
      await sendLanHtml(
        req.response,
        HttpStatus.notFound,
        lanJoinPageHtml(
          deviceName: identity.value.deviceName,
          bubbleId: cfg.bubbleId,
          pin: '',
          inviteUri: '',
          error: 'No active QR invite is open on ${identity.value.deviceName}. Re-open "Code & QR" in Bijou.',
        ),
      );
      return;
    }
    final qCode = (req.uri.queryParameters['c'] ?? '').replaceAll(RegExp(r'\s+'), '');
    if (!LanSyncCrypto.constantTimeEquals(qCode, session.pin)) {
      await sendLanHtml(
        req.response,
        HttpStatus.forbidden,
        lanJoinPageHtml(
          deviceName: identity.value.deviceName,
          bubbleId: cfg.bubbleId,
          pin: '',
          inviteUri: '',
          error: 'Invalid or expired invite code. Scan the QR code shown inside Bijou again.',
        ),
      );
      return;
    }
    await sendLanHtml(
      req.response,
      HttpStatus.ok,
      lanJoinPageHtml(
        deviceName: identity.value.deviceName,
        bubbleId: cfg.bubbleId,
        pin: session.formattedPin,
        inviteUri: session.token.encode(),
        endpoint: '${session.token.host ?? ''}:${session.token.port ?? LanBubbleNode.defaultHttpPort}',
      ),
    );
  }
}
