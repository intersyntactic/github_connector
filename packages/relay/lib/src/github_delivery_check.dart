/// GitHub's check of a delivery, for an is_relay [RelayServer]: the
/// HMAC-SHA256 of the raw body under the webhook secret, compared in
/// constant time with `X-Hub-Signature-256`.
///
/// Every delivery whose HMAC holds is recorded, as a projection of what it
/// says. No unsigned header is read: `X-GitHub-Event` and
/// `X-GitHub-Delivery` sit outside the HMAC, so a replayer could relabel a
/// signed body with them. A delivery is classified from its signed bytes
/// alone.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart'
    show RelayedEventSource;
import 'package:is_relay/is_relay.dart';

import 'github_post_endpoint.dart' show githubPlatform;
import 'github_said.dart' show GitHubSaid;

/// The source GitHub deliveries are recorded as: kind `github-event`.
final githubEventSource = RelayedEventSource.of(githubPlatform);

/// The path the webhook's payload URL names.
final githubRelayPath = RelayPath.parse('/webhook/github')!;

/// A whole request's time. GitHub marks a delivery failed after 10 s
/// without an answer.
const githubRelayBudget = Duration(seconds: 8);

/// The largest body read. A body is held whole until its request ends, and
/// is read before its HMAC is checked, so this bounds what any sender can
/// pin. A delivery that says something holds at most two bodies GitHub caps
/// at 65,536 characters each, under 1 MB even fully escaped; anything
/// larger is an event recorded as a stub anyway, so refusing it loses
/// nothing read.
const githubMaxBodyBytes = 2 * 1024 * 1024;

/// The webhook's secret. Never empty: an empty one would sign anything a
/// guesser chose.
final class GitHubWebhookSecret {
  const GitHubWebhookSecret._(this._value);

  /// [s] as a secret, or null when it is empty.
  static GitHubWebhookSecret? parse(String s) =>
      s.isEmpty ? null : GitHubWebhookSecret._(s);

  final String _value;

  /// The hex HMAC-SHA256 GitHub sends after `sha256=`, over the raw [body].
  /// The raw bytes: re-encoding a parsed body changes them.
  String sign(List<int> body) =>
      Hmac(sha256, utf8.encode(_value)).convert(body).toString();

  @override
  String toString() => 'GitHubWebhookSecret(…)';
}

/// The signature the headers offered, still to be compared against the
/// body. Only [GitHubDeliveryCheck.checkHeaders] makes one.
final class GitHubOfferedSignature {
  const GitHubOfferedSignature._(this._hex);

  /// 64 lower-case hex digits.
  final String _hex;
}

/// Records a [GitHubSaid] projection of each authentic delivery, never its
/// body: only what the translator reads. A delivery that says nothing it
/// reads is recorded as [GitHubSaid.nothingSaid], and one it can't read as
/// [GitHubSaid.deliveryUnreadable], since a 2xx means recorded and GitHub
/// must not be asked to resend it.
final class GitHubDeliveryCheck
    implements ChecksAndProjectsDeliveries<GitHubOfferedSignature> {
  GitHubDeliveryCheck({required this.secret});

  final GitHubWebhookSecret secret;

  @override
  RelayedEventSource get source => githubEventSource;

  @override
  HeaderCheck<GitHubOfferedSignature> checkHeaders(
    DeliveryHeaders headers,
    DateTime now,
  ) {
    final presented = headers['x-hub-signature-256'];
    if (presented == null || !presented.startsWith('sha256=')) {
      return const HeadersRefused(
        RefusalStatus.unauthorized,
        'no sha256= x-hub-signature-256',
      );
    }
    final hex = presented.substring(7);
    if (!_digest.hasMatch(hex)) {
      return const HeadersRefused(
        RefusalStatus.unauthorized,
        'x-hub-signature-256 is not a sha256 digest',
      );
    }
    return HeadersVouch(GitHubOfferedSignature._(hex.toLowerCase()));
  }

  @override
  ProjectedVerdict checkBody(GitHubOfferedSignature vouched, Uint8List body) =>
      constantTimeEquals(secret.sign(body), vouched._hex)
      ? RecordProjection(GitHubSaid.projectionOf(body))
      : const Refuse(RefusalStatus.unauthorized, 'signature mismatch');

  static final _digest = RegExp(r'^[0-9a-fA-F]{64}$');
}
