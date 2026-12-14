import 'package:flutter/material.dart';
import 'item_model.dart';

enum PenToolType {
  hand,
  pen,
  pencil,
  marker,
  highlighter,
  eraser,
  shape,
  sticky,
}

enum ShapeType {
  rectangle,
  circle,
  line,
  arrow,
}

class QuickPenPreset {
  final String label;
  final PenToolType tool;
  final Color color;
  final double strokeWidth;

  const QuickPenPreset({
    required this.label,
    required this.tool,
    required this.color,
    required this.strokeWidth,
  });
}

class NotebookShapeItem {
  final String id;
  final ShapeType type;
  Offset start;
  Offset end;
  final Color color;
  final double strokeWidth;

  NotebookShapeItem({
    required this.id,
    required this.type,
    required this.start,
    required this.end,
    required this.color,
    required this.strokeWidth,
  });
}

class NotebookPageData {
  int pageNumber;
  PaperPattern pattern;
  List<InkStroke> strokes;
  List<InkStroke> redoStack;
  List<CanvasSticky> stickies;
  List<NotebookShapeItem> shapes;

  NotebookPageData({
    required this.pageNumber,
    this.pattern = PaperPattern.ruled,
    List<InkStroke>? strokes,
    List<InkStroke>? redoStack,
    List<CanvasSticky>? stickies,
    List<NotebookShapeItem>? shapes,
  })  : strokes = strokes ?? [],
        redoStack = redoStack ?? [],
        stickies = stickies ?? [],
        shapes = shapes ?? [];
}
