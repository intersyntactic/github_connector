/// What a GitHub delivery says, as far as the translator reads it, and the
/// projection the relay records in place of the delivery's body.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:checked_json/checked_json.dart';
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show ConversationKind, SourceMessageId;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart'
    show EventKey;
import 'package:is_node_vocabulary/is_node_vocabulary.dart' show ActorId;
import 'package:is_web_address_vocabulary/is_web_address_vocabulary.dart'
    show Origin;

/// A GitHub account's numeric user id. The id never changes; a login can be
/// renamed, and a GitHub App's bot login follows its app's slug.
final class GitHubUserId {
  const GitHubUserId._(this.value);

  final int value;

  /// [id] as a user id, or null unless it is positive.
  static GitHubUserId? parse(int id) => id > 0 ? GitHubUserId._(id) : null;

  /// The actor the docking station knows this account as.
  ActorId get actor => ActorId.parse('github:$value')!;

  @override
  bool operator ==(Object other) =>
      other is GitHubUserId && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => 'GitHubUserId($value)';
}

/// What kind of account GitHub says wrote something: its `user.type`.
enum GitHubAccountType {
  /// An account someone signs in to: a person's, or a machine account a
  /// person made, which only a deployment can name.
  user('User'),

  /// A GitHub App's account, whose login ends in `[bot]`.
  bot('Bot'),

  /// Any other type, such as `Organization` or `Mannequin`, or none.
  other('other');

  const GitHubAccountType(this.wire);

  /// How the projection records it; for [user] and [bot], also how GitHub
  /// spells it.
  final String wire;

  /// [s], a `user.type` as GitHub sends it, or null when it sends none:
  /// [other] unless it is `User` or `Bot`.
  static GitHubAccountType ofDelivery(String? s) =>
      (s == null ? null : parse(s)) ?? other;

  static final _byWire = {for (final t in values) t.wire: t};

  /// [s] as a projection records it; null unless it is one.
  static GitHubAccountType? parse(String s) => _byWire[s];
}

/// A repository's `<owner>/<repo>`, as GitHub spells it in `full_name`:
/// an owner of up to 39 letters, digits and hyphens, and a name of up to
/// 100 letters, digits, `.`, `_` and `-`, GitHub's own limits.
final class GitHubRepository {
  const GitHubRepository._(this.value);

  final String value;

  /// [s] as a repository, or null unless it is one.
  static GitHubRepository? parse(String s) =>
      _form.hasMatch(s) ? GitHubRepository._(s) : null;

  static final _form = RegExp(
    r'^[A-Za-z0-9][A-Za-z0-9-]{0,38}/[A-Za-z0-9._-]{1,100}$',
  );

  @override
  bool operator ==(Object other) =>
      other is GitHubRepository && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value;
}

/// A repository's address in a GitHub REST API, as `repository.url` names
/// it, such as `https://api.github.com/repos/<owner>/<repo>`: an http(s)
/// [origin] with a host, and a [path].
final class GitHubApiRepository {
  const GitHubApiRepository._(this.origin, this.path);

  /// [s] as a repository's API address, or null unless it is an http(s)
  /// address whose host [Origin] accepts.
  static GitHubApiRepository? parse(String s) {
    final uri = Uri.tryParse(s);
    // Uri.origin throws on any other scheme or an empty host.
    if (uri == null ||
        uri.host.isEmpty ||
        !(uri.isScheme('https') || uri.isScheme('http'))) {
      return null;
    }
    final origin = Origin.parse(uri.origin);
    return origin == null ? null : GitHubApiRepository._(origin, uri.path);
  }

  final Origin origin;

  /// The path on [origin], such as `/repos/<owner>/<repo>`.
  final String path;

  @override
  bool operator ==(Object other) =>
      other is GitHubApiRepository &&
      other.origin == origin &&
      other.path == path;

  @override
  int get hashCode => Object.hash(origin, path);

  @override
  String toString() => '$origin$path';
}

/// The three events that say something, each named as its event key starts.
enum GitHubSaidEvent {
  issueCommentCreated('issue_comment.created'),
  issuesOpened('issues.opened'),
  pullRequestOpened('pull_request.opened');

  const GitHubSaidEvent(this.wire);

  final String wire;

  static GitHubSaidEvent? parse(String wire) {
    for (final e in values) {
      if (e.wire == wire) return e;
    }
    return null;
  }
}

/// The delivery `action`s that can say something, each named as GitHub
/// spells it.
enum _Action {
  created,
  opened;

  /// The action GitHub calls [name], or null for any other.
  static _Action? parse(String name) => _Action.values.asNameMap()[name];
}

/// A repository's `visibility`, each case named as GitHub spells it.
enum _RepositoryVisibility {
  public,
  private,
  internal;

  /// The visibility GitHub calls [name], or null for one it has added since.
  static _RepositoryVisibility? parse(String name) =>
      _RepositoryVisibility.values.asNameMap()[name];
}

/// What a recorded projection is to this build: something said, nothing
/// said, or bytes this build doesn't read.
sealed class ProjectionRead {
  const ProjectionRead();
}

/// A projection of something said.
final class ProjectionOfSomethingSaid extends ProjectionRead {
  const ProjectionOfSomethingSaid._(this.said);

  final GitHubSaid said;
}

/// A projection of a delivery that says nothing the translator reads.
final class ProjectionOfNothingSaid extends ProjectionRead {
  const ProjectionOfNothingSaid._();
}

/// Bytes this build doesn't read: not a projection, one of another
/// version, or one of this version whose fields don't have its shape. The
/// relay translates the projection it has just made, so this build wrote
/// every projection it reads; any of these is a bug in it.
final class ProjectionUnreadable extends ProjectionRead {
  const ProjectionUnreadable._();
}

/// A new issue, pull request or comment: what the translator reads from a
/// delivery, and all the relay records of one.
final class GitHubSaid {
  const GitHubSaid._({
    required this.event,
    required this.id,
    required this.repository,
    required this.apiRepository,
    required this.number,
    required this.author,
    required this.authorType,
    required this.title,
    required this.body,
    required this.kind,
  });

  /// The projection the relay records for a delivery's raw [body]: this
  /// read from it, [nothingSaid] when the body is some other event, or
  /// [deliveryUnreadable] when this can't read the body at all.
  static JsonObject projectionOf(Uint8List body) {
    final JsonObject delivery;
    try {
      delivery = JsonObject.decodeReplacingNonInterchangeCharacters(
        utf8.decode(body),
      );
    } on FormatException {
      return deliveryUnreadable;
    }
    try {
      return _fromDelivery(delivery)?.toProjection() ?? nothingSaid;
    } on FormatException {
      return nothingSaid;
    }
  }

  /// The projection of a delivery that says nothing the translator reads.
  /// The relay records it all the same, since a 2xx means recorded.
  static final nothingSaid = JsonObject.of({_version: _currentVersion});

  /// The projection of an authentic delivery whose body isn't JSON this
  /// can read, such as a form-encoded one. Recorded rather than refused,
  /// since GitHub would send the same bytes again, and translated as
  /// unreadable, so the docking station decides it rather than taking it
  /// for an event that says nothing.
  static final deliveryUnreadable = JsonObject.of({
    _version: _currentVersion,
    _unreadable: true,
  });

  /// The key that holds a projection's version.
  static const _version = 'github_said';

  /// The key that marks [deliveryUnreadable].
  static const _unreadable = 'unreadable';

  /// The version this writes and reads: 3, where the author's account
  /// type is kept beside its id.
  static const _currentVersion = 3;

  /// The bytes the relay recorded, [recorded], read as a projection.
  static ProjectionRead readProjection(Uint8List recorded) {
    final JsonObject json;
    final int version;
    try {
      json = JsonObject.decode(utf8.decode(recorded));
      version = json.integer(_version);
    } on FormatException {
      return const ProjectionUnreadable._();
    }
    if (version != _currentVersion || json.has(_unreadable)) {
      return const ProjectionUnreadable._();
    }
    try {
      return switch (_fromProjection(json)) {
        final said? => ProjectionOfSomethingSaid._(said),
        null => const ProjectionOfNothingSaid._(),
      };
    } on FormatException {
      return const ProjectionUnreadable._();
    }
  }

  /// The projection [json], of [_currentVersion], as something said, or
  /// null when it says nothing. Throws [FormatException] when a field
  /// doesn't have the shape this version promises, an unknown event or kind
  /// included.
  static GitHubSaid? _fromProjection(JsonObject json) {
    final wire = json.stringOrNull('event');
    if (wire == null) return null;
    final event =
        GitHubSaidEvent.parse(wire) ??
        (throw const FormatException('not an event this version records'));
    final kind =
        ConversationKind.parse(json.string('kind')) ??
        (throw const FormatException('not a kind this version records'));
    return GitHubSaid._(
      event: event,
      id: json.integer('id'),
      repository: _repository(json.string('repository')),
      apiRepository: _apiRepository(
        'repository_url',
        json.string('repository_url'),
      ),
      number: json.integer('number'),
      author: _userId(json.integer('author')),
      authorType:
          GitHubAccountType.parse(json.string('author_type')) ??
          (throw const FormatException('not an account type')),
      title: _titleOrNull(event, json.stringOrNull('title')),
      body: json.string('body'),
      kind: kind,
    );
  }

  /// [title] when [event] has one, as an issue or pull request does;
  /// null for a comment. Throws [FormatException] when the two disagree.
  static String? _titleOrNull(GitHubSaidEvent event, String? title) =>
      switch ((event, title)) {
        (GitHubSaidEvent.issueCommentCreated, null) => null,
        (
          GitHubSaidEvent.issuesOpened || GitHubSaidEvent.pullRequestOpened,
          final String title,
        ) =>
          title,
        _ => throw const FormatException(
          'a title belongs to an issue or pull request, and only to one',
        ),
      };

  /// The raw delivery [json] as something said, or null when it is some
  /// other event. Throws [FormatException] when it has the shape of one but
  /// a field of it doesn't.
  ///
  /// `X-GitHub-Event` sits outside the HMAC, so an event is told by the
  /// signed body's shape: an `action`, and which of `comment`, `issue` and
  /// `pull_request` it carries.
  static GitHubSaid? _fromDelivery(JsonObject json) {
    final name = json.stringOrNull('action');
    final action = name == null ? null : _Action.parse(name);
    final repo = json.objectOrNull('repository');
    if (action == null || repo == null) return null;
    final fullName = _repository(repo.string('full_name'));
    final kind = _kindOf(repo);
    final apiRepository = _apiRepository('repository.url', repo.string('url'));
    switch ((
      action,
      json.objectOrNull('comment'),
      json.objectOrNull('issue'),
      json.objectOrNull('pull_request'),
      json.has('review'),
    )) {
      case (_Action.created, final comment?, final issue?, null, false):
        return GitHubSaid._(
          event: GitHubSaidEvent.issueCommentCreated,
          id: comment.integer('id'),
          repository: fullName,
          apiRepository: apiRepository,
          number: issue.integer('number'),
          author: _author(comment),
          authorType: _authorType(comment),
          title: null,
          body: comment.stringOrNull('body') ?? '',
          kind: kind,
        );
      case (_Action.opened, null, final issue?, null, false):
        return _opened(
          GitHubSaidEvent.issuesOpened,
          fullName,
          apiRepository,
          kind,
          issue,
        );
      case (_Action.opened, null, null, final pull?, false):
        return _opened(
          GitHubSaidEvent.pullRequestOpened,
          fullName,
          apiRepository,
          kind,
          pull,
        );
      default:
        return null;
    }
  }

  static GitHubSaid _opened(
    GitHubSaidEvent event,
    GitHubRepository fullName,
    GitHubApiRepository apiRepository,
    ConversationKind kind,
    JsonObject opened,
  ) {
    return GitHubSaid._(
      event: event,
      id: opened.integer('id'),
      repository: fullName,
      apiRepository: apiRepository,
      number: opened.integer('number'),
      author: _author(opened),
      authorType: _authorType(opened),
      title: opened.string('title'),
      body: opened.stringOrNull('body') ?? '',
      kind: kind,
    );
  }

  /// [s], the value of [field], as a repository's API address.
  static GitHubApiRepository _apiRepository(String field, String s) =>
      GitHubApiRepository.parse(s) ??
      (throw FormatException('$field is not a web address'));

  static GitHubRepository _repository(String s) =>
      GitHubRepository.parse(s) ??
      (throw const FormatException('not an <owner>/<repo>'));

  static GitHubUserId _userId(int id) =>
      GitHubUserId.parse(id) ??
      (throw const FormatException('a user id must be positive'));

  /// A public repository's threads anyone on GitHub may find and read; a
  /// private or internal one's only those it lets in. GitHub Enterprise
  /// sends `visibility`; older payloads carry only `private`.
  static ConversationKind _kindOf(JsonObject repo) => switch ((
    repo.stringOrNull('visibility'),
    repo.booleanOrNull('private'),
  )) {
    (final named?, _) => switch (_RepositoryVisibility.parse(named)) {
      _RepositoryVisibility.public => ConversationKind.publicChannel,
      _RepositoryVisibility.private ||
      _RepositoryVisibility.internal => ConversationKind.privateChannel,
      null => ConversationKind.notKnown,
    },
    (null, false) => ConversationKind.publicChannel,
    (null, true) => ConversationKind.privateChannel,
    (null, null) => ConversationKind.notKnown,
  };

  static GitHubUserId _author(JsonObject written) =>
      _userId(written.object('user').integer('id'));

  static GitHubAccountType _authorType(JsonObject written) =>
      GitHubAccountType.ofDelivery(written.object('user').stringOrNull('type'));

  /// This as the relay records it.
  JsonObject toProjection() => JsonObject.of({
    _version: _currentVersion,
    'event': event.wire,
    'id': id,
    'repository': repository.value,
    'repository_url': apiRepository.toString(),
    'number': number,
    'author': author.value,
    'author_type': authorType.wire,
    'title': ?title,
    'body': body,
    'kind': kind.wire,
  });

  final GitHubSaidEvent event;

  /// GitHub's id for the comment, issue or pull request.
  final int id;

  final GitHubRepository repository;

  /// The repository in the REST API.
  final GitHubApiRepository apiRepository;

  /// The issue's or pull request's number.
  final int number;

  final GitHubUserId author;

  /// What kind of account [author] is, as GitHub says.
  final GitHubAccountType authorType;

  /// An issue's or pull request's title, read as plain text; null for a
  /// comment, which has none.
  final String? title;

  /// A comment's, issue's or pull request's body, GitHub-flavoured
  /// Markdown, empty when it has none.
  final String body;

  /// The message as the agent reads it: the title, if any, then the body.
  String get text => switch (title) {
    null => body,
    final title when body.isEmpty => title,
    final title => '$title\n\n$body',
  };

  /// Who may read the thread, from the repository's visibility.
  final ConversationKind kind;

  /// GitHub's own id for what happened, so a redelivery has the same key
  /// even if its bytes differ. Never null: an event key is 1 to 600
  /// printable ASCII characters, and this is an event's wire name, a colon
  /// and a number, under 50.
  EventKey get key => EventKey.parse('${event.wire}:$id')!;

  /// The message's place on GitHub. Never null: a source message id is 1 to
  /// 512 printable ASCII characters other than space, and a
  /// [GitHubRepository] is at most 140 of them, so with its path and a
  /// number this is under 200.
  SourceMessageId get source => SourceMessageId.parse(switch (event) {
    GitHubSaidEvent.issueCommentCreated => '$repository/issues/comments/$id',
    GitHubSaidEvent.issuesOpened ||
    GitHubSaidEvent.pullRequestOpened => '$repository/issues/$number',
  })!;
}
