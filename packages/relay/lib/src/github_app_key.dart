/// A GitHub App's private key, and the token it signs for each call the App
/// makes as itself.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/api.dart' show PrivateKeyParameter;
import 'package:pointycastle/asn1.dart';
import 'package:pointycastle/asymmetric/api.dart' show RSAPrivateKey;
import 'package:pointycastle/digests/sha256.dart';
import 'package:pointycastle/signers/rsa_signer.dart';

import 'github_rest_hook_deliveries.dart'
    show BearerToken, ProvesWhoCallsGitHub;

/// A GitHub App's id and private key. It proves the App itself is calling,
/// which GitHub asks for on the paths under `/app`; it is no installation's
/// token, so by itself it reads no repository.
final class GitHubAppKey implements ProvesWhoCallsGitHub {
  GitHubAppKey._(this._appId, this._key);

  /// The App numbered [appId], with the key in [pem] as GitHub hands it out:
  /// PKCS#1, `BEGIN RSA PRIVATE KEY`. Null for anything else, a key whose
  /// parts don't belong together included.
  static GitHubAppKey? parse({required int appId, required String pem}) {
    if (appId < 1) return null;
    final base64Text = _pem.firstMatch(pem.trim())?[1];
    if (base64Text == null) return null;
    try {
      final der = base64.decode(base64Text.replaceAll(RegExp(r'\s'), ''));
      final integers = switch (ASN1Parser(der).nextObject()) {
        ASN1Sequence(:final elements?) => [
          for (final e in elements)
            if (e case ASN1Integer(:final integer?)) integer,
        ],
        _ => const <BigInt>[],
      };
      // RFC 8017 A.1.2: version, n, e, d, p, q, then three CRT values.
      if (integers.length != 9 || integers[0] != BigInt.zero) return null;
      final [_, n, e, d, p, q, ...] = integers;
      // RSAPrivateKey checks that p and q make n. This checks that d undoes
      // e, or a damaged d would sign tokens GitHub refuses.
      for (final prime in [p, q]) {
        if (e * d % (prime - BigInt.one) != BigInt.one) return null;
      }
      return GitHubAppKey._(appId, RSAPrivateKey(n, d, p, q));
    } on Object {
      // The decoder throws Errors as well as Exceptions on a damaged key.
      return null;
    }
  }

  static final _pem = RegExp(
    r'^-----BEGIN RSA PRIVATE KEY-----\s([A-Za-z0-9+/=\s]+)'
    r'-----END RSA PRIVATE KEY-----$',
  );

  final int _appId;
  final RSAPrivateKey _key;

  /// Set back from the clock, as GitHub advises, so a clock running ahead of
  /// GitHub's doesn't make a token from the future.
  static const _issuedBefore = Duration(minutes: 1);

  /// GitHub refuses a token that expires over ten minutes ahead; a call
  /// needs one for seconds.
  static const _expiresAfter = Duration(minutes: 5);

  /// A JWT signed with RS256, naming the App and good for a few minutes.
  @override
  BearerToken bearerTokenAt(DateTime now) {
    final signed = [
      {'alg': 'RS256', 'typ': 'JWT'},
      {
        'iat': _seconds(now.subtract(_issuedBefore)),
        'exp': _seconds(now.add(_expiresAfter)),
        'iss': '$_appId',
      },
    ].map((part) => _base64Url(utf8.encode(jsonEncode(part)))).join('.');
    final signer = RSASigner(SHA256Digest(), _sha256Oid)
      ..init(true, PrivateKeyParameter<RSAPrivateKey>(_key));
    final signature = signer.generateSignature(utf8.encode(signed));
    return BearerToken.of('$signed.${_base64Url(signature.bytes)}');
  }

  /// SHA-256's object identifier in DER, as [RSASigner] takes it.
  static const _sha256Oid = '0609608648016503040201';

  static int _seconds(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

  static String _base64Url(Uint8List bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');

  @override
  String toString() => 'GitHubAppKey(App $_appId, …)';
}
