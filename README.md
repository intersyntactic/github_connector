# is_github_relay

GitHub's part of an [is_relay](https://pub.dev/packages/is_relay) relay.
is_relay's `RelayServer.projecting` takes each webhook delivery, runs this
package's check against the raw bytes, records a projection of every
authentic one in the logbook as `github-event`, and answers 2xx only after
that write. Readers get
deliveries from the logbook; nothing is pushed to anyone. See is_relay's
[DESIGN.md](https://github.com/intersyntactic/relay/blob/main/DESIGN.md)
for why.

This package supplies:

- **`GitHubDeliveryCheck`**: the HMAC-SHA256 of the raw body under the
  webhook secret, compared in constant time with `X-Hub-Signature-256`. It
  reads no other header. `X-GitHub-Event` and `X-GitHub-Delivery` are not
  covered by the signature, so a replayer could relabel a signed body with
  them; a delivery is classified from its signed bytes alone.
- **`GitHubSaid`**: what the check records in place of the body, and all
  the translator reads. A new comment, issue or pull request is recorded as
  its event, GitHub id, repository, issue number, author id and account
  type, title (an
  issue's or pull request's, kept apart from the body so its Markdown
  can't hide a mention there), body and visibility. Anything else (a push,
  an edit, a label, a body that can't be read) is recorded as
  `{"github_said": 3}`, since a 2xx means recorded. On real deliveries
  that's about 6% of the bytes, and the payload's other fields, such as
  commit authors' email addresses, are never stored. The translator reads
  only a projection of the version it writes. A newer version is
  `TranslatorBehindRelay`: whatever steps the translator stops there rather
  than decide it, since every decision is final, and carries on once a
  translator that reads it is deployed. Anything else it can't read (an
  older version, a raw body, a projection whose fields don't have its
  version's shape) is `EventUnreadable`, decided once and never admitted.
  That includes an event or conversation kind it doesn't know at its own
  version: the relay writes only the cases this package does, so adding
  one is a new version. A relay and a translator from either side of a
  change in what is recorded don't share a logbook: a translator from
  before 0.21.0 takes a version-2 projection as nothing to admit, and
  0.21.0 and later take the raw body a 0.16.x relay records as unreadable,
  both for good. See [Deploying a new version](#deploying-a-new-version).
  Recording less is for good: an event the translator learns to read later
  (an edit, a review) can only be read from the release that projects it
  on, never replayed from older entries.
- **Who said it**: a message is said by a bot when GitHub types its author
  `Bot`, as it does every App's account, or when the author is a `User`
  account the translator's `machineAccounts` names, such as one a tool posts
  as with a token; by a person when it is any other `User` account; and
  not known for any other type. The docking station counts a person's
  message as one that lets agents go on answering each other, so every
  account an agent or a tool posts as must be either an App or on that
  list.
- **Mentions**: `@<slug>` or `@<slug>[bot]`, as a whole word, in a title
  read as plain text, or in a body outside what this rule hides: HTML
  comments, fenced code, lines whose first character, past spaces and list
  markers, is `>`, and code spans. Link text, inline HTML and indented
  code count. The rule is a
  contract, not a renderer: where GitHub would show something
  differently, the rule decides. Its work is linear in the body's length,
  so no comment can stall or crash the translator. A mention decides only
  whether a turn starts, and anyone who can comment can start one with a
  plain `@<slug>`, so the rule trades precision for cost, never access.
- **`RedeliverySweep`**: GitHub never redelivers a failed webhook by
  itself. The sweep lists each hook's last 71 hours of attempts and asks
  GitHub to redeliver each delivery that no attempt delivered, once its
  latest attempt is old enough: 5 minutes after the first failure,
  doubling with each one after, never more than 2 hours. Every status
  waits by the same rule, because the number can't say whose fault it
  is: a 401 means a wrong secret, which a fix clears, or a redelivery
  GitHub still signs with an old one, which nothing does. A pass asks for
  at most 30, fewest attempts first and then oldest, so a delivery that
  keeps failing can't hold up a new one. Redelivering is safe however often:
  the translator keys an event by GitHub's id for what happened
  (`issue_comment.created:<comment id>`), so a redelivery is decided once
  even if its bytes differ.

```dart
final relay = RelayServer.projecting(
  check: GitHubDeliveryCheck(secret: GitHubWebhookSecret.parse(secret)!),
  logbook: LogbookSocket.parse('/run/logbook/write.sock')!,
  path: githubRelayPath,
  budget: githubRelayBudget, // 8 s, inside GitHub's 10 s
  maxBodyBytes: githubMaxBodyBytes, // 2 MB: see "The relay's limits"
  maxInFlight: 8,
  rate: WriteRateBound(perMinute: 300, burst: 60),
);
await relay.serve(await HttpServer.bind(InternetAddress.loopbackIPv4, 8080));
```

## Running it

Two programs, each its own process. intersyntactic/infra deploys them as
systemd units from a tagged release (`intersyntactic-github-relay/`):

- `bin/github_relay.dart`, the relay. It needs `GITHUB_WEBHOOK_SECRET` and
  `LOGBOOK_SOCKET`, and the logbook's sender table must let its user write
  `github-event`. Put TLS in front, with a proxy that times out header reads
  and logs neither headers nor bodies: GitHub signs no time, so a body
  captured before it reached the relay is accepted once whenever it is sent.
- `bin/github_redelivery_sweep.dart`, the sweep. It needs `GITHUB_TOKEN`
  and `GITHUB_HOOKS`. It holds a GitHub token, so it never shares the
  relay's process.

Each file's doc comment lists its environment variables. Missing or invalid
configuration aborts with exit 78 rather than serve an endpoint that waves
everyone in. That includes an empty `GITHUB_WEBHOOK_SECRET`:
`GitHubWebhookSecret.parse` refuses it, since an empty key would sign
whatever a guesser chose.

### Deploying a new version

Nothing runs the translator yet. The docking station builds in only the
Teams and WhatsApp translators, and the GitHub module program that will
run this one (as a program of its own, beside a logbook that keeps
running) isn't written. Until it is, `github-event` entries are recorded
and decided by no one, and deploying is deploying the relay alone.

When the module program first starts, every entry before it is decided
as having come before the module started, and never translated, so the
raw bodies a 0.16.x relay recorded are never read.

A change to what the relay records (a new projection version) starts a
fresh logbook lifetime, and no translator keeps a reader for the old
version. Every decision is final, so the old lifetime must have none left
to make:

1. Stop the old relay. GitHub then marks each delivery failed, rather than
   the relay recording it.
2. Wait until every `github-event` entry in the old lifetime has been
   decided.
3. Start the new lifetime with the new translator and the new relay.
4. List the deliveries that failed between steps 1 and 3 and redeliver
   them by hand, rather than wait for the sweep.

A translator change that keeps the projection version deploys onto the
running logbook.

The relay's limits, and why:

- **Body cap: 2 MB.** A body is held whole until its request ends, and is
  read before its HMAC is checked, so the cap bounds what anyone, signed or
  not, can make the relay hold. Every delivery the translator reads fits:
  it carries at most two bodies GitHub limits to 65,536 characters each,
  under 1 MB even fully escaped. A larger one (a huge push, say) is
  refused with 413 and never recorded, which loses nothing, since it would
  have been a stub. GitHub's own limit is 25 MB.
- **Budget: 8 s** for a whole request, inside the 10 s after which GitHub
  marks a delivery failed.
- **8 requests in flight**, against is_relay's default of 64, so at most
  16 MB of bodies held at once. A delivery refused for room fails, and the
  sweep redelivers it.
- **300 writes a minute, bursts of 60.** Room for a busy repository's every
  event, plus a sweep catching up after an outage.

The webhook: payload URL `https://<host>/webhook/github`, content type
`application/json`, any events. Every authentic delivery is recorded, but
one the translator doesn't read is recorded as a 17-byte stub, so "send me
everything" costs a stub per event, not the payload.
