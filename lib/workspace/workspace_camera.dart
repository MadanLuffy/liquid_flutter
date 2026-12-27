import 'dart:ui';

/// Pure camera math for the infinite workspace canvas (`screen = world * zoom + pan`).
class WorkspaceCamera {
  final Offset pan;
  final double zoom;
  final double minZoom;
  final double maxZoom;

  const WorkspaceCamera({
    this.pan = Offset.zero,
    this.zoom = 1.0,
    this.minZoom = 0.3,
    this.maxZoom = 2.6,
  });

  Offset screenToWorld(Offset local) => (local - pan) / zoom;

  Offset worldToScreen(Offset world) => world * zoom + pan;

  WorkspaceCamera copyWith({Offset? pan, double? zoom}) => WorkspaceCamera(
        pan: pan ?? this.pan,
        zoom: (zoom ?? this.zoom).clamp(minZoom, maxZoom),
        minZoom: minZoom,
        maxZoom: maxZoom,
      );

  /// Zooms smoothly around [focal] so the world point under the cursor/pinch
  /// remains stationary.
  WorkspaceCamera zoomAround(Offset focal, double nextZoom) {
    final clamped = nextZoom.clamp(minZoom, maxZoom);
    if (clamped == zoom) return this;
    final nextPan = focal - (focal - pan) * (clamped / zoom);
    return WorkspaceCamera(
      pan: nextPan,
      zoom: clamped,
      minZoom: minZoom,
      maxZoom: maxZoom,
    );
  }

  /// Applies a two-finger pan + pinch gesture given previous and current touch
  /// metrics.
  WorkspaceCamera applyPinch({
    required Offset startFocal,
    required double startSpan,
    required Offset currentFocal,
    required double currentSpan,
  }) {
    if (startSpan < 8 || currentSpan < 8) return this;
    final targetZoom = (zoom * (currentSpan / startSpan)).clamp(minZoom, maxZoom);
    final startWorld = (startFocal - pan) / zoom;
    final nextPan = currentFocal - startWorld * targetZoom;
    return WorkspaceCamera(
      pan: nextPan,
      zoom: targetZoom,
      minZoom: minZoom,
      maxZoom: maxZoom,
    );
  }

  /// Returns the top-left world position that centers a card of size
  /// (`cardWidth`, `cardHeight`) inside [viewportSize].
  Offset centerForCard(Size viewportSize, double cardWidth, double cardHeight) {
    if (viewportSize.width <= 0 || viewportSize.height <= 0) {
      return const Offset(120, 120);
    }
    final worldCenter = screenToWorld(
      Offset(viewportSize.width * 0.5, viewportSize.height * 0.5),
    );
    return Offset(
      worldCenter.dx - cardWidth * 0.5,
      worldCenter.dy - cardHeight * 0.5,
    );
  }

  /// Visible world-space rect for viewport culling.
  Rect visibleWorldRect(Size viewportSize, {double overscan = 120}) {
    final topLeft = screenToWorld(Offset(-overscan, -overscan));
    final bottomRight = screenToWorld(
      Offset(viewportSize.width + overscan, viewportSize.height + overscan),
    );
    return Rect.fromPoints(topLeft, bottomRight);
  }
}
