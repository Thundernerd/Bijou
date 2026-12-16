// Signed with a key kept off the account server, so a hijacked server can't push its own build.
// ECDSA P-256 / SHA-256, signature in DER (what `openssl dgst -sha256 -sign` writes).

import 'dart:typed_data';

import 'package:pointycastle/export.dart' as pc;

/// Uncompressed P-256 point, in hex.
const updatePublicKey =
    '04c85301c6ac627fbd343df95b4272ef602cd185d4a7e3db6d7a853a77d028df650600eba24b7541537a602b09f70ad10b7716b5b95221f0e9b3269442ef989206';

Uint8List _hex(String s) => Uint8List.fromList([for (var i = 0; i + 1 < s.length; i += 2) int.parse(s.substring(i, i + 2), radix: 16)]);

BigInt _int(List<int> bytes) => bytes.fold(BigInt.zero, (v, b) => (v << 8) | BigInt.from(b));

(BigInt, BigInt)? _der(Uint8List sig) {
  var i = 0;
  int? length() {
    if (i >= sig.length) return null;
    var n = sig[i++];
    if (n < 0x80) return n;
    final count = n & 0x7f;
    if (count == 0 || count > 2 || i + count > sig.length) return null;
    n = 0;
    for (var k = 0; k < count; k++) {
      n = (n << 8) | sig[i++];
    }
    return n;
  }

  BigInt? integer() {
    if (i >= sig.length || sig[i++] != 0x02) return null;
    final n = length();
    if (n == null || n == 0 || i + n > sig.length) return null;
    final v = _int(sig.sublist(i, i + n));
    i += n;
    return v;
  }

  if (sig.isEmpty || sig[i++] != 0x30) return null;
  final total = length();
  if (total == null || i + total != sig.length) return null;
  final r = integer(), s = integer();
  if (r == null || s == null || i != sig.length) return null;
  return (r, s);
}

bool updateSignatureIsValid(Uint8List message, Uint8List signature, {String publicKey = updatePublicKey}) {
  try {
    final rs = _der(signature);
    if (rs == null) return false;
    final params = pc.ECDomainParameters('prime256v1');
    final point = params.curve.decodePoint(_hex(publicKey));
    if (point == null) return false;
    final signer = pc.ECDSASigner(pc.SHA256Digest())..init(false, pc.PublicKeyParameter<pc.ECPublicKey>(pc.ECPublicKey(point, params)));
    return signer.verifySignature(message, pc.ECSignature(rs.$1, rs.$2));
  } catch (_) {
    return false;
  }
}

/// Anything after a "+" or "-" is ignored; a missing part counts as 0.
int compareVersions(String a, String b) {
  List<int> parts(String v) => [for (final p in v.trim().split(RegExp(r'[+\-]')).first.split('.')) int.tryParse(p.trim()) ?? 0];
  final x = parts(a), y = parts(b);
  for (var i = 0; i < x.length || i < y.length; i++) {
    final c = (i < x.length ? x[i] : 0).compareTo(i < y.length ? y[i] : 0);
    if (c != 0) return c;
  }
  return 0;
}
