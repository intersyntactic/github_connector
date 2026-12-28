import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:checked_json/checked_json.dart';
import 'package:is_github_relay/is_github_relay.dart';
import 'package:pointycastle/api.dart';
import 'package:pointycastle/asn1.dart';
import 'package:pointycastle/asymmetric/api.dart';
import 'package:pointycastle/digests/sha256.dart';
import 'package:pointycastle/key_generators/api.dart';
import 'package:pointycastle/key_generators/rsa_key_generator.dart';
import 'package:pointycastle/random/fortuna_random.dart';
import 'package:pointycastle/signers/rsa_signer.dart';
import 'package:test/test.dart';

/// A key made for this run, so none is kept in the repository.
AsymmetricKeyPair<RSAPublicKey, RSAPrivateKey> newKeyPair() {
  final random = FortunaRandom()
    ..seed(KeyParameter(Uint8List.fromList(List.generate(32, (i) => i))));
  final generator = RSAKeyGenerator()
    ..init(
      ParametersWithRandom(
        RSAKeyGeneratorParameters(BigInt.from(65537), 2048, 64),
        random,
      ),
    );
  return generator.generateKeyPair();
}

/// [key] as GitHub hands one out, PKCS#1 in PEM, with [privateExponent] in
/// place of its own when given.
String pemOf(RSAPrivateKey key, {BigInt? privateExponent}) {
  final (p, q) = (key.p!, key.q!);
  final d = privateExponent ?? key.privateExponent!;
  final sequence = ASN1Sequence();
  for (final integer in [
    BigInt.zero,
    key.modulus!,
    BigInt.from(65537),
    d,
    p,
    q,
    d % (p - BigInt.one),
    d % (q - BigInt.one),
    q.modInverse(p),
  ]) {
    sequence.add(ASN1Integer(integer));
  }
  final text = base64.encode(sequence.encode());
  final lines = [
    for (var i = 0; i < text.length; i += 64)
      text.substring(i, i + 64 > text.length ? text.length : i + 64),
  ];
  return '-----BEGIN RSA PRIVATE KEY-----\n${lines.join('\n')}\n'
      '-----END RSA PRIVATE KEY-----\n';
}

Uint8List decoded(String part) => base64Url.decode(base64Url.normalize(part));

JsonObject jsonOf(String part) => JsonObject.decode(utf8.decode(decoded(part)));

/// The token [caller] sends GitHub with a call made at [now].
Future<String> tokenSentAt(DateTime now, ProvesWhoCallsGitHub caller) async {
  final api = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final github = GitHubRestHookDeliveries(
    caller: caller,
    api: Uri.parse('http://127.0.0.1:${api.port}'),
    now: () => now,
  );
  try {
    final sent = api.first.then((req) async {
      req.response.statusCode = 202;
      await req.response.close();
      return req.headers.value(HttpHeaders.authorizationHeader)!;
    });
    await github.redeliver(const AppHook(), 1);
    return (await sent).replaceFirst('Bearer ', '');
  } finally {
    github.close();
    await api.close(force: true);
  }
}

void main() {
  final pair = newKeyPair();
  final pem = pemOf(pair.privateKey);
  final key = GitHubAppKey.parse(appId: 4242, pem: pem)!;
  final now = DateTime.utc(2026, 12, 28, 1);

  test("a token names the App and is signed with the App's key", () async {
    final token = await tokenSentAt(now, key);
    final [header, claims, signature] = token.split('.');
    expect(jsonOf(header).string('alg'), 'RS256');
    expect(jsonOf(claims).string('iss'), '4242');
    final verifier = RSASigner(SHA256Digest(), '0609608648016503040201')
      ..init(false, PublicKeyParameter<RSAPublicKey>(pair.publicKey));
    bool verifies(String signed) => verifier.verifySignature(
      utf8.encode(signed),
      RSASignature(decoded(signature)),
    );
    expect(verifies('$header.$claims'), isTrue);
    expect(verifies('$header.${claims}A'), isFalse);
  });

  test('a token starts a minute back and lasts under ten minutes', () async {
    final claims = jsonOf((await tokenSentAt(now, key)).split('.')[1]);
    final seconds = now.millisecondsSinceEpoch ~/ 1000;
    expect(claims.integer('iat'), seconds - 60);
    expect(claims.integer('exp'), seconds + 300);
  });

  test('a key is never printed, nor a token', () {
    expect('$key', 'GitHubAppKey(App 4242, …)');
    expect('${key.bearerTokenAt(now)}', 'BearerToken(…)');
    final token = GitHubToken.parse('ghp_abc')!;
    expect('${token.bearerTokenAt(now)}', 'BearerToken(…)');
  });

  test('nothing but a whole PKCS#1 key and a real App id is a key', () {
    final cut = pem.replaceRange(200, 600, '');
    for (final bad in [
      '',
      'not a key',
      cut,
      pem.replaceAll('RSA PRIVATE', 'PRIVATE'),
      pem.replaceAll('RSA PRIVATE', 'RSA PUBLIC'),
      '$pem$pem',
      pemOf(
        pair.privateKey,
        privateExponent: pair.privateKey.privateExponent! + BigInt.two,
      ),
    ]) {
      expect(GitHubAppKey.parse(appId: 4242, pem: bad), isNull);
    }
    expect(GitHubAppKey.parse(appId: 0, pem: pem), isNull);
  });

  group("the App's own hook", () {
    late HttpServer api;
    late GitHubRestHookDeliveries github;
    late DateTime clock;
    final seen = <(String, String, String?)>[];

    setUp(() async {
      seen.clear();
      clock = now;
      api = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      api.listen((req) async {
        seen.add((
          req.method,
          req.uri.path,
          req.headers.value(HttpHeaders.authorizationHeader),
        ));
        if (req.method == 'POST') {
          req.response.statusCode = 202;
        } else {
          req.response.write('[]');
        }
        await req.response.close();
      });
      github = GitHubRestHookDeliveries(
        caller: key,
        api: Uri.parse('http://127.0.0.1:${api.port}'),
        now: () => clock,
      );
    });

    tearDown(() async {
      github.close();
      await api.close(force: true);
    });

    test('is listed and redelivered under /app, each call with a token of '
        'its own time', () async {
      await github.attemptsSince(const AppHook(), now);
      clock = now.add(const Duration(hours: 1));
      await github.redeliver(const AppHook(), 42);
      expect(seen, [
        (
          'GET',
          '/app/hook/deliveries',
          'Bearer ${await tokenSentAt(now, key)}',
        ),
        (
          'POST',
          '/app/hook/deliveries/42/attempts',
          'Bearer ${await tokenSentAt(clock, key)}',
        ),
      ]);
    });
  });
}
