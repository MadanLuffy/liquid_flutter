import 'dart:ui';

import '../models/app_models.dart';

/// Ray-casting point-in-polygon check for ink lasso selection.
bool pointInPolygon(Offset pt, List<Offset> polygon) {
  if (polygon.length < 3) return false;
  var inside = false;
  for (var i = 0, j = polygon.length - 1; i < polygon.length; j = i++) {
    final pi = polygon[i];
    final pj = polygon[j];
    final intersects = ((pi.dy > pt.dy) != (pj.dy > pt.dy)) &&
        (pt.dx < (pj.dx - pi.dx) * (pt.dy - pi.dy) / ((pj.dy - pi.dy) == 0 ? 1e-9 : (pj.dy - pi.dy)) + pi.dx);
    if (intersects) inside = !inside;
  }
  return inside;
}

/// Returns IDs of strokes in [strokes] whose points lie meaningfully inside
/// [polygon] (at least 1/3 of points or the first/last point).
Set<String> selectStrokesInLasso(
  List<CanvasStroke> strokes,
  List<Offset> polygon,
) {
  final selected = <String>{};
  if (polygon.length < 3) return selected;
  for (final s in strokes) {
    if (s.points.isEmpty) continue;
    var hits = 0;
    for (final p in s.points) {
      if (pointInPolygon(p, polygon)) hits++;
    }
    if (hits > 0 && hits * 3 >= s.points.length) {
      selected.add(s.id);
    }
  }
  return selected;
}

/// Translates all strokes whose ID is in [selectedIds] by [delta].
void moveSelectedStrokes(
  List<CanvasStroke> strokes,
  Set<String> selectedIds,
  Offset delta,
) {
  if (selectedIds.isEmpty || delta == Offset.zero) return;
  for (final s in strokes) {
    if (!selectedIds.contains(s.id)) continue;
    for (var i = 0; i < s.points.length; i++) {
      s.points[i] = s.points[i] + delta;
    }
  }
}

/// Recolors all strokes whose ID is in [selectedIds].
void recolorSelectedStrokes(
  List<CanvasStroke> strokes,
  Set<String> selectedIds,
  int colorArgb,
) {
  if (selectedIds.isEmpty) return;
  for (final s in strokes) {
    if (selectedIds.contains(s.id)) s.color = colorArgb;
  }
}

/// Deletes all strokes whose ID is in [selectedIds]; returns count deleted.
int deleteSelectedStrokes(
  List<CanvasStroke> strokes,
  Set<String> selectedIds,
) {
  if (selectedIds.isEmpty) return 0;
  final before = strokes.length;
  strokes.removeWhere((s) => selectedIds.contains(s.id));
  return before - strokes.length;
}
