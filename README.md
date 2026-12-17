# github_connector

GitHub's connector: a pub workspace resolved into one `pubspec.lock`.

- [`packages/relay/`](packages/relay/), `is_github_relay`: checks each
  webhook delivery's HMAC, records a projection of it in the logbook with
  its translation, and sweeps GitHub for deliveries that failed. Its
  programs are `bin/github_relay.dart` and
  `bin/github_redelivery_sweep.dart`.
- [`github_app/manifest.json`](github_app/manifest.json): the GitHub App
  the agent posts as.

Releases are tagged `is_github_relay-v<version>`.
