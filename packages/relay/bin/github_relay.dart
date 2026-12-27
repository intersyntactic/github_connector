/// Runs the GitHub relay: checks each delivery's HMAC, projects what it
/// says, translates the projection, records each translated event in the
/// logbook, keeps the projection for 30 days outside it, and only then
/// answers GitHub.
///
/// Run behind a TLS proxy, which must time out header reads (dart:io doesn't)
/// and must log neither headers nor bodies: GitHub signs no time, so a body
/// captured before it reached the relay is accepted once whenever it is sent.
///
///   GITHUB_WEBHOOK_SECRET=...      the secret set on the GitHub webhook
///   LOGBOOK_SOCKET=/run/...        the logbook writer's socket; its sender
///                                  table must let this user send
///                                  `github-event`
///   GITHUB_AGENT_USER_ID=123       the account the agent posts as, whose
///                                  own messages are never admitted
///   GITHUB_AGENT_APP_SLUG=name     the App people mention the agent by
///   GITHUB_MACHINE_USER_IDS=1,2    user accounts that are machines, comma
///                                  separated; set and empty for none
///   RAW_DELIVERIES_ROOT=/var/...   an existing folder, mode 0700 or tighter,
///                                  for this relay alone and outside the
///                                  logbook and its backups: each delivery's
///                                  projection is kept there; a day's
///                                  folder is deleted at the first delivery
///                                  or start 30 days after it, and anything
///                                  else in the folder is deleted at start
///   PORT=8080                      optional
///   HOST=127.0.0.1                 optional; loopback, for a proxy on this
///                                  machine.
///
/// GitHub: payload URL `https://<host>/webhook/github`, content type
/// application/json, any events: every authentic delivery is recorded, as
/// only the fields the translator reads, or as a stub when it says nothing
/// the translator reads. GitHub doesn't redeliver a failed delivery;
/// `bin/github_redelivery_sweep.dart` does.
library;

import 'dart:io';

import 'package:is_github_relay/is_github_relay.dart';
import 'package:is_relay/is_relay.dart';

Future<void> main() async {
  final env = Platform.environment;
  void abort(String why) {
    stderr.writeln('abort: $why');
    exit(78);
  }

  final secret = GitHubWebhookSecret.parse(env['GITHUB_WEBHOOK_SECRET'] ?? '');
  if (secret == null) return abort('GITHUB_WEBHOOK_SECRET is not set');
  final logbook = LogbookSocket.parse(env['LOGBOOK_SOCKET'] ?? '');
  if (logbook == null) return abort('LOGBOOK_SOCKET is not an absolute path');
  final agent = _userId(env['GITHUB_AGENT_USER_ID'] ?? '');
  if (agent == null) return abort('GITHUB_AGENT_USER_ID is not a user id');
  final agentSlug = GitHubAppSlug.parse(env['GITHUB_AGENT_APP_SLUG'] ?? '');
  if (agentSlug == null) {
    return abort('GITHUB_AGENT_APP_SLUG is not an App slug');
  }
  final rawMachines = env['GITHUB_MACHINE_USER_IDS'];
  if (rawMachines == null) return abort('GITHUB_MACHINE_USER_IDS is not set');
  final machines = rawMachines.isEmpty
      ? <GitHubUserId>{}
      : rawMachines.split(',').map(_userId).toSet();
  if (machines.contains(null)) {
    return abort('GITHUB_MACHINE_USER_IDS is not a list of user ids');
  }
  final rawRoot = env['RAW_DELIVERIES_ROOT'] ?? '';
  if (!rawRoot.startsWith('/')) {
    return abort('RAW_DELIVERIES_ROOT is not an absolute path');
  }
  final rawDeliveries = RawDeliveriesInDayFolders.open(Directory(rawRoot));
  if (rawDeliveries == null) {
    return abort('RAW_DELIVERIES_ROOT is not a folder of mode 0700 or tighter');
  }
  final rawPort = env['PORT'] ?? '';
  final port = rawPort.isEmpty ? 8080 : int.tryParse(rawPort);
  if (port == null || port < 1 || port > 65535) {
    return abort('PORT "$rawPort" is not a port number');
  }
  final rawHost = env['HOST'] ?? '';
  final address = InternetAddress.tryParse(
    rawHost.isEmpty ? '127.0.0.1' : rawHost,
  );
  if (address == null) return abort('HOST "$rawHost" is not an IP address');

  final relay = RelayServer.projecting(
    check: GitHubDeliveryCheck(secret: secret),
    translator: GitHubEventTranslator(
      agent: agent,
      agentSlug: agentSlug,
      machineAccounts: machines.nonNulls.toSet(),
    ),
    logbook: logbook,
    rawDeliveries: rawDeliveries,
    path: githubRelayPath,
    budget: githubRelayBudget,
    maxBodyBytes: githubMaxBodyBytes,
    // With the 2 MB cap, at most 16 MB held at once, unauthenticated senders
    // included. A delivery refused for room fails, and the sweep redelivers
    // it.
    maxInFlight: 8,
    // Every event of a busy repository, with room for a sweep's catch-up.
    rate: WriteRateBound(perMinute: 300, burst: 60),
  );
  final server = await HttpServer.bind(address, port);
  stdout.writeln('github relay on ${address.address}:${server.port}');
  if (!address.isLoopback) {
    // Plain HTTP: signed bodies cross the wire in clear unless a TLS proxy
    // is the only thing that can reach this port.
    stderr.writeln(
      'warning: serving plain HTTP on ${address.address}, not loopback',
    );
  }
  await relay.serve(server);
}

/// [s], spaces around it aside, as a user id; null unless it is a positive
/// decimal integer.
GitHubUserId? _userId(String s) {
  final digits = s.trim();
  if (!RegExp(r'^[0-9]+$').hasMatch(digits)) return null;
  return switch (int.tryParse(digits)) {
    final id? => GitHubUserId.parse(id),
    null => null,
  };
}
