# Changelog

## 0.28.0

- **Breaking:** r5, on is_conversation_vocabulary `^0.17.0`,
  is_relayed_event_vocabulary `^0.13.0` and is_node_vocabulary `^0.1.1`.
  On is_relay `^0.25.0`: a delivery is recorded as one `github-event`
  entry per translated event, translation format 5, with no delivery head
  and no time received. A delivery with no event in it, such as a push,
  records no entry and is answered 200.
- **Breaking:** the relay needs `RAW_DELIVERIES_ROOT`, read by is_relay's
  `RawDeliveriesInDayFolders.openFromEnvironment`: an existing folder of
  this user's, mode 0700, not a link, holding nothing but day folders. It
  won't start otherwise, and says why. Each delivery's projection, never
  its body, is kept there under the sha256 its entries name for 30 days,
  swept hourly.
- **Breaking:** a delivery that can't be read writes no entry and is
  answered 200, so it survives only in the raw store, under the sha256
  the relay logs with `UNREADABLE`.
- **Breaking:** a delivery whose `repository.url` isn't on
  `https://api.github.com` is nothing to admit (`githubApiOrigin`), since
  a post's pins name no host and would aim it at the same owner, repo and
  number there.
- **Breaking:** a said event's `postEndpoint` is a `PostEndpoint` on
  platform `github` pinning `owner`, `repo` and `issue_number`, the path
  parameters of GitHub's create-a-comment endpoint. The API's origin is no
  longer taken from the delivery: it is a literal in the post shape.
- `githubEventSource` is made from `githubPlatform`, so every address,
  actor and endpoint the relay vouches for names the one platform its
  entries are recorded under.
- New: `githubPlatform`, the pins and `githubPostEndpoint`, exported from
  `src/github_post_endpoint.dart`.

## 0.27.0

- **Breaking:** on is_relay `^0.23.0`, is_relayed_event_vocabulary
  `^0.12.0` and is_conversation_vocabulary `^0.14.0`, r4's move from
  sign-in to account. The relay writes delivery head format 3, which is the
  only format it reads. No code in this package changed.

## 0.26.0

- **Breaking:** the relay runs `GitHubEventTranslator` itself, on is_relay
  `^0.22.0`, is_relayed_event_vocabulary `^0.11.0` and
  is_conversation_vocabulary `^0.13.0`. Each delivery is one
  `github-event` entry holding the translation and the projection, so the
  docking station reads translations and never parses what GitHub sent.
- **Breaking:** `GitHubEventTranslator` implements the stateless
  `TranslatesRelayedEvents`: `Translations translate(RelayedEvent)`
  replaces `step`.
- **Breaking:** the agent's outgoing message is a post. A said event's
  endpoint is `postEndpoint`, a `PostsUnderWebAddress`, and a message that
  doesn't mention the agent is `WhetherForTheAgent.notForTheAgent`.
- **Breaking:** a projection of any version but this build's own is
  `Unreadable`. `ProjectionOfNewerVersion` is gone, since the relay
  translates only projections it has just made.
- **Breaking:** no longer depends on is_docking_station_api.
  `MessageSaid` and the rest come from is_relayed_event_vocabulary.
- **Breaking:** `bin/github_relay.dart` needs `GITHUB_AGENT_USER_ID`,
  `GITHUB_AGENT_APP_SLUG` and `GITHUB_MACHINE_USER_IDS`, each refused with
  its own message when it doesn't parse.
- **Breaking:** on checked_json `^0.7.6`, is_node_vocabulary `^0.1.0` (in
  place of is_shapes) and is_web_address_vocabulary `^0.4.2`. A
  `UserSaid`'s text is a `ReceivedText`.
- An authentic delivery that can't be read (form-encoded, a key named
  twice, a whole number from 2^53 to 1e21, over a million values) or a new
  comment, issue or pull request with a field out of shape is recorded as
  `{"github_said": 3, "unreadable": true}` and translated as `Unreadable`,
  answered 2xx, not taken for an event that says nothing.
- A lone surrogate or noncharacter in a delivery's strings is read as
  U+FFFD, raw or escaped, rather than making the delivery unreadable.
- The repo is now `github_connector`, a pub workspace: this package is
  `packages/relay/`, with the lock at the repo root.
- Locks is_relay 0.22.0, is_logbook_client 0.16.0 and
  is_logbook_vocabulary 0.11.0.

## 0.25.0

- **Breaking:** now requires is_docking_station_api `^0.30.0`,
  is_conversation_vocabulary `^0.11.0`, is_relay `^0.21.0` and
  is_relayed_event_vocabulary `^0.7.0`, so it resolves only beside
  packages on the same ranges. Nothing this package exports or writes
  changes: it reads no decoder that conversation 0.11 changed, and every
  address it makes has the `github` source, one of the five
  `AddressInExternalSystem.parse` still accepts.

## 0.24.0

- **Breaking:** now requires is_docking_station_api `^0.28.0`, whose
  `MessageSaid` says whether a person or a bot said it.
- **Breaking:** the relay records projection version 3, which keeps the
  author's account type (`author_type`: `User`, `Bot` or `other`) beside
  its id. A translator reads only version 3, so a relay and a translator
  from either side of this release don't share a logbook: drain, then
  start a fresh logbook lifetime.
- **Breaking:** `GitHubEventTranslator` takes `machineAccounts`, the user
  accounts that are machines. A message is said by a bot when its author
  is an App's account (`Bot`) or one of those; by a person when it is any
  other user account; not known for any other type. GitHub types a
  machine user such as one a tool posts as with a token `User`, so only
  the list can say it is a bot.

## 0.23.0

- **Breaking:** now requires is_docking_station_api `^0.27.0`. It drops
  names this package never used; `StepTaken` and `TranslatesRelayedEvents`
  are unchanged.
- **Breaking:** the redelivery sweep no longer decides by status.
  Every failed delivery is due again once its latest attempt is old
  enough: 5 minutes after one failure, doubling with each one after, never
  more than 2 hours (`RedeliveryBackoff`). It used to retry a 401, 404 or
  5xx on every pass, oldest first, so 30 deliveries that kept failing with
  401 filled every pass and held newer failures back for up to 71 hours.
  A pass now takes the fewest attempts first, then the oldest.
- `AttemptOutcome` is gone; `HookDeliveryAttempt.delivered` says whether
  the relay recorded it. `RedeliverySweep` and `attemptsToRedeliver` take
  a `backoff` in place of `refusedAttempts` and `refusedSpacing`.

## 0.22.0

- **Breaking:** now requires is_docking_station_api `^0.26.0`,
  is_conversation_vocabulary `^0.9.0` and, for tests, is_content_id
  `^0.2.1`. The relay is unchanged; the translator is for a docking
  station or module program built on is_docking_station_api 0.26.0.
- `GitHubEventTranslator.step` returns a `StepTaken` and never throws. A
  projection of a newer version is `TranslatorBehindRelay`, so the docking
  station waits for a translator that reads it. An older version, a raw
  body, bytes that aren't JSON, and a projection whose fields don't have
  its version's shape are `EventUnreadable`, where they were nothing to
  admit or a throw. Whatever steps a translator steps every event again
  each time it starts, so one that threw on an older version would never
  start again.
- `GitHubSaid.fromProjection` and the `ProjectionNotRead` exceptions are
  gone. `GitHubSaid.readProjection` reads the recorded bytes into a
  `ProjectionRead`: something said, nothing said, a newer version, or
  unreadable.

## 0.21.0

- **Breaking:** now requires checked_json `^0.6.0`, is_relay `^0.20.0`,
  is_docking_station_api `^0.24.0`, is_conversation_vocabulary `^0.8.0`,
  is_web_address_vocabulary `^0.3.0`, is_relayed_event_vocabulary
  `^0.6.0` and is_shapes `^0.8.0`. is_relay's library is unchanged since
  0.16.0. checked_json 0.6.0 also refuses a number too large for a double
  and a fraction whose nearest double is whole, so a delivery holding one
  is recorded as nothing said; its refusals no longer quote the sender.
- `GitHubRepository` holds GitHub's limits, an owner of up to 39
  characters and a name of up to 100. A longer one passed before, and
  past is_conversation_vocabulary 0.8.0's 512-character source message id
  the translator threw on it; it is now nothing to admit.

- **Breaking:** the projection is version 2. An issue's or pull request's
  title is its own field, apart from the body, so a title such as three
  backticks or `<!--` can no longer hide a mention in the body. The body
  is read by the mention rule below; the title as plain text. The message
  the agent reads is still the title, then the body.
- **Breaking:** the translator reads only a version-2 projection. A
  projection of another version throws `ProjectionVersionNotRead`, and one
  naming an event or conversation kind this build doesn't know throws
  `ProjectionCaseNotRead`; both are a `ProjectionNotRead`, which stops the
  fold at that entry instead of deciding it, finally, as nothing to admit.
  A body that isn't a projection at all is nothing to admit.
  `GitHubSaid.fromDelivery` and `GitHubSaid.isProjection` are gone.
- **Breaking:** `GitHubSaid.apiRepository` is a `GitHubApiRepository`, an
  `Origin` and a path, not a `Uri`. An address with an empty host, such
  as `https:///repos/o/r`, passed the old check and then threw a
  `StateError` from `Uri.origin` in the translator, stopping the fold for
  good; it is now nothing to admit.
- **Breaking:** a mention is decided by a fixed rule, not by rendering the
  comment. Hidden: HTML comments (to the first `-->`, or the end), fenced
  code, lines whose first character past spaces and list markers is `>`,
  and code spans. Everything else counts, so indented code, link text,
  `<code>`, `<pre>` and a line after a quote with no `>` of its own now
  mention, where 0.19.1 did not. A `_` next to the name makes it part of
  another word, so `_@slug_` doesn't mention, while `**@slug**` does. A
  fence opens however far it is indented, and a backtick fence's line has
  no other backtick. The rule's work is linear in the comment's length; 0.19.1's `package:markdown` and `package:html`
  overflowed their stacks on deeply nested input and took up to 52
  seconds on flat input under GitHub's 65,536-character limit. Neither is
  a dependency any more.

## 0.20.0

- **Breaking:** now requires is_relay `^0.16.0`. A minor, since
  `GitHubDeliveryCheck` implements is_relay's `ChecksAndProjectsDeliveries`.
  is_relay 0.16.0 adds no `RefusalStatus` case, so the sweep's switch is
  unchanged.
- Through is_relay: a body broken mid-read is answered 408, not 400, which
  the sweep already resends; every 405 carries `allow: POST`.

## 0.19.1

- A mention is found in the comment as GitHub renders it: the Markdown is
  rendered to HTML (GitHub-flavoured, `package:markdown`), parsed
  (`package:html`), and only text outside `pre`, `code`, `a`, `style`,
  `script` and `blockquote` is searched. Before, three regexes over the raw
  text took out code and quotes, and missed an unclosed fence, a closing
  fence shorter than its opening, a double-backtick code span, an indented
  code block, a lazily continued quote, inline `<code>`, `<pre>`, an HTML
  comment and link text: a mention in any of those started an agent turn.

## 0.19.0

- **Breaking:** now requires is_web_address_vocabulary `^0.2.0`,
  is_conversation_vocabulary `^0.5.0` and is_docking_station_api `^0.20.0`.
  An `Origin` keeps its host in the URL Standard's form, and `Origin.parse`
  refuses a non-decimal port, a non-ASCII domain and a trailing dot.
- The translator writes only `RepliesUnderWebAddress` endpoints, whose JSON
  is the same in is_conversation_vocabulary 0.5.0; the form 0.5.0 changes is
  the pinned-body endpoint, which this package never writes.

## 0.18.1

- The committed lock takes is_relay 0.15.1 and is_logbook_client 0.8.0
  (from 0.15.0 and 0.7.0). Nothing in the pubspec's ranges changes: is_relay
  0.15.1 is 0.15.0 on the newer client, and the client's write path, the
  only part the relay uses, is the same.

## 0.18.0

- **Breaking:** now requires is_relay `^0.15.0`, is_docking_station_api
  `^0.19.0` and is_relayed_event_vocabulary `^0.1.0`. `RelayedEventSource`,
  `RelayedEvent` and `EventKey` come from the vocabulary; the api no longer
  exports them. The check, `GitHubSaid` and the sweep no longer import the
  api at all; only the translator does.
- `githubMaxBodyBytes` is 2 MB, not 25 MB. A body is held whole and read
  before its HMAC is checked, so the cap bounds what any sender can pin:
  with 8 in flight, 16 MB where it was 200 MB. Every delivery the
  translator reads fits; a larger one is refused with 413 and would have
  been recorded as a stub.
- The sweep retries a 401 or 404 every pass, as it does a 5xx, where it
  gave up after three hourly tries. It resends only what GitHub signed and
  sent to the hook's URL, so those mean the relay's secret, path or proxy
  is wrong, and a fix made a day late still recovers what failed. Every
  `RefusalStatus` case is named, so a new one won't compile until it's
  sorted.

## 0.17.0

- **Breaking:** the relay records a projection of each delivery, never its
  body. `GitHubDeliveryCheck` is a `ChecksAndProjectsDeliveries`, run with
  `RelayServer.projecting`. A new comment, issue or pull request is
  recorded as a `GitHubSaid`: its event, GitHub id, repository, issue
  number, author id, text and visibility. Anything else is recorded as
  `{"github_said": 1}`. On real deliveries that's about 6% of the bytes,
  and no other field of a payload is stored.
- `GitHubEventTranslator` reads a projection, and still reads an entry
  recorded raw before this one, the same way.
- A delivery's `action` is parsed into a closed set, not compared as a
  string.

## 0.16.0

- **Breaking:** now requires is_relay `^0.14.0`, which is on
  is_logbook_client `^0.6.0`. Only ranges changed.
- is_logbook_client is no longer a dependency: the tests take `Kind` from
  is_logbook_format and `ObjectId` from is_content_id.

## 0.15.0

- **Breaking:** now requires is_docking_station_api `^0.18.0`, is_relay
  `^0.13.0`, is_shapes `^0.7.0`, checked_json `^0.5.0`,
  is_conversation_vocabulary `^0.3.3` and is_web_address_vocabulary
  `^0.1.4`. Only ranges changed: every error checked_json 0.5 throws on bad
  input is still a `FormatException`, which the translator answers with
  `NothingToAdmit`.
- **Breaking:** `githubEventKey` is removed. The docking station never
  decided under it: `GitHubEventTranslator` keys an event by GitHub's own
  id, so a redelivery is decided once even if its bytes differ. The sweep's
  and README's account of why redelivering is safe now say so.

## 0.14.0

- **Breaking:** now requires is_docking_station_api `^0.16.0` and is_relay
  `^0.12.0`. Only ranges changed: nothing here switches over a type that
  gained cases, and the relay wire is unchanged.
- The committed lock takes is_web_address_vocabulary 0.1.3.

## 0.13.0 (tagged, not published; its changes ship in 0.14.0)

- **Breaking:** now requires is_docking_station_api `^0.15.0` and is_relay
  `^0.11.0`. The relay wire is unchanged, and the translator reads no
  admissions, so no code changed.
- A repository's `visibility` is parsed into a closed set, not compared as a
  string. Behaviour is unchanged.

## 0.12.0

- **Breaking:** now requires is_docking_station_api `^0.14.0`,
  is_conversation_vocabulary `^0.3.0` and is_relay `^0.10.0`. The
  translator still replies only through `RepliesUnderWebAddress`, so its
  entries are readable by any reader; the wire is unchanged.

## 0.11.0

- **Breaking:** now requires is_docking_station_api `^0.12.0`,
  is_conversation_vocabulary `^0.2.1`, is_relay `^0.9.0` and checked_json
  `^0.4.2`. `AddressInExternalSystem` comes from
  the vocabulary, not the api; the wire is unchanged.

## 0.10.1

- `pubspec.lock` is committed, so intersyntactic/infra can check a
  release's exact dependencies before a deploy window. Packages that
  depend on this one ignore it.
- The lock takes checked_json 0.4.2. JSON nested past 512 levels is now
  refused with a `FormatException`, where 0.4.0 overflowed the stack, by the
  sweep's listing decode as well as by `JsonObject.parse`. No code change.
- Release tags are `is_github_relay-vX.Y.Z` from now on, which
  intersyntactic/infra resolves for a root package. 0.9.0 and 0.10.0 carry
  both forms.

## 0.10.0

- **Breaking:** now requires is_docking_station_api `^0.11.0` and is_relay
  `^0.8.0`.
- **Breaking:** `GitHubEventTranslator` takes `agentSlug`, a
  `GitHubAppSlug`, beside `agent`. Each `MessageSaid` now carries
  `forTheAgent`:
  - `mentionsTheAgent` when its text says `@<slug>` (or `@<slug>[bot]`)
    as a whole word, in any case;
  - `neitherMentionsNorRepliesToTheAgent` otherwise.

  A mention counts only when it is said. One inside an address such as
  `a@slug.io` or a path, in a code span or fenced block, or on a `>`
  quoted line doesn't count. A thread the agent has posted in isn't
  followed: only a mention starts a turn (Nick, 2026-11-28).
- `GitHubAppSlug`: letters, digits and hyphens, not starting with one,
  compared without case.

## 0.9.0

- **Breaking:** now requires is_docking_station_api `^0.10.0`, is_relay
  `^0.7.0`, checked_json `^0.4.0` and is_conversation_vocabulary `^0.2.0`.
- `GitHubEventTranslator` gives each `MessageSaid` its `conversationKind`,
  read from the repository's `visibility`, or from `private` when there is
  no `visibility`:
  - `public` is `publicChannel`;
  - `private` and `internal` are `privateChannel`;
  - anything else is `notKnown`.
- The redelivery sweep reads GitHub's listing with checked_json's decoder,
  taking `id` as its exact digits (`integerFieldsAsStrings`). A listing
  that names a key twice is now refused.
- **Breaking:** `GitHubSaid` is private. It was meant to be in 0.7.0;
  `GitHubEventTranslator` and `GitHubUserId` are the public API.

## 0.8.0

- **Breaking:** now requires is_docking_station_api `^0.9.0`, is_relay
  `^0.6.0` and checked_json `^0.3.0`. The translator's `UserSaid`,
  `SourceMessageId` and `RepliesUnderWebAddress` now come from
  is_conversation_vocabulary `^0.1.1`, which replaces is_conversation_shapes
  and is_conversation_reply_vocabulary. Neither of those is a dependency any
  more.
- `GitHubEventTranslator` now treats a body that names a key twice as
  `NothingToAdmit`. checked_json 0.3.0 refuses such a body, where `jsonDecode`
  silently kept the last value.
- The redelivery sweep still reads GitHub's listing with `jsonDecode`.
  checked_json's decoder refuses integers past 2^53, and every delivery id
  GitHub hands out is one, such as 3856380378147192832.
- No container image any more: intersyntactic/infra deploys from a tagged
  release. The Dockerfile and the GHCR publish job are gone. CI runs
  analysis and tests on pushes and pull requests.

## 0.7.0

- `GitHubEventTranslator`: the docking station's translator for
  `github-event` entries. Each of these becomes `MessageSaid` in the
  thread of its issue or pull request (`github:<owner>/<repo>#<n>`, inside
  `github:<owner>/<repo>`):
  - a new comment on an issue or pull request;
  - a new issue;
  - a new pull request.

  Replies go under that issue in the REST API the delivery names. Event
  keys are GitHub's own ids (`issue_comment.created:<comment id>`), so a
  redelivery gets the same key even if its bytes differ. The rest is
  `NothingToAdmit`: anything the agent's own account wrote (`agent`, by its
  numeric user id), edits and deletes, review comments, reviews, and every
  other event. It keeps no state.
- `GitHubUserId`: an account's numeric id, which never changes when a
  login is renamed.

## 0.6.0

- **Breaking:** now requires is_relay `^0.4.0` and is_docking_station_api
  `^0.8.0`. That version of is_docking_station_api takes its reply types
  from is_conversation_reply_vocabulary, so nothing here pulls in
  is_reply_vocabulary any more. `githubEventSource` and `githubEventKey`
  return is_docking_station_api types, so a package still on `^0.7.0`
  can't resolve against this version. Behaviour is unchanged.

## 0.5.0

- **Breaking:** onto is_relay `^0.3.0` and is_docking_station_api `^0.7.0`.
  `githubEventSource` and `githubEventKey` hand out is_docking_station_api
  types, so a package still on is_docking_station_api `^0.4.0` can't
  resolve against this version. No change in behaviour.

## 0.4.0

- Onto is_relay `^0.2.0`. `AttemptOutcome.of` reads is_relay's
  `RefusalStatus.ofCode(status)?.worthAnotherTry` instead of its own list
  of statuses. A status no relay refuses with (no answer, or one the proxy
  gave itself) is worth another try, so a 4xx the relay never sends, such
  as 402 or 418, is now retried every pass rather than sparingly.
- **Breaking:** `constantTimeEquals` is no longer exported from here; it
  is is_relay's.

## 0.3.0

- **Breaking:** moves onto [is_relay](https://pub.dev/packages/is_relay).
  The relay is now is_relay's `RelayServer` with `GitHubDeliveryCheck`: it
  records every delivery whose HMAC holds in the logbook as `github-event`,
  and answers 2xx only after the write.
- **Breaking:** the `/ws` fan-out is gone, with `Relay`, `RelayMessage`,
  `RelayEvent`, `RELAY_TOKEN` and `WAKE_EVENTS`. Readers get deliveries from
  the logbook. `webhook_gate.dart` is gone too: no wake filter, no debounce,
  and no unsigned header is read.
- `githubEventKey`: the sha256 of a delivery's bytes, the key the docking
  station decides it under.
- `RedeliverySweep` and `bin/github_redelivery_sweep.dart`: GitHub never
  redelivers a failed delivery by itself, so the sweep asks it to. Its own
  process, from the same image.
- The relay now needs `LOGBOOK_SOCKET`. The SDK floor is 3.13.

## 0.2.2

- No behavior change. Corrects `docs/bus-design.md` and its pointers in
  `README.md`/`lib/src/relay.dart`: a Teams relay is already live and
  separately deployed (`teams.intersyntactic.space`), not a future
  hypothetical, and hostnames must not contain `_` (Let's Encrypt refuses
  the cert). Per `intersyntactic-a8`.

## 0.2.1

- No behavior change. A comment in `lib/src/relay.dart` and docs
  (`docs/bus-design.md`, `README.md`) now point at the bus design for a
  second webhook source. The guard added in 0.2.0 correctly caught this as
  "lib/ changed, version didn't bump" and refused to publish 0.2.0 again
  under a different commit -- this version exists to satisfy that guard,
  not because anything here behaves differently.

## 0.2.0

- **Breaking:** `RelayMessage.event` is now a `RelayEvent` (a sealed class),
  not a bare `String`. Build one with `RelayEvent.parse(wire)`, or the
  `RelayEvent.pullRequest()` / `RelayEvent.issues()` factories for a known
  kind. `RelayMessage.kind` is unchanged.
- The GHCR publish workflow's overwrite guard now fails (instead of quietly
  skipping) when the version tag already exists but was built from a
  different commit than the one being pushed -- catching a version that
  wasn't bumped to match a real code change, not just an identical rerun.

## 0.1.0

- Extracted from `enspyrco/intersyntactic`'s `packages/intersyntactic_relay`
  and `webhook_gate.dart` into its own repo, so it can ship as a versioned
  GHCR image instead of a bare binary deployed from a laptop.
- The pushed message is now a typed `RelayMessage`, read and written through
  `checked_json`, instead of an ad hoc `jsonEncode`/`jsonDecode` map.
