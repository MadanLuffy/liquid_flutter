import 'dart:math' as math;
import 'dart:ui';

import '../models/app_models.dart';

/// Represents a connectable card box in workspace world coordinates.
class LinkCardBox {
  final String id;
  final Rect rect;

  const LinkCardBox({required this.id, required this.rect});

  Offset get center => rect.center;

  /// Converts a world point into clamped relative fractions `(0..1, 0..1)`.
  ({double fx, double fy}) relativeFraction(Offset worldPt) {
    final fx = rect.width > 0
        ? ((worldPt.dx - rect.left) / rect.width).clamp(0.0, 1.0)
        : 0.5;
    final fy = rect.height > 0
        ? ((worldPt.dy - rect.top) / rect.height).clamp(0.0, 1.0)
        : 0.5;
    return (fx: fx, fy: fy);
  }

  /// Resolves a [LinkAnchor] back into world coordinates on this card.
  Offset resolveAnchor(LinkAnchor? anchor) {
    if (anchor == null || anchor.fx == null || anchor.fy == null) return center;
    return Offset(
      rect.left + anchor.fx!.clamp(0.0, 1.0) * rect.width,
      rect.top + anchor.fy!.clamp(0.0, 1.0) * rect.height,
    );
  }
}

class DetectedInkLink {
  final String fromId;
  final String toId;
  final LinkAnchor fromAnchor;
  final LinkAnchor toAnchor;

  const DetectedInkLink({
    required this.fromId,
    required this.toId,
    required this.fromAnchor,
    required this.toAnchor,
  });
}

/// Computes total polyline length in world units.
double strokePathLength(List<Offset> points) {
  var len = 0.0;
  for (var i = 1; i < points.length; i++) {
    len += (points[i] - points[i - 1]).distance;
  }
  return len;
}

/// Detects whether a freehand pen stroke is intended as an ink-link connecting
/// two distinct cards (mostly straight stroke starting near one card and ending
/// near another).
DetectedInkLink? detectInkLink({
  required List<Offset> points,
  required List<LinkCardBox> cards,
  double minLength = 24.0,
  double minStraightness = 0.80,
  double hitPadding = 26.0,
}) {
  if (points.length < 2 || cards.length < 2) return null;
  final start = points.first;
  final end = points.last;
  final chord = (end - start).distance;
  if (chord < minLength) return null;
  final total = strokePathLength(points);
  if (total <= 0 || chord / total < minStraightness) return null;

  LinkCardBox? findNear(Offset pt) {
    LinkCardBox? best;
    var bestDist = double.infinity;
    for (final c in cards) {
      if (!c.rect.inflate(hitPadding).contains(pt)) continue;
      final d = (c.center - pt).distance;
      if (d < bestDist) {
        bestDist = d;
        best = c;
      }
    }
    return best;
  }

  final from = findNear(start);
  final to = findNear(end);
  if (from == null || to == null || from.id == to.id) return null;

  final rf = from.relativeFraction(start);
  final rt = to.relativeFraction(end);
  return DetectedInkLink(
    fromId: from.id,
    toId: to.id,
    fromAnchor: LinkAnchor(kind: 'card', id: from.id, fx: rf.fx, fy: rf.fy),
    toAnchor: LinkAnchor(kind: 'card', id: to.id, fx: rt.fx, fy: rt.fy),
  );
}

/// Softly fades links that span very large distances on the infinite canvas.
double linkFadeOpacity(double distance, {bool selected = false}) {
  if (selected) return 1.0;
  if (distance <= 700) return 0.78;
  final t = ((distance - 700) / 1400).clamp(0.0, 1.0);
  return (0.78 - t * 0.48).clamp(0.28, 0.78);
}

/// Builds a smooth horizontal-biased cubic Bezier curve between [a] and [b].
Path buildConnectionCurve(Offset a, Offset b) {
  final dx = (b.dx - a.dx).abs();
  final pull = math.max(36.0, dx * 0.42);
  final sign = b.dx >= a.dx ? 1.0 : -1.0;
  return Path()
    ..moveTo(a.dx, a.dy)
    ..cubicTo(
      a.dx + pull * sign,
      a.dy,
      b.dx - pull * sign,
      b.dy,
      b.dx,
      b.dy,
    );
}

/// Draws a dashed version of [path] onto [canvas].
void drawDashedPath(
  Canvas canvas,
  Path path,
  Paint paint, {
  double dash = 6.0,
  double gap = 4.0,
}) {
  for (final metric in path.computeMetrics()) {
    var d = 0.0;
    while (d < metric.length) {
      final end = math.min(d + dash, metric.length);
      canvas.drawPath(metric.extractPath(d, end), paint);
      d += dash + gap;
    }
  }
}
