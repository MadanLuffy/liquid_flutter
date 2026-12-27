import 'dart:math';

import 'package:flutter/material.dart';

String newId([String prefix = '']) {
  final rnd = Random().nextInt(0x7fffffff).toRadixString(16);
  return '$prefix${DateTime.now().microsecondsSinceEpoch}_$rnd';
}

int colorToInt(Color c) => c.toARGB32();
Color colorFromInt(int? value, {Color fallback = const Color(0xFF2563EB)}) =>
    value == null ? fallback : Color(value);

int nowMs() => DateTime.now().millisecondsSinceEpoch;

String formatWhen(int? ms) {
  if (ms == null) return 'Just now';
  final dt = DateTime.fromMillisecondsSinceEpoch(ms);
  final diff = DateTime.now().difference(dt);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  if (diff.inDays == 1) return 'Yesterday';
  if (diff.inDays < 7) return '${diff.inDays}d ago';
  return '${dt.month}/${dt.day}/${dt.year}';
}

String initialsOf(String value) {
  final clean = value.trim();
  if (clean.isEmpty) return '?';
  final parts = clean.split(RegExp(r'[\s@._-]+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return parts.first[0].toUpperCase();
  return (parts[0][0] + parts[1][0]).toUpperCase();
}

// ---------------------------------------------------------------------------
// Settings
// ---------------------------------------------------------------------------

class CustomTag {
  final String id;
  String label;
  int color;
  String category;

  CustomTag({
    required this.id,
    required this.label,
    required this.color,
    this.category = 'General',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'color': color,
        'category': category,
      };

  factory CustomTag.fromJson(Map<String, dynamic> json) => CustomTag(
        id: json['id'] as String? ?? newId('tag_'),
        label: json['label'] as String? ?? 'Tag',
        color: (json['color'] as num?)?.toInt() ?? 0xFF2563EB,
        category: json['category'] as String? ?? 'General',
      );
}

class AppSettings {
  bool showWorkspaceGrid;
  bool snapToGrid;
  String defaultIssueTag;
  String citationStyle; // 'page' | 'pageLine' | 'custom'
  String citationTemplate;
  bool pdfNight;
  bool trackpadPinchSqueeze;
  double pdfZoom;
  List<CustomTag> customTags;

  AppSettings({
    this.showWorkspaceGrid = true,
    this.snapToGrid = false,
    this.defaultIssueTag = 'key-fact',
    this.citationStyle = 'page',
    this.citationTemplate = '{doc}, p. {page}',
    this.pdfNight = false,
    this.trackpadPinchSqueeze = false,
    this.pdfZoom = 1.0,
    List<CustomTag>? customTags,
  }) : customTags = customTags ?? [];

  Map<String, dynamic> toJson() => {
        'showWorkspaceGrid': showWorkspaceGrid,
        'snapToGrid': snapToGrid,
        'defaultIssueTag': defaultIssueTag,
        'citationStyle': citationStyle,
        'citationTemplate': citationTemplate,
        'pdfNight': pdfNight,
        'trackpadPinchSqueeze': trackpadPinchSqueeze,
        'pdfZoom': pdfZoom,
        if (customTags.isNotEmpty)
          'customTags': customTags.map((t) => t.toJson()).toList(),
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) => AppSettings(
        showWorkspaceGrid: json['showWorkspaceGrid'] as bool? ?? true,
        snapToGrid: json['snapToGrid'] as bool? ?? false,
        defaultIssueTag: json['defaultIssueTag'] as String? ?? 'key-fact',
        citationStyle: json['citationStyle'] as String? ?? 'page',
        citationTemplate: json['citationTemplate'] as String? ?? '{doc}, p. {page}',
        pdfNight: json['pdfNight'] as bool? ?? false,
        trackpadPinchSqueeze: json['trackpadPinchSqueeze'] as bool? ?? false,
        pdfZoom: (json['pdfZoom'] as num?)?.toDouble() ?? 1.0,
        customTags: ((json['customTags'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => CustomTag.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

// ---------------------------------------------------------------------------
// Library & Documents
// ---------------------------------------------------------------------------

class Folder {
  final String id;
  String name;
  final String? parentId;
  final String owner;
  final int createdAt;

  Folder({
    required this.id,
    required this.name,
    this.parentId,
    required this.owner,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'parentId': parentId,
        'owner': owner,
        'createdAt': createdAt,
      };

  factory Folder.fromJson(Map<String, dynamic> json) => Folder(
        id: json['id'] as String? ?? newId('f_'),
        name: json['name'] as String? ?? 'Folder',
        parentId: json['parentId'] as String?,
        owner: json['owner'] as String? ?? 'guest',
        createdAt: (json['createdAt'] as num?)?.toInt() ?? nowMs(),
      );
}

class DocTocEntry {
  final String title;
  final int page;
  final int depth;

  DocTocEntry({required this.title, required this.page, this.depth = 0});

  Map<String, dynamic> toJson() => {'title': title, 'page': page, 'depth': depth};

  factory DocTocEntry.fromJson(Map<String, dynamic> json) => DocTocEntry(
        title: json['title'] as String? ?? '',
        page: (json['page'] as num?)?.toInt() ?? 1,
        depth: (json['depth'] as num?)?.toInt() ?? 0,
      );
}

class PageLabelRange {
  int startPage;
  String style; // 'D' | 'r' | 'R' | 'a' | 'A' | ''
  String prefix;
  int start;

  PageLabelRange({
    required this.startPage,
    this.style = 'D',
    this.prefix = '',
    this.start = 1,
  });

  Map<String, dynamic> toJson() => {
        'startPage': startPage,
        'style': style,
        'prefix': prefix,
        'start': start,
      };

  factory PageLabelRange.fromJson(Map<String, dynamic> json) => PageLabelRange(
        startPage: (json['startPage'] as num?)?.toInt() ?? 1,
        style: json['style'] as String? ?? 'D',
        prefix: json['prefix'] as String? ?? '',
        start: (json['start'] as num?)?.toInt() ?? 1,
      );
}

/// One laid-out line of text with its normalized (0..1) page bounding box.
///
/// Stored alongside [MatterDoc.pageTexts] when a PDF text layer is available
/// so pen/lasso selections map to the actual rendered text instead of a
/// proportional guess across paragraph text. Optional in saved JSON/Hive data.
class DocTextLine {
  String text;
  double left;
  double top;
  double width;
  double height;

  DocTextLine({
    required this.text,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  Rect get rect => Rect.fromLTWH(left, top, width, height);

  Map<String, dynamic> toJson() => {
        'text': text,
        'rect': [left, top, width, height],
      };

  static DocTextLine? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final text = (raw['text'] ?? '').toString().trim();
    final rect = raw['rect'];
    if (text.isEmpty || rect is! List || rect.length < 4) return null;
    final l = (rect[0] as num?)?.toDouble();
    final t = (rect[1] as num?)?.toDouble();
    final w = (rect[2] as num?)?.toDouble();
    final h = (rect[3] as num?)?.toDouble();
    if (l == null || t == null || w == null || h == null) return null;
    if (w <= 0 || h <= 0) return null;
    return DocTextLine(
      text: text,
      left: l.clamp(0.0, 1.0).toDouble(),
      top: t.clamp(0.0, 1.0).toDouble(),
      width: w.clamp(0.0, 1.0).toDouble(),
      height: h.clamp(0.0, 1.0).toDouble(),
    );
  }
}

class MatterDoc {
  final String id;
  String name;
  String kind; // 'pdf' | 'web'
  String source; // 'windows' | 'web'
  String? sourceUrl;
  int pageCount;
  int size;
  final int importedAt;
  String? shortName;
  String? exhibit;
  String? batesPrefix;
  int? batesStart;
  int batesDigits;
  List<PageLabelRange> pageLabels;
  Map<int, String> pageTexts;
  Map<int, List<DocTextLine>> pageTextLines;
  Map<int, int> pageRotations;
  List<int> hiddenPages;
  List<int> pageOrder;
  List<DocTocEntry> toc;
  /// Optional persisted squeeze view state: `{enabled, mode, context, tag}`.
  Map<String, dynamic>? squeeze;

  MatterDoc({
    required this.id,
    required this.name,
    this.kind = 'pdf',
    this.source = 'windows',
    this.sourceUrl,
    this.pageCount = 1,
    this.size = 0,
    required this.importedAt,
    this.shortName,
    this.exhibit,
    this.batesPrefix,
    this.batesStart,
    this.batesDigits = 6,
    List<PageLabelRange>? pageLabels,
    Map<int, String>? pageTexts,
    Map<int, List<DocTextLine>>? pageTextLines,
    Map<int, int>? pageRotations,
    List<int>? hiddenPages,
    List<int>? pageOrder,
    List<DocTocEntry>? toc,
    this.squeeze,
  })  : pageLabels = pageLabels ?? [],
        pageTexts = pageTexts ?? {},
        pageTextLines = pageTextLines ?? {},
        pageRotations = pageRotations ?? {},
        hiddenPages = hiddenPages ?? [],
        pageOrder = pageOrder ?? [],
        toc = toc ?? [];

  String get pdfKey => 'pdf_$id';

  List<int> get visiblePages {
    final base = pageOrder.isNotEmpty
        ? pageOrder
        : List<int>.generate(max(1, pageCount), (i) => i + 1);
    return base.where((p) => !hiddenPages.contains(p)).toList();
  }

  String? batesFor(int page) {
    if (batesPrefix == null || batesStart == null) return null;
    final idx = visiblePages.indexOf(page);
    final num = batesStart! + (idx >= 0 ? idx : page - 1);
    return '$batesPrefix${num.toString().padLeft(batesDigits, '0')}';
  }

  String? pageLabelFor(int page) {
    if (pageLabels.isEmpty) return null;
    PageLabelRange? active;
    for (final r in pageLabels) {
      if (r.startPage <= page && (active == null || r.startPage >= active.startPage)) {
        active = r;
      }
    }
    if (active == null) return null;
    final n = active.start + (page - active.startPage);
    String formatted;
    switch (active.style) {
      case 'r':
        formatted = _toRoman(n).toLowerCase();
        break;
      case 'R':
        formatted = _toRoman(n);
        break;
      case 'a':
        formatted = _toLetters(n).toLowerCase();
        break;
      case 'A':
        formatted = _toLetters(n);
        break;
      case '':
        formatted = '';
        break;
      default:
        formatted = '$n';
    }
    return '${active.prefix}$formatted';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'kind': kind,
        'source': source,
        'sourceUrl': sourceUrl,
        'pageCount': pageCount,
        'size': size,
        'importedAt': importedAt,
        'shortName': shortName,
        'exhibit': exhibit,
        'batesPrefix': batesPrefix,
        'batesStart': batesStart,
        'batesDigits': batesDigits,
        'pageLabels': pageLabels.map((e) => e.toJson()).toList(),
        'pageTexts': pageTexts.map((k, v) => MapEntry('$k', v)),
        if (pageTextLines.isNotEmpty)
          'pageTextLines': pageTextLines.map(
            (k, v) => MapEntry('$k', v.map((l) => l.toJson()).toList()),
          ),
        'pageRotations': pageRotations.map((k, v) => MapEntry('$k', v)),
        'hiddenPages': hiddenPages,
        'pageOrder': pageOrder,
        'toc': toc.map((t) => t.toJson()).toList(),
        if (squeeze != null) 'squeeze': squeeze,
      };

  factory MatterDoc.fromJson(Map<String, dynamic> json) {
    final pt = <int, String>{};
    final rawPt = json['pageTexts'];
    if (rawPt is Map) {
      for (final e in rawPt.entries) {
        final k = int.tryParse('${e.key}');
        if (k != null && e.value is String) pt[k] = e.value as String;
      }
    }
    final ptl = <int, List<DocTextLine>>{};
    final rawPtl = json['pageTextLines'];
    if (rawPtl is Map) {
      for (final e in rawPtl.entries) {
        final k = int.tryParse('${e.key}');
        final rawLines = e.value;
        if (k == null || rawLines is! List) continue;
        final lines = <DocTextLine>[];
        for (final rawLine in rawLines) {
          final line = DocTextLine.fromJson(rawLine);
          if (line != null) lines.add(line);
        }
        if (lines.isNotEmpty) ptl[k] = lines;
      }
    }
    final pr = <int, int>{};
    final rawPr = json['pageRotations'];
    if (rawPr is Map) {
      for (final e in rawPr.entries) {
        final k = int.tryParse('${e.key}');
        if (k != null && e.value is num) pr[k] = (e.value as num).toInt();
      }
    }
    return MatterDoc(
      id: json['id'] as String? ?? newId('d_'),
      name: json['name'] as String? ?? 'Document.pdf',
      kind: json['kind'] as String? ?? 'pdf',
      source: json['source'] as String? ?? 'windows',
      sourceUrl: json['sourceUrl'] as String?,
      pageCount: (json['pageCount'] as num?)?.toInt() ?? 1,
      size: (json['size'] as num?)?.toInt() ?? 0,
      importedAt: (json['importedAt'] as num?)?.toInt() ?? nowMs(),
      shortName: json['shortName'] as String?,
      exhibit: json['exhibit'] as String?,
      batesPrefix: json['batesPrefix'] as String?,
      batesStart: (json['batesStart'] as num?)?.toInt(),
      batesDigits: (json['batesDigits'] as num?)?.toInt() ?? 6,
      pageLabels: ((json['pageLabels'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => PageLabelRange.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      pageTexts: pt,
      pageTextLines: ptl,
      pageRotations: pr,
      hiddenPages: ((json['hiddenPages'] as List?) ?? const [])
          .whereType<num>()
          .map((e) => e.toInt())
          .toList(),
      pageOrder: ((json['pageOrder'] as List?) ?? const [])
          .whereType<num>()
          .map((e) => e.toInt())
          .toList(),
      toc: ((json['toc'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => DocTocEntry.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      squeeze: json['squeeze'] is Map
          ? Map<String, dynamic>.from(json['squeeze'] as Map)
          : null,
    );
  }
}

String _toRoman(int n) {
  if (n <= 0) return '$n';
  const map = {
    1000: 'M',
    900: 'CM',
    500: 'D',
    400: 'CD',
    100: 'C',
    90: 'XC',
    50: 'L',
    40: 'XL',
    10: 'X',
    9: 'IX',
    5: 'V',
    4: 'IV',
    1: 'I',
  };
  var rem = n;
  final buf = StringBuffer();
  for (final e in map.entries) {
    while (rem >= e.key) {
      buf.write(e.value);
      rem -= e.key;
    }
  }
  return buf.toString();
}

String _toLetters(int n) {
  if (n <= 0) return '$n';
  var num = n;
  final chars = <String>[];
  while (num > 0) {
    num--;
    chars.add(String.fromCharCode(65 + (num % 26)));
    num ~/= 26;
  }
  return chars.reversed.join();
}

class DocBookmark {
  final String id;
  final String docId;
  final int page;
  String label;

  DocBookmark({
    required this.id,
    required this.docId,
    required this.page,
    required this.label,
  });

  Map<String, dynamic> toJson() => {'id': id, 'docId': docId, 'page': page, 'label': label};

  factory DocBookmark.fromJson(Map<String, dynamic> json) => DocBookmark(
        id: json['id'] as String? ?? newId('bm_'),
        docId: json['docId'] as String? ?? '',
        page: (json['page'] as num?)?.toInt() ?? 1,
        label: json['label'] as String? ?? 'Page 1',
      );
}

class PdfHighlight {
  final String id;
  final String docId;
  final int page;
  String text;
  final List<double> rectNorm; // [x, y, w, h] in 0..1
  /// Optional per-line normalized rects `[x, y, w, h]` for multi-line highlights.
  final List<List<double>>? rects;
  String tag;
  int color;

  PdfHighlight({
    required this.id,
    required this.docId,
    required this.page,
    required this.text,
    required this.rectNorm,
    this.rects,
    this.tag = 'key-fact',
    this.color = 0xFFFFE566,
  });

  Rect get rect => rectNorm.length >= 4
      ? Rect.fromLTWH(rectNorm[0], rectNorm[1], rectNorm[2], rectNorm[3])
      : const Rect.fromLTWH(0.1, 0.2, 0.7, 0.05);

  /// Returns per-line rects when available, falling back to `[rect]`.
  List<Rect> get effectiveRects {
    final multi = rects;
    if (multi != null && multi.isNotEmpty) {
      final out = <Rect>[];
      for (final r in multi) {
        if (r.length >= 4) {
          out.add(Rect.fromLTWH(r[0], r[1], r[2], r[3]));
        }
      }
      if (out.isNotEmpty) return out;
    }
    return [rect];
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'docId': docId,
        'page': page,
        'text': text,
        'rectNorm': rectNorm,
        if (rects != null && rects!.isNotEmpty) 'rects': rects,
        'tag': tag,
        'color': color,
      };

  factory PdfHighlight.fromJson(Map<String, dynamic> json) {
    final rawRects = json['rects'];
    List<List<double>>? parsedRects;
    if (rawRects is List) {
      final list = <List<double>>[];
      for (final entry in rawRects) {
        if (entry is List) {
          final nums = entry.whereType<num>().map((e) => e.toDouble()).toList();
          if (nums.length >= 4) list.add(nums);
        }
      }
      if (list.isNotEmpty) parsedRects = list;
    }
    return PdfHighlight(
      id: json['id'] as String? ?? newId('hl_'),
      docId: json['docId'] as String? ?? '',
      page: (json['page'] as num?)?.toInt() ?? 1,
      text: json['text'] as String? ?? '',
      rectNorm: ((json['rectNorm'] as List?) ?? const [0.1, 0.2, 0.7, 0.06])
          .whereType<num>()
          .map((e) => e.toDouble())
          .toList(),
      rects: parsedRects,
      tag: json['tag'] as String? ?? 'key-fact',
      color: (json['color'] as num?)?.toInt() ?? 0xFFFFE566,
    );
  }
}

class DocLink {
  final String id;
  final String docAId;
  final int pageA;
  final String textA;
  final String docBId;
  final int pageB;
  final String textB;
  final int createdAt;

  DocLink({
    required this.id,
    required this.docAId,
    required this.pageA,
    required this.textA,
    required this.docBId,
    required this.pageB,
    required this.textB,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'docAId': docAId,
        'pageA': pageA,
        'textA': textA,
        'docBId': docBId,
        'pageB': pageB,
        'textB': textB,
        'createdAt': createdAt,
      };

  factory DocLink.fromJson(Map<String, dynamic> json) => DocLink(
        id: json['id'] as String? ?? newId('dl_'),
        docAId: json['docAId'] as String? ?? '',
        pageA: (json['pageA'] as num?)?.toInt() ?? 1,
        textA: json['textA'] as String? ?? '',
        docBId: json['docBId'] as String? ?? '',
        pageB: (json['pageB'] as num?)?.toInt() ?? 1,
        textB: json['textB'] as String? ?? '',
        createdAt: (json['createdAt'] as num?)?.toInt() ?? nowMs(),
      );
}

// ---------------------------------------------------------------------------
// Workspace Cards, Frames, Ink & Links
// ---------------------------------------------------------------------------

class Excerpt {
  final String id;
  final String docId;
  final String docName;
  final int page;
  double x;
  double y;
  double w;
  double h;
  String note;
  String extractedText;
  String tag;
  List<String> tags;
  int color;
  int? cardColor;
  String workspaceId;
  String? stackId;
  int stackOrder;
  bool stackCollapsed;
  bool collapsed;
  List<double>? rectNorm;
  /// Optional excerpt shape (`'rect'` or `'polygon'`), freeform polygon points,
  /// and optional encoded mask data for Phase 1.4 freeform excerpts.
  String? shape;
  List<Offset>? polygon;
  String? mask;
  final int createdAt;

  Excerpt({
    required this.id,
    required this.docId,
    required this.docName,
    required this.page,
    required this.x,
    required this.y,
    this.w = 272,
    this.h = 196,
    this.note = '',
    this.extractedText = '',
    this.tag = 'key-fact',
    List<String>? tags,
    this.color = 0xFF2563EB,
    this.cardColor,
    this.workspaceId = 'main',
    this.stackId,
    this.stackOrder = 0,
    this.stackCollapsed = false,
    this.collapsed = false,
    this.rectNorm,
    this.shape,
    this.polygon,
    this.mask,
    required this.createdAt,
  }) : tags = tags ?? [];

  String get imageKey => 'excerpt_$id';
  Color get accent => colorFromInt(color);
  String get displayText => note.trim().isNotEmpty ? note : extractedText;

  Map<String, dynamic> toJson() => {
        'id': id,
        'docId': docId,
        'docName': docName,
        'page': page,
        'x': x,
        'y': y,
        'w': w,
        'h': h,
        'note': note,
        'extractedText': extractedText,
        'tag': tag,
        'tags': tags,
        'color': color,
        'cardColor': cardColor,
        'workspaceId': workspaceId,
        'stackId': stackId,
        'stackOrder': stackOrder,
        'stackCollapsed': stackCollapsed,
        'collapsed': collapsed,
        'rectNorm': rectNorm,
        if (shape != null) 'shape': shape,
        if (polygon != null && polygon!.isNotEmpty)
          'polygon': [
            for (final p in polygon!) [p.dx, p.dy],
          ],
        if (mask != null) 'mask': mask,
        'createdAt': createdAt,
      };

  factory Excerpt.fromJson(Map<String, dynamic> json) {
    final rawPoly = json['polygon'];
    List<Offset>? parsedPoly;
    if (rawPoly is List) {
      final pts = <Offset>[];
      for (final p in rawPoly) {
        if (p is List && p.length >= 2 && p[0] is num && p[1] is num) {
          pts.add(Offset((p[0] as num).toDouble(), (p[1] as num).toDouble()));
        }
      }
      if (pts.isNotEmpty) parsedPoly = pts;
    }
    return Excerpt(
      id: json['id'] as String? ?? newId('e_'),
      docId: json['docId'] as String? ?? '',
      docName: json['docName'] as String? ?? 'Document',
      page: (json['page'] as num?)?.toInt() ?? 1,
      x: (json['x'] as num?)?.toDouble() ?? 0,
      y: (json['y'] as num?)?.toDouble() ?? 0,
      w: (json['w'] as num?)?.toDouble() ?? 272,
      h: (json['h'] as num?)?.toDouble() ?? 196,
      note: json['note'] as String? ?? '',
      extractedText: json['extractedText'] as String? ?? '',
      tag: json['tag'] as String? ?? 'key-fact',
      tags: ((json['tags'] as List?) ?? const []).whereType<String>().toList(),
      color: (json['color'] as num?)?.toInt() ?? 0xFF2563EB,
      cardColor: (json['cardColor'] as num?)?.toInt(),
      workspaceId: json['workspaceId'] as String? ?? 'main',
      stackId: json['stackId'] as String?,
      stackOrder: (json['stackOrder'] as num?)?.toInt() ?? 0,
      stackCollapsed: json['stackCollapsed'] as bool? ?? false,
      collapsed: json['collapsed'] as bool? ?? false,
      rectNorm: (json['rectNorm'] as List?)
          ?.whereType<num>()
          .map((e) => e.toDouble())
          .toList(),
      shape: json['shape'] as String?,
      polygon: parsedPoly,
      mask: json['mask'] as String?,
      createdAt: (json['createdAt'] as num?)?.toInt() ?? nowMs(),
    );
  }
}

class StickyNote {
  final String id;
  double x;
  double y;
  String text;
  String tag;
  List<String> tags;
  int color;
  double width;
  double height;
  String workspaceId;
  bool isFrame;
  String? videoUrl;
  String? imageKey;
  String? stackId;
  int stackOrder;
  bool stackCollapsed;
  final int createdAt;

  StickyNote({
    required this.id,
    required this.x,
    required this.y,
    this.text = '',
    this.tag = 'key-fact',
    List<String>? tags,
    this.color = 0xFFFFF3BF,
    this.width = 248,
    this.height = 140,
    this.workspaceId = 'main',
    this.isFrame = false,
    this.videoUrl,
    this.imageKey,
    this.stackId,
    this.stackOrder = 0,
    this.stackCollapsed = false,
    required this.createdAt,
  }) : tags = tags ?? [];

  Color get accent => colorFromInt(color, fallback: const Color(0xFFFFF3BF));

  Map<String, dynamic> toJson() => {
        'id': id,
        'x': x,
        'y': y,
        'text': text,
        'tag': tag,
        'tags': tags,
        'color': color,
        'width': width,
        'height': height,
        'workspaceId': workspaceId,
        'isFrame': isFrame,
        'videoUrl': videoUrl,
        'imageKey': imageKey,
        'stackId': stackId,
        'stackOrder': stackOrder,
        'stackCollapsed': stackCollapsed,
        'createdAt': createdAt,
      };

  factory StickyNote.fromJson(Map<String, dynamic> json) => StickyNote(
        id: json['id'] as String? ?? newId('n_'),
        x: (json['x'] as num?)?.toDouble() ?? 0,
        y: (json['y'] as num?)?.toDouble() ?? 0,
        text: json['text'] as String? ?? '',
        tag: json['tag'] as String? ?? 'key-fact',
        tags: ((json['tags'] as List?) ?? const []).whereType<String>().toList(),
        color: (json['color'] as num?)?.toInt() ?? 0xFFFFF3BF,
        width: (json['width'] as num?)?.toDouble() ?? 248,
        height: (json['height'] as num?)?.toDouble() ?? 140,
        workspaceId: json['workspaceId'] as String? ?? 'main',
        isFrame: json['isFrame'] as bool? ?? false,
        videoUrl: json['videoUrl'] as String?,
        imageKey: json['imageKey'] as String?,
        stackId: json['stackId'] as String?,
        stackOrder: (json['stackOrder'] as num?)?.toInt() ?? 0,
        stackCollapsed: json['stackCollapsed'] as bool? ?? false,
        createdAt: (json['createdAt'] as num?)?.toInt() ?? nowMs(),
      );
}

class CanvasStroke {
  final String id;
  final List<Offset> points;

  /// Normalized pen pressure (0..1) per point for variable-width ink. Null for
  /// legacy strokes saved before pressure capture existed.
  final List<double>? pressures;
  int color;
  final double width;
  final bool highlighter;
  final String? docId;
  final int? page;
  final String workspaceId;
  Rect? _cachedBounds;
  /// Optional Phase 2.3 target scoping for ink-anywhere on cards:
  /// `targetKind == 'card'` with `targetId` set to the Excerpt/StickyNote id.
  final String? targetKind;
  final String? targetId;

  CanvasStroke({
    String? id,
    required this.points,
    this.pressures,
    required this.color,
    required this.width,
    this.highlighter = false,
    this.docId,
    this.page,
    this.workspaceId = 'main',
    this.targetKind,
    this.targetId,
  }) : id = id ?? newId('st_');

  Color get ink => colorFromInt(color, fallback: const Color(0xFF152238));

  /// Lazily cached centerline bounds inflated by the maximum tapered width.
  /// Used for viewport culling and fast erase rejection.
  Rect get bounds {
    final cached = _cachedBounds;
    if (cached != null) return cached;
    if (points.isEmpty) return _cachedBounds = Rect.zero;
    var minX = points.first.dx, maxX = points.first.dx;
    var minY = points.first.dy, maxY = points.first.dy;
    for (var i = 1; i < points.length; i++) {
      final p = points[i];
      if (p.dx < minX) minX = p.dx;
      if (p.dx > maxX) maxX = p.dx;
      if (p.dy < minY) minY = p.dy;
      if (p.dy > maxY) maxY = p.dy;
    }
    final pad = max(1.0, width * 0.8);
    return _cachedBounds = Rect.fromLTRB(
      minX - pad,
      minY - pad,
      maxX + pad,
      maxY + pad,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'points': points.map((p) => [p.dx, p.dy]).toList(),
        if (pressures != null) 'pressures': pressures,
        'color': color,
        'width': width,
        'highlighter': highlighter,
        'docId': docId,
        'page': page,
        'workspaceId': workspaceId,
        if (targetKind != null) 'targetKind': targetKind,
        if (targetId != null) 'targetId': targetId,
      };

  factory CanvasStroke.fromJson(Map<String, dynamic> json) {
    final raw = (json['points'] as List?) ?? const [];
    final rawPressures = json['pressures'];
    List<double>? pressures;
    if (rawPressures is List) {
      pressures = rawPressures
          .whereType<num>()
          .map((e) => e.toDouble().clamp(0.0, 1.0))
          .toList();
    }
    return CanvasStroke(
      id: json['id'] as String?,
      points: raw
          .whereType<List>()
          .map((p) => Offset(
                (p.isNotEmpty ? (p[0] as num).toDouble() : 0),
                (p.length > 1 ? (p[1] as num).toDouble() : 0),
              ))
          .toList(),
      pressures: pressures,
      color: (json['color'] as num?)?.toInt() ?? 0xFF152238,
      width: (json['width'] as num?)?.toDouble() ?? 2.5,
      highlighter: json['highlighter'] as bool? ?? false,
      docId: json['docId'] as String?,
      page: (json['page'] as num?)?.toInt(),
      workspaceId: json['workspaceId'] as String? ?? 'main',
      targetKind: json['targetKind'] as String?,
      targetId: json['targetId'] as String?,
    );
  }
}

/// Unified endpoint anchor for Phase 2 ink-links and cross-pane links.
/// Supports cards, PDF pages/rects, highlights, workspace points, and strokes.
class LinkAnchor {
  final String kind; // 'card' | 'page' | 'highlight' | 'point' | 'stroke'
  final String? id;
  final String? docId;
  final int? page;
  final List<double>? rectNorm;
  final double? fx; // relative 0..1 fraction (or world X when kind == 'point')
  final double? fy; // relative 0..1 fraction (or world Y when kind == 'point')

  const LinkAnchor({
    required this.kind,
    this.id,
    this.docId,
    this.page,
    this.rectNorm,
    this.fx,
    this.fy,
  });

  Map<String, dynamic> toJson() => {
        'kind': kind,
        if (id != null) 'id': id,
        if (docId != null) 'docId': docId,
        if (page != null) 'page': page,
        if (rectNorm != null) 'rectNorm': rectNorm,
        if (fx != null) 'fx': fx,
        if (fy != null) 'fy': fy,
      };

  static LinkAnchor? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final m = Map<String, dynamic>.from(raw);
    final kind = m['kind'] as String?;
    if (kind == null || kind.isEmpty) return null;
    return LinkAnchor(
      kind: kind,
      id: m['id'] as String?,
      docId: m['docId'] as String?,
      page: (m['page'] as num?)?.toInt(),
      rectNorm: (m['rectNorm'] as List?)
          ?.whereType<num>()
          .map((e) => e.toDouble())
          .toList(),
      fx: (m['fx'] as num?)?.toDouble(),
      fy: (m['fy'] as num?)?.toDouble(),
    );
  }
}

class CanvasLink {
  final String id;
  final String fromId;
  final String toId;
  String label;
  String workspaceId;
  /// Optional unified anchor metadata (backward-compatible with legacy links).
  final LinkAnchor? fromAnchor;
  final LinkAnchor? toAnchor;

  CanvasLink({
    required this.id,
    required this.fromId,
    required this.toId,
    this.label = '',
    this.workspaceId = 'main',
    this.fromAnchor,
    this.toAnchor,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'fromId': fromId,
        'toId': toId,
        'label': label,
        'workspaceId': workspaceId,
        if (fromAnchor != null) 'fromAnchor': fromAnchor!.toJson(),
        if (toAnchor != null) 'toAnchor': toAnchor!.toJson(),
      };

  factory CanvasLink.fromJson(Map<String, dynamic> json) => CanvasLink(
        id: json['id'] as String? ?? newId('l_'),
        fromId: json['fromId'] as String? ?? '',
        toId: json['toId'] as String? ?? '',
        label: json['label'] as String? ?? '',
        workspaceId: json['workspaceId'] as String? ?? 'main',
        fromAnchor: LinkAnchor.fromJson(json['fromAnchor']),
        toAnchor: LinkAnchor.fromJson(json['toAnchor']),
      );
}

class WorkspaceTab {
  final String id;
  String name;

  WorkspaceTab({required this.id, required this.name});

  Map<String, dynamic> toJson() => {'id': id, 'name': name};

  factory WorkspaceTab.fromJson(Map<String, dynamic> json) => WorkspaceTab(
        id: json['id'] as String? ?? 'main',
        name: json['name'] as String? ?? 'Main',
      );
}

// ---------------------------------------------------------------------------
// Legal Intelligence & Case Command Center User State
// ---------------------------------------------------------------------------

class CaseTask {
  final String id;
  String text;
  bool done;

  CaseTask({required this.id, required this.text, this.done = false});

  Map<String, dynamic> toJson() => {'id': id, 'text': text, 'done': done};

  factory CaseTask.fromJson(Map<String, dynamic> json) => CaseTask(
        id: json['id'] as String? ?? newId('t_'),
        text: json['text'] as String? ?? '',
        done: json['done'] as bool? ?? false,
      );
}

class LegalAuthority {
  final String id;
  String title;
  String citation;
  String notes;

  LegalAuthority({
    required this.id,
    required this.title,
    this.citation = '',
    this.notes = '',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'citation': citation,
        'notes': notes,
      };

  factory LegalAuthority.fromJson(Map<String, dynamic> json) => LegalAuthority(
        id: json['id'] as String? ?? newId('au_'),
        title: json['title'] as String? ?? '',
        citation: json['citation'] as String? ?? '',
        notes: json['notes'] as String? ?? '',
      );
}

class Matter {
  final String id;
  String name;
  String client;
  String docket;
  String? folderId;
  final String owner;
  final int createdAt;
  int updatedAt;
  int? lastOpenedAt;
  List<MatterDoc> docs;
  List<Excerpt> excerpts;
  List<StickyNote> notes;
  List<CanvasStroke> strokes;
  List<CanvasLink> links;
  List<PdfHighlight> highlights;
  List<DocBookmark> bookmarks;
  List<DocLink> docLinks;
  List<WorkspaceTab> workspaces;
  String activeWorkspaceId;
  List<CaseTask> tasks;
  List<LegalAuthority> authorities;
  List<String> userIssues;
  List<String> userConclusions;
  List<String> userParties;

  Matter({
    required this.id,
    required this.name,
    this.client = '',
    this.docket = '',
    this.folderId,
    required this.owner,
    required this.createdAt,
    required this.updatedAt,
    this.lastOpenedAt,
    List<MatterDoc>? docs,
    List<Excerpt>? excerpts,
    List<StickyNote>? notes,
    List<CanvasStroke>? strokes,
    List<CanvasLink>? links,
    List<PdfHighlight>? highlights,
    List<DocBookmark>? bookmarks,
    List<DocLink>? docLinks,
    List<WorkspaceTab>? workspaces,
    this.activeWorkspaceId = 'main',
    List<CaseTask>? tasks,
    List<LegalAuthority>? authorities,
    List<String>? userIssues,
    List<String>? userConclusions,
    List<String>? userParties,
  })  : docs = docs ?? [],
        excerpts = excerpts ?? [],
        notes = notes ?? [],
        strokes = strokes ?? [],
        links = links ?? [],
        highlights = highlights ?? [],
        bookmarks = bookmarks ?? [],
        docLinks = docLinks ?? [],
        workspaces = workspaces ?? [WorkspaceTab(id: 'main', name: 'Main')],
        tasks = tasks ?? [],
        authorities = authorities ?? [],
        userIssues = userIssues ?? [],
        userConclusions = userConclusions ?? [],
        userParties = userParties ?? [];

  int get documentCount => docs.length;
  int get totalPages => docs.fold(0, (sum, d) => sum + d.visiblePages.length);
  int get excerptCount => excerpts.length;
  String get primaryDocName => docs.isNotEmpty ? docs.first.name : '';

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'client': client,
        'docket': docket,
        'folderId': folderId,
        'owner': owner,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
        'lastOpenedAt': lastOpenedAt,
        'docs': docs.map((d) => d.toJson()).toList(),
        'excerpts': excerpts.map((e) => e.toJson()).toList(),
        'notes': notes.map((n) => n.toJson()).toList(),
        'strokes': strokes.map((s) => s.toJson()).toList(),
        'links': links.map((l) => l.toJson()).toList(),
        'highlights': highlights.map((h) => h.toJson()).toList(),
        'bookmarks': bookmarks.map((b) => b.toJson()).toList(),
        'docLinks': docLinks.map((dl) => dl.toJson()).toList(),
        'workspaces': workspaces.map((w) => w.toJson()).toList(),
        'activeWorkspaceId': activeWorkspaceId,
        'tasks': tasks.map((t) => t.toJson()).toList(),
        'authorities': authorities.map((a) => a.toJson()).toList(),
        'userIssues': userIssues,
        'userConclusions': userConclusions,
        'userParties': userParties,
      };

  factory Matter.fromJson(Map<String, dynamic> json) {
    final ws = ((json['workspaces'] as List?) ?? const [])
        .whereType<Map>()
        .map((w) => WorkspaceTab.fromJson(Map<String, dynamic>.from(w)))
        .toList();
    return Matter(
      id: json['id'] as String? ?? newId('m_'),
      name: json['name'] as String? ?? 'Untitled matter',
      client: json['client'] as String? ?? '',
      docket: json['docket'] as String? ?? '',
      folderId: json['folderId'] as String?,
      owner: json['owner'] as String? ?? 'guest',
      createdAt: (json['createdAt'] as num?)?.toInt() ?? nowMs(),
      updatedAt: (json['updatedAt'] as num?)?.toInt() ?? nowMs(),
      lastOpenedAt: (json['lastOpenedAt'] as num?)?.toInt(),
      docs: ((json['docs'] as List?) ?? const [])
          .whereType<Map>()
          .map((d) => MatterDoc.fromJson(Map<String, dynamic>.from(d)))
          .toList(),
      excerpts: ((json['excerpts'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => Excerpt.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      notes: ((json['notes'] as List?) ?? const [])
          .whereType<Map>()
          .map((n) => StickyNote.fromJson(Map<String, dynamic>.from(n)))
          .toList(),
      strokes: ((json['strokes'] as List?) ?? const [])
          .whereType<Map>()
          .map((s) => CanvasStroke.fromJson(Map<String, dynamic>.from(s)))
          .toList(),
      links: ((json['links'] as List?) ?? const [])
          .whereType<Map>()
          .map((l) => CanvasLink.fromJson(Map<String, dynamic>.from(l)))
          .toList(),
      highlights: ((json['highlights'] as List?) ?? const [])
          .whereType<Map>()
          .map((h) => PdfHighlight.fromJson(Map<String, dynamic>.from(h)))
          .toList(),
      bookmarks: ((json['bookmarks'] as List?) ?? const [])
          .whereType<Map>()
          .map((b) => DocBookmark.fromJson(Map<String, dynamic>.from(b)))
          .toList(),
      docLinks: ((json['docLinks'] as List?) ?? const [])
          .whereType<Map>()
          .map((dl) => DocLink.fromJson(Map<String, dynamic>.from(dl)))
          .toList(),
      workspaces: ws.isEmpty ? [WorkspaceTab(id: 'main', name: 'Main')] : ws,
      activeWorkspaceId: json['activeWorkspaceId'] as String? ?? 'main',
      tasks: ((json['tasks'] as List?) ?? const [])
          .whereType<Map>()
          .map((t) => CaseTask.fromJson(Map<String, dynamic>.from(t)))
          .toList(),
      authorities: ((json['authorities'] as List?) ?? const [])
          .whereType<Map>()
          .map((a) => LegalAuthority.fromJson(Map<String, dynamic>.from(a)))
          .toList(),
      userIssues: ((json['userIssues'] as List?) ?? const []).whereType<String>().toList(),
      userConclusions: ((json['userConclusions'] as List?) ?? const []).whereType<String>().toList(),
      userParties: ((json['userParties'] as List?) ?? const []).whereType<String>().toList(),
    );
  }
}

// ---------------------------------------------------------------------------
// Notebooks
// ---------------------------------------------------------------------------

enum NotebookMode { pages, freehand }

enum PaperPattern { blank, ruled, grid, graph, dotted, cornell }

enum NotebookTint { white, cream, blue, green, dark }

enum NotebookRuling { narrow, college, wide }

enum PenToolType { hand, pen, pencil, marker, highlighter, eraser, shape, lasso, text, sticky, sticker }

enum ShapeKind { rectangle, circle, line, arrow }

String paperPatternName(PaperPattern p) {
  switch (p) {
    case PaperPattern.blank:
      return 'Blank';
    case PaperPattern.ruled:
      return 'Lined';
    case PaperPattern.grid:
      return 'Grid';
    case PaperPattern.graph:
      return 'Graph';
    case PaperPattern.dotted:
      return 'Dotted';
    case PaperPattern.cornell:
      return 'Cornell';
  }
}

class InkPointData {
  final Offset offset;
  final double pressure;

  InkPointData(this.offset, [this.pressure = 0.5]);

  List<double> toJson() => [offset.dx, offset.dy, pressure];

  factory InkPointData.fromJson(List raw) => InkPointData(
        Offset(
          (raw.isNotEmpty ? (raw[0] as num).toDouble() : 0),
          (raw.length > 1 ? (raw[1] as num).toDouble() : 0),
        ),
        raw.length > 2 ? (raw[2] as num).toDouble() : 0.5,
      );
}

class NotebookStroke {
  final String id;
  final List<InkPointData> points;
  int color;
  double width;
  bool highlighter;
  String tip; // 'pen' | 'pencil' | 'marker' | 'highlighter'
  Rect? _cachedBounds;

  NotebookStroke({
    String? id,
    required this.points,
    required this.color,
    required this.width,
    this.highlighter = false,
    this.tip = 'pen',
  }) : id = id ?? newId('nk_');

  Color get ink => colorFromInt(color, fallback: const Color(0xFF152238));

  /// Lazily cached bounds inflated by the maximum tapered width.
  Rect get bounds {
    final cached = _cachedBounds;
    if (cached != null) return cached;
    if (points.isEmpty) return _cachedBounds = Rect.zero;
    var minX = points.first.offset.dx, maxX = points.first.offset.dx;
    var minY = points.first.offset.dy, maxY = points.first.offset.dy;
    for (var i = 1; i < points.length; i++) {
      final p = points[i].offset;
      if (p.dx < minX) minX = p.dx;
      if (p.dx > maxX) maxX = p.dx;
      if (p.dy < minY) minY = p.dy;
      if (p.dy > maxY) maxY = p.dy;
    }
    final pad = max(1.0, width * 0.8);
    return _cachedBounds = Rect.fromLTRB(
      minX - pad,
      minY - pad,
      maxX + pad,
      maxY + pad,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'points': points.map((p) => p.toJson()).toList(),
        'color': color,
        'width': width,
        'highlighter': highlighter,
        'tip': tip,
      };

  factory NotebookStroke.fromJson(Map<String, dynamic> json) => NotebookStroke(
        id: json['id'] as String?,
        points: ((json['points'] as List?) ?? const [])
            .whereType<List>()
            .map(InkPointData.fromJson)
            .toList(),
        color: (json['color'] as num?)?.toInt() ?? 0xFF152238,
        width: (json['width'] as num?)?.toDouble() ?? 3,
        highlighter: json['highlighter'] as bool? ?? false,
        tip: json['tip'] as String? ?? 'pen',
      );
}

class NotebookShape {
  final String id;
  ShapeKind kind;
  Offset start;
  Offset end;
  int color;
  double width;

  NotebookShape({
    required this.id,
    required this.kind,
    required this.start,
    required this.end,
    required this.color,
    required this.width,
  });

  Color get ink => colorFromInt(color, fallback: const Color(0xFF152238));

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'start': [start.dx, start.dy],
        'end': [end.dx, end.dy],
        'color': color,
        'width': width,
      };

  factory NotebookShape.fromJson(Map<String, dynamic> json) {
    final s = (json['start'] as List?) ?? const [0, 0];
    final e = (json['end'] as List?) ?? const [0, 0];
    return NotebookShape(
      id: json['id'] as String? ?? newId('sh_'),
      kind: ShapeKind.values.firstWhere(
        (k) => k.name == json['kind'],
        orElse: () => ShapeKind.rectangle,
      ),
      start: Offset((s[0] as num).toDouble(), (s[1] as num).toDouble()),
      end: Offset((e[0] as num).toDouble(), (e[1] as num).toDouble()),
      color: (json['color'] as num?)?.toInt() ?? 0xFF152238,
      width: (json['width'] as num?)?.toDouble() ?? 3,
    );
  }
}

class NotebookSticky {
  final String id;
  Offset position;
  String text;
  int color;
  double width;
  String style; // 'sticky' | 'text' | 'checklist' | 'sticker'
  bool handwriting;
  String? videoUrl;
  String? imageKey;

  NotebookSticky({
    required this.id,
    required this.position,
    this.text = '',
    this.color = 0xFFFEF08A,
    this.width = 240,
    this.style = 'sticky',
    this.handwriting = false,
    this.videoUrl,
    this.imageKey,
  });

  Color get accent => colorFromInt(color, fallback: const Color(0xFFFEF08A));

  Map<String, dynamic> toJson() => {
        'id': id,
        'position': [position.dx, position.dy],
        'text': text,
        'color': color,
        'width': width,
        'style': style,
        'handwriting': handwriting,
        'videoUrl': videoUrl,
        'imageKey': imageKey,
      };

  factory NotebookSticky.fromJson(Map<String, dynamic> json) {
    final p = (json['position'] as List?) ?? const [0, 0];
    return NotebookSticky(
      id: json['id'] as String? ?? newId('ns_'),
      position: Offset((p[0] as num).toDouble(), (p[1] as num).toDouble()),
      text: json['text'] as String? ?? '',
      color: (json['color'] as num?)?.toInt() ?? 0xFFFEF08A,
      width: (json['width'] as num?)?.toDouble() ?? 240,
      style: json['style'] as String? ?? 'sticky',
      handwriting: json['handwriting'] as bool? ?? false,
      videoUrl: json['videoUrl'] as String?,
      imageKey: json['imageKey'] as String?,
    );
  }
}

class NotebookMark {
  final String id;
  String text;
  final String pageId;
  bool done;
  final int createdAt;

  NotebookMark({
    required this.id,
    required this.text,
    required this.pageId,
    this.done = false,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'text': text,
        'pageId': pageId,
        'done': done,
        'createdAt': createdAt,
      };

  factory NotebookMark.fromJson(Map<String, dynamic> json) => NotebookMark(
        id: json['id'] as String? ?? newId('nm_'),
        text: json['text'] as String? ?? '',
        pageId: json['pageId'] as String? ?? '',
        done: json['done'] as bool? ?? false,
        createdAt: (json['createdAt'] as num?)?.toInt() ?? nowMs(),
      );
}

class NotebookPage {
  final String id;
  int pageNumber;
  PaperPattern pattern;
  NotebookTint tint;
  NotebookRuling ruling;
  List<NotebookStroke> strokes;
  List<NotebookStroke> redoStack;
  List<NotebookShape> shapes;
  List<NotebookSticky> stickies;

  NotebookPage({
    String? id,
    required this.pageNumber,
    this.pattern = PaperPattern.ruled,
    this.tint = NotebookTint.white,
    this.ruling = NotebookRuling.college,
    List<NotebookStroke>? strokes,
    List<NotebookStroke>? redoStack,
    List<NotebookShape>? shapes,
    List<NotebookSticky>? stickies,
  })  : id = id ?? newId('np_'),
        strokes = strokes ?? [],
        redoStack = redoStack ?? [],
        shapes = shapes ?? [],
        stickies = stickies ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'pageNumber': pageNumber,
        'pattern': pattern.name,
        'tint': tint.name,
        'ruling': ruling.name,
        'strokes': strokes.map((s) => s.toJson()).toList(),
        'shapes': shapes.map((s) => s.toJson()).toList(),
        'stickies': stickies.map((s) => s.toJson()).toList(),
      };

  factory NotebookPage.fromJson(Map<String, dynamic> json) => NotebookPage(
        id: json['id'] as String?,
        pageNumber: (json['pageNumber'] as num?)?.toInt() ?? 1,
        pattern: PaperPattern.values.firstWhere(
          (p) => p.name == json['pattern'],
          orElse: () => PaperPattern.ruled,
        ),
        tint: NotebookTint.values.firstWhere(
          (t) => t.name == json['tint'],
          orElse: () => NotebookTint.white,
        ),
        ruling: NotebookRuling.values.firstWhere(
          (r) => r.name == json['ruling'],
          orElse: () => NotebookRuling.college,
        ),
        strokes: ((json['strokes'] as List?) ?? const [])
            .whereType<Map>()
            .map((s) => NotebookStroke.fromJson(Map<String, dynamic>.from(s)))
            .toList(),
        shapes: ((json['shapes'] as List?) ?? const [])
            .whereType<Map>()
            .map((s) => NotebookShape.fromJson(Map<String, dynamic>.from(s)))
            .toList(),
        stickies: ((json['stickies'] as List?) ?? const [])
            .whereType<Map>()
            .map((s) => NotebookSticky.fromJson(Map<String, dynamic>.from(s)))
            .toList(),
      );
}

class Notebook {
  final String id;
  String title;
  final String owner;
  final int createdAt;
  int updatedAt;
  int? lastOpenedAt;
  String tag;
  NotebookMode mode;
  int coverColor;
  List<NotebookPage> pages;
  List<NotebookMark> marks;

  Notebook({
    required this.id,
    required this.title,
    required this.owner,
    required this.createdAt,
    required this.updatedAt,
    this.lastOpenedAt,
    this.tag = 'Notes',
    this.mode = NotebookMode.pages,
    this.coverColor = 0xFFF59E0B,
    List<NotebookPage>? pages,
    List<NotebookMark>? marks,
  })  : pages = pages ?? [NotebookPage(pageNumber: 1)],
        marks = marks ?? [];

  int get strokeCount =>
      pages.fold(0, (sum, p) => sum + p.strokes.length + p.shapes.length + p.stickies.length);

  String get previewText {
    for (final p in pages) {
      for (final s in p.stickies) {
        final t = s.text.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (t.isNotEmpty) return t;
      }
    }
    return '';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'owner': owner,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
        'lastOpenedAt': lastOpenedAt,
        'tag': tag,
        'mode': mode.name,
        'coverColor': coverColor,
        'pages': pages.map((p) => p.toJson()).toList(),
        'marks': marks.map((m) => m.toJson()).toList(),
      };

  factory Notebook.fromJson(Map<String, dynamic> json) => Notebook(
        id: json['id'] as String? ?? newId('nb_'),
        title: json['title'] as String? ?? 'Notebook',
        owner: json['owner'] as String? ?? 'guest',
        createdAt: (json['createdAt'] as num?)?.toInt() ?? nowMs(),
        updatedAt: (json['updatedAt'] as num?)?.toInt() ?? nowMs(),
        lastOpenedAt: (json['lastOpenedAt'] as num?)?.toInt(),
        tag: json['tag'] as String? ?? 'Notes',
        mode: NotebookMode.values.firstWhere(
          (m) => m.name == json['mode'],
          orElse: () => NotebookMode.pages,
        ),
        coverColor: (json['coverColor'] as num?)?.toInt() ?? 0xFFF59E0B,
        pages: ((json['pages'] as List?) ?? const [])
            .whereType<Map>()
            .map((p) => NotebookPage.fromJson(Map<String, dynamic>.from(p)))
            .toList(),
        marks: ((json['marks'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => NotebookMark.fromJson(Map<String, dynamic>.from(m)))
            .toList(),
      );
}

// ---------------------------------------------------------------------------
// Sharing & Auth
// ---------------------------------------------------------------------------

class Share {
  final String id;
  final String matterId;
  final String matterName;
  final String fromEmail;
  final String toEmail;
  final String role;
  final int sharedAt;
  int? openedAt;

  /// True when this record came from the Briefly API (as opposed to a legacy
  /// device-local share).
  final bool remote;

  Share({
    required this.id,
    required this.matterId,
    required this.matterName,
    required this.fromEmail,
    required this.toEmail,
    this.role = 'edit',
    required this.sharedAt,
    this.openedAt,
    this.remote = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'matterId': matterId,
        'matterName': matterName,
        'fromEmail': fromEmail,
        'toEmail': toEmail,
        'role': role,
        'sharedAt': sharedAt,
        'openedAt': openedAt,
        'remote': remote,
      };

  factory Share.fromJson(Map<String, dynamic> json) => Share(
        id: json['id'] as String? ?? newId('s_'),
        matterId: json['matterId'] as String? ?? '',
        matterName: json['matterName'] as String? ?? 'Matter',
        fromEmail: json['fromEmail'] as String? ?? '',
        toEmail: json['toEmail'] as String? ?? '',
        role: json['role'] as String? ?? 'edit',
        sharedAt: (json['sharedAt'] as num?)?.toInt() ?? nowMs(),
        openedAt: (json['openedAt'] as num?)?.toInt(),
        remote: json['remote'] as bool? ?? false,
      );
}

class AppUser {
  final String email;
  String name;
  final String passwordHash;
  final String salt;
  final int createdAt;

  AppUser({
    required this.email,
    required this.name,
    required this.passwordHash,
    required this.salt,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'email': email,
        'name': name,
        'passwordHash': passwordHash,
        'salt': salt,
        'createdAt': createdAt,
      };

  factory AppUser.fromJson(Map<String, dynamic> json) => AppUser(
        email: json['email'] as String? ?? '',
        name: json['name'] as String? ?? '',
        passwordHash: json['passwordHash'] as String? ?? '',
        salt: json['salt'] as String? ?? '',
        createdAt: (json['createdAt'] as num?)?.toInt() ?? nowMs(),
      );
}
