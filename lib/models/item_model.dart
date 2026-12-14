import 'package:flutter/material.dart';

enum DocumentType { notebook, workspace, pdf }

class MatterItem {
  final String id;
  String name;
  String client;
  String docket;
  String? folderId;
  DateTime createdAt;
  DateTime updatedAt;
  int documentCount;
  bool isSelected;

  MatterItem({
    required this.id,
    required this.name,
    this.client = '',
    this.docket = '',
    this.folderId,
    required this.createdAt,
    required this.updatedAt,
    this.documentCount = 1,
    this.isSelected = false,
  });
}

class FolderItem {
  final String id;
  String name;
  String? parentId;

  FolderItem({
    required this.id,
    required this.name,
    this.parentId,
  });
}

class DocumentItem {
  final String id;
  String title;
  final DocumentType type;
  DateTime lastModified;
  final String tag;
  final Color previewColor;
  int pageCount;

  DocumentItem({
    required this.id,
    required this.title,
    required this.type,
    required this.lastModified,
    required this.tag,
    required this.previewColor,
    this.pageCount = 1,
  });
}

class InkPoint {
  final Offset offset;
  final double pressure;

  InkPoint(this.offset, [this.pressure = 0.5]);
}

class InkStroke {
  final List<InkPoint> points;
  final Color color;
  final double strokeWidth;
  final bool isHighlighter;
  final bool isEraser;

  InkStroke({
    required this.points,
    required this.color,
    required this.strokeWidth,
    this.isHighlighter = false,
    this.isEraser = false,
  });
}

enum PaperPattern { blank, ruled, grid, dotted, cornell }

class CanvasSticky {
  final String id;
  Offset position;
  String text;
  Color color;

  CanvasSticky({
    required this.id,
    required this.position,
    required this.text,
    this.color = const Color(0xFFFEF08A),
  });
}
