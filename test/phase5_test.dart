import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_flutter/legal/redaction.dart';
import 'package:liquid_flutter/legal/transcript.dart';
import 'package:liquid_flutter/models/app_models.dart';

void main() {
  group('transcript', () {
    const sample = '''
1   Q. Did you receive the notice on Monday?
2      Yes, I think I did.
3   A. Yes, it arrived by email.
4   THE COURT: Please proceed.
''';

    test('parseTranscriptPage extracts line numbers and inherits speakers', () {
      final lines = parseTranscriptPage(sample);
      expect(lines.length, 4);
      expect(lines[0].speaker, 'Q');
      expect(lines[1].speaker, 'Q');
      expect(lines[2].speaker, 'A');
      expect(lines[3].speaker, 'THE COURT');
      expect(isTranscriptPage(sample), isTrue);
    });

    test('formatPinCite formats single and ranged citations', () {
      expect(formatPinCite(page: 12, lineStart: 4, lineEnd: 9), '12:4-9');
      expect(
        formatPinCite(page: 12, lineStart: 4, prefix: 'Smith Dep.'),
        'Smith Dep. 12:4',
      );
    });

    test('filterTranscriptBySpeaker returns matching lines only', () {
      final lines = parseTranscriptPage(sample);
      final answers = filterTranscriptBySpeaker(lines, 'A');
      expect(answers.length, 1);
      expect(answers.first.number, 3);
    });
  });

  group('redaction', () {
    test('RedactionMark round-trips JSON and masks overlapping lines when applied', () {
      final red = RedactionMark(
        id: 'r1',
        docId: 'd1',
        page: 2,
        rectNorm: const [0.05, 0.14, 0.5, 0.05],
        reason: 'SSN',
        applied: true,
        createdAt: 1,
      );
      final restored = RedactionMark.fromJson(red.toJson());
      expect(restored.applied, isTrue);
      expect(restored.reason, 'SSN');

      final lines = [
        DocTextLine(text: 'Public header', left: 0.1, top: 0.05, width: 0.4, height: 0.03),
        DocTextLine(text: '123-45-6789', left: 0.1, top: 0.15, width: 0.3, height: 0.03),
      ];
      final masked = applyRedactionsToLines(
        lines: lines,
        redactions: [restored],
        docId: 'd1',
        page: 2,
      );
      expect(masked[0].text, 'Public header');
      expect(masked[1].text, '[REDACTED]');
    });
  });
}
