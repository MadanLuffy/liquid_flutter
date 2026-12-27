import 'dart:math' as math;
import 'dart:ui';

/// Pure geometry and text-range matching helpers shared by the document reader,
/// excerpt selection, highlights, and unit tests.

({int start, int end})? findJoinedRange(String joined, String snippet) {
  final clean = snippet.trim();
  if (clean.isEmpty || joined.isEmpty) return null;
  final lowerJoined = joined.toLowerCase();
  final lowerClean = clean.toLowerCase();
  final direct = lowerJoined.indexOf(lowerClean);
  if (direct >= 0) {
    return (start: direct, end: direct + clean.length);
  }
  final words = clean.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return null;
  final headCount = math.min(4, words.length);
  final headPat = words.take(headCount).map(RegExp.escape).join(r'\s+');
  final headMatch = RegExp(headPat, caseSensitive: false).firstMatch(joined);
  if (headMatch == null) return null;
  var end = headMatch.end;
  if (words.length > headCount) {
    final tailCount = math.min(3, words.length);
    final tailPat = words
        .sublist(words.length - tailCount)
        .map(RegExp.escape)
        .join(r'\s+');
    final tailMatch = RegExp(tailPat, caseSensitive: false)
        .firstMatch(joined.substring(headMatch.start));
    if (tailMatch != null) {
      end = headMatch.start + tailMatch.end;
    } else {
      end = math.min(joined.length, headMatch.start + clean.length + 12);
    }
  }
  return (start: headMatch.start, end: end.clamp(headMatch.start, joined.length));
}

Offset rotateNormPoint(Offset p, int quarterTurns) {
  switch (((quarterTurns % 4) + 4) % 4) {
    case 1:
      return Offset(1.0 - p.dy, p.dx);
    case 2:
      return Offset(1.0 - p.dx, 1.0 - p.dy);
    case 3:
      return Offset(p.dy, 1.0 - p.dx);
    default:
      return p;
  }
}

Offset unrotateNormPoint(Offset p, int quarterTurns) {
  switch (((quarterTurns % 4) + 4) % 4) {
    case 1:
      return Offset(p.dy, 1.0 - p.dx);
    case 2:
      return Offset(1.0 - p.dx, 1.0 - p.dy);
    case 3:
      return Offset(1.0 - p.dy, p.dx);
    default:
      return p;
  }
}

Rect boundsOfNormPoints(Iterable<Offset> pts) {
  var minX = 1.0;
  var maxX = 0.0;
  var minY = 1.0;
  var maxY = 0.0;
  var any = false;
  for (final p in pts) {
    any = true;
    if (p.dx < minX) minX = p.dx;
    if (p.dx > maxX) maxX = p.dx;
    if (p.dy < minY) minY = p.dy;
    if (p.dy > maxY) maxY = p.dy;
  }
  if (!any) return Rect.zero;
  return Rect.fromLTRB(minX, minY, maxX, maxY);
}

Rect rotateNormRect(Rect r, int quarterTurns) {
  if (((quarterTurns % 4) + 4) % 4 == 0) return r;
  return boundsOfNormPoints([
    rotateNormPoint(r.topLeft, quarterTurns),
    rotateNormPoint(r.topRight, quarterTurns),
    rotateNormPoint(r.bottomLeft, quarterTurns),
    rotateNormPoint(r.bottomRight, quarterTurns),
  ]);
}

Rect unrotateNormRect(Rect r, int quarterTurns) {
  if (((quarterTurns % 4) + 4) % 4 == 0) return r;
  return boundsOfNormPoints([
    unrotateNormPoint(r.topLeft, quarterTurns),
    unrotateNormPoint(r.topRight, quarterTurns),
    unrotateNormPoint(r.bottomLeft, quarterTurns),
    unrotateNormPoint(r.bottomRight, quarterTurns),
  ]);
}

/// Returns true when a normalized ink gesture forms a closed lasso loop
/// around text or an image region.
bool isClosedNormLoop(List<Offset> pts) {
  if (pts.length < 6) return false;
  final bounds = boundsOfNormPoints(pts);
  final span = math.max(bounds.width, bounds.height);
  final endDist = (pts.first - pts.last).distance;
  return bounds.width > 0.015 &&
      bounds.height > 0.008 &&
      span > 0.03 &&
      endDist < math.max(0.045, span * 0.6);
}

List<double> rectToNormList(Rect r) => [r.left, r.top, r.width, r.height];

Rect normListToRect(List<double> norm) => norm.length >= 4
    ? Rect.fromLTWH(norm[0], norm[1], norm[2], norm[3])
    : const Rect.fromLTWH(0.1, 0.2, 0.7, 0.05);

/// Computes the union bounding rect for a list of normalized `[x, y, w, h]` rects.
Rect unionNormRectLists(List<List<double>> rects) {
  if (rects.isEmpty) return Rect.zero;
  var minL = double.infinity;
  var minT = double.infinity;
  var maxR = double.negativeInfinity;
  var maxB = double.negativeInfinity;
  for (final r in rects) {
    if (r.length < 4) continue;
    final left = r[0];
    final top = r[1];
    final right = r[0] + r[2];
    final bottom = r[1] + r[3];
    if (left < minL) minL = left;
    if (top < minT) minT = top;
    if (right > maxR) maxR = right;
    if (bottom > maxB) maxB = bottom;
  }
  if (!minL.isFinite || !minT.isFinite) return Rect.zero;
  return Rect.fromLTRB(minL, minT, maxR, maxB);
}
