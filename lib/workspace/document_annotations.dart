import 'dart:math' as math;
import 'dart:ui';

import '../models/app_models.dart';
import '../widgets/ink_painting.dart';

/// Unified annotation hit-testing and erasing helpers for ink strokes,
/// highlights, and document/workspace links.

bool isPointNearRect(Offset pt, Rect rect, {double tolerance = 0.0}) {
  return rect.inflate(tolerance).contains(pt);
}

bool isPointNearSegment(Offset pt, Offset a, Offset b, {double radius = 8.0}) {
  final ab = b - a;
  final lenSq = ab.dx * ab.dx + ab.dy * ab.dy;
  if (lenSq < 1e-10) return (pt - a).distance <= radius;
  final t = (((pt.dx - a.dx) * ab.dx + (pt.dy - a.dy) * ab.dy) / lenSq)
      .clamp(0.0, 1.0);
  final proj = Offset(a.dx + ab.dx * t, a.dy + ab.dy * t);
  return (pt - proj).distance <= radius;
}

class EraseResult {
  final bool strokesChanged;
  final bool highlightsChanged;
  final bool linksChanged;

  const EraseResult({
    this.strokesChanged = false,
    this.highlightsChanged = false,
    this.linksChanged = false,
  });

  bool get changed => strokesChanged || highlightsChanged || linksChanged;
}

/// Erases ink strokes (whole or partial), PDF highlights, and DocLink anchor
/// marks intersecting [norm] on `(docId, page)`.
EraseResult eraseDocumentAnnotationsAt({
  required List<CanvasStroke> strokes,
  required List<PdfHighlight> highlights,
  required List<DocLink> docLinks,
  required String docId,
  required int page,
  required Offset norm,
  double strokeRadius = 0.045,
  double highlightTolerance = 0.012,
  bool partialInk = true,
  bool eraseHighlights = true,
  bool eraseLinks = false,
}) {
  var strokesChanged = false;
  final nextStrokes = <CanvasStroke>[];
  for (final s in strokes) {
    if (s.docId != docId || s.page != page) {
      nextStrokes.add(s);
      continue;
    }
    final res = eraseCanvasStroke(
      s,
      norm,
      strokeRadius,
      partial: partialInk,
    );
    if (res.length != 1 || !identical(res.first, s)) strokesChanged = true;
    nextStrokes.addAll(res);
  }
  if (strokesChanged) {
    strokes
      ..clear()
      ..addAll(nextStrokes);
  }

  var highlightsChanged = false;
  if (eraseHighlights && highlights.isNotEmpty) {
    final before = highlights.length;
    highlights.removeWhere((h) {
      if (h.docId != docId || h.page != page) return false;
      final rects = h.effectiveRects;
      return rects.any((r) => isPointNearRect(norm, r, tolerance: highlightTolerance));
    });
    highlightsChanged = highlights.length != before;
  }

  var linksChanged = false;
  if (eraseLinks && docLinks.isNotEmpty) {
    final before = docLinks.length;
    docLinks.removeWhere((l) {
      final matchesA = l.docAId == docId && l.pageA == page;
      final matchesB = l.docBId == docId && l.pageB == page;
      if (!matchesA && !matchesB) return false;
      // DocLinks currently anchor by page; only delete on explicit link-erase
      // within a generous page-edge badge zone so normal text erasing stays safe.
      return norm.dx > 0.88 && math.min(norm.dy, 1.0 - norm.dy) < 0.08;
    });
    linksChanged = docLinks.length != before;
  }

  return EraseResult(
    strokesChanged: strokesChanged,
    highlightsChanged: highlightsChanged,
    linksChanged: linksChanged,
  );
}

/// Erases freehand workspace ink strokes intersecting [worldPt] in [workspaceId].
bool eraseWorkspaceInkAt({
  required List<CanvasStroke> strokes,
  required String workspaceId,
  required Offset worldPt,
  double radius = 18.0,
  bool partialInk = true,
}) {
  var changed = false;
  final next = <CanvasStroke>[];
  for (final s in strokes) {
    if (s.docId != null || s.workspaceId != workspaceId) {
      next.add(s);
      continue;
    }
    final res = eraseCanvasStroke(
      s,
      worldPt,
      radius,
      partial: partialInk,
    );
    if (res.length != 1 || !identical(res.first, s)) changed = true;
    next.addAll(res);
  }
  if (changed) {
    strokes
      ..clear()
      ..addAll(next);
  }
  return changed;
}
