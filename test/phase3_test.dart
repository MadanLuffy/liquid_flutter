import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_flutter/models/app_models.dart';
import 'package:liquid_flutter/services/citations.dart';
import 'package:liquid_flutter/services/doc_import_service.dart';

void main() {
  group('citations', () {
    test('formatCustomCitation supports doc, page, label, bates, and line numbers', () {
      final doc = MatterDoc(
        id: 'd1',
        name: 'Deposition.pdf',
        shortName: 'Smith Dep.',
        batesPrefix: 'EX-',
        batesStart: 10,
        batesDigits: 4,
        pageCount: 5,
        importedAt: 1,
      );
      final out = formatCustomCitation(
        template: '{doc} at p. {page}:{lineStart}-{lineEnd} ({bates})',
        doc: doc,
        page: 2,
        lineStart: 4,
        lineEnd: 9,
      );
      expect(out, 'Smith Dep. at p. 2:4-9 (EX-0011)');
    });

    test('lineNumbersForNormRect returns 1-indexed line span', () {
      final lines = [
        DocTextLine(text: 'Line 1', left: 0.1, top: 0.10, width: 0.5, height: 0.03),
        DocTextLine(text: 'Line 2', left: 0.1, top: 0.15, width: 0.5, height: 0.03),
        DocTextLine(text: 'Line 3', left: 0.1, top: 0.20, width: 0.5, height: 0.03),
      ];
      final span = lineNumbersForNormRect(lines, const [0.1, 0.15, 0.5, 0.08]);
      expect(span, isNotNull);
      expect(span!.lineStart, 2);
      expect(span.lineEnd, 3);
    });
  });

  group('doc_import_service', () {
    test('htmlToPlainText strips scripts, styles, and tags cleanly', () {
      const html =
          '<html><head><style>body{color:red}</style></head><body><h1>Title</h1><p>Hello &amp; welcome.</p></body></html>';
      final text = htmlToPlainText(html);
      expect(text, contains('Title'));
      expect(text, contains('Hello & welcome.'));
      expect(text, isNot(contains('color:red')));
    });

    test('emlToPlainText extracts headers and body', () {
      const eml =
          'From: a@example.com\nTo: b@example.com\nSubject: Notice\n\nPlease review the draft.';
      final text = emlToPlainText(eml);
      expect(text, contains('From: a@example.com'));
      expect(text, contains('Subject: Notice'));
      expect(text, contains('Please review the draft.'));
    });

    test('paginateText splits long text across multiple pages', () {
      final para = List.filled(40, 'Sample sentence.').join(' ');
      final longText = List.filled(10, para).join('\n\n');
      final pages = paginateText(longText, charsPerPage: 1000);
      expect(pages.length, greaterThan(1));
    });
  });

  group('CustomTag', () {
    test('AppSettings round-trips customTags backward-compatibly', () {
      final legacy = AppSettings.fromJson({});
      expect(legacy.customTags, isEmpty);

      final s = AppSettings(
        customTags: [
          CustomTag(id: 'damages', label: 'Damages', color: 0xFFDC2626, category: 'Claims'),
        ],
      );
      final restored = AppSettings.fromJson(s.toJson());
      expect(restored.customTags.length, 1);
      expect(restored.customTags.first.label, 'Damages');
      expect(restored.customTags.first.category, 'Claims');
    });
  });
}
