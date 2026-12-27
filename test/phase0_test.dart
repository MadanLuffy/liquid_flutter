import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_flutter/models/app_models.dart';
import 'package:liquid_flutter/workspace/document_annotations.dart';
import 'package:liquid_flutter/workspace/selection_geometry.dart';
import 'package:liquid_flutter/workspace/workspace_camera.dart';

void main() {
  group('selection_geometry', () {
    test('findJoinedRange finds exact case-insensitive matches', () {
      final r = findJoinedRange('The Plaintiff signed on Monday.', 'signed on monday');
      expect(r, isNotNull);
      expect(r!.start, 14);
      expect(r.end, 30);
    });

    test('findJoinedRange falls back to head/tail fuzzy match', () {
      final r = findJoinedRange(
        'Section 4(a) requires prior written notice before terminating the agreement.',
        'Section 4(a) requires ... terminating the agreement',
      );
      expect(r, isNotNull);
      expect(r!.start, 0);
      expect(r.end, greaterThan(40));
    });

    test('rotate/unrotate norm point round-trips for all quarter turns', () {
      const p = Offset(0.2, 0.75);
      for (var q = 0; q < 4; q++) {
        final back = unrotateNormPoint(rotateNormPoint(p, q), q);
        expect((back.dx - p.dx).abs(), lessThan(1e-9));
        expect((back.dy - p.dy).abs(), lessThan(1e-9));
      }
    });

    test('rotate/unrotate norm rect round-trips', () {
      const r = Rect.fromLTWH(0.1, 0.2, 0.5, 0.15);
      for (var q = 0; q < 4; q++) {
        final back = unrotateNormRect(rotateNormRect(r, q), q);
        expect((back.left - r.left).abs(), lessThan(1e-9));
        expect((back.top - r.top).abs(), lessThan(1e-9));
        expect((back.width - r.width).abs(), lessThan(1e-9));
        expect((back.height - r.height).abs(), lessThan(1e-9));
      }
    });

    test('isClosedNormLoop detects closed loop vs open stroke', () {
      const loop = [
        Offset(0.2, 0.2),
        Offset(0.4, 0.2),
        Offset(0.4, 0.4),
        Offset(0.2, 0.4),
        Offset(0.18, 0.3),
        Offset(0.21, 0.21),
      ];
      expect(isClosedNormLoop(loop), isTrue);

      const line = [
        Offset(0.1, 0.2),
        Offset(0.2, 0.2),
        Offset(0.3, 0.2),
        Offset(0.4, 0.2),
        Offset(0.5, 0.2),
        Offset(0.6, 0.2),
      ];
      expect(isClosedNormLoop(line), isFalse);
    });

    test('unionNormRectLists combines multi-line rects', () {
      final u = unionNormRectLists([
        [0.1, 0.2, 0.5, 0.04],
        [0.1, 0.25, 0.3, 0.04],
      ]);
      expect(u.left, closeTo(0.1, 1e-9));
      expect(u.top, closeTo(0.2, 1e-9));
      expect(u.right, closeTo(0.6, 1e-9));
      expect(u.bottom, closeTo(0.29, 1e-9));
    });
  });

  group('workspace_camera', () {
    test('screenToWorld and worldToScreen round-trip', () {
      const cam = WorkspaceCamera(pan: Offset(40, -25), zoom: 1.5);
      const world = Offset(120, 300);
      final screen = cam.worldToScreen(world);
      final back = cam.screenToWorld(screen);
      expect((back.dx - world.dx).abs(), lessThan(1e-9));
      expect((back.dy - world.dy).abs(), lessThan(1e-9));
    });

    test('zoomAround keeps focal world point stationary', () {
      const cam = WorkspaceCamera(pan: Offset(20, 10), zoom: 1.0);
      const focal = Offset(300, 200);
      final before = cam.screenToWorld(focal);
      final next = cam.zoomAround(focal, 2.0);
      final after = next.screenToWorld(focal);
      expect((after.dx - before.dx).abs(), lessThan(1e-9));
      expect((after.dy - before.dy).abs(), lessThan(1e-9));
    });

    test('visibleWorldRect expands with overscan', () {
      const cam = WorkspaceCamera(pan: Offset.zero, zoom: 1.0);
      final rect = cam.visibleWorldRect(const Size(800, 600), overscan: 100);
      expect(rect, const Rect.fromLTRB(-100, -100, 900, 700));
    });
  });

  group('document_annotations', () {
    test('isPointNearSegment detects distance accurately', () {
      expect(
        isPointNearSegment(const Offset(5, 2), Offset.zero, const Offset(10, 0), radius: 3),
        isTrue,
      );
      expect(
        isPointNearSegment(const Offset(5, 8), Offset.zero, const Offset(10, 0), radius: 3),
        isFalse,
      );
    });

    test('eraseDocumentAnnotationsAt removes ink and multi-line highlight', () {
      final strokes = [
        CanvasStroke(
          id: 's1',
          docId: 'd1',
          page: 1,
          color: 0xFF152238,
          width: 2.0,
          points: const [Offset(0.1, 0.1), Offset(0.2, 0.1), Offset(0.3, 0.1)],
        ),
      ];
      final highlights = [
        PdfHighlight(
          id: 'h1',
          docId: 'd1',
          page: 1,
          text: 'Line 1\nLine 2',
          rectNorm: const [0.1, 0.2, 0.5, 0.1],
          rects: const [
            [0.1, 0.2, 0.5, 0.04],
            [0.1, 0.25, 0.3, 0.04],
          ],
        ),
      ];
      final docLinks = <DocLink>[];

      final res = eraseDocumentAnnotationsAt(
        strokes: strokes,
        highlights: highlights,
        docLinks: docLinks,
        docId: 'd1',
        page: 1,
        norm: const Offset(0.2, 0.27),
      );
      expect(res.highlightsChanged, isTrue);
      expect(highlights, isEmpty);
      expect(strokes.length, 1);
    });
  });

  group('Phase 0 backward-compatible models', () {
    test('PdfHighlight loads legacy JSON without rects and round-trips multi-line rects', () {
      final legacy = PdfHighlight.fromJson({
        'id': 'h_old',
        'docId': 'd1',
        'page': 2,
        'text': 'Legacy highlight',
        'rectNorm': [0.1, 0.2, 0.6, 0.05],
      });
      expect(legacy.rects, isNull);
      expect(legacy.effectiveRects.length, 1);

      final multi = PdfHighlight(
        id: 'h_new',
        docId: 'd1',
        page: 2,
        text: 'Multi line',
        rectNorm: const [0.1, 0.2, 0.6, 0.1],
        rects: const [
          [0.1, 0.2, 0.6, 0.04],
          [0.1, 0.26, 0.4, 0.04],
        ],
      );
      final restored = PdfHighlight.fromJson(multi.toJson());
      expect(restored.rects?.length, 2);
      expect(restored.effectiveRects.length, 2);
    });

    test('Excerpt supports optional shape, polygon, and mask', () {
      final ex = Excerpt(
        id: 'e1',
        docId: 'd1',
        docName: 'Doc',
        page: 1,
        x: 10,
        y: 20,
        shape: 'polygon',
        polygon: const [Offset(0.1, 0.1), Offset(0.4, 0.1), Offset(0.4, 0.3)],
        mask: 'base64mask',
        createdAt: 1,
      );
      final restored = Excerpt.fromJson(ex.toJson());
      expect(restored.shape, 'polygon');
      expect(restored.polygon?.length, 3);
      expect(restored.mask, 'base64mask');
    });

    test('CanvasLink supports legacy JSON and optional LinkAnchor endpoints', () {
      final legacy = CanvasLink.fromJson({
        'id': 'l_old',
        'fromId': 'a',
        'toId': 'b',
      });
      expect(legacy.fromAnchor, isNull);
      expect(legacy.toAnchor, isNull);

      final anchored = CanvasLink(
        id: 'l_new',
        fromId: 'e1',
        toId: 'h1',
        label: 'supports',
        fromAnchor: const LinkAnchor(kind: 'card', id: 'e1', fx: 1.0, fy: 0.5),
        toAnchor: const LinkAnchor(
          kind: 'highlight',
          id: 'h1',
          docId: 'd1',
          page: 3,
          rectNorm: [0.1, 0.2, 0.4, 0.05],
        ),
      );
      final restored = CanvasLink.fromJson(anchored.toJson());
      expect(restored.fromAnchor?.kind, 'card');
      expect(restored.toAnchor?.page, 3);
      expect(restored.toAnchor?.rectNorm?.length, 4);
    });
  });
}
