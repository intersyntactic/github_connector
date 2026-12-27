import 'dart:convert';
import 'dart:typed_data';

import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_github_relay/is_github_relay.dart';
import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart' show Kind;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart';
import 'package:test/test.dart';

final agent = GitHubUserId.parse(260000001)!;
final slug = GitHubAppSlug.parse('intersyntactic-agent')!;
final machine = GitHubUserId.parse(252947439)!;
final translator = GitHubEventTranslator(
  agent: agent,
  agentSlug: slug,
  machineAccounts: {machine},
);
const person = 1144884;

/// [bytes], as the relay hands them to its translator, translated: the
/// event when it is [Translated], else the [Translation] itself, so a test
/// can expect `isA<MessageSaid>()` or `isA<NothingToAdmit>()` alike. Fails
/// the test unless there is exactly one translation.
Object translateBytes(List<int> bytes) {
  final translations = translator.translate(
    RelayedEvent(source: githubEventSource, bytes: Uint8List.fromList(bytes)),
  );
  return switch (translations.items) {
    [Translated(:final event)] => event,
    [final other] => other,
    final items => fail('${items.length} translations of one delivery'),
  };
}

/// [delivery] translated from the projection the relay makes of it.
Object translate(Map<String, Object?> delivery) => translateBytes(
  utf8.encode(
    jsonEncode(GitHubSaid.projectionOf(utf8.encode(jsonEncode(delivery)))),
  ),
);

/// What a translation says, for comparing two that should agree.
String describe(Object event) => switch (event) {
  MessageSaid(
    :final key,
    :final addressInExternalSystem,
    :final containingAddress,
    :final addressedTo,
    :final postEndpoint,
    :final conversationKind,
    :final forTheAgent,
    :final byAPerson,
    :final node,
  ) =>
    [
      key.value,
      addressInExternalSystem.value,
      containingAddress?.value,
      addressedTo?.value,
      postEndpoint == null ? null : pinsOf(postEndpoint),
      conversationKind.wire,
      forTheAgent.name,
      byAPerson.name,
      node.author.value,
      node.source.value,
      node.text.text,
    ].join(' | '),
  _ => event.runtimeType.toString(),
};

Map<String, Object?> repository({String api = 'https://api.github.com'}) => {
  'id': 700000001,
  'full_name': 'enspyrco/intersyntactic',
  'url': '$api/repos/enspyrco/intersyntactic',
  'private': false,
  'visibility': 'public',
};

Map<String, Object?> user(int id) => {
  'id': id,
  'login': id == agent.value ? 'intersyntactic-agent[bot]' : 'someone',
  'type': id == agent.value ? 'Bot' : 'User',
};

Map<String, Object?> issueComment({
  String action = 'created',
  int by = person,
  int commentId = 3500000001,
  String? body = 'Can you look at the failing build?',
  bool onPullRequest = false,
}) => {
  'action': action,
  'issue': {
    'id': 3000000007,
    'number': 7,
    'title': 'Build fails',
    'user': user(person),
    if (onPullRequest)
      'pull_request': {
        'url': 'https://api.github.com/repos/enspyrco/intersyntactic/pulls/7',
      },
  },
  'comment': {'id': commentId, 'body': body, 'user': user(by)},
  'repository': repository(),
  'sender': user(by),
};

Map<String, Object?> opened(
  String event, {
  int by = person,
  String? body = 'Steps to reproduce.',
}) => {
  'action': 'opened',
  event: {
    'id': 3000000009,
    'number': 9,
    'title': 'Crash on start',
    'body': body,
    'user': user(by),
  },
  'repository': repository(),
  'sender': user(by),
};

/// [endpoint]'s platform and pins, in pin-name order, as one line.
String pinsOf(PostEndpoint endpoint) => [
  endpoint.platform.value,
  for (final (name, value)
      in endpoint.pins.toList()..sort((a, b) => a.$1.compareTo(b.$1)))
    '$name=$value',
].join(' ');

/// [delivery]'s body as the relay takes it in, projected, as the event its
/// translator reads.
RelayedEvent relayedEventOf(String body) => RelayedEvent(
  source: githubEventSource,
  bytes: utf8.encode(jsonEncode(GitHubSaid.projectionOf(utf8.encode(body)))),
);

void main() {
  test('a new comment is said in its issue, inside its repository', () {
    final said = translate(issueComment()) as MessageSaid;
    expect(
      said.addressInExternalSystem.value,
      'github:enspyrco/intersyntactic#7',
    );
    expect(said.containingAddress?.value, 'github:enspyrco/intersyntactic');
    expect(said.key.value, 'issue_comment.created:3500000001');
    expect(said.from.value, 'github:$person');
    expect(said.node.text.text, 'Can you look at the failing build?');
    expect(
      said.node.source.value,
      'enspyrco/intersyntactic/issues/comments/3500000001',
    );
    expect(said.addressedTo, isNull);
  });

  test("the agent's posts are pinned to the thread's own issue", () {
    final endpoint = (translate(issueComment()) as MessageSaid).postEndpoint!;
    expect(
      pinsOf(endpoint),
      'github issue_number=7 owner=enspyrco repo=intersyntactic',
    );
  });

  test('a comment on another GitHub host is not admitted, since its post '
      "would go to api.github.com's issue of the same name", () {
    final delivery = issueComment()
      ..['repository'] = repository(api: 'https://ghe.example.com/api/v3');
    expect(translate(delivery), isA<NothingToAdmit>());
  });

  test('a comment on a pull request is said in that pull request', () {
    final said = translate(issueComment(onPullRequest: true)) as MessageSaid;
    expect(
      said.addressInExternalSystem.value,
      'github:enspyrco/intersyntactic#7',
    );
  });

  test('a new issue is said as its title and body', () {
    final said = translate(opened('issue')) as MessageSaid;
    expect(
      said.addressInExternalSystem.value,
      'github:enspyrco/intersyntactic#9',
    );
    expect(said.key.value, 'issues.opened:3000000009');
    expect(said.node.text.text, 'Crash on start\n\nSteps to reproduce.');
  });

  test('a new pull request is said, its title alone when it has no body', () {
    final said = translate(opened('pull_request', body: null)) as MessageSaid;
    expect(said.key.value, 'pull_request.opened:3000000009');
    expect(said.node.text.text, 'Crash on start');
    expect(
      pinsOf(said.postEndpoint!),
      'github issue_number=9 owner=enspyrco repo=intersyntactic',
    );
  });

  group("the agent's own", () {
    test('comment is not said, so it never starts a turn', () {
      expect(translate(issueComment(by: agent.value)), isA<NothingToAdmit>());
    });

    test('edited comment is not admitted either', () {
      expect(
        translate(issueComment(action: 'edited', by: agent.value)),
        isA<NothingToAdmit>(),
      );
    });

    test('issue and pull request are not said', () {
      expect(
        translate(opened('issue', by: agent.value)),
        isA<NothingToAdmit>(),
      );
      expect(
        translate(opened('pull_request', by: agent.value)),
        isA<NothingToAdmit>(),
      );
    });
  });

  test("a person's edit or delete is not said again", () {
    expect(translate(issueComment(action: 'edited')), isA<NothingToAdmit>());
    expect(translate(issueComment(action: 'deleted')), isA<NothingToAdmit>());
  });

  test('a redelivery has the same key, even with different bytes', () {
    final first = translate(issueComment()) as MessageSaid;
    final again = translate({
      ...issueComment(),
      'installation': {'id': 1},
    }) as MessageSaid;
    expect(again.key, first.key);
    final other = translate(issueComment(commentId: 3500000002)) as MessageSaid;
    expect(other.key, isNot(first.key));
  });

  test('an empty comment is not said', () {
    expect(translate(issueComment(body: '  ')), isA<NothingToAdmit>());
    expect(translate(issueComment(body: null)), isA<NothingToAdmit>());
  });

  test('review comments, reviews, pushes and pings are not said', () {
    expect(
      translate({
        'action': 'created',
        'comment': {'id': 1, 'body': 'nit', 'user': user(person)},
        'pull_request': {
          'id': 2,
          'number': 3,
          'title': 't',
          'user': user(person),
        },
        'repository': repository(),
      }),
      isA<NothingToAdmit>(),
    );
    expect(
      translate({
        'action': 'submitted',
        'review': {'id': 1},
        'pull_request': {
          'id': 2,
          'number': 3,
          'title': 't',
          'user': user(person),
        },
        'repository': repository(),
      }),
      isA<NothingToAdmit>(),
    );
    expect(
      translate({'ref': 'refs/heads/main', 'repository': repository()}),
      isA<NothingToAdmit>(),
    );
    expect(
      translate({'zen': 'Keep it logically awesome.', 'hook_id': 700598542}),
      isA<NothingToAdmit>(),
    );
  });

  test('recorded bytes that are not a projection are unreadable', () {
    expect(translateBytes(utf8.encode('not json')), isA<Unreadable>());
    expect(translateBytes([0xff, 0xfe]), isA<Unreadable>());
  });

  test(
    'a comment, issue or pull request with a malformed field is unreadable',
    () {
      final noUser = issueComment();
      (noUser['comment']! as Map<String, Object?>).remove(
        'user',
      ); // cast-ok: built just above
      expect(translate(noUser), isA<Unreadable>());
      for (final url in [
        'not a url',
        'mailto:a@b.c',
        '/repos/enspyrco/intersyntactic',
        'https:///repos/enspyrco/intersyntactic',
      ]) {
        expect(
          translate({
            ...issueComment(),
            'repository': {...repository(), 'url': url},
          }),
          isA<Unreadable>(),
          reason: url,
        );
      }
    },
  );

  test('a delivery naming a key twice is projected as unreadable', () {
    // jsonDecode keeps the last `body`; checked_json refuses the object, so
    // no one can hide one comment behind another inside a signed body.
    final twice = jsonEncode(issueComment()).replaceFirst(
      '"body":"Can you look at the failing build?"',
      '"body":"shown","body":"Can you look at the failing build?"',
    );
    expect(twice, contains('"body":"shown"'));
    expect(
      jsonEncode(GitHubSaid.projectionOf(utf8.encode(twice))),
      jsonEncode(GitHubSaid.deliveryUnreadable),
    );
  });

  test('a character JSON should not carry is said as U+FFFD', () {
    // Raw U+FDD0 in the UTF-8, the same escaped, and a lone surrogate,
    // which UTF-8 can't carry, so it only arrives escaped.
    for (final (written, said) in [
      ('a\u{FDD0}b', 'a\u{FFFD}b'),
      ('a\\ufdd0b', 'a\u{FFFD}b'),
      (r'a\ud800b', 'a\u{FFFD}b'),
      ('\\ud83d\\ude00', '\u{1F600}'),
    ]) {
      final delivery = jsonEncode(issueComment()).replaceFirst(
        '"body":"Can you look at the failing build?"',
        '"body":"$written"',
      );
      expect(delivery, contains(written));
      final event = translateBytes(
        utf8.encode(jsonEncode(GitHubSaid.projectionOf(utf8.encode(delivery)))),
      );
      expect((event as MessageSaid).node.text.text, said, reason: written);
    }
  });

  test('a body the relay could not read translates as unreadable', () {
    for (final body in ['payload=%7B%7D', '{', '[1]']) {
      expect(
        translateBytes(
          utf8.encode(jsonEncode(GitHubSaid.projectionOf(utf8.encode(body)))),
        ),
        isA<Unreadable>(),
        reason: body,
      );
    }
    expect(
      translateBytes(utf8.encode(jsonEncode(GitHubSaid.nothingSaid))),
      isA<NothingToAdmit>(),
    );
  });

  group("the conversation's kind follows who may read the repository", () {
    ConversationKind kindWith(Map<String, Object?> visibility) {
      final repo = {...repository()}
        ..remove('private')
        ..remove('visibility')
        ..addAll(visibility);
      final said =
          translate({...issueComment(), 'repository': repo}) as MessageSaid;
      return said.conversationKind;
    }

    test('public is a public channel', () {
      expect(
        kindWith({'private': false, 'visibility': 'public'}),
        ConversationKind.publicChannel,
      );
    });
    test('private and internal are private channels', () {
      expect(
        kindWith({'private': true, 'visibility': 'private'}),
        ConversationKind.privateChannel,
      );
      expect(
        kindWith({'private': true, 'visibility': 'internal'}),
        ConversationKind.privateChannel,
      );
    });
    test('`private` alone decides when there is no visibility', () {
      expect(kindWith({'private': false}), ConversationKind.publicChannel);
      expect(kindWith({'private': true}), ConversationKind.privateChannel);
    });
    test('neither, or a visibility it does not know, is not known', () {
      expect(kindWith({}), ConversationKind.notKnown);
      expect(kindWith({'visibility': 'secret-ish'}), ConversationKind.notKnown);
      expect(
        kindWith({'private': false, 'visibility': 'secret-ish'}),
        ConversationKind.notKnown,
      );
    });
  });

  group('who said it, as GitHub types the account', () {
    /// Who said a comment by account [id], whose `user.type` is [type], or
    /// that has none when [type] is null.
    WhetherSaidByAPerson byAPerson(int id, String? type) {
      final author = {'id': id, 'login': 'someone', 'type': ?type};
      final delivery = {
        ...issueComment(by: id),
        'comment': {'id': 3500000001, 'body': 'Hello', 'user': author},
      };
      return (translate(delivery) as MessageSaid).byAPerson;
    }

    test('a user account is a person', () {
      expect(byAPerson(person, 'User'), WhetherSaidByAPerson.saidByAPerson);
    });

    test("an App's account is a bot", () {
      // github-actions[bot], say: an App, but not the agent's own.
      expect(byAPerson(41898282, 'Bot'), WhetherSaidByAPerson.saidByABot);
    });

    test('a user account named as a machine is a bot', () {
      expect(byAPerson(machine.value, 'User'), WhetherSaidByAPerson.saidByABot);
    });

    test('a machine named by id is a bot only as a user account', () {
      // The list names user accounts; an unknown type stays unknown.
      expect(
        byAPerson(machine.value, 'Organization'),
        WhetherSaidByAPerson.notKnown,
      );
    });

    test('any other type, or none, is not known', () {
      for (final type in ['Organization', 'Mannequin', 'user', 'bot', null]) {
        expect(
          byAPerson(person, type),
          WhetherSaidByAPerson.notKnown,
          reason: '$type',
        );
      }
    });

    test('a new issue or pull request is read the same way', () {
      for (final event in ['issue', 'pull_request']) {
        final said = translate(opened(event)) as MessageSaid;
        expect(said.byAPerson, WhetherSaidByAPerson.saidByAPerson);
      }
    });

    test('the projection keeps the type beside the id', () {
      final projection = GitHubSaid.projectionOf(
        utf8.encode(jsonEncode(issueComment())),
      );
      expect(projection.string('author_type'), 'User');
    });
  });

  group('for the agent', () {
    WhetherForTheAgent forTheAgent(String body) =>
        (translate(issueComment(body: body)) as MessageSaid).forTheAgent;
    const mentions = WhetherForTheAgent.mentionsTheAgent;
    const neither = WhetherForTheAgent.notForTheAgent;

    test('a mention of the App is for it, by slug or bot login, any case', () {
      expect(forTheAgent('@intersyntactic-agent can you look?'), mentions);
      expect(forTheAgent('thanks @Intersyntactic-Agent[bot]'), mentions);
      expect(forTheAgent('(cc @intersyntactic-agent)'), mentions);
      expect(forTheAgent('over to you, @intersyntactic-agent.'), mentions);
      expect(forTheAgent('first line\n@intersyntactic-agent second'), mentions);
    });

    test('anything else is neither, even with the name in it', () {
      expect(forTheAgent('Can you look at the failing build?'), neither);
      expect(forTheAgent('intersyntactic-agent without the @'), neither);
      expect(forTheAgent('mail me@intersyntactic-agent.io'), neither);
      expect(forTheAgent('@intersyntactic-agent-two please'), neither);
      expect(forTheAgent('see enspyrco/@intersyntactic-agent'), neither);
      expect(forTheAgent('_@intersyntactic-agent_ please'), neither);
    });

    test('a mention shown in code or quoted is not said', () {
      expect(forTheAgent('run `@intersyntactic-agent help`'), neither);
      expect(
        forTheAgent('```\n@intersyntactic-agent\n```\nnothing else'),
        neither,
      );
      expect(forTheAgent('> @intersyntactic-agent fix it\n\nagreed'), neither);
      expect(forTheAgent('```\n@intersyntactic-agent never closed'), neither);
      expect(forTheAgent('~~~~sh\nx\n~~~\n@intersyntactic-agent'), neither);
      expect(forTheAgent('say ``@intersyntactic-agent` x`` here'), neither);
      expect(forTheAgent('- item\n\n  > @intersyntactic-agent go'), neither);
      expect(forTheAgent('<!-- @intersyntactic-agent -->\n\nhi'), neither);
    });

    test('link text, inline HTML, indented code and a line after a quote '
        'are said, by the rule', () {
      expect(forTheAgent('> a\n@intersyntactic-agent not quoted'), mentions);
      expect(forTheAgent('<code>@intersyntactic-agent</code> x'), mentions);
      expect(forTheAgent('<pre>\n@intersyntactic-agent\n</pre>'), mentions);
      expect(forTheAgent('[@intersyntactic-agent](https://x.io)'), mentions);
      expect(forTheAgent('intro\n\n    @intersyntactic-agent help'), mentions);
    });

    test('a mention in emphasis, a list or a summary is said', () {
      expect(forTheAgent('**@intersyntactic-agent** please'), mentions);
      expect(forTheAgent('- first\n- @intersyntactic-agent look'), mentions);
      expect(
        forTheAgent(
          '<details><summary>@intersyntactic-agent</summary>\n\nx\n</details>',
        ),
        mentions,
      );
      expect(forTheAgent('`x` then @intersyntactic-agent'), mentions);
      expect(
        forTheAgent(
          '> @intersyntactic-agent fix it\n\n@intersyntactic-agent yes, please',
        ),
        mentions,
      );
    });
    test('a new issue or pull request mentions it in its title or body', () {
      final said = translate({
        ...opened('issue'),
        'issue': {
          ...(opened('issue')['issue']! as Map<String, Object?>),
          'title': '@intersyntactic-agent crash',
        }, // cast-ok: built by opened()
      }) as MessageSaid;
      expect(said.forTheAgent, mentions);
      expect(
        (translate(opened('pull_request')) as MessageSaid).forTheAgent,
        neither,
      );
    });

    test('a slug is letters, digits and hyphens, not starting with one', () {
      expect(GitHubAppSlug.parse('intersyntactic-agent'), isNotNull);
      expect(GitHubAppSlug.parse('Agent2'), GitHubAppSlug.parse('agent2'));
      expect(GitHubAppSlug.parse(''), isNull);
      expect(GitHubAppSlug.parse('-agent'), isNull);
      expect(GitHubAppSlug.parse('agent bot'), isNull);
      expect(GitHubAppSlug.parse('agent[bot]'), isNull);
    });
  });

  test("a repository is within GitHub's limits: owner 39, name 100", () {
    expect(GitHubRepository.parse('${'o' * 39}/${'r' * 100}'), isNotNull);
    expect(GitHubRepository.parse('${'o' * 40}/r'), isNull);
    expect(GitHubRepository.parse('o/${'r' * 101}'), isNull);
  });

  test('a repository past those limits is unreadable, never a throw', () {
    expect(
      translate({
        ...issueComment(),
        'repository': {...repository(), 'full_name': 'o/${'r' * 500}'},
      }),
      isA<Unreadable>(),
    );
    expect(
      translate({
        ...issueComment(),
        'repository': {
          ...repository(),
          'full_name': '${'o' * 39}/${'r' * 100}',
        },
      }),
      isA<MessageSaid>(),
    );
  });

  test('another event is nothing to admit whatever its repository holds', () {
    // repository_dispatch's action is the caller's own; label.created is
    // GitHub's. Neither is read, so its repository is never checked.
    for (final action in ['created', 'opened']) {
      expect(
        translate({
          'action': action,
          'label': {'id': 1, 'name': 'bug'},
          'repository': {...repository(), 'full_name': 'o/${'r' * 500}'},
        }),
        isA<NothingToAdmit>(),
        reason: action,
      );
    }
  });

  test('a user id must be positive', () {
    expect(GitHubUserId.parse(0), isNull);
    expect(GitHubUserId.parse(-1), isNull);
  });

  group('reads only a projection of the version it writes', () {
    final projection = GitHubSaid.projectionOf(
      utf8.encode(jsonEncode(issueComment())),
    );
    Object translateWith(Map<String, Object?> changes) =>
        translateBytes(utf8.encode(jsonEncode({...projection, ...changes})));

    test('the version it writes is said', () {
      expect(translateWith({'github_said': 3}), isA<MessageSaid>());
    });

    test('any other, missing or non-integer version is unreadable', () {
      for (final version in [4, 1 << 40, 2, 1, 0, -3, '3', 2.5, null]) {
        expect(
          translateWith({'github_said': version}),
          isA<Unreadable>(),
          reason: '$version',
        );
      }
    });

    test('an event or kind this version does not record is unreadable', () {
      for (final (field, wire) in [
        ('event', 'discussion.created'),
        ('kind', 'a-kind-from-a-newer-vocabulary'),
      ]) {
        expect(translateWith({field: wire}), isA<Unreadable>(), reason: field);
      }
    });

    test('an account type this version does not record is unreadable', () {
      for (final type in ['Organization', 'user', '', 7, null]) {
        expect(
          translateWith({'author_type': type}),
          isA<Unreadable>(),
          reason: '$type',
        );
      }
    });

    test('a repository address with no host is unreadable', () {
      expect(
        translateWith({
          'repository_url': 'https:///repos/enspyrco/intersyntactic',
        }),
        isA<Unreadable>(),
      );
    });

    test('a raw delivery, not its projection, is unreadable', () {
      expect(
        translateBytes(utf8.encode(jsonEncode(issueComment()))),
        isA<Unreadable>(),
      );
    });
  });

  group("an issue's title is read apart from its body", () {
    MessageSaid openedWith(String title, String body) => translate({
      ...opened('issue'),
      'issue': {
        ...(opened('issue')['issue']! as Map<String, Object?>),
        'title': title,
        'body': body,
      }, // cast-ok: built by opened()
    }) as MessageSaid;
    const mentions = WhetherForTheAgent.mentionsTheAgent;
    const neither = WhetherForTheAgent.notForTheAgent;

    test("a title's Markdown can't hide a mention in the body", () {
      expect(
        openedWith('```', '@intersyntactic-agent look').forTheAgent,
        mentions,
      );
      expect(
        openedWith('<!--', '@intersyntactic-agent look').forTheAgent,
        mentions,
      );
    });

    test('a title is plain text, so a quote mark in it hides nothing', () {
      expect(openedWith('> @intersyntactic-agent', 'x').forTheAgent, mentions);
      expect(openedWith('`@intersyntactic-agent`', '').forTheAgent, mentions);
    });

    test('a body is still Markdown', () {
      expect(openedWith('t', '`@intersyntactic-agent`').forTheAgent, neither);
    });

    test('the message is the title, then the body', () {
      expect(openedWith('t', 'b').node.text.text, 't\n\nb');
      expect(openedWith('t', '').node.text.text, 't');
    });
  });
  group('what the relay records', () {
    final deliveries = {
      'a comment': issueComment(),
      'a comment on a pull request': issueComment(onPullRequest: true),
      'a new issue': opened('issue'),
      'a new pull request': opened('pull_request'),
    };

    for (final MapEntry(key: name, value: delivery) in deliveries.entries) {
      test('$name encodes and reads back as its own platform\'s entry', () {
        final event = relayedEventOf(jsonEncode(delivery));
        final entries = switch (encodeRelayedTranslations(
          event,
          translator.translate(event),
        )) {
          EntriesToWrite(:final entries) => entries,
          TranslationNamesAnotherPlatform(:final item) => fail(
            'item $item names another platform',
          ),
        };
        expect(entries, hasLength(1));
        for (final (kind, body) in entries) {
          expect(kind.name, 'github-event');
          expect(
            RelayedTranslation.read(
              ObjectId.of(body),
              Kind.parse(kind.name)!,
              body,
            ),
            isA<EntryRead>(),
          );
        }
      });

      test('$name names one identity however it comes in', () {
        final body = jsonEncode(delivery);
        final once = translator.translate(relayedEventOf(body));
        // A redelivery the sweep asked for carries the same body.
        expect(
          compareEventIdentities(
            once,
            translator.translate(relayedEventOf(body)),
          ),
          isEmpty,
        );
        // Fields the translator doesn't read, and key order, change nothing.
        final reordered = jsonEncode({
          'installation': {'id': 1},
          for (final key in delivery.keys.toList().reversed) key: delivery[key],
        });
        expect(
          compareEventIdentities(
            once,
            translator.translate(relayedEventOf(reordered)),
          ),
          isEmpty,
        );
      });
    }
  });
}
