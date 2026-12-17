/// The text a GitHub comment says, by a fixed rule over its Markdown, in time
/// linear in its length.
library;

/// The text of [markdown], GitHub-flavoured Markdown, that counts as said.
///
/// The rule, in the order it is applied:
///
/// 1. An HTML comment, from `<!--` to the first `-->` after it, or to the
///    end when none follows, is hidden wherever it is.
/// 2. A fenced code block is hidden: a run of three or more backticks or
///    tildes, after spaces and any list markers, with no other backtick
///    after a backtick run on its line, up to a line holding a run of the
///    same character at least as long and nothing else, or to the end.
/// 3. A quote line is hidden: one whose first character, after spaces and
///    any list markers, is `>`. A line after it that has no `>` is not.
/// 4. A code span is hidden: a run of backticks up to the next run of the
///    same length in the same paragraph.
///
/// Everything else is said, indented code, link text and inline HTML
/// included: how far a line is indented hides nothing. A space stands
/// wherever hidden text was, so the words either side stay apart.
///
/// This is a rule, not a renderer: where GitHub would show something
/// differently, the rule decides. Every step reads each character a fixed
/// number of times, and nothing recurses.
String textSaidIn(String markdown) {
  final said = StringBuffer();
  final paragraph = StringBuffer();
  void endParagraph() {
    if (paragraph.isEmpty) return;
    _sayOutsideCodeSpans(paragraph.toString(), said);
    paragraph.clear();
  }

  _Fence? fence;
  for (final raw in _withoutHtmlComments(markdown).split('\n')) {
    final line = raw.endsWith('\r') ? raw.substring(0, raw.length - 1) : raw;
    final at = _pastSpaces(line, 0);

    if (fence case final open?) {
      if (_closesFence(line, at, open)) fence = null;
      continue;
    }
    if (at == line.length) {
      endParagraph();
      continue;
    }
    final content = _pastListMarkers(line, at);
    if (_fenceAt(line, content) case (final char, final length)?) {
      endParagraph();
      fence = (char: char, length: length);
      continue;
    }
    if (content < line.length && line.codeUnitAt(content) == _gt) {
      endParagraph();
      continue;
    }
    paragraph
      ..write(line.substring(at))
      ..write('\n');
  }
  endParagraph();
  return said.toString();
}

typedef _Fence = ({int char, int length});

const _tab = 0x09;
const _newline = 0x0A;
const _space = 0x20;
const _closeParen = 0x29;
const _star = 0x2A;
const _plus = 0x2B;
const _dash = 0x2D;
const _dot = 0x2E;
const _gt = 0x3E;
const _backtick = 0x60;
const _tilde = 0x7E;

bool _isDigit(int c) => c >= 0x30 && c <= 0x39;
bool _isSpaceOrTab(int c) => c == _space || c == _tab;

/// [markdown] with each HTML comment, `<!--` to `-->`, made one space and
/// the line ends it held, so the words either side stay apart and the lines
/// around it keep their breaks. A comment that never closes runs to the end.
String _withoutHtmlComments(String markdown) {
  var open = markdown.indexOf('<!--');
  if (open < 0) return markdown;
  final out = StringBuffer();
  var from = 0;
  while (open >= 0) {
    out.write(markdown.substring(from, open));
    final close = markdown.indexOf('-->', open + 4);
    final end = close < 0 ? markdown.length : close + 3;
    out.writeCharCode(_space);
    for (var i = open; i < end; i++) {
      if (markdown.codeUnitAt(i) == _newline) out.writeCharCode(_newline);
    }
    from = end;
    open = end < markdown.length ? markdown.indexOf('<!--', end) : -1;
  }
  out.write(markdown.substring(from));
  return out.toString();
}

/// Where the spaces and tabs from [at] end in [line].
int _pastSpaces(String line, int at) {
  var i = at;
  while (i < line.length && _isSpaceOrTab(line.codeUnitAt(i))) {
    i++;
  }
  return i;
}

/// Where [line]'s content starts from [at], past any list markers and the
/// spaces after each.
int _pastListMarkers(String line, int at) {
  var i = at;
  for (
    var end = _listMarkerEnd(line, i);
    end != null;
    end = _listMarkerEnd(line, i)
  ) {
    i = _pastSpaces(line, end);
  }
  return i;
}

/// Where a list marker that starts at [at] ends, or null when none does:
/// `-`, `+` or `*`, or one to nine digits and `.` or `)`, then a space, a
/// tab or the line's end.
int? _listMarkerEnd(String line, int at) {
  if (at >= line.length) return null;
  final c = line.codeUnitAt(at);
  var end = at;
  if (c == _dash || c == _plus || c == _star) {
    end = at + 1;
  } else {
    while (end < line.length &&
        end - at < 10 &&
        _isDigit(line.codeUnitAt(end))) {
      end++;
    }
    final digits = end - at;
    if (digits == 0 || digits > 9 || end == line.length) return null;
    final d = line.codeUnitAt(end);
    if (d != _dot && d != _closeParen) return null;
    end++;
  }
  if (end < line.length && !_isSpaceOrTab(line.codeUnitAt(end))) return null;
  return end;
}

/// The fence character and run length when a code fence opens at [at]. A
/// backtick fence's info string holds no backtick.
(int, int)? _fenceAt(String line, int at) {
  if (at >= line.length) return null;
  final c = line.codeUnitAt(at);
  if (c != _backtick && c != _tilde) return null;
  var end = at;
  while (end < line.length && line.codeUnitAt(end) == c) {
    end++;
  }
  final length = end - at;
  if (length < 3) return null;
  if (c == _backtick && line.indexOf('`', end) >= 0) return null;
  return (c, length);
}

/// Whether [line], from [at], closes [fence]: a run of its character at
/// least as long, then only spaces.
bool _closesFence(String line, int at, _Fence fence) {
  var end = at;
  while (end < line.length && line.codeUnitAt(end) == fence.char) {
    end++;
  }
  if (end - at < fence.length) return false;
  return _pastSpaces(line, end) == line.length;
}

/// Writes [s], one paragraph, into [said] with each code span made a space,
/// and a line end after it. A backtick run with no later run of its length
/// is text. Each length's run starts are listed once and read with a cursor
/// that only moves forward, so no run is looked for twice.
void _sayOutsideCodeSpans(String s, StringBuffer said) {
  final startsByLength = <int, List<int>>{};
  final runs = <(int, int)>[];
  var i = 0;
  while (i < s.length) {
    if (s.codeUnitAt(i) != _backtick) {
      i++;
      continue;
    }
    final start = i;
    while (i < s.length && s.codeUnitAt(i) == _backtick) {
      i++;
    }
    (startsByLength[i - start] ??= []).add(start);
    runs.add((start, i - start));
  }
  final cursors = <int, int>{};
  var from = 0;
  for (final (start, length) in runs) {
    if (start < from) continue;
    final starts = startsByLength[length]!;
    var cursor = cursors[length] ?? 0;
    while (cursor < starts.length && starts[cursor] <= start) {
      cursor++;
    }
    cursors[length] = cursor;
    if (cursor == starts.length) continue;
    said
      ..write(s.substring(from, start))
      ..writeCharCode(_space);
    from = starts[cursor] + length;
  }
  said
    ..write(s.substring(from))
    ..write('\n');
}
