// The public key in update_signature.dart must be the half of the key that signs Bijou's update
// list (the UPDATE_SIGNING_KEY secret, kept in ~/.bijou/update-signing-key.pem). The fixture
// below was signed with it once; if the key in the app is ever swapped, sign the fixture again:
//
//   printf '%s\n' '{"version":"0.0.0","notes":"Bijou update-key fixture"}' > f.json
//   openssl dgst -sha256 -sign ~/.bijou/update-signing-key.pem f.json | base64

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/updates/update_signature.dart';

void main() {
  final message = Uint8List.fromList(utf8.encode('{"version":"0.0.0","notes":"Bijou update-key fixture"}\n'));
  final signature = base64.decode('MEUCIGeWeBd11kb1vPkuxcZab+ITg0FAKbF+bNd0+3JVKjhhAiEAxh3PtdJDUYoiMsJ7gvsGrezoZmZuOK5KSq349SYVpyA=');

  test('the release key signed the fixture', () {
    expect(updateSignatureIsValid(message, signature), isTrue);
  });

  test('a changed message is refused', () {
    final changed = Uint8List.fromList(message)..[2] ^= 1;
    expect(updateSignatureIsValid(changed, signature), isFalse);
  });

  test('upstream VyseTV\'s key is no longer trusted', () {
    const upstream =
        '040e137dd4731029da56b8963caab9dcf29ff2f40b4a96702f20c1c8fa4656515359f133bca28dcc3887df9f8258240857dd543499f999c5548ad4653bd12cfd88';
    expect(updatePublicKey, isNot(upstream));
    expect(updateSignatureIsValid(message, signature, publicKey: upstream), isFalse);
  });
}
