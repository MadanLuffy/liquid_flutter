import 'dart:math' as math;

import 'search_query.dart';

class IndexPage {
  final int page;
  final String text;

  const IndexPage({required this.page, required this.text});
}

class SearchMark {
  final int start;
  final int end;

  const SearchMark(this.start, this.end);
}

class SearchHit {
  final String documentId;
  final int page;
  final int hits;
  final String snippet;
  final List<SearchMark> marks;
  final List<({int start, int end})> rawRanges;

  const SearchHit({
    required this.documentId,
    required this.page,
    required this.hits,
    required this.snippet,
    required this.marks,
    this.rawRanges = const [],
  });
}

class SearchResult {
  final String query;
  final bool advanced;
  final List<SearchHit> hits;
  final Map<String, List<int>> byDocument;
  final int total;
  final int pages;
  final int ms;

  const SearchResult({
    required this.query,
    required this.advanced,
    required this.hits,
    required this.byDocument,
    required this.total,
    required this.pages,
    required this.ms,
  });

  static SearchResult empty(String query) => SearchResult(
        query: query,
        advanced: false,
        hits: const [],
        byDocument: const {},
        total: 0,
        pages: 0,
        ms: 0,
      );
}

class _PageEntry {
  final String text;
  final List<int> starts;
  final List<int> ends;

  _PageEntry({
    required this.text,
    required this.starts,
    required this.ends,
  });
}

class _DocIndex {
  final Map<int, _PageEntry> pages = {};
  final Map<String, Map<int, List<int>>> postings = {};
  List<String>? vocab;
}

class _EvalMatch {
  final bool ok;
  final List<({int start, int end})> ranges;
  final List<int> wordPositions;

  const _EvalMatch({
    required this.ok,
    this.ranges = const [],
    this.wordPositions = const [],
  });

  static const none = _EvalMatch(ok: false);
}

const int _snippetBefore = 55;
const int _snippetAfter = 105;

/// Whitespace-insensitive literal match returning offsets into [text].
List<({int start, int end})> findSearchMatches(String text, String query) {
  final q = query.replaceAll(RegExp(r'\s+'), '').toLowerCase();
  if (q.isEmpty || text.isEmpty) return const [];
  final toRaw = <int>[];
  final rawBuf = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    final code = text.codeUnitAt(i);
    if (code == 32 || code == 9 || code == 10 || code == 13 || code == 12) {
      continue;
    }
    toRaw.add(i);
    rawBuf.writeCharCode(code);
  }
  final hay = rawBuf.toString().toLowerCase();
  final matches = <({int start, int end})>[];
  var from = 0;
  while (true) {
    final idx = hay.indexOf(q, from);
    if (idx == -1) break;
    final rawStart = toRaw[idx];
    final rawEnd = (idx + q.length - 1 < toRaw.length
            ? toRaw[idx + q.length - 1]
            : rawStart) +
        1;
    matches.add((start: rawStart, end: rawEnd));
    from = idx + q.length;
  }
  return matches;
}

/// Builds a compact single-line snippet around the first match in [text].
({String snippet, List<SearchMark> marks}) makeSnippet(
  String text,
  List<({int start, int end})> ranges,
) {
  if (text.isEmpty) return (snippet: '', marks: const []);
  if (ranges.isEmpty) {
    final s = text.length > _snippetAfter ? text.substring(0, _snippetAfter) : text;
    return (snippet: s.replaceAll(RegExp(r'\s+'), ' ').trim(), marks: const []);
  }
  final first = ranges.first;
  var from = math.max(0, first.start - _snippetBefore);
  var to = math.min(text.length, first.end + _snippetAfter);
  if (from > 0) {
    final ws = text.substring(from, first.start).indexOf(RegExp(r'\s'));
    if (ws >= 0) from += ws + 1;
  }
  if (to < text.length) {
    final tailStart = math.max(first.end, to - 20);
    final ws = text.substring(tailStart, to).lastIndexOf(RegExp(r'\s'));
    if (ws >= 0) to = tailStart + ws;
  }
  final lead = from > 0 ? '…' : '';
  final out = StringBuffer(lead);
  final map = List<int>.filled(to - from + 1, 0);
  var prevSpace = false;
  for (var i = from; i < to; i++) {
    map[i - from] = out.length;
    final ch = text[i];
    final isWs = ch.trim().isEmpty;
    if (isWs) {
      if (out.length > lead.length && !prevSpace) {
        out.write(' ');
        prevSpace = true;
      }
    } else {
      out.write(ch);
      prevSpace = false;
    }
  }
  map[to - from] = out.length;
  final marks = <SearchMark>[];
  for (final r in ranges) {
    if (r.start < from || r.start >= to) continue;
    final s = map[r.start - from];
    final e = map[math.min(r.end, to) - from];
    if (e > s) marks.add(SearchMark(s, e));
  }
  final snippet = '${out.toString().trimRight()}${to < text.length ? '…' : ''}';
  return (snippet: snippet, marks: marks);
}

/// Pure-Dart inverted index supporting boolean, phrase, prefix, and proximity
/// (`w/N`) queries across documents and pages.
class SearchEngine {
  final Map<String, _DocIndex> _docs = {};

  List<String> get documentIds => _docs.keys.toList();

  int pageCount([String? documentId]) {
    if (documentId != null) return _docs[documentId]?.pages.length ?? 0;
    var n = 0;
    for (final d in _docs.values) {
      n += d.pages.length;
    }
    return n;
  }

  _DocIndex _doc(String documentId) =>
      _docs.putIfAbsent(documentId, _DocIndex.new);

  void removeDocument(String documentId) {
    _docs.remove(documentId);
  }

  void clear() {
    _docs.clear();
  }

  void _unindexPage(_DocIndex d, int page) {
    final entry = d.pages.remove(page);
    if (entry == null) return;
    for (final t in tokenizeWords(entry.text)) {
      final post = d.postings[t.value];
      if (post == null) continue;
      post.remove(page);
      if (post.isEmpty) {
        d.postings.remove(t.value);
        d.vocab = null;
      }
    }
  }

  void upsert(String documentId, List<IndexPage> pages) {
    final d = _doc(documentId);
    for (final p in pages) {
      if (d.pages[p.page]?.text == p.text) continue;
      _unindexPage(d, p.page);
      final tokens = tokenizeWords(p.text);
      final starts = List<int>.filled(tokens.length, 0);
      final ends = List<int>.filled(tokens.length, 0);
      for (var i = 0; i < tokens.length; i++) {
        final t = tokens[i];
        starts[i] = t.start;
        ends[i] = t.end;
        final post = d.postings.putIfAbsent(t.value, () {
          d.vocab = null;
          return <int, List<int>>{};
        });
        post.putIfAbsent(p.page, () => <int>[]).add(i);
      }
      d.pages[p.page] = _PageEntry(text: p.text, starts: starts, ends: ends);
    }
  }

  List<String> _matchingTerms(_DocIndex d, String prefix) {
    final vocab = d.vocab ??= (d.postings.keys.toList()..sort());
    final out = <String>[];
    var lo = 0;
    var hi = vocab.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (vocab[mid].compareTo(prefix) < 0) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    for (var i = lo; i < vocab.length; i++) {
      final term = vocab[i];
      if (!term.startsWith(prefix)) break;
      out.add(term);
    }
    return out;
  }

  bool _hasPos(List<int>? sorted, int value) {
    if (sorted == null || sorted.isEmpty) return false;
    var lo = 0;
    var hi = sorted.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (sorted[mid] < value) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo < sorted.length && sorted[lo] == value;
  }

  _EvalMatch _evalNode(_DocIndex d, int page, _PageEntry entry, QueryNode node) {
    switch (node) {
      case TermNode(:final value, :final prefix):
        final terms = prefix ? _matchingTerms(d, value) : [value];
        final positions = <int>[];
        for (final term in terms) {
          final pos = d.postings[term]?[page];
          if (pos != null) positions.addAll(pos);
        }
        if (positions.isEmpty) return _EvalMatch.none;
        positions.sort();
        final ranges = [
          for (final pos in positions)
            (start: entry.starts[pos], end: entry.ends[pos]),
        ];
        return _EvalMatch(ok: true, ranges: ranges, wordPositions: positions);

      case PhraseNode(:final words):
        if (words.isEmpty) return _EvalMatch.none;
        final firstPost = d.postings[words.first]?[page];
        if (firstPost == null || firstPost.isEmpty) return _EvalMatch.none;
        final ranges = <({int start, int end})>[];
        final positions = <int>[];
        for (final startPos in firstPost) {
          var ok = true;
          for (var offset = 1; offset < words.length; offset++) {
            if (!_hasPos(d.postings[words[offset]]?[page], startPos + offset)) {
              ok = false;
              break;
            }
          }
          if (ok) {
            final endPos = startPos + words.length - 1;
            positions.add(startPos);
            ranges.add((start: entry.starts[startPos], end: entry.ends[endPos]));
          }
        }
        if (ranges.isEmpty) return _EvalMatch.none;
        return _EvalMatch(ok: true, ranges: ranges, wordPositions: positions);

      case NotNode(:final child):
        final res = _evalNode(d, page, entry, child);
        return res.ok ? _EvalMatch.none : const _EvalMatch(ok: true);

      case AndNode(:final left, :final right):
        final l = _evalNode(d, page, entry, left);
        if (!l.ok) return _EvalMatch.none;
        final r = _evalNode(d, page, entry, right);
        if (!r.ok) return _EvalMatch.none;
        final ranges = [...l.ranges, ...r.ranges]
          ..sort((a, b) => a.start.compareTo(b.start));
        return _EvalMatch(
          ok: true,
          ranges: ranges,
          wordPositions: [...l.wordPositions, ...r.wordPositions]..sort(),
        );

      case OrNode(:final left, :final right):
        final l = _evalNode(d, page, entry, left);
        final r = _evalNode(d, page, entry, right);
        if (!l.ok && !r.ok) return _EvalMatch.none;
        final ranges = [...l.ranges, ...r.ranges]
          ..sort((a, b) => a.start.compareTo(b.start));
        return _EvalMatch(
          ok: true,
          ranges: ranges,
          wordPositions: [...l.wordPositions, ...r.wordPositions]..sort(),
        );

      case NearNode(:final left, :final right, :final distance):
        final l = _evalNode(d, page, entry, left);
        if (!l.ok || l.wordPositions.isEmpty) return _EvalMatch.none;
        final r = _evalNode(d, page, entry, right);
        if (!r.ok || r.wordPositions.isEmpty) return _EvalMatch.none;
        var matched = false;
        for (final lp in l.wordPositions) {
          for (final rp in r.wordPositions) {
            if ((lp - rp).abs() <= distance) {
              matched = true;
              break;
            }
          }
          if (matched) break;
        }
        if (!matched) return _EvalMatch.none;
        final ranges = [...l.ranges, ...r.ranges]
          ..sort((a, b) => a.start.compareTo(b.start));
        return _EvalMatch(
          ok: true,
          ranges: ranges,
          wordPositions: [...l.wordPositions, ...r.wordPositions]..sort(),
        );
    }
  }

  SearchResult search(
    String rawQuery, {
    int limit = 120,
    String? documentId,
  }) {
    final sw = Stopwatch()..start();
    final q = rawQuery.trim();
    if (q.length < 2) return SearchResult.empty(rawQuery);
    final advanced = isAdvancedQuery(q);
    final ast = advanced ? parseQuery(q) : null;
    if (advanced && ast == null) return SearchResult.empty(rawQuery);

    final hits = <SearchHit>[];
    final byDocument = <String, List<int>>{};
    var totalHits = 0;
    var totalPages = 0;

    final targetDocIds = documentId != null ? [documentId] : _docs.keys.toList();
    for (final docId in targetDocIds) {
      final d = _docs[docId];
      if (d == null) continue;
      final pageNums = d.pages.keys.toList()..sort();
      for (final page in pageNums) {
        final entry = d.pages[page]!;
        List<({int start, int end})> ranges;
        if (advanced) {
          final m = _evalNode(d, page, entry, ast!);
          if (!m.ok) continue;
          ranges = m.ranges;
        } else {
          ranges = findSearchMatches(entry.text, q);
          if (ranges.isEmpty) continue;
        }
        totalPages++;
        totalHits += math.max(1, ranges.length);
        byDocument.putIfAbsent(docId, () => <int>[]).add(page);
        if (hits.length < limit) {
          final snip = makeSnippet(entry.text, ranges);
          hits.add(
            SearchHit(
              documentId: docId,
              page: page,
              hits: math.max(1, ranges.length),
              snippet: snip.snippet,
              marks: snip.marks,
              rawRanges: ranges,
            ),
          );
        }
      }
    }

    sw.stop();
    return SearchResult(
      query: q,
      advanced: advanced,
      hits: hits,
      byDocument: byDocument,
      total: totalHits,
      pages: totalPages,
      ms: sw.elapsedMilliseconds,
    );
  }
}
