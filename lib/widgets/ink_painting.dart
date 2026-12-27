import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/app_models.dart'
    show CanvasStroke, NotebookShape, NotebookStroke, ShapeKind;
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

/// Holds the in-progress stroke / shape / lasso / marquee for a drawing
/// surface. Listeners are only the live ink [CustomPainter]s, so a pen move
/// repaints just the ink layer without rebuilding the screen widget tree.
class LiveInkController extends ChangeNotifier {
  final List<Offset> points = <Offset>[];
  final List<Offset> lassoPoints = <Offset>[];

  /// Optional target scoping (e.g. PDF docId + page) so every visible page can
  /// keep its [LiveInkPainter] mounted without calling `setState` on pen down.
  String? targetDocId;
  int? targetPage;

  Color color = const Color(0xFF152238);
  double width = 3.0;
  bool highlighter = false;
  String tip = 'pen';

  Offset? shapeStart;
  Offset? shapeEnd;
  ShapeKind shapeKind = ShapeKind.rectangle;

  Offset? marqueeStart;
  Offset? marqueeEnd;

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
  }) {
    targetDocId = docId;
    targetPage = page;
    points
      ..clear()
      ..add(p);
    this.color = color;
    this.width = width;
    this.highlighter = highlighter;
    this.tip = tip;
    notifyListeners();
  }

  /// Appends [p] while filtering sub-pixel jitter ([minDistance]) that 240Hz
  /// Apple Pencil / stylus digitizers emit. Uses a gentle moving-blend only on
  /// very dense samples to keep curves silky without lagging behind the tip.
  void addPoint(Offset p, {double minDistance = 0.0}) {
    if (points.isEmpty) return;
    final last = points.last;
    final dx = p.dx - last.dx;
    final dy = p.dy - last.dy;
    final distSq = dx * dx + dy * dy;
    final minSq = minDistance > 0 ? minDistance * minDistance : 1e-10;
    if (distSq < minSq) return;
    points.add(p);
    notifyListeners();
  }

  /// Clears the live stroke and returns its points for committing.
  List<Offset> takeStroke() {
    final out = List<Offset>.of(points);
    points.clear();
    if (!isActive) {
      targetDocId = null;
      targetPage = null;
    }
    notifyListeners();
    return out;
  }

  void cancelStroke() {
    if (points.isEmpty) return;
    points.clear();
    if (!isActive) {
      targetDocId = null;
      targetPage = null;
    }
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
    final had = isActive || targetDocId != null || targetPage != null;
    points.clear();
    lassoPoints.clear();
    shapeStart = null;
    shapeEnd = null;
    marqueeStart = null;
    marqueeEnd = null;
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
    this.targetDocId,
    this.targetPage,
  }) : super(repaint: controller);

  void _drawStroke(Canvas canvas, Size size) {
    final pts = controller.points;
    if (pts.isEmpty) return;
    final hl = controller.highlighter;
    final marker = controller.tip == 'marker';
    final cap = (hl && squareHighlighterCap) || (marker && squareMarkerCap)
        ? StrokeCap.square
        : StrokeCap.round;
    final paint = Paint()
      ..color = hl
          ? controller.color.withValues(alpha: 0.34)
          : controller.color
      ..strokeWidth = controller.width
      ..style = PaintingStyle.stroke
      ..strokeCap = cap
      ..strokeJoin = StrokeJoin.round;

    if (pts.length == 1) {
      final p = Offset(
        normalized ? pts[0].dx * size.width : pts[0].dx,
        normalized ? pts[0].dy * size.height : pts[0].dy,
      );
      canvas.drawCircle(
        p,
        controller.width * 0.5,
        Paint()
          ..color = paint.color
          ..style = PaintingStyle.fill,
      );
      return;
    }

    final path = buildSmoothInkPath(
      pts,
      scaleX: normalized ? size.width : 1.0,
      scaleY: normalized ? size.height : 1.0,
    );
    canvas.drawPath(path, paint);
  }

  void _drawShape(Canvas canvas, Size size) {
    final a = controller.shapeStart;
    final b = controller.shapeEnd;
    if (a == null || b == null) return;
    final p1 = Offset(
      normalized ? a.dx * size.width : a.dx,
      normalized ? a.dy * size.height : a.dy,
    );
    final p2 = Offset(
      normalized ? b.dx * size.width : b.dx,
      normalized ? b.dy * size.height : b.dy,
    );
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
    )..close();
    canvas.drawPath(
      path,
      Paint()
        ..color = AppTheme.brand.withValues(alpha: 0.14)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = AppTheme.brand
        ..strokeWidth = 2.2
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  void _drawMarquee(Canvas canvas, Size size) {
    final a = controller.marqueeStart;
    final b = controller.marqueeEnd;
    if (a == null || b == null) return;
    final p1 = Offset(
      normalized ? a.dx * size.width : a.dx,
      normalized ? a.dy * size.height : a.dy,
    );
    final p2 = Offset(
      normalized ? b.dx * size.width : b.dx,
      normalized ? b.dy * size.height : b.dy,
    );
    canvas.drawRect(
      Rect.fromPoints(p1, p2),
      Paint()
        ..color = AppTheme.brand
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (!controller.isActive) return;
    if (targetDocId != null || targetPage != null) {
      if (!controller.matchesTarget(targetDocId, targetPage)) return;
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
