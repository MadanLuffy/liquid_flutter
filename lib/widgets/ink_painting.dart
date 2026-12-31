import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';

import '../models/app_models.dart'
    show
        CanvasStroke,
        InkPointData,
        NotebookShape,
        NotebookStroke,
        ShapeKind;
import '../theme/app_theme.dart';

/// Builds a smoothed path through [pts] using midpoint quadratic Bézier
/// segments. This removes the visible polygon corners of straight `lineTo`
/// polylines and keeps live ink fluid while a pen is moving.
Path buildSmoothInkPath(
  List<Offset> pts, {
  double scaleX = 1.0,
  double scaleY = 1.0,
}) {
  final path = Path();
  if (pts.isEmpty) return path;

  Offset at(int i) => Offset(pts[i].dx * scaleX, pts[i].dy * scaleY);

  final first = at(0);
  path.moveTo(first.dx, first.dy);
  if (pts.length == 1) {
    // Emit a tiny segment so round-capped strokes render an immediate dot on tap.
    path.lineTo(first.dx + 0.01, first.dy);
    return path;
  }
  if (pts.length == 2) {
    final second = at(1);
    path.lineTo(second.dx, second.dy);
    return path;
  }

  // Smooth the first segment into the first midpoint.
  final p1 = at(1);
  path.lineTo((first.dx + p1.dx) * 0.5, (first.dy + p1.dy) * 0.5);

  for (var i = 1; i < pts.length - 1; i++) {
    final cur = at(i);
    final next = at(i + 1);
    final mid = Offset(
      (cur.dx + next.dx) * 0.5,
      (cur.dy + next.dy) * 0.5,
    );
    path.quadraticBezierTo(cur.dx, cur.dy, mid.dx, mid.dy);
  }
  final last = at(pts.length - 1);
  path.lineTo(last.dx, last.dy);
  return path;
}

// ---------------------------------------------------------------------------
// Pressure-aware variable-width ink
// ---------------------------------------------------------------------------

/// Converts a raw [PointerEvent] pressure reading into a normalized 0..1 value,
/// or returns null when the device has no real pressure hardware (mouse,
/// trackpad, many touchscreens) so callers can fall back to velocity.
double? normalizedPointerPressure(PointerEvent e) {
  if (e.kind == PointerDeviceKind.mouse ||
      e.kind == PointerDeviceKind.trackpad) {
    return null;
  }
  final range = e.pressureMax - e.pressureMin;
  if (range <= 0.001 || e.pressureMax <= 0.001) return null;
  final p = (e.pressure - e.pressureMin) / range;
  if (!p.isFinite) return null;
  return p.clamp(0.0, 1.0);
}

/// Maps normalized pressure to a stroke-width multiplier. Pressure 0.5 keeps
/// roughly the nominal width; light touches thin out, firm presses broaden.
double inkWidthFactor(double pressure) {
  final p = pressure.clamp(0.0, 1.0);
  return (0.42 + 1.0 * p).clamp(0.32, 1.42);
}

bool _hasPressureVariation(List<double>? pressures) {
  if (pressures == null || pressures.isEmpty) return false;
  var lo = pressures.first;
  var hi = pressures.first;
  for (final p in pressures) {
    if (p < lo) lo = p;
    if (p > hi) hi = p;
  }
  return (hi - lo).abs() > 0.025;
}

class _RibbonSample {
  final Offset point;
  final double pressure;
  const _RibbonSample(this.point, this.pressure);
}

double _lerpDouble(double a, double b, double t) => a + (b - a) * t;

/// Samples the midpoint-quadratic smoothing spline into a dense centerline with
/// interpolated pressure values, so the variable-width ribbon curves smoothly.
List<_RibbonSample> _sampleCenterline(
  List<Offset> pts,
  List<double>? pressures,
  double scaleX,
  double scaleY,
) {
  final n = pts.length;
  final p = List<double>.generate(
    n,
    (i) => pressures != null && i < pressures.length
        ? pressures[i].clamp(0.0, 1.0)
        : 0.6,
  );
  Offset s(int i) => Offset(pts[i].dx * scaleX, pts[i].dy * scaleY);
  Offset mid(int a, int b) {
    final pa = s(a), pb = s(b);
    return Offset((pa.dx + pb.dx) * 0.5, (pa.dy + pb.dy) * 0.5);
  }

  final out = <_RibbonSample>[];
  if (n == 1) {
    out.add(_RibbonSample(s(0), p[0]));
    return out;
  }
  if (n == 2) {
    out.add(_RibbonSample(s(0), p[0]));
    out.add(_RibbonSample(s(1), p[1]));
    return out;
  }

  // p0 -> midpoint(p0, p1)
  final a0 = s(0);
  final m01 = mid(0, 1);
  final pm01 = (p[0] + p[1]) * 0.5;
  out.add(_RibbonSample(a0, p[0]));
  final firstLen = (m01 - a0).distance;
  if (firstLen > 3.0) {
    out.add(_RibbonSample(Offset.lerp(a0, m01, 0.5)!, _lerpDouble(p[0], pm01, 0.5)));
  }
  out.add(_RibbonSample(m01, pm01));

  for (var i = 1; i < n - 1; i++) {
    final c = s(i);
    final end = mid(i, i + 1);
    final start = mid(i - 1, i);
    final ctrlLen = (c - start).distance + (end - c).distance;
    final steps = (ctrlLen / 5.0).ceil().clamp(2, 6);
    final pStart = (p[i - 1] + p[i]) * 0.5;
    final pEnd = (p[i] + p[i + 1]) * 0.5;
    for (var k = 1; k <= steps; k++) {
      final t = k / steps;
      final mt = 1 - t;
      final pos =
          start * (mt * mt) + c * (2 * mt * t) + end * (t * t);
      final pr = pStart * (mt * mt) + p[i] * (2 * mt * t) + pEnd * (t * t);
      out.add(_RibbonSample(pos, pr.clamp(0.0, 1.0)));
    }
  }

  // midpoint(p(n-2), p(n-1)) -> p(n-1)
  final mn = mid(n - 2, n - 1);
  final pmn = (p[n - 2] + p[n - 1]) * 0.5;
  final last = s(n - 1);
  final lastLen = (last - mn).distance;
  if (lastLen > 3.0) {
    out.add(
      _RibbonSample(Offset.lerp(mn, last, 0.5)!, _lerpDouble(pmn, p[n - 1], 0.5)),
    );
  }
  out.add(_RibbonSample(last, p[n - 1]));
  return out;
}

/// Builds a filled variable-width ribbon around the smoothed stroke centerline.
///
/// Width follows pressure (via [inkWidthFactor]) with a gentle start/end taper
/// and rounded caps, which is what gives Apple Pencil writing its natural look.
Path buildTaperedInkPath(
  List<Offset> pts, {
  required double width,
  List<double>? pressures,
  double scaleX = 1.0,
  double scaleY = 1.0,
  bool taper = true,
}) {
  final path = Path();
  if (pts.isEmpty) return path;
  if (pts.length == 1) {
    final c = Offset(pts[0].dx * scaleX, pts[0].dy * scaleY);
    final w = width * inkWidthFactor(pressures?.first ?? 0.6) * 0.5;
    path.addOval(Rect.fromCircle(center: c, radius: w));
    return path;
  }

  final samples = _sampleCenterline(pts, pressures, scaleX, scaleY);
  final m = samples.length;
  if (m < 2) return path;

  // Cumulative arc length for tapering.
  final cumulative = List<double>.filled(m, 0);
  for (var i = 1; i < m; i++) {
    cumulative[i] = cumulative[i - 1] + (samples[i].point - samples[i - 1].point).distance;
  }
  final total = cumulative.last;
  if (total <= 0.001) {
    final w = width * inkWidthFactor(samples.first.pressure) * 0.5;
    path.addOval(Rect.fromCircle(center: samples.first.point, radius: w));
    return path;
  }

  final startTaper = taper ? math.min(total * 0.22, math.max(3.0, width * 1.4)) : 0.0;
  final endTaper = taper ? math.min(total * 0.34, math.max(5.0, width * 2.4)) : 0.0;

  double taperFactor(int i) {
    final d = cumulative[i];
    var f = 1.0;
    if (startTaper > 0 && d < startTaper) {
      final t = (d / startTaper).clamp(0.0, 1.0);
      f *= 0.42 + 0.58 * math.sqrt(t);
    }
    if (endTaper > 0 && total - d < endTaper) {
      final t = ((total - d) / endTaper).clamp(0.0, 1.0);
      f *= 0.3 + 0.7 * math.sqrt(t);
    }
    return f;
  }

  final left = <Offset>[];
  final right = <Offset>[];
  final halfWidths = List<double>.filled(m, 0);
  final tangents = List<Offset>.filled(m, const Offset(1, 0));

  for (var i = 0; i < m; i++) {
    final prev = samples[i == 0 ? 0 : i - 1].point;
    final next = samples[i == m - 1 ? m - 1 : i + 1].point;
    var tx = next.dx - prev.dx;
    var ty = next.dy - prev.dy;
    final len = math.sqrt(tx * tx + ty * ty);
    if (len > 1e-6) {
      tx /= len;
      ty /= len;
    } else {
      tx = 1;
      ty = 0;
    }
    final t = Offset(tx, ty);
    tangents[i] = t;
    final nx = -ty;
    final ny = tx;
    final halfW = math.max(
          0.35,
          width * 0.5 * inkWidthFactor(samples[i].pressure) * taperFactor(i),
        );
    halfWidths[i] = halfW;
    final c = samples[i].point;
    left.add(Offset(c.dx + nx * halfW, c.dy + ny * halfW));
    right.add(Offset(c.dx - nx * halfW, c.dy - ny * halfW));
  }

  path.moveTo(left.first.dx, left.first.dy);
  for (var i = 1; i < m; i++) {
    path.lineTo(left[i].dx, left[i].dy);
  }

  // End cap: semicircle from left to right through the forward tangent.
  const capSteps = 6;
  final endT = tangents.last;
  final endN = Offset(-endT.dy, endT.dx);
  final endC = samples.last.point;
  final endHw = halfWidths.last;
  for (var k = 1; k <= capSteps; k++) {
    final a = math.pi * k / capSteps;
    final ox = endN.dx * math.cos(a) + endT.dx * math.sin(a);
    final oy = endN.dy * math.cos(a) + endT.dy * math.sin(a);
    path.lineTo(endC.dx + ox * endHw, endC.dy + oy * endHw);
  }

  for (var i = m - 2; i >= 0; i--) {
    path.lineTo(right[i].dx, right[i].dy);
  }

  // Start cap: semicircle from right back to left through the backward tangent.
  final startT = tangents.first;
  final startN = Offset(-startT.dy, startT.dx);
  final startC = samples.first.point;
  final startHw = halfWidths.first;
  for (var k = 1; k < capSteps; k++) {
    final a = math.pi * k / capSteps;
    final ox = -startN.dx * math.cos(a) - startT.dx * math.sin(a);
    final oy = -startN.dy * math.cos(a) - startT.dy * math.sin(a);
    path.lineTo(startC.dx + ox * startHw, startC.dy + oy * startHw);
  }

  path.close();
  return path;
}

/// Paints one committed or live stroke consistently across PDF pages, the
/// workspace canvas and notebook pages: flat square-capped highlighters plus
/// pressure-sensitive tapered pen/marker/pencil ribbons.
void paintInkStroke(
  Canvas canvas, {
  required List<Offset> points,
  required Color color,
  required double width,
  List<double>? pressures,
  bool highlighter = false,
  double highlighterAlpha = 0.34,
  double scaleX = 1.0,
  double scaleY = 1.0,
  bool squareCap = false,
  bool usePressure = true,
  bool forceTaper = false,
  bool multiplyHighlighter = false,
  double inkAlpha = 1.0,
  InkPathCache? pathCache,
  String? pathCacheKey,
}) {
  if (points.isEmpty) return;
  final baseColor = highlighter
      ? color.withValues(alpha: highlighterAlpha)
      : color.withValues(alpha: inkAlpha);
  final blend = highlighter && multiplyHighlighter ? BlendMode.multiply : null;

  if (points.length == 1) {
    final c = Offset(points[0].dx * scaleX, points[0].dy * scaleY);
    final factor = usePressure && !highlighter
        ? inkWidthFactor(pressures?.first ?? 0.6)
        : 1.0;
    final paint = Paint()
      ..color = baseColor
      ..style = PaintingStyle.fill;
    if (blend != null) paint.blendMode = blend;
    canvas.drawCircle(c, math.max(0.4, width * 0.5 * factor), paint);
    return;
  }

  final wantsTaper = usePressure &&
      !highlighter &&
      (forceTaper ||
          (pressures != null &&
              pressures.length == points.length &&
              _hasPressureVariation(pressures)));

  if (wantsTaper) {
    Path build() => buildTaperedInkPath(
          points,
          width: width,
          pressures: pressures,
          scaleX: scaleX,
          scaleY: scaleY,
        );
    final path = pathCache != null && pathCacheKey != null
        ? pathCache.fetch(pathCacheKey, build)
        : build();
    canvas.drawPath(
      path,
      Paint()
        ..color = baseColor
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );
    return;
  }

  Path buildSmooth() =>
      buildSmoothInkPath(points, scaleX: scaleX, scaleY: scaleY);
  final path = pathCache != null && pathCacheKey != null
      ? pathCache.fetch(pathCacheKey, buildSmooth)
      : buildSmooth();
  final paint = Paint()
    ..color = baseColor
    ..strokeWidth = width
    ..style = PaintingStyle.stroke
    ..strokeCap = (highlighter && squareCap) ? StrokeCap.square : StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..isAntiAlias = true;
  if (blend != null) paint.blendMode = blend;
  canvas.drawPath(path, paint);
}

// ---------------------------------------------------------------------------
// Partial eraser geometry
// ---------------------------------------------------------------------------

class InkRun {
  final List<Offset> points;
  final List<double> pressures;
  const InkRun(this.points, this.pressures);
}

double _pointSegmentDistSq(Offset p, Offset a, Offset b) {
  final dx = b.dx - a.dx;
  final dy = b.dy - a.dy;
  final lenSq = dx * dx + dy * dy;
  if (lenSq <= 1e-12) {
    final px = p.dx - a.dx, py = p.dy - a.dy;
    return px * px + py * py;
  }
  final t = (((p.dx - a.dx) * dx + (p.dy - a.dy) * dy) / lenSq).clamp(0.0, 1.0);
  final cx = a.dx + dx * t, cy = a.dy + dy * t;
  final px = p.dx - cx, py = p.dy - cy;
  return px * px + py * py;
}

/// Fast reject: does the bounding box intersect the eraser circle's box?
bool boundsMayHitCircle(Rect bounds, Offset center, double radius) {
  return bounds.left <= center.dx + radius &&
      bounds.right >= center.dx - radius &&
      bounds.top <= center.dy + radius &&
      bounds.bottom >= center.dy - radius;
}

/// Returns true when any point or segment of the polyline lies inside [radius].
bool polylineHitsCircle(
  List<Offset> pts,
  Offset center,
  double radius, {
  Rect? bounds,
}) {
  if (pts.isEmpty) return false;
  if (bounds != null && !boundsMayHitCircle(bounds, center, radius)) {
    return false;
  }
  final r2 = radius * radius;
  if (pts.length == 1) {
    final d = pts[0] - center;
    return d.dx * d.dx + d.dy * d.dy <= r2;
  }
  for (var i = 0; i < pts.length - 1; i++) {
    if (_pointSegmentDistSq(center, pts[i], pts[i + 1]) <= r2) return true;
  }
  return false;
}

Offset _lerpOffset(Offset a, Offset b, double t) =>
    Offset(a.dx + (b.dx - a.dx) * t, a.dy + (b.dy - a.dy) * t);

/// Splits a polyline around the eraser circle, clipping each segment exactly at
/// the circle boundary. Returns the remaining runs (empty when fully erased).
List<InkRun> erasePolylineRuns(
  List<Offset> pts,
  Offset center,
  double radius, {
  List<double>? pressures,
}) {
  if (pts.isEmpty) return const [];
  final hasPressures = pressures != null && pressures.length == pts.length;
  double pr(int i) => hasPressures ? pressures[i] : 0.6;

  if (pts.length == 1) {
    final d = pts[0] - center;
    if (d.dx * d.dx + d.dy * d.dy <= radius * radius) return const [];
    return [InkRun([pts[0]], [pr(0)])];
  }

  final runs = <InkRun>[];
  var runPts = <Offset>[];
  var runPr = <double>[];

  void flush() {
    if (runPts.length >= 2) {
      runs.add(InkRun(runPts, runPr));
    }
    runPts = <Offset>[];
    runPr = <double>[];
  }

  void appendPoint(Offset p, double pressure, {required bool continuous}) {
    if (!continuous) flush();
    if (runPts.isEmpty) {
      runPts.add(p);
      runPr.add(pressure);
      return;
    }
    final last = runPts.last;
    if ((last - p).distanceSquared < 1e-8) return;
    runPts.add(p);
    runPr.add(pressure);
  }

  final r2 = radius * radius;
  for (var i = 0; i < pts.length - 1; i++) {
    final a = pts[i];
    final b = pts[i + 1];
    final p0 = pr(i);
    final p1 = pr(i + 1);
    final dx = b.dx - a.dx;
    final dy = b.dy - a.dy;
    final fx = a.dx - center.dx;
    final fy = a.dy - center.dy;
    final aa = dx * dx + dy * dy;

    // Find removed interval [inStart, inEnd] inside the circle along t in 0..1.
    double? inStart;
    double? inEnd;
    if (aa <= 1e-12) {
      if (fx * fx + fy * fy <= r2) {
        inStart = 0.0;
        inEnd = 1.0;
      }
    } else {
      final bb = 2 * (fx * dx + fy * dy);
      final cc = fx * fx + fy * fy - r2;
      final disc = bb * bb - 4 * aa * cc;
      if (disc > 0) {
        final sq = math.sqrt(disc);
        final t1 = (-bb - sq) / (2 * aa);
        final t2 = (-bb + sq) / (2 * aa);
        final lo = math.max(0.0, t1);
        final hi = math.min(1.0, t2);
        if (hi > lo) {
          inStart = lo;
          inEnd = hi;
        } else if (t2 <= 0 && t1 <= 0) {
          // both endpoints before intersection
        } else if (t1 >= 1 && t2 >= 1) {
          // intersection past segment
        } else if (cc <= 0 && lo >= hi) {
          inStart = 0.0;
          inEnd = 1.0;
        }
      } else if (cc <= 0) {
        // Segment entirely within circle.
        inStart = 0.0;
        inEnd = 1.0;
      }
    }

    if (inStart == null || inEnd == null) {
      // Whole segment survives. Continue the current run if it ended here.
      final continuous = runPts.isNotEmpty && (runPts.last - a).distanceSquared < 1e-6;
      if (!continuous) {
        appendPoint(a, p0, continuous: false);
      }
      appendPoint(b, p1, continuous: true);
      continue;
    }

    // Kept portion before the erased interval.
    if (inStart > 1e-6) {
      final continuous = runPts.isNotEmpty && (runPts.last - a).distanceSquared < 1e-6;
      final endP = _lerpOffset(a, b, inStart);
      final endPr = p0 + (p1 - p0) * inStart;
      if (!continuous) appendPoint(a, p0, continuous: false);
      appendPoint(endP, endPr, continuous: true);
    }
    // Erased middle: break the run.
    flush();

    // Kept portion after the erased interval.
    if (inEnd < 1 - 1e-6) {
      final startP = _lerpOffset(a, b, inEnd);
      final startPr = p0 + (p1 - p0) * inEnd;
      appendPoint(startP, startPr, continuous: false);
      appendPoint(b, p1, continuous: true);
    }
  }

  flush();
  if (runs.isEmpty) {
    // A stroke reduced to a single surviving point still deserves to remain
    // if the original stroke was a dot/tap; otherwise drop stray specks.
    return const [];
  }
  return runs;
}

/// Applies whole-stroke or partial erase to a [CanvasStroke]. Returns the
/// surviving replacement strokes. If untouched, returns `[stroke]` itself.
List<CanvasStroke> eraseCanvasStroke(
  CanvasStroke stroke,
  Offset center,
  double radius, {
  bool partial = true,
}) {
  if (stroke.points.isEmpty) return [stroke];
  if (!boundsMayHitCircle(stroke.bounds, center, radius)) return [stroke];
  if (!partial) {
    if (!polylineHitsCircle(stroke.points, center, radius, bounds: stroke.bounds)) {
      return [stroke];
    }
    return const [];
  }
  // Exact clipping pass (also acts as the hit test).
  if (!polylineHitsCircle(stroke.points, center, radius, bounds: stroke.bounds)) {
    return [stroke];
  }
  final runs = erasePolylineRuns(
    stroke.points,
    center,
    radius,
    pressures: stroke.pressures,
  );
  if (runs.isEmpty) return const [];
  if (runs.length == 1 &&
      runs.first.points.length == stroke.points.length &&
      stroke.points.isNotEmpty &&
      (runs.first.points.first - stroke.points.first).distanceSquared < 1e-8 &&
      (runs.first.points.last - stroke.points.last).distanceSquared < 1e-8) {
    return [stroke];
  }
  var first = true;
  final out = <CanvasStroke>[];
  for (final run in runs) {
    out.add(
      CanvasStroke(
        id: first ? stroke.id : null,
        points: run.points,
        pressures: stroke.pressures == null ? null : run.pressures,
        color: stroke.color,
        width: stroke.width,
        highlighter: stroke.highlighter,
        docId: stroke.docId,
        page: stroke.page,
        workspaceId: stroke.workspaceId,
      ),
    );
    first = false;
  }
  return out;
}

/// Applies whole-stroke or partial erase to a [NotebookStroke].
List<NotebookStroke> eraseNotebookStroke(
  NotebookStroke stroke,
  Offset center,
  double radius, {
  bool partial = true,
}) {
  if (stroke.points.isEmpty) return [stroke];
  final pts = stroke.points.map((p) => p.offset).toList();
  if (!boundsMayHitCircle(stroke.bounds, center, radius)) return [stroke];
  if (!polylineHitsCircle(pts, center, radius, bounds: stroke.bounds)) {
    return [stroke];
  }
  if (!partial) return const [];
  final pressures = stroke.points.map((p) => p.pressure).toList();
  final runs = erasePolylineRuns(pts, center, radius, pressures: pressures);
  if (runs.isEmpty) return const [];
  var first = true;
  final out = <NotebookStroke>[];
  for (final run in runs) {
    out.add(
      NotebookStroke(
        id: first ? stroke.id : null,
        points: [
          for (var i = 0; i < run.points.length; i++)
            InkPointData(run.points[i], run.pressures[i]),
        ],
        color: stroke.color,
        width: stroke.width,
        highlighter: stroke.highlighter,
        tip: stroke.tip,
      ),
    );
    first = false;
  }
  return out;
}

// ---------------------------------------------------------------------------
// Live stroke controller & painter
// ---------------------------------------------------------------------------

/// Holds the in-progress stroke / shape / lasso / marquee for a drawing
/// surface. Listeners are only the live ink [CustomPainter]s, so a pen move
/// repaints just the ink layer without rebuilding the screen widget tree.
class LiveInkController extends ChangeNotifier {
  final List<Offset> points = <Offset>[];
  final List<double> pressures = <double>[];
  final List<Offset> lassoPoints = <Offset>[];

  /// Optional target scoping (e.g. PDF docId + page) so every visible page can
  /// keep its [LiveInkPainter] mounted without calling `setState` on pen down.
  String? targetDocId;
  int? targetPage;

  Color color = const Color(0xFF152238);
  double width = 3.0;
  bool highlighter = false;
  String tip = 'pen';

  /// Adaptive EMA stabilization. Low lag at speed, steady when writing slowly.
  bool smoothingEnabled = true;

  /// Latest raw, unfiltered sample for the sub-frame nib preview dot.
  Offset? rawPoint;
  double rawPressure = 0.6;

  /// Hover cursor (Apple Pencil hover / mouse) in the controller's coordinate
  /// space, plus the ring radius for eraser or pen previews.
  Offset? hoverPoint;
  double hoverRadius = 9.0;

  Offset? shapeStart;
  Offset? shapeEnd;
  ShapeKind shapeKind = ShapeKind.rectangle;

  Offset? marqueeStart;
  Offset? marqueeEnd;

  Offset _lastRawInput = Offset.zero;
  int _lastSampleMs = 0;
  bool _hasRealPressure = false;

  bool get isDrawing => points.isNotEmpty;

  bool get isActive =>
      points.isNotEmpty ||
      lassoPoints.isNotEmpty ||
      shapeStart != null ||
      marqueeStart != null;

  bool matchesTarget(String? docId, int? page) =>
      targetDocId == docId && targetPage == page;

  void beginStroke(
    Offset p, {
    required Color color,
    required double width,
    required bool highlighter,
    String tip = 'pen',
    String? docId,
    int? page,
    double? pressure,
  }) {
    targetDocId = docId;
    targetPage = page;
    points
      ..clear()
      ..add(p);
    final initialPressure = (pressure ?? 0.55).clamp(0.05, 1.0);
    pressures
      ..clear()
      ..add(initialPressure);
    rawPoint = p;
    rawPressure = initialPressure;
    _lastRawInput = p;
    _lastSampleMs = DateTime.now().millisecondsSinceEpoch;
    _hasRealPressure = pressure != null;
    this.color = color;
    this.width = width;
    this.highlighter = highlighter;
    this.tip = tip;
    notifyListeners();
  }

  /// Appends [p] while filtering sub-pixel jitter ([minDistance]) and applying
  /// speed-adaptive stabilization. [pressure] should be the normalized pointer
  /// pressure, or null to use velocity fallback (mouse/trackpad/no hardware).
  void addPoint(
    Offset p, {
    double minDistance = 0.0,
    double? pressure,
  }) {
    if (points.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final dt = math.max(1, now - _lastSampleMs);
    _lastSampleMs = now;

    final rawDx = p.dx - _lastRawInput.dx;
    final rawDy = p.dy - _lastRawInput.dy;
    final distSq = rawDx * rawDx + rawDy * rawDy;
    final minSq = minDistance > 0 ? minDistance * minDistance : 1e-10;
    rawPoint = p;
    if (distSq < minSq) {
      return;
    }

    final rawDist = math.sqrt(distSq);
    // In normalized PDF space (0..1), scale distance to approximate page pixels
    // so velocity-based smoothing and pressure fallback stay responsive.
    final isNormalized = minDistance > 0 && minDistance < 0.01;
    final pxDist = isNormalized ? rawDist * 700.0 : rawDist;
    final speed = pxDist / dt; // approximate logical px per ms
    double targetPressure;
    if (pressure != null) {
      _hasRealPressure = true;
      targetPressure = pressure.clamp(0.05, 1.0);
    } else if (_hasRealPressure) {
      targetPressure = rawPressure;
    } else {
      // Fast strokes taper, slow deliberate strokes are fuller.
      targetPressure = (0.95 - (speed / 2.2).clamp(0.0, 0.55)).clamp(0.3, 1.0);
    }
    final smoothedPressure =
        (rawPressure + (targetPressure - rawPressure) * 0.42).clamp(0.05, 1.0);
    rawPressure = smoothedPressure;
    _lastRawInput = p;

    var out = p;
    if (smoothingEnabled) {
      final prev = points.last;
      // Fast movement -> follow raw input closely; slow movement -> filter more.
      final alpha = (0.52 + speed * 0.48).clamp(0.52, 0.96);
      out = Offset(
        prev.dx + (p.dx - prev.dx) * alpha,
        prev.dy + (p.dy - prev.dy) * alpha,
      );
      final fdx = out.dx - prev.dx;
      final fdy = out.dy - prev.dy;
      final minFilteredSq = isNormalized ? minSq : 0.0025;
      if (fdx * fdx + fdy * fdy < minFilteredSq) {
        return;
      }
    }
    points.add(out);
    pressures.add(smoothedPressure);
    notifyListeners();
  }

  /// Clears the live stroke and returns its points for committing.
  List<Offset> takeStroke() => takeStrokeDetailed().points;

  /// Returns both points and matching pressures, then clears the live stroke.
  ({List<Offset> points, List<double> pressures}) takeStrokeDetailed() {
    final outPts = List<Offset>.of(points);
    final outPr = List<double>.of(pressures);
    points.clear();
    pressures.clear();
    rawPoint = null;
    if (!isActive) {
      targetDocId = null;
      targetPage = null;
    }
    notifyListeners();
    return (points: outPts, pressures: outPr);
  }

  void cancelStroke() {
    if (points.isEmpty) return;
    points.clear();
    pressures.clear();
    rawPoint = null;
    if (!isActive) {
      targetDocId = null;
      targetPage = null;
    }
    notifyListeners();
  }

  /// Updates the hover preview ring (pass null when the pointer leaves).
  void setHover(Offset? p, {double radius = 9.0}) {
    if (hoverPoint == p && (p == null || hoverRadius == radius)) return;
    hoverPoint = p;
    hoverRadius = radius;
    notifyListeners();
  }

  void beginShape(
    Offset p,
    ShapeKind kind, {
    required Color color,
    required double width,
  }) {
    shapeStart = p;
    shapeEnd = p;
    shapeKind = kind;
    this.color = color;
    this.width = width;
    highlighter = false;
    tip = 'pen';
    notifyListeners();
  }

  void updateShape(Offset p) {
    if (shapeStart == null) return;
    shapeEnd = p;
    notifyListeners();
  }

  void clearShape() {
    if (shapeStart == null && shapeEnd == null) return;
    shapeStart = null;
    shapeEnd = null;
    notifyListeners();
  }

  void beginLasso(Offset p, {String? docId, int? page}) {
    targetDocId = docId;
    targetPage = page;
    lassoPoints
      ..clear()
      ..add(p);
    notifyListeners();
  }

  void addLassoPoint(Offset p, {double minDistance = 0.0}) {
    if (lassoPoints.isNotEmpty) {
      final last = lassoPoints.last;
      final dx = p.dx - last.dx;
      final dy = p.dy - last.dy;
      final minSq = minDistance > 0 ? minDistance * minDistance : 1e-10;
      if (dx * dx + dy * dy < minSq) return;
    }
    lassoPoints.add(p);
    notifyListeners();
  }

  List<Offset> takeLasso() {
    final out = List<Offset>.of(lassoPoints);
    lassoPoints.clear();
    if (!isActive) {
      targetDocId = null;
      targetPage = null;
    }
    notifyListeners();
    return out;
  }

  void clearLasso() {
    if (lassoPoints.isEmpty) return;
    lassoPoints.clear();
    if (!isActive) {
      targetDocId = null;
      targetPage = null;
    }
    notifyListeners();
  }

  void beginMarquee(Offset p, {String? docId, int? page}) {
    targetDocId = docId;
    targetPage = page;
    marqueeStart = p;
    marqueeEnd = p;
    notifyListeners();
  }

  void updateMarquee(Offset p) {
    if (marqueeStart == null) return;
    marqueeEnd = p;
    notifyListeners();
  }

  void clearMarquee() {
    if (marqueeStart == null && marqueeEnd == null) return;
    marqueeStart = null;
    marqueeEnd = null;
    if (!isActive) {
      targetDocId = null;
      targetPage = null;
    }
    notifyListeners();
  }

  void clearAll() {
    final had = isActive ||
        targetDocId != null ||
        targetPage != null ||
        rawPoint != null ||
        hoverPoint != null;
    points.clear();
    pressures.clear();
    lassoPoints.clear();
    shapeStart = null;
    shapeEnd = null;
    marqueeStart = null;
    marqueeEnd = null;
    rawPoint = null;
    hoverPoint = null;
    targetDocId = null;
    targetPage = null;
    if (had) notifyListeners();
  }
}

/// Small FIFO cache for committed stroke paths so a redraw does not rebuild
/// every path in the workspace/document/notebook.
class InkPathCache {
  final Map<String, Path> _paths = <String, Path>{};
  final List<String> _order = <String>[];

  Path fetch(String key, Path Function() builder) {
    final hit = _paths[key];
    if (hit != null) return hit;
    final path = builder();
    _paths[key] = path;
    _order.add(key);
    if (_order.length > 600) {
      final drop = _order.removeAt(0);
      _paths.remove(drop);
    }
    return path;
  }
}

/// Paints only the in-progress ink/shape/lasso/marquee. Bound to
/// [LiveInkController] through `repaint:` so pointer updates never call
/// `setState`.
class LiveInkPainter extends CustomPainter {
  final LiveInkController controller;

  /// When true, points are 0–1 page coordinates scaled to [Size].
  final bool normalized;

  /// Workspace world transform (`screen = world * zoom + pan`).
  final bool worldSpace;
  final Offset pan;
  final double zoom;

  /// Document highlighter uses square caps; notebook marker uses square caps.
  final bool squareHighlighterCap;
  final bool squareMarkerCap;

  /// Use [BlendMode.multiply] for highlighters on light backgrounds.
  final bool multiplyHighlighter;

  /// When set, paints only while [controller.matchesTarget] matches.
  final String? targetDocId;
  final int? targetPage;

  LiveInkPainter({
    required this.controller,
    this.normalized = false,
    this.worldSpace = false,
    this.pan = Offset.zero,
    this.zoom = 1.0,
    this.squareHighlighterCap = false,
    this.squareMarkerCap = false,
    this.multiplyHighlighter = true,
    this.targetDocId,
    this.targetPage,
  }) : super(repaint: controller);

  Offset _map(Offset p, Size size) => normalized
      ? Offset(p.dx * size.width, p.dy * size.height)
      : p;

  void _drawStroke(Canvas canvas, Size size) {
    final pts = controller.points;
    if (pts.isEmpty) return;
    final hl = controller.highlighter;
    final marker = controller.tip == 'marker';
    final squareCap =
        (hl && squareHighlighterCap) || (marker && squareMarkerCap);
    paintInkStroke(
      canvas,
      points: pts,
      pressures: controller.pressures,
      color: controller.color,
      width: controller.width,
      highlighter: hl,
      highlighterAlpha: 0.34,
      scaleX: normalized ? size.width : 1.0,
      scaleY: normalized ? size.height : 1.0,
      squareCap: squareCap,
      usePressure: !hl,
      forceTaper: !hl,
      multiplyHighlighter: multiplyHighlighter && hl,
    );

    // Sub-frame nib/tip dot so ink visually stays glued to the pen tip.
    final raw = controller.rawPoint;
    if (!hl && raw != null) {
      final p = _map(raw, size);
      final radius = math.max(
        1.1,
        controller.width * 0.5 * inkWidthFactor(controller.rawPressure) * 0.9,
      );
      canvas.drawCircle(
        p,
        radius,
        Paint()
          ..color = controller.color
          ..style = PaintingStyle.fill,
      );
    }
  }

  void _drawHover(Canvas canvas, Size size) {
    final hover = controller.hoverPoint;
    if (hover == null || controller.isDrawing) return;
    final p = _map(hover, size);
    final r = controller.hoverRadius.clamp(2.0, 80.0);
    canvas.drawCircle(
      p,
      r,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.18)
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      p,
      r,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6,
    );
    canvas.drawCircle(
      p,
      r,
      Paint()
        ..color = controller.color.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    canvas.drawCircle(
      p,
      math.min(2.2, r * 0.35),
      Paint()..color = controller.color.withValues(alpha: 0.85),
    );
  }

  void _drawShape(Canvas canvas, Size size) {
    final a = controller.shapeStart;
    final b = controller.shapeEnd;
    if (a == null || b == null) return;
    final p1 = _map(a, size);
    final p2 = _map(b, size);
    final paint = Paint()
      ..color = controller.color
      ..strokeWidth = controller.width
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    switch (controller.shapeKind) {
      case ShapeKind.rectangle:
        canvas.drawRect(Rect.fromPoints(p1, p2), paint);
        break;
      case ShapeKind.circle:
        canvas.drawOval(Rect.fromPoints(p1, p2), paint);
        break;
      case ShapeKind.line:
        canvas.drawLine(p1, p2, paint);
        break;
      case ShapeKind.arrow:
        canvas.drawLine(p1, p2, paint);
        final angle = math.atan2(p2.dy - p1.dy, p2.dx - p1.dx);
        const len = 14.0;
        canvas.drawLine(
          p2,
          p2 - Offset(math.cos(angle - 0.45), math.sin(angle - 0.45)) * len,
          paint,
        );
        canvas.drawLine(
          p2,
          p2 - Offset(math.cos(angle + 0.45), math.sin(angle + 0.45)) * len,
          paint,
        );
        break;
    }
  }

  void _drawLasso(Canvas canvas, Size size) {
    final pts = controller.lassoPoints;
    if (pts.length < 2) return;
    final path = buildSmoothInkPath(
      pts,
      scaleX: normalized ? size.width : 1.0,
      scaleY: normalized ? size.height : 1.0,
    );
    // Soft white halo keeps the selection loop legible over dark text/images.
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.78)
        ..strokeWidth = 5.2
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = AppTheme.brand.withValues(alpha: 0.95)
        ..strokeWidth = 2.4
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    final first = _map(pts.first, size);
    canvas.drawCircle(
      first,
      3.2,
      Paint()..color = AppTheme.brand.withValues(alpha: 0.95),
    );
  }

  void _drawMarquee(Canvas canvas, Size size) {
    final a = controller.marqueeStart;
    final b = controller.marqueeEnd;
    if (a == null || b == null) return;
    final p1 = _map(a, size);
    final p2 = _map(b, size);
    final rect = Rect.fromPoints(p1, p2);
    canvas.drawRect(
      rect,
      Paint()
        ..color = AppTheme.brand.withValues(alpha: 0.11)
        ..style = PaintingStyle.fill,
    );
    canvas.drawRect(
      rect,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.65)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.6,
    );
    canvas.drawRect(
      rect,
      Paint()
        ..color = AppTheme.brand
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final active = controller.isActive;
    final showHover = controller.hoverPoint != null && !controller.isDrawing;
    if (!active && !showHover) return;
    final hasTarget = targetDocId != null || targetPage != null;
    if (hasTarget && !controller.matchesTarget(targetDocId, targetPage)) {
      return;
    }
    if (worldSpace) {
      canvas.save();
      canvas.translate(pan.dx, pan.dy);
      canvas.scale(zoom);
    }
    _drawStroke(canvas, size);
    _drawLasso(canvas, size);
    _drawShape(canvas, size);
    _drawMarquee(canvas, size);
    _drawHover(canvas, size);
    if (worldSpace) canvas.restore();
  }

  @override
  bool shouldRepaint(covariant LiveInkPainter old) =>
      old.normalized != normalized ||
      old.worldSpace != worldSpace ||
      old.pan != pan ||
      old.zoom != zoom ||
      old.squareHighlighterCap != squareHighlighterCap ||
      old.squareMarkerCap != squareMarkerCap ||
      old.multiplyHighlighter != multiplyHighlighter ||
      old.targetDocId != targetDocId ||
      old.targetPage != targetPage;
}

bool sameInkStrokes(List<CanvasStroke> a, List<CanvasStroke> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!identical(a[i], b[i])) return false;
  }
  return true;
}

bool sameNotebookStrokes(List<NotebookStroke> a, List<NotebookStroke> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!identical(a[i], b[i])) return false;
  }
  return true;
}

bool sameNotebookShapes(List<NotebookShape> a, List<NotebookShape> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!identical(a[i], b[i])) return false;
  }
  return true;
}
