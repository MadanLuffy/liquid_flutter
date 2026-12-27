import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_flutter/models/app_models.dart';
import 'package:liquid_flutter/workspace/ink_lasso.dart';
import 'package:liquid_flutter/workspace/link_geometry.dart';
import 'package:liquid_flutter/workspace/shape_snap.dart';

void main() {
  group('link_geometry', () {
    test('detectInkLink detects straight stroke between two cards with relative anchors', () {
      final cards = [
        const LinkCardBox(id: 'c1', rect: Rect.fromLTWH(0, 0, 200, 120)),
        const LinkCardBox(id: 'c2', rect: Rect.fromLTWH(320, 40, 200, 120)),
      ];
      final stroke = [
        const Offset(190, 60),
        const Offset(260, 80),
        const Offset(330, 100),
      ];
      final link = detectInkLink(points: stroke, cards: cards);
      expect(link, isNotNull);
      expect(link!.fromId, 'c1');
      expect(link.toId, 'c2');
      expect(link.fromAnchor.fx, closeTo(0.95, 1e-6));
      expect(link.toAnchor.fx, closeTo(0.05, 1e-6));
    });

    test('detectInkLink ignores curved scribbles and same-card strokes', () {
      final cards = [
        const LinkCardBox(id: 'c1', rect: Rect.fromLTWH(0, 0, 200, 120)),
        const LinkCardBox(id: 'c2', rect: Rect.fromLTWH(320, 40, 200, 120)),
      ];
      final scribble = [
        const Offset(190, 60),
        const Offset(220, 0),
        const Offset(260, 180),
        const Offset(300, 0),
        const Offset(330, 100),
      ];
      expect(detectInkLink(points: scribble, cards: cards), isNull);

      final inside = [
        const Offset(20, 20),
        const Offset(100, 40),
        const Offset(160, 80),
      ];
      expect(detectInkLink(points: inside, cards: cards), isNull);
    });

    test('linkFadeOpacity dims far links unless selected', () {
      expect(linkFadeOpacity(300), closeTo(0.78, 1e-6));
      expect(linkFadeOpacity(2500), lessThan(0.5));
      expect(linkFadeOpacity(2500, selected: true), 1.0);
    });
  });

  group('shape_snap', () {
    test('recognizeShape detects a straight line', () {
      final pts = [
        const Offset(0, 0),
        const Offset(50, 0),
        const Offset(100, 0),
        const Offset(150, 0),
      ];
      final res = recognizeShape(pts);
      expect(res?.shape, SnapShape.line);
      expect(res?.points.length, 2);
    });

    test('recognizeShape detects a rough box', () {
      final pts = [
        const Offset(0, 0),
        const Offset(50, 0),
        const Offset(100, 0),
        const Offset(100, 50),
        const Offset(100, 100),
        const Offset(50, 100),
        const Offset(0, 100),
        const Offset(0, 50),
        const Offset(2, 2),
      ];
      final res = recognizeShape(pts);
      expect(res?.shape, SnapShape.box);
    });

    test('recognizeShape detects a rough circle', () {
      final pts = <Offset>[];
      for (var i = 0; i <= 24; i++) {
        final a = (i / 24) * math.pi * 2;
        pts.add(Offset(100 + math.cos(a) * 50, 100 + math.sin(a) * 50));
      }
      final res = recognizeShape(pts);
      expect(res?.shape, SnapShape.circle);
    });
  });

  group('ink_lasso', () {
    test('selectStrokesInLasso, move, recolor, and delete', () {
      final strokes = [
        CanvasStroke(
          id: 'in',
          color: 0xFF000000,
          width: 2,
          points: [const Offset(20, 20), const Offset(30, 30), const Offset(40, 25)],
        ),
        CanvasStroke(
          id: 'out',
          color: 0xFF000000,
          width: 2,
          points: [const Offset(200, 200), const Offset(220, 220)],
        ),
      ];
      final lasso = [
        const Offset(0, 0),
        const Offset(80, 0),
        const Offset(80, 80),
        const Offset(0, 80),
      ];
      final selected = selectStrokesInLasso(strokes, lasso);
      expect(selected, {'in'});

      moveSelectedStrokes(strokes, selected, const Offset(10, 5));
      expect(strokes.first.points.first, const Offset(30, 25));

      recolorSelectedStrokes(strokes, selected, 0xFFFF0000);
      expect(strokes.first.color, 0xFFFF0000);

      final removed = deleteSelectedStrokes(strokes, selected);
      expect(removed, 1);
      expect(strokes.length, 1);
      expect(strokes.first.id, 'out');
    });
  });

  group('CanvasStroke targetKind/targetId', () {
    test('round-trips optional card target metadata', () {
      final st = CanvasStroke(
        id: 'cs1',
        color: 0xFF152238,
        width: 2.5,
        points: [const Offset(0.1, 0.2), const Offset(0.5, 0.6)],
        targetKind: 'card',
        targetId: 'ex_123',
      );
      final restored = CanvasStroke.fromJson(st.toJson());
      expect(restored.targetKind, 'card');
      expect(restored.targetId, 'ex_123');
    });
  });
}
