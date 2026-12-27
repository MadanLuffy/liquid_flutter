import 'dart:math' as math;
import 'dart:ui';

import '../models/app_models.dart';
import 'selection_geometry.dart';

enum ExcerptEdge { top, bottom }

class ExcerptSpanResult {
  final String text;
  final List<double> rectNorm;
  final List<List<double>> lineRects;

  const ExcerptSpanResult({
    required this.text,
    required this.rectNorm,
    required this.lineRects,
  });
}

/// Computes per-line normalized rects `[x, y, w, h]` intersecting [rectNorm]
/// inside [pageLines]. Falls back to `[rectNorm]` if line data is absent.
List<List<double>> lineRectsForNormRect(
  List<DocTextLine>? pageLines,
  List<double> rectNorm,
) {
  if (rectNorm.length < 4) return const [];
  if (pageLines == null || pageLines.isEmpty) {
    return [List<double>.of(rectNorm)];
  }
  final target = normListToRect(rectNorm).inflate(0.004);
  final out = <List<double>>[];
  for (final l in pageLines) {
    final lr = Rect.fromLTWH(l.left, l.top, l.width, l.height);
    if (lr.overlaps(target)) {
      out.add(rectToNormList(lr));
    }
  }
  return out.isNotEmpty ? out : [List<double>.of(rectNorm)];
}

/// Finds the inclusive `(startIdx, endIdx)` range in [sortedLines] overlapping
/// [rectNorm]. Returns `null` when no line overlaps.
({int start, int end})? _findLineRange(
  List<DocTextLine> sortedLines,
  Rect target,
) {
  int? first;
  int? last;
  for (var i = 0; i < sortedLines.length; i++) {
    final l = sortedLines[i];
    final lr = Rect.fromLTWH(l.left, l.top, l.width, l.height);
    if (lr.overlaps(target.inflate(0.004))) {
      first ??= i;
      last = i;
    }
  }
  if (first == null || last == null) return null;
  return (start: first, end: last);
}

/// Grows (`delta > 0`) or shrinks (`delta < 0`) an excerpt along [edge] using
/// [pageLines]. Returns `null` if the operation cannot change the selection
/// (e.g. missing line data, already at page boundary, or shrinking below 1 line).
ExcerptSpanResult? resizeExcerptByLines({
  required List<DocTextLine>? pageLines,
  required List<double>? currentRectNorm,
  required ExcerptEdge edge,
  required int delta,
}) {
  if (pageLines == null ||
      pageLines.isEmpty ||
      currentRectNorm == null ||
      currentRectNorm.length < 4 ||
      delta == 0) {
    return null;
  }

  final sorted = List<DocTextLine>.of(pageLines)
    ..sort((a, b) {
      final dy = a.top.compareTo(b.top);
      return dy != 0 ? dy : a.left.compareTo(b.left);
    });

  final target = normListToRect(currentRectNorm);
  final range = _findLineRange(sorted, target);
  if (range == null) return null;

  var start = range.start;
  var end = range.end;
  if (edge == ExcerptEdge.top) {
    final nextStart = (start - delta).clamp(0, end);
    if (nextStart == start) return null;
    start = nextStart;
  } else {
    final nextEnd = (end + delta).clamp(start, sorted.length - 1);
    if (nextEnd == end) return null;
    end = nextEnd;
  }

  final slice = sorted.sublist(start, end + 1);
  final lineRects = <List<double>>[];
  final textBuf = StringBuffer();
  for (var i = 0; i < slice.length; i++) {
    final l = slice[i];
    final t = l.text.trim();
    if (t.isNotEmpty) {
      if (textBuf.isNotEmpty) {
        final prev = textBuf.toString();
        if (prev.endsWith('-') && t.isNotEmpty) {
          textBuf.clear();
          textBuf.write(prev.substring(0, prev.length - 1));
          textBuf.write(t);
        } else {
          textBuf.write(' ');
          textBuf.write(t);
        }
      } else {
        textBuf.write(t);
      }
    }
    lineRects.add([
      l.left.clamp(0.0, 1.0),
      l.top.clamp(0.0, 1.0),
      math.max(0.004, l.width).clamp(0.0, 1.0),
      math.max(0.004, l.height).clamp(0.0, 1.0),
    ]);
  }

  final union = unionNormRectLists(lineRects);
  return ExcerptSpanResult(
    text: textBuf.toString(),
    rectNorm: rectToNormList(union),
    lineRects: lineRects,
  );
}
