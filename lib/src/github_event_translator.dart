import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show AddressInExternalSystem, RepliesUnderWebAddress, UserSaid;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart';
import 'package:is_web_address_vocabulary/is_web_address_vocabulary.dart'
    show AddressPrefix, PathPrefix;

import 'github_delivery_check.dart' show githubEventSource;
import 'github_said.dart'
    show
        GitHubAccountType,
        GitHubSaid,
        GitHubUserId,
        ProjectionOfNothingSaid,
        ProjectionOfSomethingSaid,
        ProjectionUnreadable;
import 'text_said_in_markdown.dart' show textSaidIn;

/// A GitHub App's slug, the name its bot is mentioned by: `@<slug>`, its bot
/// login being `<slug>[bot]`. Letters, digits and hyphens, compared
/// without case, as GitHub compares logins.
final class GitHubAppSlug {
  const GitHubAppSlug._(this.value);

  /// Lower case.
  final String value;

  /// [s] as a slug, or null unless it is one.
  static GitHubAppSlug? parse(String s) =>
      _slug.hasMatch(s) ? GitHubAppSlug._(s.toLowerCase()) : null;

  static final _slug = RegExp(r'^[A-Za-z0-9][A-Za-z0-9-]*$');

  /// Whether [text], GitHub-flavoured Markdown, mentions this App:
  /// `@<slug>` or `@<slug>[bot]` as a whole word in what the comment says
  /// by [textSaidIn]'s rule: not in an HTML comment, fenced code, a code
  /// span, or a line whose first character, past spaces and list markers,
  /// is `>`.
  /// Not inside an address such as `a@slug.io` or a path, and not where the
  /// name runs on, as in `@slug-two`. Linear in [text]'s length.
  bool isMentionedIn(String text) => isMentionedInPlainText(textSaidIn(text));

  /// Whether [text], read as written with no Markdown, mentions this App, as
  /// [isMentionedIn] matches a mention. An issue's title is such text.
  bool isMentionedInPlainText(String text) {
    for (var at = text.indexOf('@'); at >= 0; at = text.indexOf('@', at + 1)) {
      if (_mentionAt(text, at)) return true;
    }
    return false;
  }

  /// Whether the `@` at [at] in [said] starts a mention of this App.
  bool _mentionAt(String said, int at) {
    if (at > 0 && _continuesName(said.codeUnitAt(at - 1), before: true)) {
      return false;
    }
    final end = at + 1 + value.length;
    if (end > said.length) return false;
    for (var i = 0; i < value.length; i++) {
      final c = said.codeUnitAt(at + 1 + i);
      final lower = c >= 0x41 && c <= 0x5A ? c | 0x20 : c;
      if (lower != value.codeUnitAt(i)) return false;
    }
    if (end == said.length) return true;
    final next = said.codeUnitAt(end);
    if (_continuesName(next, before: false)) return false;
    // A dot then a letter or digit is a domain, as in `@slug.io`.
    return !(next == 0x2E &&
        end + 1 < said.length &&
        _isAsciiAlphanumeric(said.codeUnitAt(end + 1)));
  }

  /// Whether [c], next to a mention, makes it part of something longer:
  /// a letter, digit, `_` or `-` either side, and `.`, `/` or `@` before.
  static bool _continuesName(int c, {required bool before}) =>
      _isAsciiAlphanumeric(c) ||
      c == 0x5F ||
      c == 0x2D ||
      (before && (c == 0x2E || c == 0x2F || c == 0x40));

  static bool _isAsciiAlphanumeric(int c) =>
      (c >= 0x30 && c <= 0x39) || ((c | 0x20) >= 0x61 && (c | 0x20) <= 0x7A);

  @override
  bool operator ==(Object other) =>
      other is GitHubAppSlug && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => 'GitHubAppSlug($value)';
}

/// What a GitHub delivery taught the relay's translator: always nothing,
/// since every delivery names its repository, thread, author and text.
/// Its learnt line is `{}`.
enum GitHubDeliveryLearnt {
  nothing;

  static GitHubDeliveryLearnt? fromJson(JsonObject json) =>
      json.keys.isEmpty ? nothing : null;

  JsonObject toJson() => JsonObject.of(const {});
}

/// The GitHub relay's translator, which the relay runs on each delivery as
/// it records it: what the delivery is, in the docking station's terms.
///
/// Something said is a new issue, a new pull request, or a new comment on
/// either: each is [MessageSaid] in that issue's or pull request's thread.
/// Everything else is [NothingToAdmit] for now:
///
/// - anything [agent] wrote. GitHub delivers the agent's own comments to its
///   webhook too, and each said event may start a turn, so admitting them
///   would have the agent answer itself without end;
/// - an edit or a delete, until a module can say what a message became;
/// - review comments, reviews, pushes and every other event.
///
/// It remembers nothing: every delivery names its repository, thread,
/// author and text, so `translate` reads each one alone.
///
/// The relay records a [GitHubSaid] projection of each delivery, not its
/// body, and hands this the projection it has just made. Anything it can't
/// read as one is [Unreadable].
///
/// Addresses: `github:<owner>/<repo>#<number>` for a thread, inside
/// `github:<owner>/<repo>`, the mission. The agent's posts go under the
/// thread's issue in the REST API the delivery names (`repository.url`), which is
/// where GitHub takes comments on issues and pull requests alike.
///
/// Event keys are GitHub's own id for what happened, not the delivery's
/// bytes, so a redelivery has the same key even if GitHub sends it with
/// different bytes: `issue_comment.created:<comment id>`,
/// `issues.opened:<issue id>`, `pull_request.opened:<pull request id>`.
///
/// [AddressedEvent.addressedTo] is null: a repository's webhook is sent to
/// no account GitHub vouches for.
///
/// GitHub delivers everyone's messages, so each is
/// [WhetherForTheAgent.mentionsTheAgent] when it mentions [agentSlug] and
/// [WhetherForTheAgent.neitherMentionsNorRepliesToTheAgent] otherwise. A
/// thread the agent has posted in isn't followed: only a mention is for it.
final class GitHubEventTranslator
    implements TranslatesRelayedEvents<Null, GitHubDeliveryLearnt> {
  const GitHubEventTranslator({
    required this.agent,
    required this.agentSlug,
    required this.machineAccounts,
  });

  /// The account the agent writes on GitHub as, whose own messages are
  /// never admitted. Its id, not its login, so renaming the App can't let
  /// the agent answer itself.
  final GitHubUserId agent;

  /// The agent's App, by the name people mention it by.
  final GitHubAppSlug agentSlug;

  /// The user accounts that are machines, not people, such as one a tool
  /// posts as with a token. GitHub types them `User`, so only this list can
  /// say so. One missing from it is counted as a person, and a person's
  /// message lets agents go on answering each other.
  final Set<GitHubUserId> machineAccounts;

  @override
  RelayedEventSource get source => githubEventSource;

  @override
  Null get start => null;

  @override
  GitHubDeliveryLearnt get nothingLearnt => GitHubDeliveryLearnt.nothing;

  @override
  Null remember(Null memory, GitHubDeliveryLearnt learnt) => null;

  @override
  GitHubDeliveryLearnt? learntFromJson(JsonObject json) =>
      GitHubDeliveryLearnt.fromJson(json);

  @override
  JsonObject learntToJson(GitHubDeliveryLearnt learnt) => learnt.toJson();

  @override
  (Translations, GitHubDeliveryLearnt) translate(
    Null memory,
    RelayedEvent event,
  ) => (
    Translations.one(switch (GitHubSaid.readProjection(event.bytes)) {
      ProjectionOfSomethingSaid(:final said) => _translated(said),
      ProjectionOfNothingSaid() => const NothingToAdmit(),
      ProjectionUnreadable() => const Unreadable(),
    }),
    GitHubDeliveryLearnt.nothing,
  );

  Translation _translated(GitHubSaid said) {
    if (said.author == agent) return const NothingToAdmit();
    final mentioned =
        agentSlug.isMentionedIn(said.body) ||
        switch (said.title) {
          final title? => agentSlug.isMentionedInPlainText(title),
          null => false,
        };
    final forTheAgent = mentioned
        ? WhetherForTheAgent.mentionsTheAgent
        : WhetherForTheAgent.neitherMentionsNorRepliesToTheAgent;
    return switch (_event(said, forTheAgent, _byAPerson(said))) {
      final event? => Translated(event),
      null => const NothingToAdmit(),
    };
  }

  /// Whether a person wrote [said]: GitHub types an App's account `Bot`,
  /// and a user account is a person unless [machineAccounts] names it.
  WhetherSaidByAPerson _byAPerson(GitHubSaid said) => switch (said.authorType) {
    GitHubAccountType.bot => WhetherSaidByAPerson.saidByABot,
    GitHubAccountType.user when machineAccounts.contains(said.author) =>
      WhetherSaidByAPerson.saidByABot,
    GitHubAccountType.user => WhetherSaidByAPerson.saidByAPerson,
    GitHubAccountType.other => WhetherSaidByAPerson.notKnown,
  };

  /// [said] as the docking station's event, or null when a part of it isn't
  /// one the docking station takes.
  static MessageSaid? _event(
    GitHubSaid said,
    WhetherForTheAgent forTheAgent,
    WhetherSaidByAPerson byAPerson,
  ) {
    final GitHubSaid(:repository, :number, :apiRepository, :text) = said;
    final address = AddressInExternalSystem.parse('github:$repository#$number');
    final thread = PathPrefix.parse('${apiRepository.path}/issues/$number/');
    if (address == null || thread == null || text.trim().isEmpty) {
      return null;
    }
    return MessageSaid(
      addressInExternalSystem: address,
      containingAddress: AddressInExternalSystem.parse('github:$repository'),
      addressedTo: null,
      replyEndpoint: RepliesUnderWebAddress(
        AddressPrefix.of(apiRepository.origin, thread),
      ),
      conversationKind: said.kind,
      forTheAgent: forTheAgent,
      byAPerson: byAPerson,
      key: said.key,
      node: UserSaid(
        author: said.author.actor,
        source: said.source,
        text: text,
      ),
    );
  }
}
