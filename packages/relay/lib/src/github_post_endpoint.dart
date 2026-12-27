/// GitHub's platform name, and where posts into an issue or pull request go.
library;

import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show PinName, PlatformName, PostEndpoint;
import 'package:is_web_address_vocabulary/is_web_address_vocabulary.dart'
    show Origin;

import 'github_said.dart' show GitHubRepository;

/// GitHub's name as a platform, the prefix of each address the relay builds.
final githubPlatform = PlatformName.parse('github')!;

/// The pin naming a repository's owner: the `{owner}` in GitHub's
/// `POST /repos/{owner}/{repo}/issues/{issue_number}/comments`.
final githubOwnerPin = PinName.parse('owner')!;

/// The pin naming a repository: that path's `{repo}`.
final githubRepoPin = PinName.parse('repo')!;

/// The pin naming an issue or pull request: that path's `{issue_number}`.
/// A pull request's comments are its issue's, under the same number.
final githubIssueNumberPin = PinName.parse('issue_number')!;

/// The one API origin the agent posts to, the literal base of GitHub's post
/// shapes. A delivery naming its repository on any other host, such as a
/// GitHub Enterprise Server, is not admitted, since its pins would aim a
/// post at the same owner, repo and number here.
final githubApiOrigin = Origin.parse('https://api.github.com')!;

/// Where a post into issue or pull request [number] of [repository] goes.
/// The API's origin is no pin: it is [githubApiOrigin], a literal in the
/// post shape, so a delivery can't name another host for the agent to post
/// to.
PostEndpoint githubPostEndpoint(GitHubRepository repository, int number) {
  final (owner, repo) = repository.ownerAndName;
  return PostEndpoint.of(githubPlatform, {
    githubOwnerPin: owner,
    githubRepoPin: repo,
    githubIssueNumberPin: '$number',
  })!; // a repository's parts are ASCII and never empty, and JSON carries them
}
