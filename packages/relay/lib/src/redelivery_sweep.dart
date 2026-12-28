/// GitHub never redelivers a failed webhook by itself, so this does: it
/// lists each hook's recent deliveries and asks GitHub to redeliver every
/// one whose attempts all failed, backing off as its failures mount.
///
/// The translator keys an event by GitHub's own id for what happened, so a
/// redelivery is decided once even if its bytes differ, and redelivering
/// twice is harmless. That is why this keeps no record of its own: what
/// GitHub lists is the whole state.
///
/// It holds a GitHub token or an App's key, so it runs in its own process;
/// the relay never holds either.
library;

import 'dart:async';
import 'dart:io';

import 'package:checked_json/checked_json.dart';

/// A webhook whose deliveries are swept: a repository's, an organisation's
/// or a GitHub App's own.
sealed class GitHubHook {
  const GitHubHook();

  /// `owner/repo:id` for a repository's hook, `org:id` for an
  /// organisation's; null for anything else.
  static GitHubHook? parse(String s) {
    final m = _form.firstMatch(s.trim());
    if (m == null) return null;
    final id = int.tryParse(m[3]!);
    if (id == null || id < 1) return null;
    return switch (m[2]) {
      final repo? => RepositoryHook._(m[1]!, repo, id),
      null => OrganisationHook._(m[1]!, id),
    };
  }

  static final _form = RegExp(
    r'^([A-Za-z0-9][A-Za-z0-9_.-]*)(?:/([A-Za-z0-9_.-]+))?:([0-9]{1,19})$',
  );

  /// Where its deliveries are listed, under the REST API's root.
  String get deliveriesPath;
}

final class RepositoryHook extends GitHubHook {
  const RepositoryHook._(this.owner, this.repo, this.id);
  final String owner;
  final String repo;
  final int id;

  @override
  String get deliveriesPath => '/repos/$owner/$repo/hooks/$id/deliveries';

  @override
  String toString() => '$owner/$repo:$id';
}

final class OrganisationHook extends GitHubHook {
  const OrganisationHook._(this.org, this.id);
  final String org;
  final int id;

  @override
  String get deliveriesPath => '/orgs/$org/hooks/$id/deliveries';

  @override
  String toString() => '$org:$id';
}

/// The one webhook a GitHub App has, whichever App's key signs the calls:
/// GitHub answers these paths only to a [GitHubAppKey].
final class AppHook extends GitHubHook {
  const AppHook();

  @override
  String get deliveriesPath => '/app/hook/deliveries';

  @override
  String toString() => "the App's hook";
}

/// One attempt at a delivery, as GitHub lists it. Attempts at one delivery
/// share a [guid]; each has its own [id].
final class HookDeliveryAttempt {
  const HookDeliveryAttempt({
    required this.id,
    required this.guid,
    required this.deliveredAt,
    required this.status,
  });

  /// One entry of `GET …/hooks/{id}/deliveries`, decoded with `id` as its
  /// digits: GitHub's ids are past 2^53, which only a 64-bit int holds, and
  /// this runs only on the VM. `int.parse` refuses one past 2^63 - 1.
  factory HookDeliveryAttempt.fromJson(JsonObject json) => HookDeliveryAttempt(
    id: int.parse(json.string('id')),
    guid: json.string('guid'),
    deliveredAt: DateTime.parse(json.string('delivered_at')),
    status: json.integer('status_code'),
  );

  final int id;
  final String guid;
  final DateTime deliveredAt;

  /// The HTTP status the relay answered, or 0 when it gave none.
  final int status;

  /// Whether the relay recorded it: a 2xx means recorded, and nothing else
  /// does.
  bool get delivered => status >= 200 && status < 300;
}

/// Lists a hook's delivery attempts, and asks GitHub to redeliver one.
abstract interface class ListsAndRedeliversHookDeliveries {
  /// The hook's attempts delivered at or after [since], newest first.
  Future<List<HookDeliveryAttempt>> attemptsSince(
    GitHubHook hook,
    DateTime since,
  );

  /// Asks GitHub to deliver attempt [attemptId]'s payload again.
  Future<void> redeliver(GitHubHook hook, int attemptId);
}

/// How long after a failed delivery's latest attempt it is due again: [first]
/// after one failed attempt, doubling with each one after, never more than
/// [most].
///
/// Every failure waits by the same rule, whatever its status. The status
/// can't say whether the delivery or the relay is at fault: a 401 is a
/// wrong secret, which a fix clears, unless GitHub signs a redelivery with
/// the secret it had when it first sent it, when nothing does. Backing off
/// costs a delivery that never clears a few dozen tries over GitHub's three
/// days, and one that clears waits at most [most] after the fix.
final class RedeliveryBackoff {
  const RedeliveryBackoff({
    this.first = const Duration(minutes: 5),
    this.most = const Duration(hours: 2),
  });

  final Duration first;
  final Duration most;

  /// The wait after [failedAttempts] failed attempts, at least one.
  Duration after(int failedAttempts) {
    var wait = first;
    for (var i = 1; i < failedAttempts && wait < most; i++) {
      wait *= 2;
    }
    return wait < most ? wait : most;
  }
}

/// For each delivery among [attempts] that none delivered, its latest
/// attempt, once that is old enough at [now] by [backoff].
///
/// Redelivering is safe however often: it only resends what GitHub itself
/// sent, and the translator keys it by GitHub's id, not by its bytes.
///
/// Fewest attempts first, then oldest by its first attempt. A pass asks for
/// only so many, so a new failure goes ahead of one that has failed many
/// times and may never clear; among equals, the oldest is nearest the end
/// of the time GitHub will still redeliver it.
List<HookDeliveryAttempt> attemptsToRedeliver(
  Iterable<HookDeliveryAttempt> attempts, {
  required DateTime now,
  RedeliveryBackoff backoff = const RedeliveryBackoff(),
}) {
  final byGuid = <String, List<HookDeliveryAttempt>>{};
  for (final a in attempts) {
    (byGuid[a.guid] ??= []).add(a);
  }
  final dueNow =
      [
        for (final tries in byGuid.values)
          if (!tries.any((t) => t.delivered))
            if (_latest(tries) case final last
                when now.difference(last.deliveredAt) >=
                    backoff.after(tries.length))
              (tries: tries.length, first: _first(tries), last: last),
      ]..sort(
        (a, b) => switch (a.tries.compareTo(b.tries)) {
          0 => a.first.compareTo(b.first),
          final c => c,
        },
      );
  return [for (final d in dueNow) d.last];
}

DateTime _first(List<HookDeliveryAttempt> tries) =>
    tries.map((t) => t.deliveredAt).reduce((a, b) => a.isBefore(b) ? a : b);

HookDeliveryAttempt _latest(List<HookDeliveryAttempt> tries) => tries.reduce(
  (a, b) => switch (a.deliveredAt.compareTo(b.deliveredAt)) {
    < 0 => b,
    > 0 => a,
    _ => a.id >= b.id ? a : b,
  },
);

/// One pass over [hooks]: list each one's recent attempts and redeliver the
/// failed deliveries.
final class RedeliverySweep {
  RedeliverySweep({
    required this.github,
    required this.hooks,
    this.window = const Duration(hours: 71),
    this.maxPerSweep = 30,
    this.backoff = const RedeliveryBackoff(),
    this._now = DateTime.now,
    this.log = _stderr,
  });

  final ListsAndRedeliversHookDeliveries github;
  final List<GitHubHook> hooks;

  /// How far back attempts are read. GitHub redelivers only what it
  /// delivered in the last 3 days, so this stays inside that.
  final Duration window;

  /// The most redeliveries GitHub accepts in one pass, across every hook.
  /// After an outage the relay's write-rate bound would refuse a flood of
  /// them; the rest wait for the next pass. One GitHub refuses doesn't
  /// count, so a delivery it will no longer redeliver can't hold the
  /// others back.
  final int maxPerSweep;

  /// How long a failed delivery waits before it is due again: see
  /// [attemptsToRedeliver].
  final RedeliveryBackoff backoff;

  /// One line per hook and per redelivery: ids and statuses, never content.
  final void Function(String line) log;

  final DateTime Function() _now;

  static void _stderr(String line) => stderr.writeln(line);

  /// Runs one pass. A hook whose listing fails is skipped, and a
  /// redelivery GitHub refuses is logged: the next pass tries both again.
  Future<({int redelivered, int failed})> sweep() async {
    final now = _now().toUtc();
    final since = now.subtract(window);
    var redelivered = 0;
    var failed = 0;
    for (final hook in hooks) {
      final List<HookDeliveryAttempt> attempts;
      try {
        attempts = await github.attemptsSince(hook, since);
      } on Exception catch (e) {
        log('sweep $hook: listing failed: $e');
        continue;
      }
      final due = attemptsToRedeliver(attempts, now: now, backoff: backoff);
      log(
        'sweep $hook: ${attempts.length} attempt(s), ${due.length} to redeliver',
      );
      for (final a in due) {
        if (redelivered >= maxPerSweep) {
          log('sweep: $maxPerSweep asked for this pass; the rest wait');
          return (redelivered: redelivered, failed: failed);
        }
        try {
          await github.redeliver(hook, a.id);
          redelivered++;
          log(
            'sweep $hook: redelivered ${a.guid} (attempt ${a.id}, was ${a.status})',
          );
        } on Exception catch (e) {
          failed++;
          log('sweep $hook: redelivering ${a.guid} failed: $e');
        }
      }
    }
    return (redelivered: redelivered, failed: failed);
  }
}
