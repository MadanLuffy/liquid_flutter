import 'dart:math' as math;
import 'dart:ui';

enum SnapShape { line, arrow, box, circle }

class RecognizedShape {
  final SnapShape shape;
  final List<Offset> points;

  const RecognizedShape({required this.shape, required this.points});
}

double _pathLength(List<Offset> points) {
  var len = 0.0;
  for (var i = 1; i < points.length; i++) {
    len += (points[i] - points[i - 1]).distance;
  }
  return len;
}

double _polygonArea(List<Offset> points) {
  var a = 0.0;
  for (var i = 0; i < points.length; i++) {
    final p = points[i];
    final q = points[(i + 1) % points.length];
    a += p.dx * q.dy - q.dx * p.dy;
  }
  return a.abs() * 0.5;
}

Rect _boundsOf(List<Offset> points) {
  var minX = double.infinity;
  var minY = double.infinity;
  var maxX = double.negativeInfinity;
  var maxY = double.negativeInfinity;
  for (final p in points) {
    if (p.dx < minX) minX = p.dx;
    if (p.dy < minY) minY = p.dy;
    if (p.dx > maxX) maxX = p.dx;
    if (p.dy > maxY) maxY = p.dy;
  }
  return Rect.fromLTRB(minX, minY, maxX, maxY);
}

List<Offset> _arrowHead(Offset from, Offset tip, double size) {
  final angle = math.atan2(tip.dy - from.dy, tip.dx - from.dx);
  const spread = math.pi / 7;
  Offset barb(double a) => Offset(
        tip.dx - math.cos(a) * size,
        tip.dy - math.sin(a) * size,
      );
  return [tip, barb(angle - spread), tip, barb(angle + spread)];
}

/// Resamples a polyline evenly every [step] units.
List<Offset> resamplePolyline(List<Offset> points, double step) {
  if (points.length < 2 || step <= 0) return List<Offset>.of(points);
  final out = <Offset>[points.first];
  var carry = 0.0;
  for (var i = 1; i < points.length; i++) {
    final a = points[i - 1];
    final b = points[i];
    final seg = (b - a).distance;
    if (seg < 1e-6) continue;
    var t = step - carry;
    while (t <= seg) {
      final frac = t / seg;
      out.add(Offset(a.dx + (b.dx - a.dx) * frac, a.dy + (b.dy - a.dy) * frac));
      t += step;
    }
    carry = seg - (t - step);
  }
  final last = points.last;
  if ((out.last - last).distance > step * 0.25) out.add(last);
  return out;
}

/// Pure-Dart port of `liquidtt/src/lib/shapeSnap.ts`. Recognizes rough pen
/// strokes as clean `line`, `arrow`, `box`, or `circle` shapes.
RecognizedShape? recognizeShape(List<Offset> points) {
  if (points.length < 4) return null;
  final total = _pathLength(points);
  if (total < 24) return null;
  final start = points.first;
  final end = points.last;
  final box = _boundsOf(points);
  final closed = (start - end).distance < total * 0.18 &&
      math.min(box.width, box.height) > total * 0.08;

  if (!closed) {
    if ((start - end).distance / total > 0.92) {
      return RecognizedShape(shape: SnapShape.line, points: [start, end]);
    }
    var tipIndex = 0;
    var bestDist = 0.0;
    for (var i = 1; i < points.length; i++) {
      final d = (points[i] - start).distance;
      if (d > bestDist) {
        bestDist = d;
        tipIndex = i;
      }
    }
    final tip = points[tipIndex];
    final shaft = (tip - start).distance;
    final shaftPath = _pathLength(points.sublist(0, tipIndex + 1));
    final head = points.sublist(tipIndex);
    var headSpan = 0.0;
    for (final p in head) {
      final d = (p - tip).distance;
      if (d > headSpan) headSpan = d;
    }
    if (tipIndex < points.length - 2 &&
        shaftPath > 0 &&
        shaft / shaftPath > 0.9 &&
        _pathLength(head) > total * 0.08 &&
        headSpan < shaft * 0.45) {
      return RecognizedShape(
        shape: SnapShape.arrow,
        points: [start, ..._arrowHead(start, tip, math.max(headSpan, shaft * 0.12))],
      );
    }
    return null;
  }

  final boxArea = box.width * box.height;
  if (boxArea <= 0) return null;
  final fill = _polygonArea(points) / boxArea;

  if (fill > 0.80) {
    return RecognizedShape(
      shape: SnapShape.box,
      points: [
        box.topLeft,
        box.topRight,
        box.bottomRight,
        box.bottomLeft,
        box.topLeft,
      ],
    );
  }

  if (fill > 0.58 && fill <= 0.86) {
    final c = box.center;
    final rx = box.width * 0.5;
    final ry = box.height * 0.5;
    const steps = 32;
    final circlePts = <Offset>[];
    for (var i = 0; i <= steps; i++) {
      final theta = (i / steps) * math.pi * 2;
      circlePts.add(Offset(c.dx + math.cos(theta) * rx, c.dy + math.sin(theta) * ry));
    }
    return RecognizedShape(shape: SnapShape.circle, points: circlePts);
  }

  return null;
}
