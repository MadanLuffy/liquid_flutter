/// Lawyer-style search syntax ported from `liquidtt/src/lib/searchQuery.ts`:
/// `"exact phrase"`, `AND`, `OR`, `NOT`, `w/N` (within N words), `prefix*`,
/// and parentheses. Words next to each other are implicitly ANDed.
/// Operators must be uppercase so ordinary words like "or" and "not" stay
/// searchable. Precedence (tightest first): `w/N`, `NOT`, `AND`, `OR`.
sealed class QueryNode {
  const QueryNode();
}

final class TermNode extends QueryNode {
  final String value;
  final bool prefix;
  const TermNode(this.value, {this.prefix = false});
}

final class PhraseNode extends QueryNode {
  final List<String> words;
  const PhraseNode(this.words);
}

final class AndNode extends QueryNode {
  final QueryNode left;
  final QueryNode right;
  const AndNode(this.left, this.right);
}

final class OrNode extends QueryNode {
  final QueryNode left;
  final QueryNode right;
  const OrNode(this.left, this.right);
}

final class NotNode extends QueryNode {
  final QueryNode child;
  const NotNode(this.child);
}

final class NearNode extends QueryNode {
  final QueryNode left;
  final QueryNode right;
  final int distance;
  const NearNode(this.left, this.right, this.distance);
}

class WordToken {
  final String value;
  final int start;
  final int end;

  const WordToken({
    required this.value,
    required this.start,
    required this.end,
  });
}

final RegExp _wordRe = RegExp(r'[\p{L}\p{N}]+', unicode: true);
final RegExp _nonAsciiRe = RegExp(r'[^\x20-\x7e\t\n\r]');
final RegExp _advancedRe = RegExp(
  r'["()]|[\p{L}\p{N}]\*|\b(?:AND|OR|NOT)\b|(?:^|\s)(?:w|W|NEAR|near)/\d+',
  unicode: true,
);
final RegExp _lexRe = RegExp(r'"([^"]*)"?|(\()|(\))|([^\s()"]+)');
final RegExp _nearRe = RegExp(r'^(?:w|near)/(\d+)$', caseSensitive: false);

const int _maxDistance = 999;

/// Common Latin diacritic folding map so pure Dart strips accents reliably
/// across Web, iOS, Android, and desktop without extra dependencies.
const Map<int, String> _accentFold = {
  0x00C0: 'a', 0x00C1: 'a', 0x00C2: 'a', 0x00C3: 'a', 0x00C4: 'a', 0x00C5: 'a',
  0x00E0: 'a', 0x00E1: 'a', 0x00E2: 'a', 0x00E3: 'a', 0x00E4: 'a', 0x00E5: 'a',
  0x00C7: 'c', 0x00E7: 'c',
  0x00C8: 'e', 0x00C9: 'e', 0x00CA: 'e', 0x00CB: 'e',
  0x00E8: 'e', 0x00E9: 'e', 0x00EA: 'e', 0x00EB: 'e',
  0x00CC: 'i', 0x00CD: 'i', 0x00CE: 'i', 0x00CF: 'i',
  0x00EC: 'i', 0x00ED: 'i', 0x00EE: 'i', 0x00EF: 'i',
  0x00D1: 'n', 0x00F1: 'n',
  0x00D2: 'o', 0x00D3: 'o', 0x00D4: 'o', 0x00D5: 'o', 0x00D6: 'o', 0x00D8: 'o',
  0x00F2: 'o', 0x00F3: 'o', 0x00F4: 'o', 0x00F5: 'o', 0x00F6: 'o', 0x00F8: 'o',
  0x00D9: 'u', 0x00DA: 'u', 0x00DB: 'u', 0x00DC: 'u',
  0x00F9: 'u', 0x00FA: 'u', 0x00FB: 'u', 0x00FC: 'u',
  0x00DD: 'y', 0x00FD: 'y', 0x00FF: 'y',
  0x00DF: 'ss',
  0x0100: 'a', 0x0101: 'a', 0x0102: 'a', 0x0103: 'a', 0x0104: 'a', 0x0105: 'a',
  0x0106: 'c', 0x0107: 'c', 0x010C: 'c', 0x010D: 'c',
  0x010E: 'd', 0x010F: 'd', 0x0110: 'd', 0x0111: 'd',
  0x0112: 'e', 0x0113: 'e', 0x0118: 'e', 0x0119: 'e', 0x011A: 'e', 0x011B: 'e',
  0x0141: 'l', 0x0142: 'l', 0x0143: 'n', 0x0144: 'n', 0x0147: 'n', 0x0148: 'n',
  0x0152: 'oe', 0x0153: 'oe', 0x0158: 'r', 0x0159: 'r',
  0x015A: 's', 0x015B: 's', 0x015E: 's', 0x015F: 's', 0x0160: 's', 0x0161: 's',
  0x0162: 't', 0x0163: 't', 0x0164: 't', 0x0165: 't',
  0x016E: 'u', 0x016F: 'u', 0x0170: 'u', 0x0171: 'u',
  0x0179: 'z', 0x017A: 'z', 0x017B: 'z', 0x017C: 'z', 0x017D: 'z', 0x017E: 'z',
};

/// Lower-case and fold Latin accents so "Café" and "cafe" index the same.
String normalizeWord(String word) {
  if (!_nonAsciiRe.hasMatch(word)) return word.toLowerCase();
  final buf = StringBuffer();
  for (final rune in word.runes) {
    // Skip combining diacritical marks (U+0300..U+036F).
    if (rune >= 0x0300 && rune <= 0x036F) continue;
    final folded = _accentFold[rune];
    if (folded != null) {
      buf.write(folded);
    } else {
      buf.write(String.fromCharCode(rune).toLowerCase());
    }
  }
  return buf.toString();
}

/// Tokenizes [text] into normalized word tokens with raw UTF-16 offsets.
List<WordToken> tokenizeWords(String text) {
  final out = <WordToken>[];
  for (final m in _wordRe.allMatches(text)) {
    final value = normalizeWord(m.group(0)!);
    if (value.isNotEmpty) {
      out.add(WordToken(value: value, start: m.start, end: m.end));
    }
  }
  return out;
}

List<String> wordsOf(String text) =>
    tokenizeWords(text).map((t) => t.value).toList();

/// True when [query] uses any operator; plain queries keep literal substring
/// matching behavior.
bool isAdvancedQuery(String query) => _advancedRe.hasMatch(query);

sealed class _Lexeme {
  const _Lexeme();
}

final class _PhraseLex extends _Lexeme {
  final List<String> words;
  const _PhraseLex(this.words);
}

final class _WordLex extends _Lexeme {
  final List<String> words;
  final bool prefix;
  const _WordLex(this.words, this.prefix);
}

final class _OpLex extends _Lexeme {
  final String op; // 'and' | 'or' | 'not' | 'lp' | 'rp'
  const _OpLex(this.op);
}

final class _NearLex extends _Lexeme {
  final int n;
  const _NearLex(this.n);
}

List<_Lexeme> _lex(String input) {
  final out = <_Lexeme>[];
  for (final m in _lexRe.allMatches(input)) {
    final phrase = m.group(1);
    final lp = m.group(2);
    final rp = m.group(3);
    final chunk = m.group(4);
    if (phrase != null) {
      out.add(_PhraseLex(wordsOf(phrase)));
    } else if (lp != null) {
      out.add(const _OpLex('lp'));
    } else if (rp != null) {
      out.add(const _OpLex('rp'));
    } else if (chunk != null) {
      final near = _nearRe.firstMatch(chunk);
      if (chunk == 'AND' || chunk == '&' || chunk == '&&') {
        out.add(const _OpLex('and'));
      } else if (chunk == 'OR' || chunk == '|' || chunk == '||') {
        out.add(const _OpLex('or'));
      } else if (chunk == 'NOT') {
        out.add(const _OpLex('not'));
      } else if (near != null) {
        final dist = int.tryParse(near.group(1)!) ?? 0;
        out.add(_NearLex(dist > _maxDistance ? _maxDistance : dist));
      } else {
        out.add(_WordLex(wordsOf(chunk), chunk.endsWith('*')));
      }
    }
  }
  return out;
}

QueryNode? _wordsNode(List<String> words, bool prefix) {
  if (words.isEmpty) return null;
  if (words.length == 1) return TermNode(words[0], prefix: prefix);
  return PhraseNode(words);
}

QueryNode? _join(String type, QueryNode? left, QueryNode? right) {
  if (left == null) return right;
  if (right == null) return left;
  return type == 'and' ? AndNode(left, right) : OrNode(left, right);
}

/// Parses [input] into a [QueryNode] AST. Never throws: stray operators and
/// unbalanced brackets are gracefully ignored.
QueryNode? parseQuery(String input) {
  final toks = _lex(input);
  var i = 0;

  _Lexeme? peek() => i < toks.length ? toks[i] : null;

  late QueryNode? Function() orExpr;

  QueryNode? primary() {
    if (i >= toks.length) return null;
    final t = toks[i++];
    if (t is _OpLex && t.op == 'lp') {
      final inner = orExpr();
      final p = peek();
      if (p is _OpLex && p.op == 'rp') i++;
      return inner;
    }
    if (t is _PhraseLex) return _wordsNode(t.words, false);
    if (t is _WordLex) return _wordsNode(t.words, t.prefix);
    return null;
  }

  QueryNode? nearExpr() {
    var left = primary();
    for (var t = peek(); t is _NearLex; t = peek()) {
      i++;
      final right = primary();
      if (left != null && right != null) {
        left = NearNode(left, right, t.n);
      } else {
        left = left ?? right;
      }
    }
    return left;
  }

  QueryNode? notExpr() {
    final p = peek();
    if (p is _OpLex && p.op == 'not') {
      i++;
      final child = notExpr();
      return child != null ? NotNode(child) : null;
    }
    return nearExpr();
  }

  QueryNode? andExpr() {
    var left = notExpr();
    while (true) {
      final t = peek();
      if (t == null || (t is _OpLex && (t.op == 'or' || t.op == 'rp'))) {
        return left;
      }
      final before = i;
      if (t is _OpLex && t.op == 'and') i++;
      left = _join('and', left, notExpr());
      if (i == before) return left;
    }
  }

  orExpr = () {
    var left = andExpr();
    while (true) {
      final p = peek();
      if (p is! _OpLex || p.op != 'or') break;
      i++;
      left = _join('or', left, andExpr());
    }
    return left;
  };

  QueryNode? node;
  while (i < toks.length) {
    final before = i;
    node = _join('and', node, orExpr());
    if (i == before) i++;
  }
  return node;
}

/// Words and phrases that should be highlighted on a page (excluding NOT).
List<String> queryNeedles(QueryNode? node) {
  final out = <String>{};
  void walk(QueryNode n) {
    switch (n) {
      case TermNode(:final value):
        out.add(value);
      case PhraseNode(:final words):
        out.add(words.join(' '));
      case NotNode():
        return;
      case AndNode(:final left, :final right):
        walk(left);
        walk(right);
      case OrNode(:final left, :final right):
        walk(left);
        walk(right);
      case NearNode(:final left, :final right):
        walk(left);
        walk(right);
    }
  }

  if (node != null) walk(node);
  return out.toList();
}

/// Needles to highlight on a page for a raw search query.
List<String> searchNeedles(String query) {
  final q = query.trim();
  if (q.length < 2) return const [];
  return isAdvancedQuery(q) ? queryNeedles(parseQuery(q)) : [q];
}

/// Human-readable form of [node] for tests and tooltips.
String describeQuery(QueryNode? node) {
  if (node == null) return '';
  return switch (node) {
    TermNode(:final value, :final prefix) => prefix ? '$value*' : value,
    PhraseNode(:final words) => '"${words.join(' ')}"',
    NotNode(:final child) => 'NOT ${describeQuery(child)}',
    NearNode(:final left, :final right, :final distance) =>
      '(${describeQuery(left)} w/$distance ${describeQuery(right)})',
    AndNode(:final left, :final right) =>
      '(${describeQuery(left)} AND ${describeQuery(right)})',
    OrNode(:final left, :final right) =>
      '(${describeQuery(left)} OR ${describeQuery(right)})',
  };
}
