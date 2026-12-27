import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_flutter/services/search_index.dart';
import 'package:liquid_flutter/services/search_query.dart';

void main() {
  group('search_query', () {
    test('normalizeWord folds case and Latin accents', () {
      expect(normalizeWord('Café'), 'cafe');
      expect(normalizeWord('NAÏVE'), 'naive');
      expect(normalizeWord('Straße'), 'strasse');
    });

    test('isAdvancedQuery distinguishes plain and operator queries', () {
      expect(isAdvancedQuery('breach of contract'), isFalse);
      expect(isAdvancedQuery('"breach of contract"'), isTrue);
      expect(isAdvancedQuery('breach AND notice'), isTrue);
      expect(isAdvancedQuery('breach w/5 notice'), isTrue);
      expect(isAdvancedQuery('terminat*'), isTrue);
      expect(isAdvancedQuery('or not'), isFalse);
    });

    test('parseQuery respects operator precedence', () {
      final ast = parseQuery('alpha OR beta AND NOT gamma');
      expect(describeQuery(ast), '(alpha OR (beta AND NOT gamma))');

      final near = parseQuery('"written notice" w/4 terminate');
      expect(describeQuery(near), '("written notice" w/4 terminate)');
    });

    test('queryNeedles excludes NOT branches', () {
      final ast = parseQuery('breach AND "written notice" NOT draft');
      final needles = queryNeedles(ast);
      expect(needles, containsAll(['breach', 'written notice']));
      expect(needles, isNot(contains('draft')));
    });
  });

  group('SearchEngine', () {
    test('indexes and evaluates plain, phrase, boolean, prefix, and proximity queries', () {
      final engine = SearchEngine();
      engine.upsert('doc1', const [
        IndexPage(
          page: 1,
          text: 'The Plaintiff served prior written notice before terminating the lease.',
        ),
        IndexPage(
          page: 2,
          text: 'A café receipt was signed on Tuesday without any notice of termination.',
        ),
        IndexPage(
          page: 3,
          text: 'Draft memo mentioning breach only.',
        ),
      ]);

      final plain = engine.search('written notice');
      expect(plain.pages, 1);
      expect(plain.hits.first.page, 1);

      final accent = engine.search('cafe');
      expect(accent.pages, 0); // literal substring search
      final accentAdv = engine.search('cafe AND tuesday');
      expect(accentAdv.pages, 1);
      expect(accentAdv.hits.first.page, 2);

      final phrase = engine.search('"written notice"');
      expect(phrase.pages, 1);
      expect(phrase.hits.first.page, 1);

      final near = engine.search('notice w/3 terminating');
      expect(near.pages, 1);
      expect(near.hits.first.page, 1);

      final prefix = engine.search('terminat*');
      expect(prefix.pages, 2);
      expect(prefix.byDocument['doc1'], [1, 2]);

      final notOp = engine.search('notice NOT draft');
      expect(notOp.pages, 2);
    });

    test('makeSnippet collapses whitespace and maps highlight marks', () {
      const text = 'One   two\nthree written notice four five six.';
      final matches = findSearchMatches(text, 'written notice');
      final snip = makeSnippet(text, matches);
      expect(snip.marks, isNotEmpty);
      final m = snip.marks.first;
      expect(snip.snippet.substring(m.start, m.end), 'written notice');
    });
  });
}
