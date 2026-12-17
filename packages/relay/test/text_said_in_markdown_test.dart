import 'package:is_github_relay/src/text_said_in_markdown.dart';
import 'package:test/test.dart';

/// GitHub's longest comment body.
const _longestComment = 65536;

/// [unit] repeated to fill a comment, before `@slug`.
String _filled(String unit) =>
    '${unit * ((_longestComment - 5) ~/ unit.length)}@slug';

Matcher get _says => contains('@slug');
Matcher get _hides => isNot(contains('@slug'));

void main() {
  group('1. an HTML comment is hidden wherever it is', () {
    test('inline, across lines and blank lines, or never closed', () {
      expect(textSaidIn('a <!-- @slug --> b'), _hides);
      expect(textSaidIn('<!--\n\n@slug\n\n-->'), _hides);
      expect(textSaidIn('x <!-- @slug'), _hides);
    });

    test('and what follows it is said', () {
      expect(textSaidIn('<!-- x -->@slug'), _says);
      expect(textSaidIn('<!--\n```\n-->\n@slug'), _says);
    });
  });

  group('2. a fenced code block is hidden', () {
    test('backticks or tildes, closed or not', () {
      expect(textSaidIn('```\n@slug\n```'), _hides);
      expect(textSaidIn('~~~\n@slug'), _hides);
    });

    test('closed only by a run at least as long, with nothing after', () {
      expect(textSaidIn('````\n```\n@slug'), _hides);
      expect(textSaidIn('```\n``` x\n@slug'), _hides);
      expect(textSaidIn('```\nx\n```\n@slug'), _says);
    });

    test('opened however far indented', () {
      expect(textSaidIn('    ```\n@slug\n```'), _hides);
      expect(textSaidIn('    ```\nx\n```\n@slug'), _says);
    });

    test('opened after list markers', () {
      expect(textSaidIn('1. ```\n   @slug\n   ```'), _hides);
    });

    test('Windows line ends', () {
      expect(textSaidIn('```\r\nx\r\n```\r\n@slug'), _says);
    });
  });

  group('3. a quote line is hidden', () {
    test('after spaces or list markers', () {
      expect(textSaidIn('> @slug'), _hides);
      expect(textSaidIn('  > @slug'), _hides);
      expect(textSaidIn('- > @slug'), _hides);
      expect(textSaidIn('> > @slug'), _hides);
    });

    test('a line after it with no > is said', () {
      expect(textSaidIn('> a\n@slug'), _says);
    });
  });

  group('indentation hides nothing', () {
    test('however far a line is indented', () {
      expect(textSaidIn('    @slug'), _says);
      expect(textSaidIn('a\n\n\t@slug'), _says);
      expect(textSaidIn('- a\n\n      @slug'), _says);
    });

    test('nor do the spaces that stand for HTML comments', () {
      expect(textSaidIn('<!--a--><!--b--><!--c--><!--d-->@slug'), _says);
      expect(textSaidIn('  <!-- context --> @slug'), _says);
      expect(textSaidIn('intro\n\n   <!-- context -->@slug'), _says);
    });
  });

  group('4. a code span is hidden', () {
    test('closed by a run of the same length, across lines', () {
      expect(textSaidIn('`@slug`'), _hides);
      expect(textSaidIn('``a ` @slug``'), _hides);
      expect(textSaidIn('`a\n@slug`'), _hides);
    });

    test('a run with no closer of its length is text', () {
      expect(textSaidIn('`` @slug `'), _says);
      expect(textSaidIn('`a`\n\n@slug`'), _says);
    });

    test('never across a paragraph break', () {
      expect(textSaidIn('`a\n\n@slug`'), _says);
    });
  });

  // Where GitHub would show something differently, the rule decides.
  group('everything else is said, by the rule', () {
    test('link text, images and inline HTML', () {
      expect(textSaidIn('[@slug](https://x.io)'), _says);
      expect(textSaidIn('<code>@slug</code>'), _says);
      expect(textSaidIn('<blockquote>@slug</blockquote>'), _says);
    });

    test('emphasis, headings, lists and tables', () {
      expect(textSaidIn('**@slug**'), contains('**@slug**'));
      expect(textSaidIn('# @slug'), _says);
      expect(textSaidIn('1. a\n2. @slug'), _says);
      expect(textSaidIn('| a |\n|---|\n| @slug |'), _says);
    });
  });

  // Inputs that took package:markdown and package:html tens of seconds, or
  // overflowed their stacks, each at GitHub's longest comment, and inputs
  // aimed at each step of the rule. Linear work reads one in a few
  // milliseconds; the budget catches growth with the square of the length,
  // which a code-span cursor that restarts each time takes past it.
  group('reads hostile Markdown quickly', () {
    setUpAll(() => textSaidIn(_filled('`a > ```\n<!-- -->\n')));
    final hostile = {
      'backtick pairs': _filled('`a'),
      'nested quotes': _filled('>'),
      'nested lists': _filled('- '),
      'list markers per line': _filled('- - - - - - - - - - x\n'),
      'nested emphasis': _filled('*'),
      'nested divs': _filled('<div>'),
      'underscores': _filled('_a'),
      'brackets': '${'[' * 32000}@slug${']' * 32000}',
      'open links': _filled('[a]('),
      'backtick runs': List.generate(360, (i) => '`' * i).join(' '),
      'comment openers': _filled('<!--'),
      'comment closers': _filled('-->'),
      'fences': _filled('```\n'),
      'fence openers with backticks': _filled('``` `\n'),
      'indents': _filled('    \n'),
    };
    for (final MapEntry(key: name, value: markdown) in hostile.entries) {
      test(name, () {
        expect(markdown.length, lessThanOrEqualTo(_longestComment));
        final clock = Stopwatch()..start();
        textSaidIn(markdown);
        expect(clock.elapsedMilliseconds, lessThan(100));
      });
    }
  });
}
