import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_flutter/models/app_models.dart';
import 'package:liquid_flutter/workspace/excerpt_resize.dart';

void main() {
  final sampleLines = [
    DocTextLine(text: 'First line of the contract.', left: 0.1, top: 0.10, width: 0.6, height: 0.03),
    DocTextLine(text: 'Second line requires written', left: 0.1, top: 0.15, width: 0.62, height: 0.03),
    DocTextLine(text: 'notice before termination.', left: 0.1, top: 0.20, width: 0.55, height: 0.03),
    DocTextLine(text: 'Fourth line covers remedies.', left: 0.1, top: 0.25, width: 0.58, height: 0.03),
  ];

  test('lineRectsForNormRect returns all intersecting line boxes', () {
    final rects = lineRectsForNormRect(sampleLines, const [0.1, 0.15, 0.62, 0.08]);
    expect(rects.length, 2);
  });

  test('resizeExcerptByLines grows downward and upward by 1 line', () {
    final down = resizeExcerptByLines(
      pageLines: sampleLines,
      currentRectNorm: const [0.1, 0.15, 0.62, 0.03],
      edge: ExcerptEdge.bottom,
      delta: 1,
    );
    expect(down, isNotNull);
    expect(down!.lineRects.length, 2);
    expect(down.text, 'Second line requires written notice before termination.');

    final up = resizeExcerptByLines(
      pageLines: sampleLines,
      currentRectNorm: down.rectNorm,
      edge: ExcerptEdge.top,
      delta: 1,
    );
    expect(up, isNotNull);
    expect(up!.lineRects.length, 3);
    expect(up.text, startsWith('First line of the contract.'));
  });

  test('resizeExcerptByLines refuses to shrink below 1 line', () {
    final res = resizeExcerptByLines(
      pageLines: sampleLines,
      currentRectNorm: const [0.1, 0.15, 0.62, 0.03],
      edge: ExcerptEdge.bottom,
      delta: -1,
    );
    expect(res, isNull);
  });
}
