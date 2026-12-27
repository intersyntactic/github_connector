import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:checked_json/checked_json.dart';
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show ConversationKind;
import 'package:is_github_relay/is_github_relay.dart';
import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart' show Kind;
import 'package:is_relay/is_relay.dart';
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart'
    show EntryRead, MessageSaid, RelayedEvent, RelayedTranslation;
import 'package:test/test.dart';

import 'support/fake_logbook.dart';

final secret = GitHubWebhookSecret.parse('correct horse battery staple')!;
final check = GitHubDeliveryCheck(secret: secret);

Uint8List body(Map<String, Object?> payload) =>
    utf8.encode(jsonEncode(payload));

final issueOpened = body({
  'action': 'opened',
  'issue': {
    'id': 3000000007,
    'number': 7,
    'title': 'a task',
    'body': 'details',
    'node_id': 'I_kwDOAAAAAA',
    'html_url': 'https://github.com/enspyrco/intersyntactic/issues/7',
    'user': {
      'id': 1144884,
      'login': 'someone',
      'type': 'User',
      'avatar_url': 'https://x',
    },
  },
  'repository': {
    'full_name': 'enspyrco/intersyntactic',
    'url': 'https://api.github.com/repos/enspyrco/intersyntactic',
    'visibility': 'private',
    'description': 'never recorded',
  },
  'sender': {'id': 1144884, 'email': 'someone@example.com'},
});

/// The translated event the relay recorded in [entry], failing the test
/// unless it reads as one.
RelayedTranslation recorded(Uint8List entry, Kind kind) =>
    switch (RelayedTranslation.read(ObjectId.of(entry), kind, entry)) {
      EntryRead(:final value) => value,
      final other => fail('not read: $other'),
    };

/// The relay's raw store, which says when it has kept its first delivery:
/// the relay keeps bytes beside its answer, not before it.
final class RawStoreWatched implements KeepsRawDeliveries {
  RawStoreWatched(this._store);

  final RawDeliveriesInDayFolders _store;

  void close() => _store.close();

  /// Completes once a delivery's bytes are kept.
  final kept = Completer<void>();

  @override
  Future<void> keep(RelayedEvent event) async {
    await _store.keep(event);
    if (!kept.isCompleted) kept.complete();
  }
}

/// Each file the raw store under [root] keeps, by its name, the sha256 of
/// its bytes.
Map<String, Uint8List> keptUnder(Directory root) => {
  for (final file in root.listSync(recursive: true).whereType<File>())
    file.uri.pathSegments.last: file.readAsBytesSync(),
};

final translator = GitHubEventTranslator(
  agent: GitHubUserId.parse(260000001)!,
  agentSlug: GitHubAppSlug.parse('intersyntactic-agent')!,
  machineAccounts: {GitHubUserId.parse(252947439)!},
);

String signatureOf(List<int> b) => 'sha256=${secret.sign(b)}';

HeaderCheck<GitHubOfferedSignature> headers(Map<String, String> h) =>
    check.checkHeaders(DeliveryHeaders(h), DateTime.utc(2026, 11, 24));

ProjectedVerdict verdict(Uint8List b, {String? signature}) =>
    switch (headers({'X-Hub-Signature-256': signature ?? signatureOf(b)})) {
      HeadersVouch(:final vouched) => check.checkBody(vouched, b),
      HeadersRefused(:final reason) => fail('headers refused: $reason'),
    };

Matcher refusedHeaders = isA<HeadersRefused<Object>>().having(
  (r) => r.status,
  'status',
  RefusalStatus.unauthorized,
);

void main() {
  group('the secret', () {
    test('an empty one is no secret', () {
      expect(GitHubWebhookSecret.parse(''), isNull);
    });

    test('signs as GitHub documents it', () {
      // GitHub's worked example, from "Validating webhook deliveries".
      final s = GitHubWebhookSecret.parse("It's a Secret to Everybody")!;
      expect(
        s.sign(utf8.encode('Hello, World!')),
        '757107ea0eb2509fc211221cce984b8a37570b6d7586c22c46f4379c8b043e17',
      );
    });

    test('never prints itself', () {
      expect('$secret', isNot(contains('horse')));
    });
  });

  group('the header check', () {
    test('refuses a delivery with no signature', () {
      expect(headers({'X-GitHub-Event': 'issues'}), refusedHeaders);
    });

    test('refuses the old sha1 signature', () {
      expect(headers({'X-Hub-Signature': 'sha1=${'0' * 40}'}), refusedHeaders);
    });

    test('refuses a sha256= that is not a digest', () {
      expect(headers({'X-Hub-Signature-256': 'sha256=nothex'}), refusedHeaders);
      expect(
        headers({'X-Hub-Signature-256': 'sha256=${'a' * 63}'}),
        refusedHeaders,
      );
    });

    test('vouches for a well-formed signature, without the body', () {
      expect(
        headers({'x-hub-signature-256': 'sha256=${'A' * 64}'}),
        isA<HeadersVouch<GitHubOfferedSignature>>(),
      );
    });
  });

  group('the body check', () {
    test('records a body whose HMAC holds', () {
      expect(verdict(issueOpened), isA<RecordProjection>());
    });

    test('records only what the translator reads, never the body', () {
      final projection = (verdict(issueOpened) as RecordProjection).projection;
      expect(projection, {
        'github_said': 3,
        'event': 'issues.opened',
        'id': 3000000007,
        'repository': 'enspyrco/intersyntactic',
        'repository_url':
            'https://api.github.com/repos/enspyrco/intersyntactic',
        'number': 7,
        'author': 1144884,
        'author_type': 'User',
        'title': 'a task',
        'body': 'details',
        'kind': ConversationKind.privateChannel.wire,
      });
      final recorded = jsonEncode(projection);
      expect(recorded, isNot(contains('example.com')));
      expect(recorded, isNot(contains('never recorded')));
    });

    test('records a lone surrogate in a signed body as U+FFFD', () {
      final signed = utf8.encode(
        utf8.decode(issueOpened).replaceFirst('"details"', r'"a\ud800b"'),
      );
      expect(utf8.decode(signed), contains(r'\ud800'));
      final projection = (verdict(signed) as RecordProjection).projection;
      expect(projection.string('body'), 'a\u{FFFD}b');
    });

    test('takes the digest in upper case', () {
      final upper = 'sha256=${secret.sign(issueOpened).toUpperCase()}';
      expect(verdict(issueOpened, signature: upper), isA<RecordProjection>());
    });

    test('refuses a body that is not the one signed', () {
      final other = body({'action': 'closed'});
      expect(
        verdict(other, signature: signatureOf(issueOpened)),
        isA<Refuse>().having(
          (r) => r.status,
          'status',
          RefusalStatus.unauthorized,
        ),
      );
    });

    test('records a body that is not JSON as unreadable, not refused', () {
      expect(
        (verdict(utf8.encode('payload=%7B%7D')) as RecordProjection).projection,
        GitHubSaid.deliveryUnreadable,
      );
    });

    test('answers with no body: GitHub reads only the status', () {
      expect((verdict(issueOpened) as RecordProjection).response, isNull);
    });
  });

  group('the relay, end to end', () {
    late HttpServer server;
    late FakeLogbook logbook;
    late Directory rawRoot;
    late RawStoreWatched rawStore;
    late List<String> logged;
    late Uri url;

    setUp(() async {
      logbook = await FakeLogbook.start();
      // createTemp makes the folder 0700, as the store requires.
      rawRoot = await Directory.systemTemp.createTemp('raw');
      rawStore = switch (RawDeliveriesInDayFolders.open(rawRoot)) {
        Opened(:final store) => RawStoreWatched(store),
        RootRefused(:final reason) => fail(reason.why),
      };
      logged = [];
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      url = Uri.parse('http://127.0.0.1:${server.port}/webhook/github');
      RelayServer.projecting(
        check: check,
        translator: translator,
        logbook: logbook.socket,
        rawDeliveries: rawStore,
        path: githubRelayPath,
        budget: githubRelayBudget,
        maxBodyBytes: githubMaxBodyBytes,
        rate: WriteRateBound(perMinute: 60, burst: 10),
        log: logged.add,
      ).serve(server).ignore();
    });

    tearDown(() async {
      await server.close(force: true);
      await logbook.stop();
      rawStore.close();
      await rawRoot.delete(recursive: true);
    });

    Future<int> post(List<int> b, Map<String, String> h) async {
      final client = HttpClient();
      try {
        final req = await client.postUrl(url);
        h.forEach(req.headers.set);
        req.add(b);
        final res = await req.close();
        await res.drain<void>();
        return res.statusCode;
      } on SocketException {
        // A refusal unread drops the connection; read it off the log.
        return int.parse(logged.last.split(' ')[2]);
      } finally {
        client.close(force: true);
      }
    }

    test(
      'records the translated event as github-event, then answers 200',
      () async {
        final status = await post(issueOpened, {
          'X-Hub-Signature-256': signatureOf(issueOpened),
          'X-GitHub-Event': 'issues',
          'Content-Type': 'application/json',
        });
        expect(status, 200);
        final (kind, entry) = FakeLogbook.parse(logbook.requests.single);
        expect(kind.name, 'github-event');
        expect(
          recorded(entry, kind).event,
          isA<MessageSaid>().having(
            (m) => m.addressInExternalSystem.value,
            'address',
            'github:enspyrco/intersyntactic#7',
          ),
        );
      },
    );

    test('keeps the projection, never the body, under the hash its entry '
        'names', () async {
      await post(issueOpened, {
        'X-Hub-Signature-256': signatureOf(issueOpened),
      });
      final (kind, entry) = FakeLogbook.parse(logbook.requests.single);
      final hash = recorded(entry, kind).relayedEventBytesSha256.hex;
      await rawStore.kept.future;
      final kept = keptUnder(rawRoot);
      expect(kept.keys, [hash]);
      expect(
        JsonObject.decode(utf8.decode(kept[hash]!)),
        (verdict(issueOpened) as RecordProjection).projection,
      );
      expect(utf8.decode(kept[hash]!), isNot(contains('someone@example.com')));
    });

    test('records no entry for any other event, answers 200, and keeps its '
        'stub: there is no wake filter', () async {
      final push = body({
        'ref': 'refs/heads/main',
        'commits': [
          {
            'author': {'email': 'someone@example.com'},
          },
        ],
      });
      final status = await post(push, {
        'X-Hub-Signature-256': signatureOf(push),
        'X-GitHub-Event': 'push',
      });
      expect(status, 200);
      expect(logbook.requests, isEmpty);
      await rawStore.kept.future;
      expect(
        keptUnder(rawRoot).values.map((b) => JsonObject.decode(utf8.decode(b))),
        [GitHubSaid.nothingSaid],
      );
    });

    test('records nothing of an unsigned header', () async {
      await post(issueOpened, {
        'X-Hub-Signature-256': signatureOf(issueOpened),
        'X-GitHub-Event': 'relabelled-by-a-replayer',
        'X-GitHub-Delivery': 'not-a-guid',
      });
      await rawStore.kept.future;
      for (final recorded in [
        utf8.decode(logbook.requests.single),
        ...keptUnder(rawRoot).values.map(utf8.decode),
      ]) {
        expect(recorded, isNot(contains('relabelled')));
        expect(recorded, isNot(contains('not-a-guid')));
      }
    });

    test('refuses a forged body with 401 and records nothing', () async {
      final status = await post(body({'action': 'closed'}), {
        'X-Hub-Signature-256': signatureOf(issueOpened),
      });
      expect(status, 401);
      expect(logbook.requests, isEmpty);
    });

    test('refuses an unsigned delivery with 401 and records nothing', () async {
      final status = await post(issueOpened, {'X-GitHub-Event': 'ping'});
      expect(status, 401);
      expect(logbook.requests, isEmpty);
    });

    test('refuses a body past the 2 MB cap with 413 whatever signature '
        'it names, and one naming none with 401 before reading it', () async {
      final large = Uint8List(githubMaxBodyBytes + 1);
      final signed = await post(large, {
        'X-Hub-Signature-256': signatureOf(large),
      });
      final forged = await post(large, {
        'X-Hub-Signature-256': 'sha256=${'a' * 64}',
      });
      final unsigned = await post(large, {});
      expect(githubMaxBodyBytes, 2 * 1024 * 1024);
      expect((signed, forged, unsigned), (413, 413, 401));
      expect(logbook.requests, isEmpty);
    });

    test('answers 503 when the logbook refuses', () async {
      logbook.answer = FakeAnswer.refusedKind;
      final status = await post(issueOpened, {
        'X-Hub-Signature-256': signatureOf(issueOpened),
      });
      expect(status, 503);
    });
  });
}
