import 'dart:convert';

String lanJoinPageHtml({
  required String deviceName,
  required String bubbleId,
  required String pin,
  required String inviteUri,
  String endpoint = '',
  String? error,
}) {
  const esc = HtmlEscape(HtmlEscapeMode.attribute);
  final safeName = esc.convert(deviceName);
  final safeBubble = esc.convert(bubbleId);
  final safePin = esc.convert(pin);
  final safeUri = esc.convert(inviteUri);
  final safeEp = esc.convert(endpoint);
  if (error != null) {
    return '<!doctype html><html><head><meta charset="utf-8">'
        '<meta name="viewport" content="width=device-width,initial-scale=1">'
        '<title>Join $safeName · Bijou</title></head>'
        '<body style="margin:0;background:#0b0b0e;color:#f4f4f6;font-family:system-ui,-apple-system,sans-serif;padding:24px">'
        '<div style="max-width:440px;margin:24px auto;background:#15161c;border:1px solid #262833;border-radius:16px;padding:22px">'
        '<h1 style="margin:0 0 10px;font-size:20px">Bijou Bubble Invite</h1>'
        '<p style="color:#ff6b6b;font-weight:600;margin:0">${esc.convert(error)}</p>'
        '</div></body></html>';
  }
  return '<!doctype html><html><head><meta charset="utf-8">'
      '<meta name="viewport" content="width=device-width,initial-scale=1">'
      '<title>Join $safeName · Bijou</title></head>'
      '<body style="margin:0;background:#0b0b0e;color:#f4f4f6;font-family:system-ui,-apple-system,sans-serif;padding:24px">'
      '<div style="max-width:440px;margin:24px auto;background:#15161c;border:1px solid #262833;border-radius:16px;padding:22px">'
      '<h1 style="margin:0 0 8px;font-size:20px">Join $safeName\'s Bubble</h1>'
      '<p style="margin:0 0 16px;color:#9ea3b0;font-size:14px">Tap below to open Bijou on this phone and join Household Bubble <b>$safeBubble</b> automatically.</p>'
      '<a href="$safeUri" style="display:block;text-align:center;text-decoration:none;width:100%;box-sizing:border-box;padding:14px 16px;border-radius:999px;background:#e50914;color:#fff;font-size:16px;font-weight:700;margin-bottom:12px">Open in Bijou &amp; Join</a>'
      '<button type="button" onclick="copyInvite()" style="width:100%;padding:12px 16px;border-radius:999px;border:1px solid #333746;background:#1e2029;color:#f4f4f6;font-size:14px;font-weight:600;cursor:pointer">Copy Invite Link</button>'
      '<p id="copied" style="display:none;color:#4ade80;font-size:13px;margin:8px 0 0">Copied! Open Bijou → Profile → LAN Bubble → Paste Link if needed.</p>'
      '<div style="margin-top:16px;padding-top:14px;border-top:1px solid #262833;font-size:12.5px;color:#9ea3b0">'
      '<div>6-Digit Code: <b style="color:#fff;letter-spacing:2px">$safePin</b></div>'
      '<div style="margin-top:4px">Host: <code style="color:#d4d7e0">$safeEp</code></div>'
      '</div>'
      '<textarea id="tok" readonly rows="2" style="width:100%;box-sizing:border-box;margin-top:10px;padding:8px;border-radius:8px;border:1px solid #262833;background:#0e0f14;color:#9ea3b0;font-size:11px">$safeUri</textarea>'
      '</div>'
      '<script>function copyInvite(){var t=document.getElementById("tok");t.select();if(navigator.clipboard){navigator.clipboard.writeText(t.value).catch(function(){});}document.execCommand("copy");document.getElementById("copied").style.display="block";}</script>'
      '</body></html>';
}

String lanPairPageHtml({
  required String deviceName,
  required String code,
  String? error,
  bool success = false,
}) {
  const esc = HtmlEscape();
  final safeName = esc.convert(deviceName);
  final safeCode = esc.convert(code);
  final safeErr = error == null ? '' : '<p style="color:#ff6b6b;font-weight:600">${esc.convert(error)}</p>';
  final body = success
      ? '<h2 style="color:#4ade80">TV Connected!</h2><p>Your TV has joined the household LAN bubble. You can close this tab.</p>'
      : '<form method="POST" action="/pair">'
          '<label style="display:block;font-size:13px;color:#aaa;margin-bottom:6px">TV 6-digit code</label>'
          '<input name="c" value="$safeCode" inputmode="numeric" required '
          'style="width:100%;box-sizing:border-box;padding:12px;border-radius:10px;border:1px solid #333;background:#111;color:#fff;font-size:18px;letter-spacing:3px;margin-bottom:14px" />'
          '<label style="display:block;font-size:13px;color:#aaa;margin-bottom:6px">Paste Bijou invite link (copied on this phone)</label>'
          '<textarea name="token" rows="3" placeholder="bijou://bubble?id=..." required '
          'style="width:100%;box-sizing:border-box;padding:12px;border-radius:10px;border:1px solid #333;background:#111;color:#fff;font-size:14px;margin-bottom:16px"></textarea>'
          '<button type="submit" '
          'style="width:100%;padding:14px;border:none;border-radius:999px;background:#e50914;color:#fff;font-size:16px;font-weight:700">Pair $safeName</button>'
          '</form>';
  return '<!doctype html><html><head><meta charset="utf-8">'
      '<meta name="viewport" content="width=device-width,initial-scale=1">'
      '<title>Pair $safeName · Bijou</title></head>'
      '<body style="margin:0;background:#0b0b0e;color:#f4f4f6;font-family:system-ui,-apple-system,sans-serif;padding:24px">'
      '<div style="max-width:440px;margin:24px auto;background:#15161c;border:1px solid #262833;border-radius:16px;padding:22px">'
      '<h1 style="margin:0 0 8px;font-size:20px">Add $safeName to Bubble</h1>'
      '<p style="margin:0 0 18px;color:#9ea3b0;font-size:14px">Copy your bubble invite inside Bijou on this phone, paste it below, and tap Pair — no typing on your TV remote.</p>'
      '$safeErr$body</div></body></html>';
}
