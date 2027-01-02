import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter, PointerDeviceKind;

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/gestures.dart'
    show GestureBinding, PointerHoverEvent, PointerScrollEvent;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/app_models.dart';
import '../models/sync_collab_models.dart';
import '../services/advanced_export_service.dart';
import '../services/auth_service.dart';
import '../services/doc_import_service.dart';
import '../services/export_service.dart';
import '../services/file_pick_helper.dart';
import '../services/intel_service.dart';
import '../services/library_service.dart';
import '../services/ocr_backend_register.dart';
import '../services/ocr_service.dart';
import '../services/pdf_service.dart';
import '../services/pdf_text_extractor.dart';
import '../services/search_index.dart';
import '../services/search_service.dart';
import '../services/storage_service.dart';
import '../services/sync_engine.dart';
import '../services/theme_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/app_modals.dart';
import '../widgets/app_widgets.dart';
import '../widgets/brand_mark.dart';
import '../widgets/ink_painting.dart';
import '../widgets/workspace/case_intel_drawer.dart';
import '../widgets/workspace/comments_panel.dart';
import '../widgets/workspace/counsel_chat.dart';
import '../widgets/workspace/export_modals.dart';
import '../widgets/workspace/global_search_modal.dart';
import '../widgets/workspace/link_map_modal.dart';
import '../widgets/workspace/ocr_queue_panel.dart';
import '../widgets/workspace/page_editor_modal.dart';
import '../widgets/workspace/redaction_modal.dart';
import '../widgets/workspace/sync_status_pill.dart';
import '../widgets/workspace/tag_manager_modal.dart';
import '../widgets/workspace/transcript_modal.dart';
import '../workspace/document_annotations.dart';
import '../workspace/excerpt_resize.dart';
import '../workspace/link_geometry.dart';
import '../workspace/selection_geometry.dart';
import '../workspace/shape_snap.dart';
import '../workspace/workspace_camera.dart';

class _TextSel {
  final String docId;
  final int page;
  final String text;
  final List<double>? rectNorm;
  final List<List<double>>? lineRects;
  final List<Offset>? polygon;
  const _TextSel({
    required this.docId,
    required this.page,
    required this.text,
    this.rectNorm,
    this.lineRects,
    this.polygon,
  });
}

class _PickedText {
  final String text;
  final List<double> rectNorm;
  final List<List<double>> lineRects;
  const _PickedText({
    required this.text,
    required this.rectNorm,
    this.lineRects = const [],
  });
}

class WorkspaceScreen extends StatefulWidget {
  final Matter matter;
  final bool isFreehandNotebook;

  const WorkspaceScreen({
    super.key,
    required this.matter,
    this.isFreehandNotebook = false,
  });

  @override
  State<WorkspaceScreen> createState() => _WorkspaceScreenState();
}

class _WorkspaceScreenState extends State<WorkspaceScreen> {
  final _lib = LibraryService.instance;
  final _auth = AuthService.instance;
  final _pdf = PdfService.instance;

  // Pane visibility & split ratio
  late bool _showFiles;
  late bool _showDoc;
  bool _showWorkspace = true;
  double _splitRatio = 0.46;

  // Topbar search & edit title
  final _searchCtrl = TextEditingController();
  final _topBarScroll = ScrollController();
  String _searchQuery = '';
  bool _editingTitle = false;
  late final TextEditingController _titleCtrl;

  // Document reader state
  MatterDoc? _activeDoc;
  final List<MatterDoc> _compareDocs = [];
  final Map<String, ScrollController> _compareScrollCtrls = {};
  double _mainPaneFlex = 1.0;
  bool _shapeSnapEnabled = true;
  bool _syncCompareScroll = false;
  bool _syncingScroll = false;
  int _searchHitIndex = 0;
  String? _squeezeTag;
  int _activePage = 1;
  String _docTool = 'select'; // 'select' | 'hand' | 'lasso' | 'clip' | 'draw' | 'highlight' | 'erase'
  bool _stylusAutoDraw = true;
  bool _docTextLayerMode = false;
  bool _pdfInkHighlighter = false;
  Color _pdfInkColor = const Color(0xFFDC2626);
  final double _pdfInkWidth = 2.6;
  bool _stylusDrawingActive = false;
  double _docGestureBodyW = 0;
  double _docGestureBodyH = 0;
  final Set<String> _textLinesRequested = <String>{};
  final _docScrollLock = ValueNotifier<bool>(false);
  int? _docActivePointer;
  PointerDeviceKind? _docActivePointerKind;
  int _docLastStylusUpMs = 0;
  bool _docEraseDirty = false;
  int? _wsActivePointer;
  PointerDeviceKind? _wsActivePointerKind;
  int _wsLastStylusUpMs = 0;
  bool _wsEraseDirty = false;
  bool _partialEraser = true;
  double _docZoom = 1.0;
  final Map<int, Offset> _docTouchPointers = <int, Offset>{};
  bool _docTransforming = false;
  double _docLastSpan = 1;
  Offset _docLastFocal = Offset.zero;
  final Map<int, Offset> _wsTouchPointers = <int, Offset>{};
  bool _wsTransforming = false;
  double _wsLastSpan = 1;
  Offset _wsLastFocal = Offset.zero;
  Timer? _pageWarmTimer;
  final GlobalKey _docViewportKey = GlobalKey();
  bool _pageSyncScheduled = false;
  bool _viewportChecked = false;
  bool _squeeze = false;
  int _squeezeContext = 1;
  String _squeezeMode = 'all'; // 'all' | 'ink' | 'highlights' | 'notes' | 'search'
  final Set<String> _expandedSqueezeKeys = {};
  bool _showDocIntel = true;
  bool _docIntelExpanded = false;
  String _docIntelTab = 'people';
  final _docScrollCtrl = ScrollController();
  final Map<String, Future<RenderedPage>> _pageRenderCache = {};
  final Map<String, GlobalKey> _pageKeys = {};
  final Map<String, GlobalKey> _pageBodyKeys = {};
  _TextSel? _pendingSelection;
  int _selectionColor = 0xFFFFE566;
  late String _selectionTag;
  ({String docId, int page, String text})? _docLinkStart;

  // Active marquee / lasso / PDF ink state
  int? _marqueePage;
  int? _lassoPage;
  int? _pdfDrawingPage;
  String? _pdfDrawingDocId;
  final _docInkCtrl = LiveInkController();
  final _docInkCache = InkPathCache();
  final _docInkRepaint = ValueNotifier<int>(0);

  // Workspace canvas state
  String _workspaceView = 'canvas'; // 'canvas' | 'timeline'
  String _wsTool = 'move'; // 'move' | 'draw' | 'erase'
  Offset _wsPan = Offset.zero;
  double _wsZoom = 1.0;
  Size _wsViewportSize = Size.zero;
  String? _activeTagFilter;
  String? _selectedCardId;
  String? _stackDropTargetId;
  String? _focusedExcerptId;
  bool _showPointOutFlash = false;
  Timer? _pointOutTimer;
  String? _linkingFromId;
  int _cachedBadgeCount = 0;
  String? _cachedDocIntelKey;
  DocumentIntelligence? _cachedDocIntel;
  final _wsInkCtrl = LiveInkController();
  final _wsInkCache = InkPathCache();
  final _wsInkRepaint = ValueNotifier<int>(0);
  Color _wsInkColor = const Color(0xFF152238);
  final double _wsInkWidth = 3.0;
  bool _wsHighlighter = false;

  // Drawers
  bool _showIntelDrawer = false;
  bool _showChatDrawer = false;

  // Sidebar expand state
  bool _sbDocsOpen = true;
  bool _sbTocOpen = true;
  bool _sbTagsOpen = true;
  bool _sbHlOpen = true;
  bool _sbConnOpen = true;
  bool _sbBmOpen = false;

  // Collaboration comments persisted per matter
  List<MatterComment> _comments = [];

  void _loadComments() {
    final raw =
        StorageService.instance.getString('comments_${widget.matter.id}');
    if (raw == null || raw.isEmpty) return;
    try {
      final list = jsonDecode(raw) as List;
      _comments = list
          .whereType<Map>()
          .map((m) => MatterComment.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    } catch (_) {}
  }

  void _saveComments() {
    unawaited(
      StorageService.instance.setString(
        'comments_${widget.matter.id}',
        jsonEncode(_comments.map((c) => c.toJson()).toList()),
      ),
    );
  }

  // Undo / Redo snapshot stacks
  final List<String> _undoStack = [];
  final List<String> _redoStack = [];

  bool get _isDesktopMousePlatform =>
      defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.linux;

  @override
  void initState() {
    super.initState();
    _docTool = _isDesktopMousePlatform ? 'select' : 'hand';
    _showFiles = !widget.isFreehandNotebook;
    _showDoc = !widget.isFreehandNotebook;
    _titleCtrl = TextEditingController(text: widget.matter.name);
    _selectionTag = _lib.settings.defaultIssueTag;
    _docZoom = _lib.settings.pdfZoom;
    if (widget.matter.docs.isNotEmpty) {
      _activeDoc = widget.matter.docs.first;
      final vis = _activeDoc!.visiblePages;
      _activePage = vis.isNotEmpty ? vis.first : 1;
    }
    _refreshIntelCaches();
    _loadComments();
    SyncEngine.instance.init();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _lib.touchMatter(widget.matter);
        _schedulePageWarmup();
      }
    });
    _lib.addListener(_onLibChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_viewportChecked) {
      _viewportChecked = true;
      final w = MediaQuery.sizeOf(context).width;
      if (w < 1080 && _showFiles) {
        _showFiles = false;
      }
      if (w < 760 && !widget.isFreehandNotebook) {
        // On compact mobile screens start focused on Document pane (user can switch to Workspace cleanly)
        _showDoc = true;
        _showWorkspace = false;
      }
    }
  }

  @override
  void dispose() {
    _pointOutTimer?.cancel();
    _pageWarmTimer?.cancel();
    _lib.removeListener(_onLibChanged);
    unawaited(_lib.flushNow());
    _searchCtrl.dispose();
    _topBarScroll.dispose();
    _titleCtrl.dispose();
    _docScrollCtrl.dispose();
    for (final c in _compareScrollCtrls.values) {
      c.dispose();
    }
    _compareScrollCtrls.clear();
    _docScrollLock.dispose();
    _docInkCtrl.dispose();
    _wsInkCtrl.dispose();
    _docInkRepaint.dispose();
    _wsInkRepaint.dispose();
    super.dispose();
  }

  void _refreshIntelCaches() {
    final intel = IntelService.instance.buildCaseIntel(widget.matter);
    _cachedBadgeCount =
        intel.conflicts.where((c) => c.status == 'open').length +
        widget.matter.tasks.where((t) => !t.done).length;
    _cachedDocIntelKey = null;
    _cachedDocIntel = null;
  }

  void _onLibChanged() {
    if (!mounted) return;
    if (_activeDoc == null && widget.matter.docs.isNotEmpty) {
      _activeDoc = widget.matter.docs.first;
      final vis = _activeDoc!.visiblePages;
      _activePage = vis.isNotEmpty ? vis.first : 1;
    }
    _refreshIntelCaches();
    if (!_docTransforming &&
        (_docZoom - _lib.settings.pdfZoom).abs() > 0.01) {
      _docZoom = _lib.settings.pdfZoom;
    }
    setState(() {});
  }

  // -------------------------------------------------------------------------
  // Undo / Redo Snapshot Helpers
  // -------------------------------------------------------------------------

  String _captureSnapshot() => jsonEncode({
    'excerpts': widget.matter.excerpts.map((e) => e.toJson()).toList(),
    'notes': widget.matter.notes.map((n) => n.toJson()).toList(),
    'highlights': widget.matter.highlights.map((h) => h.toJson()).toList(),
    'links': widget.matter.links.map((l) => l.toJson()).toList(),
    'strokes': widget.matter.strokes.map((s) => s.toJson()).toList(),
    'bookmarks': widget.matter.bookmarks.map((b) => b.toJson()).toList(),
    'docLinks': widget.matter.docLinks.map((d) => d.toJson()).toList(),
    'docIds': widget.matter.docs.map((d) => d.id).toList(),
    'docsMeta': {
      for (final d in widget.matter.docs)
        d.id: {
          'pageCount': d.pageCount,
          'pageOrder': d.pageOrder,
          'hiddenPages': d.hiddenPages,
          'pageRotations': {
            for (final e in d.pageRotations.entries) '${e.key}': e.value,
          },
          'pageLabels': d.pageLabels.map((l) => l.toJson()).toList(),
          'batesPrefix': d.batesPrefix,
          'batesStart': d.batesStart,
          'batesDigits': d.batesDigits,
        },
    },
  });

  void _recordUndo() {
    _undoStack.add(_captureSnapshot());
    if (_undoStack.length > 30) _undoStack.removeAt(0);
    _redoStack.clear();
  }

  void _applySnapshot(String raw) {
    final m = jsonDecode(raw) as Map<String, dynamic>;
    widget.matter.excerpts = ((m['excerpts'] as List?) ?? [])
        .whereType<Map>()
        .map((e) => Excerpt.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    widget.matter.notes = ((m['notes'] as List?) ?? [])
        .whereType<Map>()
        .map((n) => StickyNote.fromJson(Map<String, dynamic>.from(n)))
        .toList();
    widget.matter.highlights = ((m['highlights'] as List?) ?? [])
        .whereType<Map>()
        .map((h) => PdfHighlight.fromJson(Map<String, dynamic>.from(h)))
        .toList();
    widget.matter.links = ((m['links'] as List?) ?? [])
        .whereType<Map>()
        .map((l) => CanvasLink.fromJson(Map<String, dynamic>.from(l)))
        .toList();
    widget.matter.strokes = ((m['strokes'] as List?) ?? [])
        .whereType<Map>()
        .map((s) => CanvasStroke.fromJson(Map<String, dynamic>.from(s)))
        .toList();
    widget.matter.bookmarks = ((m['bookmarks'] as List?) ?? [])
        .whereType<Map>()
        .map((b) => DocBookmark.fromJson(Map<String, dynamic>.from(b)))
        .toList();
    widget.matter.docLinks = ((m['docLinks'] as List?) ?? [])
        .whereType<Map>()
        .map((d) => DocLink.fromJson(Map<String, dynamic>.from(d)))
        .toList();
    final rawDocIds = m['docIds'];
    if (rawDocIds is List) {
      final keepIds = rawDocIds.whereType<String>().toSet();
      widget.matter.docs.removeWhere((d) => !keepIds.contains(d.id));
    }
    final rawMeta = m['docsMeta'];
    if (rawMeta is Map) {
      for (final d in widget.matter.docs) {
        final meta = rawMeta[d.id];
        if (meta is! Map) continue;
        final dm = Map<String, dynamic>.from(meta);
        d.pageCount = (dm['pageCount'] as num?)?.toInt() ?? d.pageCount;
        d.pageOrder = ((dm['pageOrder'] as List?) ?? const [])
            .whereType<num>()
            .map((e) => e.toInt())
            .toList();
        d.hiddenPages = ((dm['hiddenPages'] as List?) ?? const [])
            .whereType<num>()
            .map((e) => e.toInt())
            .toList();
        final rotRaw = dm['pageRotations'];
        d.pageRotations = {};
        if (rotRaw is Map) {
          for (final e in rotRaw.entries) {
            final k = int.tryParse('${e.key}');
            if (k != null && e.value is num) {
              d.pageRotations[k] = (e.value as num).toInt();
            }
          }
        }
        d.pageLabels = ((dm['pageLabels'] as List?) ?? const [])
            .whereType<Map>()
            .map((l) => PageLabelRange.fromJson(Map<String, dynamic>.from(l)))
            .toList();
        d.batesPrefix = dm['batesPrefix'] as String?;
        d.batesStart = (dm['batesStart'] as num?)?.toInt();
        d.batesDigits = (dm['batesDigits'] as num?)?.toInt() ?? d.batesDigits;
      }
    }
    _docInkRepaint.value++;
    _wsInkRepaint.value++;
    _lib.saveMatter(widget.matter);
    _refreshIntelCaches();
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    _redoStack.add(_captureSnapshot());
    _applySnapshot(_undoStack.removeLast());
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    _undoStack.add(_captureSnapshot());
    _applySnapshot(_redoStack.removeLast());
  }

  // -------------------------------------------------------------------------
  // Navigation & Actions
  // -------------------------------------------------------------------------

  static const TextStyle _docTypesetStyle = TextStyle(
    fontFamily: 'Source Serif 4',
    fontSize: 16.5,
    height: 1.72,
    color: Color(0xFF0F172A),
  );

  ({int start, int end})? _findJoinedRange(String joined, String snippet) =>
      findJoinedRange(joined, snippet);

  Rect? _measureTypesetExcerptRect(
    BuildContext context,
    String pageText,
    String snippet,
    BoxConstraints box,
  ) {
    if (pageText.isEmpty || snippet.trim().isEmpty || box.maxWidth <= 96) {
      return null;
    }
    final joined = pageText
        .split('\n')
        .map((l) => l.startsWith('## ') ? l.substring(3).toUpperCase() : l)
        .join('\n\n');
    final range = _findJoinedRange(joined, snippet);
    if (range == null) return null;
    final tp = TextPainter(
      text: TextSpan(text: joined, style: _docTypesetStyle),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: math.max(120.0, box.maxWidth - 88));
    final boxes = tp.getBoxesForSelection(
      TextSelection(baseOffset: range.start, extentOffset: range.end),
    );
    if (boxes.isEmpty) return null;
    var minL = double.infinity;
    var minT = double.infinity;
    var maxR = 0.0;
    var maxB = 0.0;
    for (final b in boxes) {
      if (b.left < minL) minL = b.left;
      if (b.top < minT) minT = b.top;
      if (b.right > maxR) maxR = b.right;
      if (b.bottom > maxB) maxB = b.bottom;
    }
    if (!minL.isFinite || !minT.isFinite) return null;
    return Rect.fromLTRB(
      (44.0 + minL - 6).clamp(8.0, math.max(8.0, box.maxWidth - 16)),
      (34.0 + minT - 3).clamp(4.0, math.max(4.0, box.maxHeight - 16)),
      (44.0 + maxR + 6).clamp(24.0, math.max(24.0, box.maxWidth - 8)),
      (34.0 + maxB + 3).clamp(16.0, math.max(16.0, box.maxHeight - 4)),
    );
  }

  List<double> _estimateRectNormForText(
    MatterDoc doc,
    int page,
    String snippet,
  ) {
    final clean = snippet.trim();
    final rawText = doc.pageTexts[page] ?? '';
    if (clean.isEmpty || rawText.isEmpty) {
      return const [0.06, 0.22, 0.88, 0.09];
    }
    final pageLines = doc.pageTextLines[page];
    if (pageLines != null && pageLines.isNotEmpty) {
      final joined = pageLines.map((l) => l.text.trim()).join(' ');
      final range = _findJoinedRange(joined, clean);
      if (range != null) {
        final q = (((doc.pageRotations[page] ?? 0) ~/ 90) % 4 + 4) % 4;
        final hits = <Rect>[];
        var cursor = 0;
        for (final line in pageLines) {
          final len = line.text.trim().length;
          final start = cursor;
          final end = start + len;
          cursor = end + 1;
          if (end <= range.start || start >= range.end) continue;
          final base = Rect.fromLTWH(
            line.left,
            line.top,
            line.width,
            line.height,
          ).inflate(0.004);
          hits.add(_rotateNormRect(base, q));
        }
        if (hits.isNotEmpty) {
          var minL = 1.0, minT = 1.0, maxR = 0.0, maxB = 0.0;
          for (final r in hits) {
            if (r.left < minL) minL = r.left;
            if (r.top < minT) minT = r.top;
            if (r.right > maxR) maxR = r.right;
            if (r.bottom > maxB) maxB = r.bottom;
          }
          return [
            minL.clamp(0.0, 1.0),
            minT.clamp(0.0, 1.0),
            (maxR - minL).clamp(0.02, 1.0),
            (maxB - minT).clamp(0.02, 1.0),
          ];
        }
      }
    }
    final joined = rawText
        .split('\n')
        .map((l) => l.startsWith('## ') ? l.substring(3).toUpperCase() : l)
        .join('\n\n');
    final range = _findJoinedRange(joined, clean);
    if (range == null) {
      return const [0.06, 0.24, 0.88, 0.10];
    }
    int countVisualLines(String text) {
      var count = 0;
      for (final line in text.split('\n')) {
        count += math.max(1, (line.length / 64).ceil());
      }
      return count;
    }

    final totalLines = math.max(1, countVisualLines(joined));
    final preLines = countVisualLines(joined.substring(0, range.start));
    final spanLines = math.max(
      1,
      countVisualLines(joined.substring(range.start, range.end)),
    );
    final top = (0.05 + (preLines / totalLines) * 0.86).clamp(0.04, 0.88);
    final height = ((spanLines / totalLines) * 0.86 + 0.025)
        .clamp(0.045, math.max(0.045, 0.95 - top))
        .toDouble();
    return [0.055, top, 0.89, height];
  }

  void _triggerPointOutFlash() {
    _pointOutTimer?.cancel();
    _showPointOutFlash = true;
    _pointOutTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() => _showPointOutFlash = false);
      }
    });
  }

  void _jumpToDocPage(String docId, int page, {String? focusCardId}) {
    final doc = widget.matter.docs.where((d) => d.id == docId).firstOrNull;
    if (doc == null) return;
    setState(() {
      _activeDoc = doc;
      _activePage = page;
      _showDoc = true;
      if (focusCardId != null) {
        _selectedCardId = focusCardId;
        _focusedExcerptId = focusCardId;
        _triggerPointOutFlash();
      }
    });
    void scrollExact() {
      final key = _pageKeys['${doc.id}_$page'];
      if (key?.currentContext != null) {
        Scrollable.ensureVisible(
          key!.currentContext!,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          alignment: 0.10,
        );
      }
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final key = _pageKeys['${doc.id}_$page'];
      if (key?.currentContext != null) {
        scrollExact();
        return;
      }
      if (!_docScrollCtrl.hasClients) return;
      final vis = doc.visiblePages;
      final pageIdx = math.max(0, vis.indexOf(page));
      final approxOffset = (pageIdx * 680.0).clamp(
        _docScrollCtrl.position.minScrollExtent,
        _docScrollCtrl.position.maxScrollExtent,
      );
      _docScrollCtrl.jumpTo(approxOffset);
      WidgetsBinding.instance.addPostFrameCallback((_) => scrollExact());
    });
    _schedulePageWarmup();
  }

  // -------------------------------------------------------------------------
  // PDF page render cache / adjacent pre-rendering
  // -------------------------------------------------------------------------

  Future<RenderedPage> _pageFuture(
    MatterDoc doc,
    int page,
    Uint8List rawPdf, {
    double targetWidth = 1400,
  }) {
    final key = '${doc.id}_${page}_${targetWidth.round()}';
    final hit = _pageRenderCache.remove(key);
    if (hit != null) {
      _pageRenderCache[key] = hit; // refresh LRU position
      return hit;
    }
    final future = _pdf.renderPage(
      doc.id,
      rawPdf,
      page,
      targetWidth: targetWidth,
    );
    _pageRenderCache[key] = future;
    unawaited(
      future.then<void>(
        (_) {},
        onError: (Object _) {
          if (identical(_pageRenderCache[key], future)) {
            _pageRenderCache.remove(key);
          }
        },
      ),
    );
    while (_pageRenderCache.length > 14) {
      _pageRenderCache.remove(_pageRenderCache.keys.first);
    }
    return future;
  }

  /// Keeps `_activePage` and the adjacent-page pre-render window in sync with
  /// continuous scrolling, not just explicit jumps.
  void _scheduleActivePageSync(MatterDoc doc) {
    if (_pageSyncScheduled) return;
    _pageSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pageSyncScheduled = false;
      if (!mounted) return;
      final listBox =
          _docViewportKey.currentContext?.findRenderObject() as RenderBox?;
      if (listBox == null || !listBox.hasSize) return;
      final vpCenter = listBox.localToGlobal(
        Offset(listBox.size.width / 2, listBox.size.height / 2),
      );
      final prefix = '${doc.id}_';
      int? bestPage;
      var bestDist = double.infinity;
      _pageKeys.forEach((k, gk) {
        if (!k.startsWith(prefix)) return;
        final box = gk.currentContext?.findRenderObject() as RenderBox?;
        if (box == null || !box.hasSize) return;
        final c = box.localToGlobal(
          Offset(box.size.width / 2, box.size.height / 2),
        );
        final d = (c.dy - vpCenter.dy).abs();
        if (d < bestDist) {
          bestDist = d;
          bestPage = int.tryParse(k.substring(prefix.length));
        }
      });
      if (bestPage != null && bestPage != _activePage) {
        setState(() => _activePage = bestPage!);
        _schedulePageWarmup();
      }
    });
  }

  void _schedulePageWarmup() {
    _pageWarmTimer?.cancel();
    _pageWarmTimer = Timer(const Duration(milliseconds: 280), () {
      if (!mounted) return;
      final doc = _activeDoc;
      if (doc == null) return;
      final rawPdf = _lib.pdfBytesFor(doc);
      if (rawPdf == null || rawPdf.isEmpty) return;
      final vis = doc.visiblePages;
      final idx = vis.indexOf(_activePage);
      if (idx < 0) return;
      for (final delta in const [1, 2, -1]) {
        final i = idx + delta;
        if (i < 0 || i >= vis.length) continue;
        unawaited(_pageFuture(doc, vis[i], rawPdf).then<void>((_) {}, onError: (_) {}));
      }
    });
  }

  Future<void> _pickAndImportPdfs() async {
    try {
      final files = await pickDocumentFiles(
        dialogTitle: 'Import documents (PDF, DOCX/TXT/MD/HTML/EML, Images)',
        extensions: const [
          'pdf',
          'txt',
          'md',
          'html',
          'htm',
          'eml',
          'png',
          'jpg',
          'jpeg',
        ],
        allowMultiple: true,
      );
      if (files.isEmpty) return;
      if (mounted) {
        showAppToast(context, 'Importing ${files.length} document(s)...');
      }
      MatterDoc? firstImported;
      var importedCount = 0;
      for (final f in files) {
        if (f.bytes.isEmpty) continue;
        final isPdf = f.name.toLowerCase().endsWith('.pdf');
        MatterDoc? doc;
        if (isPdf) {
          doc = await _lib.addPdfToMatter(widget.matter, f.name, f.bytes);
        } else {
          final converted = await convertFileForImport(f.name, f.bytes);
          if (converted != null) {
            doc = await _lib.addPdfToMatter(
              widget.matter,
              converted.name.endsWith('.pdf')
                  ? converted.name
                  : '${converted.name}.pdf',
              converted.pdfBytes,
            );
            if (doc != null && converted.pageTexts.isNotEmpty) {
              doc.pageTexts.addAll(converted.pageTexts);
              await _lib.saveMatter(widget.matter);
            }
          }
        }
        if (doc != null) {
          firstImported ??= doc;
          importedCount++;
          OcrService.instance.enqueueEmptyPages(widget.matter, doc);
        }
      }
      if (firstImported != null && mounted) {
        setState(() {
          _activeDoc = firstImported;
          _activePage = 1;
          _showDoc = true;
        });
      }
      if (mounted) {
        showAppToast(
          context,
          importedCount > 0
              ? 'Imported $importedCount PDF(s).'
              : 'Could not import selected PDF.',
          error: importedCount == 0,
        );
      }
    } catch (e) {
      if (mounted) showAppToast(context, 'PDF import failed: $e', error: true);
    }
  }

  Future<void> _addWebPagePrompt() async {
    final url = await promptText(
      context,
      title: 'Add web page source',
      label: 'URL',
      hint: 'https://...',
      confirmLabel: 'Add page',
    );
    if (url == null || url.trim().isEmpty) return;
    final doc = await _lib.addWebDocToMatter(widget.matter, url.trim());
    setState(() {
      _activeDoc = doc;
      _activePage = 1;
      _showDoc = true;
    });
  }

  void _toggleBookmarkCurrent() {
    final doc = _activeDoc;
    if (doc == null) return;
    _recordUndo();
    final idx = widget.matter.bookmarks.indexWhere(
      (b) => b.docId == doc.id && b.page == _activePage,
    );
    if (idx >= 0) {
      widget.matter.bookmarks.removeAt(idx);
      showAppToast(context, 'Bookmark removed.');
    } else {
      widget.matter.bookmarks.add(
        DocBookmark(
          id: newId('bm_'),
          docId: doc.id,
          page: _activePage,
          label: '${doc.shortName ?? doc.name} · p. $_activePage',
        ),
      );
      showAppToast(context, 'Bookmarked page $_activePage.');
    }
    _lib.saveMatter(widget.matter);
    _refreshIntelCaches();
  }

  WorkspaceCamera get _wsCamera => WorkspaceCamera(pan: _wsPan, zoom: _wsZoom);

  Offset _canvasCenterForNewCard(double w, double h) =>
      _wsCamera.centerForCard(_wsViewportSize, w, h);

  Future<void> _createNote({
    bool isFrame = false,
    String? text,
    String? videoUrl,
  }) async {
    _recordUndo();
    final w = isFrame ? 460.0 : 252.0;
    final h = isFrame ? 320.0 : 148.0;
    final cascade = Offset(
      16.0 * (widget.matter.notes.length % 5),
      16.0 * (widget.matter.notes.length % 5),
    );
    final note = await _lib.addSticky(
      widget.matter,
      text: text ?? '',
      isFrame: isFrame,
      videoUrl: videoUrl,
      width: w,
      height: h,
      position: _canvasCenterForNewCard(w, h) + cascade,
    );
    setState(() {
      _showWorkspace = true;
      _workspaceView = 'canvas';
      _selectedCardId = note.id;
    });
  }

  Future<void> _addVideoCardDialog() async {
    final url = await promptText(
      context,
      title: 'Add video evidence card',
      label: 'Video URL (YouTube, Vimeo, or deposition stream)',
      hint: 'https://...',
      confirmLabel: 'Add video card',
    );
    if (url == null || url.trim().isEmpty) return;
    await _createNote(text: 'Video clip reference', videoUrl: url.trim());
  }

  int get _maxReaderPanes {
    final w = MediaQuery.sizeOf(context).width;
    if (w < 640) return 1;
    if (w < 1100) return 3;
    return 5;
  }

  void _openCompareDoc(MatterDoc doc) {
    final maxExtra = math.max(0, _maxReaderPanes - 1);
    if (maxExtra == 0) {
      setState(() => _activeDoc = doc);
      return;
    }
    setState(() {
      if (_compareDocs.any((d) => d.id == doc.id)) return;
      if (_compareDocs.length >= maxExtra) {
        _compareDocs.removeAt(0);
      }
      _compareDocs.add(doc);
      _showDoc = true;
    });
  }

  ScrollController _compareScrollFor(String docId) =>
      _compareScrollCtrls.putIfAbsent(docId, ScrollController.new);

  void _mirrorScroll(ScrollController source, {required bool sourceIsMain}) {
    if (!_syncCompareScroll || _syncingScroll || !source.hasClients) return;
    _syncingScroll = true;
    try {
      final pos = source.position;
      final frac = pos.maxScrollExtent > 0
          ? (pos.pixels / pos.maxScrollExtent).clamp(0.0, 1.0)
          : 0.0;
      if (!sourceIsMain && _docScrollCtrl.hasClients) {
        final mp = _docScrollCtrl.position;
        _docScrollCtrl.jumpTo(
          (mp.maxScrollExtent * frac).clamp(mp.minScrollExtent, mp.maxScrollExtent),
        );
      }
      for (final ctrl in _compareScrollCtrls.values) {
        if (identical(ctrl, source) || !ctrl.hasClients) continue;
        final cp = ctrl.position;
        ctrl.jumpTo(
          (cp.maxScrollExtent * frac).clamp(cp.minScrollExtent, cp.maxScrollExtent),
        );
      }
    } finally {
      _syncingScroll = false;
    }
  }

  void _persistSqueezeState() {
    final doc = _activeDoc;
    if (doc == null) return;
    doc.squeeze = {
      'enabled': _squeeze,
      'mode': _squeezeMode,
      'context': _squeezeContext,
      if (_squeezeTag != null) 'tag': _squeezeTag,
    };
    _lib.saveMatter(widget.matter, notify: false);
  }

  void _closeCompareAt(int index) {
    if (index < 0 || index >= _compareDocs.length) return;
    setState(() {
      final removed = _compareDocs.removeAt(index);
      final ctrl = _compareScrollCtrls.remove(removed.id);
      ctrl?.dispose();
    });
  }

  Future<void> _createCardFromSelection(
    _TextSel sel, {
    Offset? dropWorldPosition,
  }) async {
    final doc = widget.matter.docs.where((d) => d.id == sel.docId).firstOrNull;
    if (doc == null) return;
    _recordUndo();
    Uint8List cropBytes = Uint8List(0);
    if (sel.rectNorm != null && sel.rectNorm!.length >= 4) {
      final rawPdf = _lib.pdfBytesFor(doc);
      if (rawPdf != null && rawPdf.isNotEmpty) {
        try {
          final rendered = await _pdf.renderPage(
            doc.id,
            rawPdf,
            sel.page,
            targetWidth: 1500,
          );
          final r = Rect.fromLTWH(
            sel.rectNorm![0].clamp(0.0, 0.98),
            sel.rectNorm![1].clamp(0.0, 0.98),
            sel.rectNorm![2].clamp(0.02, 1.0),
            sel.rectNorm![3].clamp(0.02, 1.0),
          );
          cropBytes = await _pdf.cropPng(rendered.bytes, r);
        } catch (_) {}
      }
    }
    final excerpt = await _lib.addExcerpt(
      matter: widget.matter,
      doc: doc,
      page: sel.page,
      croppedPng: cropBytes,
      extractedText: sel.text,
      tag: _selectionTag,
      color: AppTheme.tagSpec(_selectionTag).color.toARGB32(),
      rectNorm: sel.rectNorm,
    );
    if (dropWorldPosition != null) {
      excerpt.x = dropWorldPosition.dx;
      excerpt.y = dropWorldPosition.dy;
    }
    if (sel.polygon != null && sel.polygon!.length >= 3) {
      excerpt.shape = 'polygon';
      excerpt.polygon = sel.polygon;
    }
    await _lib.saveMatter(widget.matter);
    _refreshIntelCaches();
    setState(() {
      _pendingSelection = null;
      _showWorkspace = true;
      _workspaceView = 'canvas';
      _selectedCardId = excerpt.id;
      _focusedExcerptId = excerpt.id;
      _activeDoc = doc;
      _activePage = sel.page;
      _triggerPointOutFlash();
    });
    if (mounted) {
      showAppToast(context, 'Created card on workspace.');
    }
  }

  Future<void> _highlightSelection(_TextSel sel) async {
    _recordUndo();
    final rectNorm = sel.rectNorm ?? const [0.08, 0.25, 0.84, 0.05];
    final doc = widget.matter.docs.where((d) => d.id == sel.docId).firstOrNull;
    List<List<double>>? rects;
    if (sel.lineRects != null && sel.lineRects!.isNotEmpty) {
      rects = [for (final r in sel.lineRects!) List<double>.of(r)];
    } else if (doc != null) {
      final computed = lineRectsForNormRect(
        doc.pageTextLines[sel.page],
        rectNorm,
      );
      if (computed.length > 1) rects = computed;
    }
    widget.matter.highlights.add(
      PdfHighlight(
        id: newId('hl_'),
        docId: sel.docId,
        page: sel.page,
        text: sel.text,
        rectNorm: rectNorm,
        rects: rects,
        tag: _selectionTag,
        color: _selectionColor,
      ),
    );
    await _lib.saveMatter(widget.matter);
    setState(() => _pendingSelection = null);
    if (mounted) showAppToast(context, 'Highlight saved.');
  }

  Future<void> _resizeExcerptEdge(
    Excerpt e,
    ExcerptEdge edge,
    int delta,
  ) async {
    final doc = widget.matter.docs.where((d) => d.id == e.docId).firstOrNull;
    if (doc == null) return;
    final res = resizeExcerptByLines(
      pageLines: doc.pageTextLines[e.page],
      currentRectNorm: e.rectNorm,
      edge: edge,
      delta: delta,
    );
    if (res == null) {
      if (mounted) {
        showAppToast(context, 'No more lines to ${delta > 0 ? "add" : "trim"} on this page.');
      }
      return;
    }
    _recordUndo();
    e.extractedText = res.text;
    e.rectNorm = res.rectNorm;
    final rawPdf = _lib.pdfBytesFor(doc);
    if (rawPdf != null && rawPdf.isNotEmpty) {
      try {
        final rendered = await _pdf.renderPage(
          doc.id,
          rawPdf,
          e.page,
          targetWidth: 1500,
        );
        final r = Rect.fromLTWH(
          res.rectNorm[0].clamp(0.0, 0.98),
          res.rectNorm[1].clamp(0.0, 0.98),
          res.rectNorm[2].clamp(0.02, 1.0),
          res.rectNorm[3].clamp(0.02, 1.0),
        );
        final crop = await _pdf.cropPng(rendered.bytes, r);
        if (crop.isNotEmpty) {
          await StorageService.instance.setBytes(e.imageKey, crop);
        }
      } catch (_) {}
    }
    await _lib.saveMatter(widget.matter);
    if (mounted) setState(() {});
  }

  Future<void> _linkSelectionAcrossDocs(_TextSel sel) async {
    if (_docLinkStart == null) {
      setState(() {
        _docLinkStart = (docId: sel.docId, page: sel.page, text: sel.text);
        _pendingSelection = null;
      });
      showAppToast(context, 'Select a second passage in any document to link.');
      return;
    }
    _recordUndo();
    final a = _docLinkStart!;
    widget.matter.docLinks.add(
      DocLink(
        id: newId('dl_'),
        docAId: a.docId,
        pageA: a.page,
        textA: a.text,
        docBId: sel.docId,
        pageB: sel.page,
        textB: sel.text,
        createdAt: nowMs(),
      ),
    );
    await _lib.saveMatter(widget.matter);
    setState(() {
      _docLinkStart = null;
      _pendingSelection = null;
    });
    if (mounted) showAppToast(context, 'Documents linked!');
  }

  void _openCommandPalette() {
    showCommandPaletteDialog(
      context,
      activeMatter: widget.matter,
      commands: [
        PaletteCommand(
          id: 'new_note',
          label: 'New sticky note on workspace',
          hint: 'N',
          icon: Icons.sticky_note_2_outlined,
          run: () => _createNote(),
        ),
        PaletteCommand(
          id: 'new_frame',
          label: 'New section frame on workspace',
          icon: Icons.select_all_rounded,
          run: () => _createNote(isFrame: true, text: 'Section'),
        ),
        PaletteCommand(
          id: 'import_pdf',
          label: 'Import PDF document',
          icon: Icons.note_add_outlined,
          run: _pickAndImportPdfs,
        ),
        PaletteCommand(
          id: 'ocr_queue',
          label: 'Open OCR Queue (scanned PDFs)',
          icon: Icons.document_scanner_outlined,
          run: () {
            registerDefaultOcrBackend();
            showOcrQueuePanel(
              context,
              matter: widget.matter,
              activeDoc: _activeDoc,
              renderPagePng: (docId, page) async {
                final d =
                    widget.matter.docs.where((x) => x.id == docId).firstOrNull;
                if (d == null) return null;
                final raw = _lib.pdfBytesFor(d);
                if (raw == null || raw.isEmpty) return null;
                final rendered = await _pdf.renderPage(
                  d.id,
                  raw,
                  page,
                  targetWidth: 1600,
                );
                return rendered.bytes;
              },
              onPageResult: (docId, page, result) {
                final d =
                    widget.matter.docs.where((x) => x.id == docId).firstOrNull;
                if (d == null) return;
                d.pageTexts[page] = result.text;
                if (result.lines.isNotEmpty) {
                  d.pageTextLines[page] = result.lines;
                }
                SearchService.instance.invalidateMatter(widget.matter.id);
                _lib.saveMatter(widget.matter);
              },
            );
          },
        ),
        PaletteCommand(
          id: 'global_search',
          label: 'Search All Matters (global library search)',
          icon: Icons.travel_explore_rounded,
          run: () => showGlobalSearchModal(
            context,
            matters: _lib.visibleMatters,
            onOpenResult: (matter, docId, page) {
              if (matter.id == widget.matter.id && docId != null) {
                _jumpToDocPage(docId, page ?? 1);
              } else {
                Navigator.of(context).pushReplacement(
                  MaterialPageRoute(
                    builder: (_) => WorkspaceScreen(matter: matter),
                  ),
                );
              }
            },
          ),
        ),
        if (_activeDoc != null)
          PaletteCommand(
            id: 'transcript_view',
            label: 'Open Deposition Transcript Viewer (current page)',
            icon: Icons.subtitles_outlined,
            run: () => showTranscriptModal(
              context,
              doc: _activeDoc!,
              page: _activePage,
            ),
          ),
        PaletteCommand(
          id: 'toggle_shape_snap',
          label: 'Shape snap (${_shapeSnapEnabled ? "ON" : "OFF"})',
          icon: Icons.pentagon_outlined,
          run: () => setState(() => _shapeSnapEnabled = !_shapeSnapEnabled),
        ),
        PaletteCommand(
          id: 'tag_manager',
          label: 'Manage Custom Tags',
          icon: Icons.label_outline_rounded,
          run: () => showTagManagerModal(context),
        ),
        PaletteCommand(
          id: 'link_map',
          label: 'Open Link Map (all anchors & connections)',
          icon: Icons.hub_outlined,
          run: () => showLinkMapModal(
            context,
            matter: widget.matter,
            onJumpCard: (cardId) {
              setState(() {
                _showWorkspace = true;
                _workspaceView = 'canvas';
                _selectedCardId = cardId;
              });
            },
            onJumpDoc: (docId, page) => _jumpToDocPage(docId, page),
            onRenameLink: (link, nextLabel) {
              _recordUndo();
              link.label = nextLabel;
              _lib.saveMatter(widget.matter);
            },
            onDeleteLink: (link) {
              _recordUndo();
              widget.matter.links.removeWhere((l) => l.id == link.id);
              _lib.saveMatter(widget.matter);
            },
            onDeleteDocLink: (link) {
              _recordUndo();
              widget.matter.docLinks.removeWhere((d) => d.id == link.id);
              _lib.saveMatter(widget.matter);
            },
          ),
        ),
        PaletteCommand(
          id: 'comments_panel',
          label: 'Comments & Threads (${_comments.length})',
          icon: Icons.forum_outlined,
          run: () => showCommentsPanel(
            context,
            matterId: widget.matter.id,
            currentAuthor: _auth.user?.email ?? 'Guest',
            comments: _comments,
            activeCardId: _selectedCardId,
            activeDocId: _activeDoc?.id,
            activePage: _activePage,
            onChanged: _saveComments,
          ),
        ),
        if (_activeDoc != null)
          PaletteCommand(
            id: 'redactions',
            label: 'Redactions (mark & apply on current page)',
            icon: Icons.visibility_off_outlined,
            run: () => showRedactionModal(
              context,
              matter: widget.matter,
              doc: _activeDoc!,
              page: _activePage,
              initialRectNorm: _pendingSelection?.rectNorm,
            ),
          ),
        PaletteCommand(
          id: 'export_annotated_pdf',
          label: 'Export Annotated PDF (redaction-safe)',
          icon: Icons.picture_as_pdf_outlined,
          run: () async {
            await saveAnnotatedPdfExport(widget.matter);
            if (mounted) showAppToast(context, 'Annotated PDF exported.');
          },
        ),
        PaletteCommand(
          id: 'export_workspace_map_pdf',
          label: 'Export Workspace Map PDF',
          icon: Icons.map_outlined,
          run: () async {
            await saveWorkspaceMapPdfExport(widget.matter);
            if (mounted) showAppToast(context, 'Workspace Map PDF exported.');
          },
        ),
        PaletteCommand(
          id: 'sync_now',
          label: 'Sync Now (${SyncEngine.instance.pendingCount} pending)',
          icon: Icons.sync_rounded,
          run: () => SyncEngine.instance.flush(),
        ),
        PaletteCommand(
          id: 'case_intel',
          label: 'Open Case Command Center',
          icon: Icons.balance_outlined,
          run: () => setState(() => _showIntelDrawer = true),
        ),
        PaletteCommand(
          id: 'counsel_chat',
          label: 'Ask Brief Counsel Assistant',
          icon: Icons.auto_awesome_rounded,
          run: () => setState(() => _showChatDrawer = true),
        ),
        PaletteCommand(
          id: 'squeeze',
          label: _squeeze ? 'Exit Squeeze view' : 'Squeeze unmarked pages',
          icon: Icons.compress_rounded,
          run: () => setState(() => _squeeze = !_squeeze),
        ),
        if (_activeDoc != null)
          PaletteCommand(
            id: 'page_editor',
            label: 'Open Page Editor (Bates, labels, rotate, split)',
            icon: Icons.grid_view_rounded,
            run: () => showPageEditorModal(
              context,
              matter: widget.matter,
              doc: _activeDoc!,
              onBeforeEdit: _recordUndo,
              onUpdated: () => setState(() {}),
            ),
          ),
        PaletteCommand(
          id: 'timeline',
          label: _workspaceView == 'timeline'
              ? 'Switch to Workspace Canvas'
              : 'Switch to Timeline View',
          icon: Icons.timeline_rounded,
          run: () => setState(
            () => _workspaceView = _workspaceView == 'canvas'
                ? 'timeline'
                : 'canvas',
          ),
        ),
        PaletteCommand(
          id: 'arrange_page',
          label: 'Auto-arrange cards by page',
          icon: Icons.view_agenda_outlined,
          run: () => _lib.autoArrangeWorkspace(widget.matter, 'page'),
        ),
        PaletteCommand(
          id: 'arrange_tag',
          label: 'Auto-arrange cards by issue tag',
          icon: Icons.label_outline_rounded,
          run: () => _lib.autoArrangeWorkspace(widget.matter, 'tag'),
        ),
        PaletteCommand(
          id: 'exhibit_list',
          label: 'Open Exhibit list',
          icon: Icons.table_chart_outlined,
          run: () => showExhibitListModal(
            context,
            matter: widget.matter,
            onOpenDoc: (id) => _jumpToDocPage(id, 1),
          ),
        ),
      ],
    );
  }

  // -------------------------------------------------------------------------
  // Build
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final badgeCount = _cachedBadgeCount;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true):
            _openCommandPalette,
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
            _openCommandPalette,
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true): _undo,
        const SingleActivator(
          LogicalKeyboardKey.keyZ,
          control: true,
          shift: true,
        ): _redo,
        const SingleActivator(LogicalKeyboardKey.digit0, control: true):
            _fitWorkspaceToContent,
        const SingleActivator(LogicalKeyboardKey.digit0, meta: true):
            _fitWorkspaceToContent,
        const SingleActivator(LogicalKeyboardKey.escape): _clearTransientState,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: context.bg,
          body: SafeArea(
            child: Stack(
              children: [
                Column(
                  children: [
                    _buildTopBar(badgeCount),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final w = constraints.maxWidth;
                          final compact = w < 760;
                          final desktopSidebar = w >= 1080;
                          final avail = math.max(
                            320.0,
                            w -
                                (_showFiles &&
                                        desktopSidebar &&
                                        !widget.isFreehandNotebook
                                    ? 256.0
                                    : 0.0),
                          );
                          final docWidth = (avail * _splitRatio)
                              .clamp(240.0, math.max(240.0, avail - 240.0))
                              .toDouble();

                          Widget body;
                          if (compact &&
                              _showDoc &&
                              _showWorkspace &&
                              !widget.isFreehandNotebook) {
                            body = Column(
                              children: [
                                Expanded(
                                  flex: 52,
                                  child: RepaintBoundary(
                                    child: _buildDocumentPane(),
                                  ),
                                ),
                                Container(
                                  height: 1,
                                  color: context.borderStrong,
                                ),
                                Expanded(
                                  flex: 48,
                                  child: RepaintBoundary(
                                    child: _buildWorkspacePane(),
                                  ),
                                ),
                              ],
                            );
                          } else {
                            body = Row(
                              children: [
                                if (_showFiles &&
                                    desktopSidebar &&
                                    !widget.isFreehandNotebook)
                                  _buildSidebar(),
                                if (_showDoc && !widget.isFreehandNotebook)
                                  _showWorkspace
                                      ? SizedBox(
                                          width: docWidth,
                                          child: RepaintBoundary(
                                            child: _buildDocumentPane(),
                                          ),
                                        )
                                      : Expanded(
                                          child: RepaintBoundary(
                                            child: _buildDocumentPane(),
                                          ),
                                        ),
                                if (_showDoc &&
                                    _showWorkspace &&
                                    !widget.isFreehandNotebook &&
                                    !compact)
                                  MouseRegion(
                                    cursor: SystemMouseCursors.resizeLeftRight,
                                    child: GestureDetector(
                                      onHorizontalDragUpdate: (d) {
                                        if (avail <= 400) return;
                                        setState(() {
                                          _splitRatio =
                                              (_splitRatio + d.delta.dx / avail)
                                                  .clamp(0.28, 0.72);
                                        });
                                      },
                                      child: Container(
                                        width: 6,
                                        color: Colors.transparent,
                                        child: Center(
                                          child: Container(
                                            width: 1,
                                            color: context.border,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                if (_showWorkspace)
                                  Expanded(
                                    child: RepaintBoundary(
                                      child: _buildWorkspacePane(),
                                    ),
                                  ),
                              ],
                            );
                          }

                          return Stack(
                            children: [
                              body,
                              if (_showFiles &&
                                  !desktopSidebar &&
                                  !widget.isFreehandNotebook)
                                Positioned.fill(
                                  child: Row(
                                    children: [
                                      _buildSidebar(),
                                      Expanded(
                                        child: GestureDetector(
                                          onTap: () => setState(
                                            () => _showFiles = false,
                                          ),
                                          child: Container(
                                            color: Colors.black38,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              if (_searchQuery.trim().isNotEmpty)
                                _buildSearchDropdown(w),
                              // Cross-doc link mode banner (inside the body so a wrapped
                              // top bar never overlaps it).
                              if (_docLinkStart != null)
                                Positioned(
                                  top: 10,
                                  left: 8,
                                  right: 8,
                                  child: Center(
                                    child: Material(
                                      elevation: 6,
                                      borderRadius: BorderRadius.circular(999),
                                      color: AppTheme.brand,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 7,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(
                                              Icons.link_rounded,
                                              size: 14,
                                              color: Colors.white,
                                            ),
                                            const SizedBox(width: 8),
                                            const Flexible(
                                              child: Text(
                                                'Linking passage: select destination text in any document',
                                                style: TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            InkWell(
                                              onTap: () => setState(
                                                () => _docLinkStart = null,
                                              ),
                                              child: const Icon(
                                                Icons.close_rounded,
                                                size: 14,
                                                color: Colors.white,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),

                // Floating Counsel Chat FAB
                if (!_showChatDrawer &&
                    !widget.isFreehandNotebook &&
                    _pendingSelection == null)
                  Positioned(
                    right: MediaQuery.sizeOf(context).width < 600 ? 14 : 64,
                    bottom: 18,
                    child: MediaQuery.sizeOf(context).width < 600
                        ? FloatingActionButton.small(
                            heroTag: 'counsel_chat_fab',
                            backgroundColor: AppTheme.brand,
                            foregroundColor: Colors.white,
                            tooltip: 'Ask Counsel',
                            onPressed: () =>
                                setState(() => _showChatDrawer = true),
                            child: const Icon(
                              Icons.auto_awesome_rounded,
                              size: 18,
                            ),
                          )
                        : FloatingActionButton.extended(
                            heroTag: 'counsel_chat_fab',
                            backgroundColor: AppTheme.brand,
                            foregroundColor: Colors.white,
                            onPressed: () =>
                                setState(() => _showChatDrawer = true),
                            icon: const Icon(
                              Icons.auto_awesome_rounded,
                              size: 16,
                            ),
                            label: const Text(
                              'Ask Counsel',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                  ),

                // Right slide-over Case Command Center
                if (_showIntelDrawer)
                  Positioned.fill(
                    child: Container(
                      color: Colors.black38,
                      alignment: Alignment.centerRight,
                      child: CaseIntelDrawer(
                        matter: widget.matter,
                        activeDoc: _activeDoc,
                        onClose: () => setState(() => _showIntelDrawer = false),
                        onJump: (docId, page, quote) {
                          setState(() => _showIntelDrawer = false);
                          _jumpToDocPage(docId, page);
                        },
                      ),
                    ),
                  ),

                // Right slide-over Counsel Chat
                if (_showChatDrawer)
                  Positioned.fill(
                    child: Container(
                      color: Colors.black26,
                      alignment: Alignment.centerRight,
                      child: CounselChatDrawer(
                        matter: widget.matter,
                        activeDoc: _activeDoc,
                        currentPage: _activePage,
                        onClose: () => setState(() => _showChatDrawer = false),
                        onJump: (docId, page, quote) {
                          setState(() => _showChatDrawer = false);
                          _jumpToDocPage(docId, page);
                        },
                        onPinNote: (text) => _createNote(text: text),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // TopBar (50px matches TopBar.tsx)
  // -------------------------------------------------------------------------

  Widget _buildTopBar(int intelBadge) {
    final doc = _activeDoc;
    final visPages = doc?.visiblePages ?? const [1];
    final maxPage = visPages.isNotEmpty ? visPages.last : (doc?.pageCount ?? 1);
    final label = doc?.pageLabelFor(_activePage);
    final isBookmarked =
        doc != null &&
        widget.matter.bookmarks.any(
          (b) => b.docId == doc.id && b.page == _activePage,
        );

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final compact = width < 900;
        final tight = width < 620;
        final titleMax = tight ? 140.0 : (compact ? 190.0 : 260.0);
        final searchWidth = tight ? 168.0 : (compact ? 210.0 : 250.0);

        return ClipRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: Container(
          height: 56,
          padding: EdgeInsets.symmetric(
            horizontal: tight ? 6 : (compact ? 8 : 12),
            vertical: 6,
          ),
          decoration: BoxDecoration(
            color: context.surface.withValues(alpha: context.isDark ? 0.78 : 0.86),
            border: Border(bottom: BorderSide(color: context.border)),
          ),
          child: Listener(
            onPointerSignal: (event) {
              if (event is! PointerScrollEvent) return;
              if (HardwareKeyboard.instance.isControlPressed ||
                  HardwareKeyboard.instance.isMetaPressed) {
                return;
              }
              if (!_topBarScroll.hasClients) return;
              final d = event.scrollDelta;
              final delta = d.dy.abs() >= d.dx.abs() ? d.dy : d.dx;
              if (delta == 0) return;
              final pos = _topBarScroll.position;
              final next = (pos.pixels + delta).clamp(
                pos.minScrollExtent,
                pos.maxScrollExtent,
              );
              if (next != pos.pixels) _topBarScroll.jumpTo(next);
            },
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(
                dragDevices: const {
                  PointerDeviceKind.touch,
                  PointerDeviceKind.mouse,
                  PointerDeviceKind.trackpad,
                  PointerDeviceKind.stylus,
                },
                scrollbars: false,
              ),
              child: Scrollbar(
                controller: _topBarScroll,
                thumbVisibility: true,
                thickness: 3,
                radius: const Radius.circular(3),
                scrollbarOrientation: ScrollbarOrientation.bottom,
                child: SingleChildScrollView(
                  controller: _topBarScroll,
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      // Back to Home / Notebooks
                      TextButton.icon(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const BrandMark(size: 22),
                        label: Text(
                          widget.isFreehandNotebook ? 'Notebooks' : 'Home',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: context.textPrimary,
                          ),
                        ),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: 'Undo (Ctrl+Z)',
                        onPressed: _undoStack.isNotEmpty ? _undo : null,
                        icon: const Icon(Icons.undo_rounded, size: 17),
                        visualDensity: VisualDensity.compact,
                      ),
                      IconButton(
                        tooltip: 'Redo (Ctrl+Shift+Z)',
                        onPressed: _redoStack.isNotEmpty ? _redo : null,
                        icon: const Icon(Icons.redo_rounded, size: 17),
                        visualDensity: VisualDensity.compact,
                      ),
                      const SizedBox(width: 4),
                      // Inline editable matter name
                      if (_editingTitle)
                        SizedBox(
                          width: math.min(210, titleMax),
                          height: 34,
                          child: TextField(
                            controller: _titleCtrl,
                            autofocus: true,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                            decoration: const InputDecoration(
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 6,
                              ),
                            ),
                            onSubmitted: (v) {
                              _lib.renameMatter(widget.matter, v);
                              setState(() => _editingTitle = false);
                            },
                          ),
                        )
                      else
                        InkWell(
                          onTap: () => setState(() {
                            _titleCtrl.text = widget.matter.name;
                            _editingTitle = true;
                          }),
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 5,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: titleMax,
                                  ),
                                  child: Text(
                                    widget.matter.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                      color: context.textPrimary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Icon(
                                  Icons.edit_outlined,
                                  size: 13,
                                  color: context.textMuted,
                                ),
                              ],
                            ),
                          ),
                        ),

                      if (!widget.isFreehandNotebook && doc != null) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: context.surface2,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: context.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              InkWell(
                                onTap: _activePage > 1
                                    ? () => _jumpToDocPage(
                                        doc.id,
                                        _activePage - 1,
                                      )
                                    : null,
                                child: Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: Icon(
                                    Icons.chevron_left_rounded,
                                    size: 15,
                                    color: context.textSoft,
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                ),
                                child: Text(
                                  '${label ?? _activePage} / ${visPages.length}',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: context.textPrimary,
                                  ),
                                ),
                              ),
                              InkWell(
                                onTap: _activePage < maxPage
                                    ? () => _jumpToDocPage(
                                        doc.id,
                                        _activePage + 1,
                                      )
                                    : null,
                                child: Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: Icon(
                                    Icons.chevron_right_rounded,
                                    size: 15,
                                    color: context.textSoft,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],

                      const SizedBox(width: 8),
                      // Search matter input
                      SizedBox(
                        width: searchWidth,
                        height: 36,
                        child: TextField(
                          controller: _searchCtrl,
                          onChanged: (v) => setState(() => _searchQuery = v),
                          style: const TextStyle(fontSize: 13),
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: 'Search matter...',
                            prefixIcon: const Icon(
                              Icons.search_rounded,
                              size: 15,
                            ),
                            suffixIcon: _searchQuery.isNotEmpty
                                ? IconButton(
                                    padding: EdgeInsets.zero,
                                    icon: const Icon(
                                      Icons.close_rounded,
                                      size: 14,
                                    ),
                                    onPressed: () {
                                      _searchCtrl.clear();
                                      setState(() => _searchQuery = '');
                                    },
                                  )
                                : null,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                          ),
                        ),
                      ),

                      if (!widget.isFreehandNotebook) ...[
                        // Files | Document | Workspace pane toggles
                        _topSegToggle(
                          'Files',
                          _showFiles,
                          () => setState(() => _showFiles = !_showFiles),
                          icon: Icons.folder_outlined,
                        ),
                        _topSegToggle('Document', _showDoc, () {
                          if (_showDoc && !_showWorkspace) return;
                          setState(() => _showDoc = !_showDoc);
                        }, icon: Icons.description_outlined),
                        _topSegToggle('Workspace', _showWorkspace, () {
                          if (_showWorkspace && !_showDoc) return;
                          setState(() => _showWorkspace = !_showWorkspace);
                        }, icon: Icons.dashboard_customize_outlined),
                      ],

                      // Canvas | Timeline toggle
                      _topSegToggle(
                        'Canvas',
                        _workspaceView == 'canvas',
                        () => setState(() => _workspaceView = 'canvas'),
                        icon: Icons.grid_on_rounded,
                      ),
                      _topSegToggle(
                        'Timeline',
                        _workspaceView == 'timeline',
                        () => setState(() => _workspaceView = 'timeline'),
                        icon: Icons.timeline_rounded,
                      ),

                      const SizedBox(width: 8),
                      // Case Command Center button with badge
                      OutlinedButton.icon(
                        onPressed: () => setState(
                          () => _showIntelDrawer = !_showIntelDrawer,
                        ),
                        icon: const Icon(Icons.balance_outlined, size: 15),
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text(
                              'Command',
                              style: TextStyle(fontSize: 12.5),
                            ),
                            if (intelBadge > 0) ...[
                              const SizedBox(width: 5),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTheme.brand,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '$intelBadge',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          minimumSize: const Size(0, 34),
                        ),
                      ),

                      if (!widget.isFreehandNotebook) ...[
                        if (_isDesktopMousePlatform && doc != null) ...[
                          const SizedBox(width: 6),
                          Tooltip(
                            message: 'Desktop mouse text selection',
                            child: OutlinedButton.icon(
                              onPressed: () {
                                setState(() {
                                  if (_docTool == 'select' &&
                                      _docTextLayerMode) {
                                    _docTextLayerMode = false;
                                  } else {
                                    _docTool = 'select';
                                    if (doc.pageTexts.isNotEmpty)
                                      _docTextLayerMode = true;
                                  }
                                });
                              },
                              icon: Icon(
                                Icons.text_fields_rounded,
                                size: 15,
                                color:
                                    (_docTool == 'select' && _docTextLayerMode)
                                    ? AppTheme.brand
                                    : null,
                              ),
                              label: Text(
                                'Select Text',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color:
                                      (_docTool == 'select' &&
                                          _docTextLayerMode)
                                      ? AppTheme.brand
                                      : null,
                                ),
                              ),
                              style: OutlinedButton.styleFrom(
                                backgroundColor:
                                    (_docTool == 'select' && _docTextLayerMode)
                                    ? AppTheme.brandSoft
                                    : null,
                                side: BorderSide(
                                  color:
                                      (_docTool == 'select' &&
                                          _docTextLayerMode)
                                      ? AppTheme.brand
                                      : context.border,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                minimumSize: const Size(0, 34),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(width: 6),
                        // Squeeze toggle
                        Tooltip(
                          message: 'Squeeze pages',
                          child: OutlinedButton.icon(
                            onPressed: () =>
                                setState(() => _squeeze = !_squeeze),
                            icon: Icon(
                              Icons.compress_rounded,
                              size: 15,
                              color: _squeeze ? AppTheme.brand : null,
                            ),
                            label: Text(
                              'Squeeze',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: _squeeze ? AppTheme.brand : null,
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              backgroundColor: _squeeze
                                  ? AppTheme.brandSoft
                                  : null,
                              side: BorderSide(
                                color: _squeeze
                                    ? AppTheme.brand
                                    : context.border,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              minimumSize: const Size(0, 34),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        // Page Editor
                        if (doc != null)
                          IconButton(
                            tooltip:
                                'Page editor (Bates, labels, rotate, split)',
                            onPressed: () => showPageEditorModal(
                              context,
                              matter: widget.matter,
                              doc: doc,
                              onBeforeEdit: _recordUndo,
                              onUpdated: () => setState(() {}),
                            ),
                            icon: const Icon(Icons.grid_view_rounded, size: 17),
                            visualDensity: VisualDensity.compact,
                          ),
                        // Bookmark toggle
                        IconButton(
                          tooltip: isBookmarked
                              ? 'Remove bookmark'
                              : 'Bookmark page',
                          onPressed: doc == null
                              ? null
                              : _toggleBookmarkCurrent,
                          icon: Icon(
                            Icons.bookmark_border_rounded,
                            size: 17,
                            color: isBookmarked ? AppTheme.brand : null,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],

                      // Add Note
                      IconButton(
                        tooltip: 'Add note card',
                        onPressed: () => _createNote(),
                        icon: const Icon(
                          Icons.sticky_note_2_outlined,
                          size: 17,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                      // Command Palette
                      IconButton(
                        tooltip: 'Command palette (Ctrl+K)',
                        onPressed: _openCommandPalette,
                        icon: const Icon(
                          Icons.keyboard_command_key_rounded,
                          size: 17,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                      // Export 7-option Menu
                      PopupMenuButton<String>(
                        tooltip: 'Export brief & documents',
                        onSelected: (value) async {
                          try {
                            switch (value) {
                              case 'print_pdf':
                                await showExportBriefModal(
                                  context,
                                  matter: widget.matter,
                                  initialFormat: 'html',
                                );
                                break;
                              case 'pdf':
                                await ExportService.instance.exportMatterPdf(
                                  widget.matter,
                                );
                                if (mounted)
                                  showAppToast(context, 'Exported PDF brief.');
                                break;
                              case 'word':
                                await showExportBriefModal(
                                  context,
                                  matter: widget.matter,
                                  initialFormat: 'word',
                                );
                                break;
                              case 'exhibits':
                                await showExhibitListModal(
                                  context,
                                  matter: widget.matter,
                                  onOpenDoc: (id) => _jumpToDocPage(id, 1),
                                );
                                break;
                              case 'txt':
                                await ExportService.instance.exportText(
                                  widget.matter,
                                );
                                if (mounted)
                                  showAppToast(
                                    context,
                                    'Exported plain text outline.',
                                  );
                                break;
                              case 'backup':
                                await ExportService.instance.exportBackup(
                                  widget.matter,
                                );
                                if (mounted)
                                  showAppToast(
                                    context,
                                    'Saved .briefly backup.',
                                  );
                                break;
                            }
                          } catch (e) {
                            if (mounted)
                              showAppToast(
                                context,
                                'Export failed: $e',
                                error: true,
                              );
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: 'print_pdf',
                            child: Text('Print / Save brief (HTML)...'),
                          ),
                          PopupMenuItem(
                            value: 'pdf',
                            child: Text('Brief (.pdf)'),
                          ),
                          PopupMenuItem(
                            value: 'word',
                            child: Text('Word document (.doc)...'),
                          ),
                          PopupMenuItem(
                            value: 'exhibits',
                            child: Text('Exhibit list (.doc)...'),
                          ),
                          PopupMenuItem(
                            value: 'txt',
                            child: Text('Plain text outline (.txt)'),
                          ),
                          PopupMenuItem(
                            value: 'backup',
                            child: Text('Matter backup (.briefly)'),
                          ),
                          PopupMenuDivider(),
                          PopupMenuItem(
                            enabled: false,
                            value: 'close',
                            child: Text('Close menu'),
                          ),
                        ],
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            border: Border.all(color: context.border),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.download_rounded,
                                size: 15,
                                color: context.textPrimary,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                'Export',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: context.textPrimary,
                                ),
                              ),
                              const SizedBox(width: 3),
                              Icon(
                                Icons.keyboard_arrow_down_rounded,
                                size: 14,
                                color: context.textSoft,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      // Share
                      OutlinedButton.icon(
                        onPressed: () => showShareMatterDialog(
                          context,
                          matter: widget.matter,
                          community: _auth.users
                              .where((u) => u.email != _auth.ownerKey)
                              .map((u) => u.email)
                              .toList(),
                        ),
                        icon: const Icon(Icons.share_outlined, size: 15),
                        label: const Text(
                          'Share',
                          style: TextStyle(fontSize: 12.5),
                        ),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          minimumSize: const Size(0, 34),
                        ),
                      ),
                      const SizedBox(width: 6),
                      const SyncStatusPill(),
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: 'Comments & Threads (${_comments.length})',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => showCommentsPanel(
                          context,
                          matterId: widget.matter.id,
                          currentAuthor: _auth.user?.email ?? 'Guest',
                          comments: _comments,
                          activeCardId: _selectedCardId,
                          activeDocId: _activeDoc?.id,
                          activePage: _activePage,
                          onChanged: _saveComments,
                        ),
                        icon: const Icon(Icons.forum_outlined, size: 17),
                      ),
                      IconButton(
                        tooltip: 'Toggle theme',
                        onPressed: () => ThemeController.instance.toggle(),
                        icon: Icon(
                          context.isDark
                              ? Icons.light_mode_outlined
                              : Icons.dark_mode_outlined,
                          size: 17,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                      IconButton(
                        tooltip: 'Keyboard shortcuts & help',
                        onPressed: () => showHelpDialog(context),
                        icon: const Icon(Icons.help_outline_rounded, size: 17),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
            ),
          ),
        );
      },
    );
  }

  Widget _topSegToggle(
    String label,
    bool active,
    VoidCallback onTap, {
    IconData? icon,
  }) {
    return Semantics(
      label: label,
      button: true,
      selected: active,
      child: ExcludeSemantics(
        child: Tooltip(
          message: label,
          child: GestureDetector(
            onTap: onTap,
            child: Container(
              margin: const EdgeInsets.only(right: 3),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: active
                    ? AppTheme.brand.withValues(alpha: 0.13)
                    : context.surface2,
                borderRadius: BorderRadius.circular(7),
                border: Border.all(
                  color: active
                      ? AppTheme.brand.withValues(alpha: 0.45)
                      : context.border,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(
                      icon,
                      size: 15,
                      color: active ? AppTheme.brand : context.textSoft,
                    ),
                    const SizedBox(width: 5),
                  ],
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: active ? AppTheme.brand : context.textSoft,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Search Dropdown
  // -------------------------------------------------------------------------

  Widget _buildSearchDropdown(double availWidth) {
    final rawQ = _searchQuery.trim();
    final qLower = rawQ.toLowerCase();
    final docResult = SearchService.instance.searchMatter(
      widget.matter,
      rawQ,
      limit: 60,
    );
    final docById = {for (final d in widget.matter.docs) d.id: d};

    final cardHits = <({
      String label,
      String sub,
      List<SearchMark> marks,
      VoidCallback onTap,
    })>[];

    for (final e in widget.matter.excerpts) {
      if (e.displayText.toLowerCase().contains(qLower) ||
          e.docName.toLowerCase().contains(qLower)) {
        final txt = e.displayText.isEmpty ? e.docName : e.displayText;
        final snip = makeSnippet(txt, findSearchMatches(txt, rawQ));
        cardHits.add((
          label: snip.snippet,
          sub: 'Card · ${e.docName} p. ${e.page}',
          marks: snip.marks,
          onTap: () {
            _jumpToDocPage(e.docId, e.page, focusCardId: e.id);
            setState(() {
              _searchCtrl.clear();
              _searchQuery = '';
            });
          },
        ));
      }
    }

    for (final hit in docResult.hits) {
      final doc = docById[hit.documentId];
      final docName = doc?.shortName ?? doc?.name ?? 'Document';
      cardHits.add((
        label: hit.snippet,
        sub: '$docName · p. ${hit.page} · ${hit.hits} hit${hit.hits == 1 ? '' : 's'}',
        marks: hit.marks,
        onTap: () {
          _jumpToDocPage(hit.documentId, hit.page);
          setState(() {
            _searchCtrl.clear();
            _searchQuery = '';
          });
        },
      ));
    }

    TextSpan buildHighlighted(String text, List<SearchMark> marks) {
      if (marks.isEmpty) return TextSpan(text: text);
      final spans = <TextSpan>[];
      var cursor = 0;
      for (final m in marks) {
        if (m.start < cursor || m.start >= text.length) continue;
        final end = math.min(m.end, text.length);
        if (m.start > cursor) {
          spans.add(TextSpan(text: text.substring(cursor, m.start)));
        }
        spans.add(
          TextSpan(
            text: text.substring(m.start, end),
            style: TextStyle(
              backgroundColor: AppTheme.brand.withValues(alpha: 0.22),
              fontWeight: FontWeight.w700,
              color: context.textPrimary,
            ),
          ),
        );
        cursor = end;
      }
      if (cursor < text.length) {
        spans.add(TextSpan(text: text.substring(cursor)));
      }
      return TextSpan(children: spans);
    }

    final narrow = availWidth < 640;
    return Positioned(
      top: 6,
      left: narrow ? 8 : 220,
      right: narrow ? 8 : null,
      child: Material(
        elevation: 10,
        borderRadius: BorderRadius.circular(12),
        color: context.surface,
        child: Container(
          width: narrow ? null : 460,
          constraints: const BoxConstraints(maxHeight: 390),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: context.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: context.surface2,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(12),
                  ),
                  border: Border(bottom: BorderSide(color: context.border)),
                ),
                child: Row(
                  children: [
                    Icon(
                      docResult.advanced
                          ? Icons.filter_alt_outlined
                          : Icons.search_rounded,
                      size: 13,
                      color: context.textMuted,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        docResult.pages > 0
                            ? '${docResult.total} hit${docResult.total == 1 ? '' : 's'} · ${docResult.pages} page${docResult.pages == 1 ? '' : 's'} · ${docResult.ms} ms${docResult.advanced ? ' (query)' : ''}'
                            : 'Try "exact phrase", AND, OR, NOT, w/5, prefix*',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: context.textMuted,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (_activeDoc != null && docResult.pages > 0) ...[
                      IconButton(
                        tooltip: 'Previous hit',
                        visualDensity: VisualDensity.compact,
                        iconSize: 15,
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints(minWidth: 24, minHeight: 24),
                        onPressed: cardHits.isEmpty
                            ? null
                            : () {
                                setState(() {
                                  _searchHitIndex =
                                      (_searchHitIndex - 1 + cardHits.length) %
                                          cardHits.length;
                                });
                                final h = cardHits[_searchHitIndex];
                                h.onTap();
                              },
                        icon: const Icon(Icons.keyboard_arrow_up_rounded),
                      ),
                      IconButton(
                        tooltip: 'Next hit',
                        visualDensity: VisualDensity.compact,
                        iconSize: 15,
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints(minWidth: 24, minHeight: 24),
                        onPressed: cardHits.isEmpty
                            ? null
                            : () {
                                setState(() {
                                  _searchHitIndex =
                                      (_searchHitIndex + 1) % cardHits.length;
                                });
                                final h = cardHits[_searchHitIndex];
                                h.onTap();
                              },
                        icon: const Icon(Icons.keyboard_arrow_down_rounded),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () {
                          setState(() {
                            _squeeze = true;
                            _squeezeMode = 'search';
                          });
                          _persistSqueezeState();
                        },
                        child: const Text(
                          'Squeeze hits',
                          style: TextStyle(fontSize: 11),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Flexible(
                child: cardHits.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          'No matches for "$_searchQuery"',
                          style: TextStyle(color: context.textSoft),
                        ),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        itemCount: cardHits.length,
                        separatorBuilder: (_, _) =>
                            Divider(height: 1, color: context.border),
                        itemBuilder: (_, i) {
                          final h = cardHits[i];
                          return ListTile(
                            dense: true,
                            onTap: h.onTap,
                            title: RichText(
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              text: TextSpan(
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: context.textPrimary,
                                  height: 1.35,
                                ),
                                children: [buildHighlighted(h.label, h.marks)],
                              ),
                            ),
                            subtitle: Text(
                              h.sub,
                              style: TextStyle(
                                fontSize: 11,
                                color: context.accent,
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Left Sidebar (`Files` pane matching Sidebar.tsx)
  // -------------------------------------------------------------------------

  Widget _buildSidebar() {
    final docs = widget.matter.docs;
    final pdfDocs = docs.where((d) => d.kind != 'web').toList();
    final webDocs = docs.where((d) => d.kind == 'web').toList();

    return Container(
      width: 256,
      decoration: BoxDecoration(
        border: Border(right: BorderSide(color: context.border)),
      ),
      child: Material(
        color: context.surface,
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
          children: [
          // DOCUMENTS section
          _sbSectionHeader(
            'DOCUMENTS (${docs.length})',
            _sbDocsOpen,
            () => setState(() => _sbDocsOpen = !_sbDocsOpen),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Add PDF documents',
                  onPressed: _pickAndImportPdfs,
                  icon: const Icon(Icons.note_add_outlined, size: 14),
                  visualDensity: VisualDensity.compact,
                ),
                IconButton(
                  tooltip: 'Add web page source',
                  onPressed: _addWebPagePrompt,
                  icon: const Icon(Icons.public_rounded, size: 14),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),
          if (_sbDocsOpen) ...[
            if (pdfDocs.isNotEmpty) ...[
              _sbSubLabel('PDF DOCUMENTS (${pdfDocs.length})'),
              for (final d in pdfDocs) _docTreeTile(d),
            ],
            if (webDocs.isNotEmpty) ...[
              _sbSubLabel('WEB PAGES (${webDocs.length})'),
              for (final d in webDocs) _docTreeTile(d),
            ],
            if (docs.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Text(
                  'No documents yet.',
                  style: TextStyle(fontSize: 12, color: context.textMuted),
                ),
              ),
          ],

          // CONTENTS (TOC)
          if (_activeDoc != null && _activeDoc!.toc.isNotEmpty) ...[
            const Divider(height: 18),
            _sbSectionHeader(
              'CONTENTS (${_activeDoc!.toc.length})',
              _sbTocOpen,
              () => setState(() => _sbTocOpen = !_sbTocOpen),
            ),
            if (_sbTocOpen)
              for (final t in _activeDoc!.toc)
                InkWell(
                  onTap: () => _jumpToDocPage(_activeDoc!.id, t.page),
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(8 + t.depth * 10.0, 5, 6, 5),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            t.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: context.textPrimary,
                            ),
                          ),
                        ),
                        Text(
                          'p.${t.page}',
                          style: TextStyle(
                            fontSize: 11,
                            color: context.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
          ],

          // TAGS
          const Divider(height: 18),
          _sbSectionHeader(
            'TAGS',
            _sbTagsOpen,
            () => setState(() => _sbTagsOpen = !_sbTagsOpen),
          ),
          if (_sbTagsOpen)
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                _tagFilterPill(null, 'All', AppTheme.brand),
                for (final t in AppTheme.issueTags)
                  if (widget.matter.excerpts.any(
                        (e) => e.tag == t.id || e.tags.contains(t.id),
                      ) ||
                      widget.matter.notes.any(
                        (n) => n.tag == t.id || n.tags.contains(t.id),
                      ) ||
                      widget.matter.highlights.any((h) => h.tag == t.id))
                    _tagFilterPill(t.id, t.label, t.color),
              ],
            ),

          // HIGHLIGHTS
          const Divider(height: 18),
          _sbSectionHeader(
            'HIGHLIGHTS (${widget.matter.highlights.length})',
            _sbHlOpen,
            () => setState(() => _sbHlOpen = !_sbHlOpen),
          ),
          if (_sbHlOpen)
            for (final hl in widget.matter.highlights)
              InkWell(
                onTap: () => _jumpToDocPage(hl.docId, hl.page),
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 5,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 4,
                        height: 26,
                        margin: const EdgeInsets.only(top: 2, right: 8),
                        decoration: BoxDecoration(
                          color: colorFromInt(hl.color),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              hl.text.isEmpty ? 'Highlighted region' : hl.text,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: context.textPrimary,
                              ),
                            ),
                            Text(
                              'p. ${hl.page}',
                              style: TextStyle(
                                fontSize: 10.5,
                                color: context.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

          // CONNECTIONS
          const Divider(height: 18),
          _sbSectionHeader(
            'CONNECTIONS (${widget.matter.links.length + widget.matter.docLinks.length})',
            _sbConnOpen,
            () => setState(() => _sbConnOpen = !_sbConnOpen),
          ),
          if (_sbConnOpen) ...[
            for (final dl in widget.matter.docLinks)
              ListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                leading: const Icon(Icons.link_rounded, size: 13),
                title: Text(
                  dl.textA.isEmpty
                      ? 'p.${dl.pageA} <-> p.${dl.pageB}'
                      : dl.textA,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
                subtitle: Text(
                  'Compare both pages',
                  style: TextStyle(fontSize: 10.5, color: context.accent),
                ),
                onTap: () {
                  final dA = widget.matter.docs
                      .where((d) => d.id == dl.docAId)
                      .firstOrNull;
                  final dB = widget.matter.docs
                      .where((d) => d.id == dl.docBId)
                      .firstOrNull;
                  setState(() {
                    if (dA != null) {
                      _activeDoc = dA;
                      _activePage = dl.pageA;
                    }
                    if (dB != null && !_compareDocs.any((x) => x.id == dB.id)) {
                      _compareDocs.add(dB);
                    }
                    _showDoc = true;
                  });
                },
              ),
            for (final l in widget.matter.links)
              ListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                leading: const Icon(Icons.merge_type_rounded, size: 13),
                title: Text(
                  l.label.isEmpty ? 'Workspace card link' : l.label,
                  style: const TextStyle(fontSize: 12),
                ),
                onTap: () async {
                  final newLabel = await promptText(
                    context,
                    title: 'Connection label',
                    label: 'Label',
                    initial: l.label,
                  );
                  if (newLabel != null) {
                    l.label = newLabel;
                    _lib.saveMatter(widget.matter);
                  }
                },
              ),
          ],

          // BOOKMARKS
          const Divider(height: 18),
          _sbSectionHeader(
            'BOOKMARKS (${widget.matter.bookmarks.length})',
            _sbBmOpen,
            () => setState(() => _sbBmOpen = !_sbBmOpen),
          ),
          if (_sbBmOpen)
            for (final b in widget.matter.bookmarks)
              ListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                leading: const Icon(
                  Icons.bookmark_border_rounded,
                  size: 13,
                  color: AppTheme.brand,
                ),
                title: Text(
                  b.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
                onTap: () => _jumpToDocPage(b.docId, b.page),
                trailing: IconButton(
                  icon: const Icon(Icons.close_rounded, size: 12),
                  onPressed: () {
                    widget.matter.bookmarks.remove(b);
                    _lib.saveMatter(widget.matter);
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _sbSectionHeader(
    String title,
    bool open,
    VoidCallback onToggle, {
    Widget? trailing,
  }) {
    return InkWell(
      onTap: onToggle,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
        child: Row(
          children: [
            Icon(
              open
                  ? Icons.keyboard_arrow_down_rounded
                  : Icons.chevron_right_rounded,
              size: 13,
              color: context.textMuted,
            ),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                  color: context.textSoft,
                ),
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }

  Widget _sbSubLabel(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 10,
        fontWeight: FontWeight.w700,
        color: context.textMuted,
      ),
    ),
  );

  Widget _docTreeTile(MatterDoc d) {
    final active = _activeDoc?.id == d.id;
    final clipCount = widget.matter.excerpts
        .where((e) => e.docId == d.id)
        .length;
    return InkWell(
      onTap: () => _jumpToDocPage(d.id, 1),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        margin: const EdgeInsets.only(bottom: 3),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: BoxDecoration(
          color: active ? context.activeBg : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Icon(
              d.kind == 'web' ? Icons.public_rounded : Icons.article_outlined,
              size: 14,
              color: active ? AppTheme.brand : context.textSoft,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    d.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      color: context.textPrimary,
                    ),
                  ),
                  Text(
                    '${d.visiblePages.length}p · $clipCount clips',
                    style: TextStyle(fontSize: 10.5, color: context.textMuted),
                  ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              padding: EdgeInsets.zero,
              icon: Icon(
                Icons.more_vert_rounded,
                size: 13,
                color: context.textMuted,
              ),
              onSelected: (v) async {
                if (v == 'compare') {
                  _openCompareDoc(d);
                } else if (v == 'rename') {
                  final next = await promptText(
                    context,
                    title: 'Rename document',
                    initial: d.name,
                  );
                  if (next != null && next.isNotEmpty) {
                    d.name = next;
                    _lib.saveMatter(widget.matter);
                  }
                } else if (v == 'delete') {
                  final ok = await confirmDialog(
                    context,
                    title: 'Remove document?',
                    message: 'Remove "${d.name}" from this matter?',
                  );
                  if (ok) {
                    await _lib.removePdfFromMatter(widget.matter, d);
                    if (_activeDoc?.id == d.id) {
                      _activeDoc = widget.matter.docs.firstOrNull;
                    }
                    setState(() {});
                  }
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'compare',
                  child: Text('Compare side-by-side'),
                ),
                PopupMenuItem(value: 'rename', child: Text('Rename')),
                PopupMenuItem(value: 'delete', child: Text('Remove')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _tagFilterPill(String? id, String label, Color color) {
    final active = _activeTagFilter == id;
    return GestureDetector(
      onTap: () => setState(() => _activeTagFilter = active ? null : id),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: active ? color.withValues(alpha: 0.2) : context.surface2,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: active ? color : context.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: active ? color : context.textSoft,
          ),
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Center Document Pane (Reader + DocumentIntelligence + DocumentDock + SelectionToolbar)
  // -------------------------------------------------------------------------

  Widget _buildDocumentPane() {
    var doc = _activeDoc;
    if (doc == null && widget.matter.docs.isNotEmpty) {
      doc = widget.matter.docs.first;
      _activeDoc = doc;
      final vis = doc.visiblePages;
      _activePage = vis.isNotEmpty ? vis.first : 1;
    }
    if (doc == null) {
      return Container(
        color: context.dashBg,
        child: Center(
          child: EmptyState(
            icon: Icons.article_outlined,
            title: 'No document open',
            message: 'Import a PDF or add a web page source to review and extract evidence.',
            action: FilledButton.icon(
              onPressed: _pickAndImportPdfs,
              icon: const Icon(Icons.upload_file_rounded, size: 15),
              label: const Text('Add documents'),
            ),
          ),
        ),
      );
    }

    return Container(
      color: context.dashBg,
      child: Column(
        children: [
          // Document intelligence collapsible bar (never overlapped by DocumentDock)
          if (_showDocIntel && doc.kind != 'web') _buildDocIntelPanel(doc),
          // Main reader row + floating DocumentDock + SelectionToolbar
          Expanded(
            child: Stack(
              children: [
                Row(
                  children: [
                    Expanded(
                      flex: (_mainPaneFlex * 100).round().clamp(30, 300),
                      child: _buildSingleReader(doc, isCompare: false),
                    ),
                    for (var ci = 0; ci < _compareDocs.length; ci++) ...[
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onHorizontalDragUpdate: (d) {
                          setState(() {
                            _mainPaneFlex =
                                (_mainPaneFlex + d.delta.dx / 400).clamp(0.4, 2.5);
                          });
                        },
                        child: MouseRegion(
                          cursor: SystemMouseCursors.resizeColumn,
                          child: Container(
                            width: 6,
                            color: AppTheme.brand.withValues(alpha: 0.22),
                            child: Center(
                              child: Container(
                                width: 1.5,
                                color: AppTheme.brand.withValues(alpha: 0.65),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 100,
                        child: _buildSingleReader(
                          _compareDocs[ci],
                          isCompare: true,
                          compareIndex: ci,
                        ),
                      ),
                    ],
                  ],
                ),

                // Floating Left DocumentDock (positioned inside reader viewport below DocIntel)
                Positioned(left: 10, top: 12, child: _buildDocumentDock(doc)),

          // Active Draw / Circle / Clip / Highlighter bar (Android, iPad, Desktop quick controls)
          if (_docTool != 'select' &&
              _docTool != 'hand' &&
              _pendingSelection == null)
            Positioned(
              left: 58,
              right: 16,
              bottom: 14,
              child: Center(
                child: _frostedPanel(
                  radius: 999,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _docTool == 'lasso'
                                ? Icons.gesture_rounded
                                : _docTool == 'clip'
                                ? Icons.crop_rounded
                                : _docTool == 'highlight'
                                ? Icons.highlight_rounded
                                : _docTool == 'erase'
                                ? Icons.cleaning_services_outlined
                                : Icons.draw_outlined,
                            size: 14,
                            color: AppTheme.brand,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _docTool == 'lasso'
                                ? 'Circle any text or area to select & extract'
                                : _docTool == 'clip'
                                ? 'Drag box to clip onto workspace'
                                : _docTool == 'highlight'
                                ? 'Drag to highlight PDF'
                                : _docTool == 'erase'
                                ? 'Drag over ink to erase'
                                : 'Draw freehand on page',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: context.textPrimary,
                            ),
                          ),
                          if (_docTool == 'draw' ||
                              _docTool == 'highlight') ...[
                            const SizedBox(width: 10),
                            for (final c in const [
                              Color(0xFFDC2626),
                              Color(0xFF2563EB),
                              Color(0xFF16A34A),
                              Color(0xFFF59E0B),
                              Color(0xFF7C3AED),
                              Color(0xFF0F172A),
                            ])
                              GestureDetector(
                                onTap: () => setState(() => _pdfInkColor = c),
                                child: Container(
                                  width: 16,
                                  height: 16,
                                  margin: const EdgeInsets.only(right: 5),
                                  decoration: BoxDecoration(
                                    color: c,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color:
                                          _pdfInkColor.toARGB32() ==
                                              c.toARGB32()
                                          ? Colors.white
                                          : Colors.black26,
                                      width:
                                          _pdfInkColor.toARGB32() ==
                                              c.toARGB32()
                                          ? 2
                                          : 1,
                                    ),
                                    boxShadow:
                                        _pdfInkColor.toARGB32() == c.toARGB32()
                                        ? [BoxShadow(color: c, blurRadius: 4)]
                                        : null,
                                  ),
                                ),
                              ),
                          ],
                          const SizedBox(width: 8),
                          TextButton.icon(
                            onPressed: () => setState(
                              () => _docTool =
                                  _isDesktopMousePlatform ? 'select' : 'hand',
                            ),
                            icon: const Icon(
                              Icons.pan_tool_alt_outlined,
                              size: 13,
                            ),
                            label: const Text(
                              'Done · Scroll',
                              style: TextStyle(fontSize: 11.5),
                            ),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

          // Floating SelectionToolbar when text, circle, or marquee captured
          if (_pendingSelection != null)
            Positioned(
              left: MediaQuery.sizeOf(context).width < 600 ? 10 : 58,
              right: 12,
              bottom: 14,
              child: _buildSelectionToolbar(_pendingSelection!),
            ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDocIntelPanel(MatterDoc doc) {
    final intelKey = '${doc.id}_${doc.pageTexts.length}_${doc.name}';
    if (_cachedDocIntel == null || _cachedDocIntelKey != intelKey) {
      _cachedDocIntelKey = intelKey;
      _cachedDocIntel = IntelService.instance.analyzeDocument(doc);
    }
    final intel = _cachedDocIntel!;
    final categories = <({String id, String label, List<DocIntelChip> chips})>[
      (id: 'people', label: 'People', chips: intel.people),
      (id: 'orgs', label: 'Orgs', chips: intel.organizations),
      (id: 'dates', label: 'Dates', chips: intel.dates),
      (id: 'amounts', label: 'Amounts', chips: intel.amounts),
      (id: 'locations', label: 'Locations', chips: intel.locations),
      (id: 'clauses', label: 'Clauses', chips: intel.clauses),
      (id: 'refs', label: 'Legal refs', chips: intel.legalRefs),
      (id: 'terms', label: 'Terms', chips: intel.definedTerms),
      (id: 'cross', label: 'Cross-refs', chips: intel.crossRefs),
    ].where((c) => c.chips.isNotEmpty).toList();

    final currentCat =
        categories.where((c) => c.id == _docIntelTab).firstOrNull ??
        categories.firstOrNull;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: context.surface,
        border: Border(bottom: BorderSide(color: context.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.auto_awesome_rounded,
                size: 14,
                color: AppTheme.brand,
              ),
              const SizedBox(width: 6),
              Pill(intel.docType),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  intel.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: context.textPrimary,
                  ),
                ),
              ),
              TextButton(
                onPressed: () {
                  for (final k in [
                    ...intel.clauses.take(2),
                    ...intel.amounts.take(2),
                  ]) {
                    _createNote(
                      text:
                          '${k.label}\n"${k.quote}" (${doc.name}, p. ${k.pin.page})',
                    );
                  }
                  showAppToast(context, 'Extracted key facts to workspace.');
                },
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text(
                  'Extract facts',
                  style: TextStyle(fontSize: 11.5),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () =>
                    setState(() => _docIntelExpanded = !_docIntelExpanded),
                icon: Icon(
                  _docIntelExpanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 15,
                ),
              ),
            ],
          ),
          if (_docIntelExpanded && categories.isNotEmpty) ...[
            const SizedBox(height: 6),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final c in categories)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(
                          '${c.label} (${c.chips.length})',
                          style: const TextStyle(fontSize: 11),
                        ),
                        selected: currentCat?.id == c.id,
                        onSelected: (_) => setState(() => _docIntelTab = c.id),
                      ),
                    ),
                ],
              ),
            ),
            if (currentCat != null) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final ch in currentCat.chips.take(12))
                    ActionChip(
                      label: Text(
                        '${ch.label} · p.${ch.pin.page}',
                        style: const TextStyle(fontSize: 11),
                      ),
                      onPressed: () =>
                          _jumpToDocPage(ch.pin.docId, ch.pin.page),
                    ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildSingleReader(
    MatterDoc doc, {
    required bool isCompare,
    int compareIndex = 0,
  }) {
    if (doc.kind == 'web') {
      return ListView(
        padding: const EdgeInsets.fromLTRB(58, 20, 20, 40),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: context.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: context.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (isCompare)
                  Row(
                    children: [
                      const Pill('COMPARE'),
                      const Spacer(),
                      IconButton(
                        onPressed: () => _closeCompareAt(compareIndex),
                        icon: const Icon(Icons.close_rounded, size: 15),
                      ),
                    ],
                  ),
                Row(
                  children: [
                    const Icon(
                      Icons.public_rounded,
                      size: 18,
                      color: AppTheme.brand,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        doc.sourceUrl ?? doc.name,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                SelectableText(
                  doc.pageTexts[1] ?? 'Web reference',
                  style: const TextStyle(fontSize: 14, height: 1.6),
                  onSelectionChanged: (sel, _) {
                    final full = doc.pageTexts[1] ?? '';
                    if (!sel.isCollapsed && sel.end <= full.length) {
                      final txt = full.substring(sel.start, sel.end).trim();
                      if (txt.isNotEmpty) {
                        setState(
                          () => _pendingSelection = _TextSel(
                            docId: doc.id,
                            page: 1,
                            text: txt,
                          ),
                        );
                      }
                    }
                  },
                ),
              ],
            ),
          ),
        ],
      );
    }

    final vis = doc.visiblePages;
    final items = _buildReaderItems(doc, vis);

    return Column(
      children: [
        if (isCompare)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            color: context.surface,
            child: Row(
              children: [
                const Pill('Compare'),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    doc.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: _syncCompareScroll
                      ? 'Disable linked scrolling'
                      : 'Enable linked scrolling',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(
                    () => _syncCompareScroll = !_syncCompareScroll,
                  ),
                  icon: Icon(
                    Icons.sync_rounded,
                    size: 15,
                    color: _syncCompareScroll ? AppTheme.brand : null,
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _closeCompareAt(compareIndex),
                  icon: const Icon(Icons.close_rounded, size: 15),
                ),
              ],
            ),
          ),
        if (!isCompare && _squeeze)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: AppTheme.brandSoft.withValues(alpha: 0.45),
              border: Border(bottom: BorderSide(color: context.border)),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  const Icon(
                    Icons.compress_rounded,
                    size: 14,
                    color: AppTheme.brand,
                  ),
                  const SizedBox(width: 6),
                  for (final m in const [
                    ('all', 'All'),
                    ('highlights', 'Highlights'),
                    ('ink', 'Ink'),
                    ('notes', 'Notes'),
                    ('tag', 'Tag'),
                    ('search', 'Search'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 5),
                      child: ChoiceChip(
                        label: Text(
                          m.$2,
                          style: const TextStyle(fontSize: 11),
                        ),
                        selected: _squeezeMode == m.$1,
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onSelected: (_) {
                          setState(() {
                            _squeezeMode = m.$1;
                            if (m.$1 == 'tag') {
                              _squeezeTag ??= _selectionTag;
                            }
                          });
                          _persistSqueezeState();
                        },
                      ),
                    ),
                  const SizedBox(width: 6),
                  Text(
                    'Context:',
                    style: TextStyle(fontSize: 11, color: context.textMuted),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    iconSize: 15,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                    onPressed: _squeezeContext > 0
                        ? () => setState(() => _squeezeContext--)
                        : null,
                    icon: const Icon(Icons.remove_circle_outline_rounded),
                  ),
                  Text(
                    '±$_squeezeContext',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    iconSize: 15,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                    onPressed: _squeezeContext < 3
                        ? () => setState(() => _squeezeContext++)
                        : null,
                    icon: const Icon(Icons.add_circle_outline_rounded),
                  ),
                ],
              ),
            ),
          ),
        Expanded(
          child: Listener(
            onPointerSignal: (event) {
              if (event is! PointerScrollEvent || isCompare) return;
              if (_docTool == 'select' || _docTool == 'hand') return;
              if (!_docScrollCtrl.hasClients) return;
              GestureBinding.instance.pointerSignalResolver.register(event, (
                raw,
              ) {
                if (raw is! PointerScrollEvent || !_docScrollCtrl.hasClients) {
                  return;
                }
                final pos = _docScrollCtrl.position;
                final next = (pos.pixels + raw.scrollDelta.dy)
                    .clamp(pos.minScrollExtent, pos.maxScrollExtent)
                    .toDouble();
                _docScrollCtrl.jumpTo(next);
              });
            },
            child: NotificationListener<ScrollNotification>(
              onNotification: (n) {
                if (n is ScrollUpdateNotification ||
                    n is ScrollEndNotification) {
                  if (!isCompare) {
                    _scheduleActivePageSync(doc);
                    _mirrorScroll(_docScrollCtrl, sourceIsMain: true);
                  } else {
                    _mirrorScroll(
                      _compareScrollFor(doc.id),
                      sourceIsMain: false,
                    );
                  }
                }
                return false;
              },
              child: Scrollbar(
              controller: isCompare ? _compareScrollFor(doc.id) : _docScrollCtrl,
              child: ValueListenableBuilder<bool>(
                valueListenable: _docScrollLock,
                builder: (ctx, scrollLocked, _) => ListView.builder(
                  key: isCompare ? null : _docViewportKey,
                  controller:
                      isCompare ? _compareScrollFor(doc.id) : _docScrollCtrl,
                  physics:
                      ((_docTool == 'select' || _docTool == 'hand') &&
                          !_stylusDrawingActive &&
                          !scrollLocked)
                      ? const AlwaysScrollableScrollPhysics()
                      : const NeverScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                    MediaQuery.sizeOf(context).width < 600 ? 48 : 56,
                    14,
                    MediaQuery.sizeOf(context).width < 600 ? 10 : 18,
                    90,
                  ),
                  itemCount: items.length,
                  itemBuilder: (ctx, idx) {
                    final item = items[idx];
                    if (item.squeezedPages != null) {
                      return _buildSqueezedBand(doc, item.squeezedPages!);
                    }
                    return _buildPageCard(doc, item.page!, isCompare: isCompare);
                  },
                ),
              ),
            ),
            ),
          ),
        ),
      ],
    );
  }

  List<({int? page, List<int>? squeezedPages})> _buildReaderItems(
    MatterDoc doc,
    List<int> vis,
  ) {
    if (!_squeeze) {
      return [for (final p in vis) (page: p, squeezedPages: null)];
    }
    final marked = <int>{};
    if (_squeezeMode == 'all' || _squeezeMode == 'notes') {
      for (final e in widget.matter.excerpts) {
        if (e.docId == doc.id) marked.add(e.page);
      }
      for (final b in widget.matter.bookmarks) {
        if (b.docId == doc.id) marked.add(b.page);
      }
    }
    if (_squeezeMode == 'all' || _squeezeMode == 'highlights') {
      for (final h in widget.matter.highlights) {
        if (h.docId == doc.id) marked.add(h.page);
      }
    }
    if (_squeezeMode == 'all' || _squeezeMode == 'ink') {
      for (final s in widget.matter.strokes) {
        if (s.docId == doc.id && s.page != null) marked.add(s.page!);
      }
    }
    if (_squeezeMode == 'tag' && _squeezeTag != null) {
      for (final e in widget.matter.excerpts) {
        if (e.docId == doc.id && (e.tag == _squeezeTag || e.tags.contains(_squeezeTag))) {
          marked.add(e.page);
        }
      }
      for (final h in widget.matter.highlights) {
        if (h.docId == doc.id && h.tag == _squeezeTag) marked.add(h.page);
      }
    }
    if (_squeezeMode == 'search' && _searchQuery.trim().length >= 2) {
      final res = SearchService.instance.searchMatter(
        widget.matter,
        _searchQuery,
        documentId: doc.id,
        limit: 200,
      );
      final pages = res.byDocument[doc.id];
      if (pages != null) marked.addAll(pages);
    }
    if (marked.isEmpty) marked.add(vis.firstOrNull ?? 1);

    final keep = <int>{};
    for (final p in marked) {
      for (var d = -_squeezeContext; d <= _squeezeContext; d++) {
        keep.add(p + d);
      }
    }

    final out = <({int? page, List<int>? squeezedPages})>[];
    var run = <int>[];
    void flush() {
      if (run.isEmpty) return;
      final key = '${doc.id}:${run.first}-${run.last}';
      if (_expandedSqueezeKeys.contains(key)) {
        for (final p in run) {
          out.add((page: p, squeezedPages: null));
        }
      } else {
        out.add((page: null, squeezedPages: [...run]));
      }
      run = [];
    }

    for (final p in vis) {
      if (keep.contains(p)) {
        flush();
        out.add((page: p, squeezedPages: null));
      } else {
        run.add(p);
      }
    }
    flush();
    return out;
  }

  Widget _buildSqueezedBand(MatterDoc doc, List<int> pages) {
    final key = '${doc.id}:${pages.first}-${pages.last}';
    return GestureDetector(
      onTap: () => setState(() => _expandedSqueezeKeys.add(key)),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: context.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: context.border),
        ),
        child: Row(
          children: [
            const Icon(Icons.compress_rounded, size: 15, color: AppTheme.brand),
            const SizedBox(width: 8),
            Text(
              '${pages.length} unmarked page${pages.length == 1 ? '' : 's'} squeezed (pp. ${pages.first}–${pages.last})',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: context.textSoft,
              ),
            ),
            const Spacer(),
            const Text(
              'Expand',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppTheme.brand,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Offset _normForPage(String keyStr, Offset localPos, double fallbackWidth) {
    final box =
        _pageBodyKeys[keyStr]?.currentContext?.findRenderObject() as RenderBox?;
    final size = box?.size;
    final w = (size != null && size.width > 10) ? size.width : fallbackWidth;
    final h = (size != null && size.height > 10)
        ? size.height
        : math.max(400.0, fallbackWidth * 1.28);
    return Offset(
      (localPos.dx / w).clamp(0.0, 1.0),
      (localPos.dy / h).clamp(0.0, 1.0),
    );
  }

  String _joinedPageText(String pageText) => pageText
      .split('\n')
      .map((l) => l.startsWith('## ') ? l.substring(3).toUpperCase() : l)
      .join('\n\n');

  Size? _pageBodySizeFor(MatterDoc doc, int page) {
    final direct =
        _pageBodyKeys['${doc.id}_$page']?.currentContext?.findRenderObject()
            as RenderBox?;
    final box = direct ??
        _pageBodyKeys['cmp_${doc.id}_$page']?.currentContext
                ?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    return box.size;
  }

  Offset _unrotateNormPoint(Offset p, int q) => unrotateNormPoint(p, q);

  Rect _rotateNormRect(Rect r, int q) => rotateNormRect(r, q);

  Rect _unrotateNormRect(Rect r, int q) => unrotateNormRect(r, q);

  Rect _boundsOfPoints(Iterable<Offset> pts) => boundsOfNormPoints(pts);

  ({List<Rect> rects, List<String> texts}) _typesetLineBoxes(
    String pageText,
    double pageW,
    double pageH,
  ) {
    final empty = (rects: const <Rect>[], texts: const <String>[]);
    if (pageText.trim().isEmpty || pageW <= 20 || pageH <= 20) {
      return empty;
    }
    final joined = _joinedPageText(pageText);
    final tp = TextPainter(
      text: TextSpan(text: joined, style: _docTypesetStyle),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: math.max(120.0, pageW - 88.0));
    final metrics = tp.computeLineMetrics();
    final out = <Rect>[];
    final texts = <String>[];
    var y = 0.0;
    for (final lm in metrics) {
      final midY = y + lm.height * 0.5;
      final pos = tp.getPositionForOffset(Offset(1.0, midY));
      final range = tp.getLineBoundary(pos);
      final lineText = range.start >= 0 && range.end > range.start
          ? joined.substring(range.start, range.end).trim()
          : '';
      final left = (44.0 + lm.left) / pageW;
      final top = (34.0 + y) / pageH;
      final width = lm.width / pageW;
      final height = lm.height / pageH;
      if (lineText.isNotEmpty && width > 0 && height > 0) {
        out.add(
          Rect.fromLTWH(
            left.clamp(0.0, 1.0),
            top.clamp(0.0, 1.0),
            width.clamp(0.0, 1.0 - left.clamp(0.0, 1.0)),
            height.clamp(0.0, 1.0 - top.clamp(0.0, 1.0)),
          ),
        );
        texts.add(lineText);
      }
      y += lm.height;
    }
    return (rects: out, texts: texts);
  }

  /// Builds approximate normalized line boxes from paragraph text when no
  /// PDF line geometry exists. Wraps each paragraph by estimated visual lines
  /// so vertical selection still lands on the correct paragraph.
  List<DocTextLine> _syntheticTextLines(String pageText) {
    final rawParagraphs = pageText
        .split('\n')
        .map((l) => l.startsWith('## ') ? l.substring(3).trim() : l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (rawParagraphs.isEmpty) return const [];
    const topBody = 0.05;
    const bodyHeight = 0.9;
    const leftBody = 0.06;
    const bodyWidth = 0.88;
    const charsPerLine = 64;
    final chunks = <String>[];
    for (final para in rawParagraphs) {
      final text = para.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (text.isEmpty) continue;
      if (text.length <= charsPerLine) {
        chunks.add(text);
        continue;
      }
      var start = 0;
      while (start < text.length) {
        var end = math.min(text.length, start + charsPerLine);
        if (end < text.length) {
          final sp = text.lastIndexOf(' ', end);
          if (sp > start + charsPerLine ~/ 2) end = sp;
        }
        final chunk = text.substring(start, end).trim();
        if (chunk.isNotEmpty) chunks.add(chunk);
        start = end;
        while (start < text.length && text[start] == ' ') {
          start++;
        }
      }
    }
    if (chunks.isEmpty) return const [];
    final lineH = bodyHeight / chunks.length;
    final out = <DocTextLine>[];
    for (var i = 0; i < chunks.length; i++) {
      final text = chunks[i];
      out.add(
        DocTextLine(
          text: text,
          left: leftBody,
          top: topBody + i * lineH,
          width: bodyWidth,
          height: lineH * 0.9,
        ),
      );
    }
    return out;
  }

  List<DocTextLine> _textLinesForSelection(MatterDoc doc, int page) {
    final pageText = doc.pageTexts[page] ?? '';
    final rawPdf = _lib.pdfBytesFor(doc);
    final hasPdf = rawPdf != null &&
        rawPdf.isNotEmpty &&
        doc.kind != 'web' &&
        !_docTextLayerMode;
    if (!hasPdf) {
      final box = _pageBodySizeFor(doc, page);
      if (box != null) {
        final q = (((doc.pageRotations[page] ?? 0) ~/ 90) % 4 + 4) % 4;
        final baseW = q.isOdd ? box.height : box.width;
        final baseH = q.isOdd ? box.width : box.height;
        final laid = _typesetLineBoxes(pageText, baseW, baseH);
        if (laid.rects.isNotEmpty && laid.texts.length == laid.rects.length) {
          return [
            for (var i = 0; i < laid.rects.length; i++)
              DocTextLine(
                text: laid.texts[i],
                left: laid.rects[i].left,
                top: laid.rects[i].top,
                width: laid.rects[i].width,
                height: laid.rects[i].height,
              ),
          ];
        }
      }
      return _syntheticTextLines(pageText);
    }
    final stored = doc.pageTextLines[page];
    if (stored != null && stored.isNotEmpty) return stored;
    return _syntheticTextLines(pageText);
  }

  bool _pointInPolygon(List<Offset> poly, Offset p) {
    var inside = false;
    for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) {
      final a = poly[i];
      final b = poly[j];
      final crosses = ((a.dy > p.dy) != (b.dy > p.dy)) &&
          (p.dx <
              (b.dx - a.dx) * (p.dy - a.dy) / ((b.dy - a.dy) == 0 ? 1e-9 : (b.dy - a.dy)) +
                  a.dx);
      if (crosses) inside = !inside;
    }
    return inside;
  }

  bool _inSelectionShape(Offset p, List<Offset>? poly) {
    if (poly != null && poly.length >= 3) return _pointInPolygon(poly, p);
    return true;
  }

  _PickedText _pickTextForSelection(
    MatterDoc doc,
    int page,
    Rect rectNorm, {
    List<Offset>? polygon,
  }) {
    final q = (((doc.pageRotations[page] ?? 0) ~/ 90) % 4 + 4) % 4;
    final basePoly = polygon != null && polygon.length >= 3
        ? polygon.map((p) => _unrotateNormPoint(p, q)).toList()
        : null;
    final baseRect = basePoly != null
        ? _boundsOfPoints(basePoly)
        : (q == 0 ? rectNorm : _unrotateNormRect(rectNorm, q));
    final lines = _textLinesForSelection(doc, page)
        .where((l) => l.width > 0 && l.height > 0 && l.text.trim().isNotEmpty)
        .toList();
    if (lines.isEmpty) {
      final r = rectNorm;
      return _PickedText(
        text: '${doc.shortName ?? doc.name}, p. $page (circled region)',
        rectNorm: [r.left, r.top, r.width, r.height],
      );
    }

    // Grid samples inside the marked selection region.
    final selectionPoints = <Offset>[];
    const selCols = 7;
    const selRows = 5;
    for (var ry = 0; ry < selRows; ry++) {
      for (var rx = 0; rx < selCols; rx++) {
        final p = Offset(
          baseRect.left + baseRect.width * ((rx + 0.5) / selCols),
          baseRect.top + baseRect.height * ((ry + 0.5) / selRows),
        );
        if (_inSelectionShape(p, basePoly)) selectionPoints.add(p);
      }
    }
    if (selectionPoints.length < 4) {
      selectionPoints.add(baseRect.center);
      if (basePoly != null) {
        for (var i = 0; i < basePoly.length; i += math.max(1, basePoly.length ~/ 8)) {
          selectionPoints.add(basePoly[i]);
        }
      }
      if (selectionPoints.length < 2) {
        selectionPoints
          ..add(baseRect.topLeft)
          ..add(baseRect.bottomRight)
          ..add(baseRect.topRight)
          ..add(baseRect.bottomLeft);
      }
    }

    final hitRect = baseRect.inflate(0.005);
    final selected = <DocTextLine>[];
    const lineCols = 7;
    const lineRows = 5;
    for (final line in lines) {
      final lr = line.rect;
      if (lr.right < hitRect.left ||
          lr.left > hitRect.right ||
          lr.bottom < hitRect.top ||
          lr.top > hitRect.bottom) {
        continue;
      }

      if (basePoly == null) {
        // For rectangular clip selections, use exact overlap ratios with a
        // forgiving vertical threshold so grazing the top/bottom line of a
        // multi-line selection (e.g. line 1 of 10) never silently drops it.
        final inter = lr.intersect(hitRect);
        final vOverlap =
            lr.height > 0 ? (inter.height / lr.height).clamp(0.0, 1.0) : 0.0;
        final hOverlap =
            lr.width > 0 ? (inter.width / lr.width).clamp(0.0, 1.0) : 0.0;
        if (vOverlap >= 0.20 && hOverlap >= 0.08) {
          selected.add(line);
          continue;
        }
      }

      var lineInside = 0;
      for (var ry = 0; ry < lineRows; ry++) {
        for (var rx = 0; rx < lineCols; rx++) {
          final p = Offset(
            lr.left + lr.width * ((rx + 0.5) / lineCols),
            lr.top + lr.height * ((ry + 0.5) / lineRows),
          );
          if (basePoly == null) {
            if (hitRect.contains(p)) lineInside++;
          } else if (_pointInPolygon(basePoly, p)) {
            lineInside++;
          }
        }
      }
      final lineFrac = lineInside / (lineCols * lineRows);
      final expanded = lr.inflate(0.002);
      var selInsideLine = 0;
      for (final p in selectionPoints) {
        if (expanded.contains(p)) selInsideLine++;
      }
      final selFrac = selInsideLine / selectionPoints.length;
      if (lineFrac >= 0.14 || lineInside >= 4 || selFrac >= 0.25) {
        selected.add(line);
      }
    }

    if (selected.isEmpty) {
      // Be forgiving for small circles drawn tightly around a few words.
      final center = basePoly != null
          ? Offset(
              basePoly.fold<double>(0, (s, p) => s + p.dx) / basePoly.length,
              basePoly.fold<double>(0, (s, p) => s + p.dy) / basePoly.length,
            )
          : baseRect.center;
      DocTextLine? nearest;
      var nearestDist = double.infinity;
      for (final line in lines) {
        final r = line.rect;
        final dx = center.dx < r.left
            ? r.left - center.dx
            : center.dx > r.right
                ? center.dx - r.right
                : 0.0;
        final dy = center.dy < r.top
            ? r.top - center.dy
            : center.dy > r.bottom
                ? center.dy - r.bottom
                : 0.0;
        final d = math.sqrt(dx * dx + dy * dy);
        if (d < nearestDist) {
          nearestDist = d;
          nearest = line;
        }
      }
      if (nearest != null && nearestDist <= 0.07) {
        selected.add(nearest);
      }
    }

    if (selected.isEmpty) {
      final r = rectNorm;
      return _PickedText(
        text: '${doc.shortName ?? doc.name}, p. $page (circled region)',
        rectNorm: [r.left, r.top, r.width, r.height],
      );
    }

    selected.sort((a, b) {
      final dy = a.top - b.top;
      if (dy.abs() > math.max(a.height, b.height) * 0.5) return dy < 0 ? -1 : 1;
      return a.left.compareTo(b.left);
    });
    final texts = selected
        .map((l) => l.text.trim())
        .where((t) => t.isNotEmpty)
        .toList();
    final pickedText = texts.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();

    final visibleLineRects = <Rect>[];
    for (final line in selected) {
      final norm = Rect.fromLTWH(line.left, line.top, line.width, line.height);
      final padded = Rect.fromLTRB(
        (norm.left - 0.004).clamp(0.0, 1.0),
        (norm.top - 0.004).clamp(0.0, 1.0),
        (norm.right + 0.004).clamp(0.0, 1.0),
        (norm.bottom + 0.004).clamp(0.0, 1.0),
      );
      visibleLineRects.add(_rotateNormRect(padded, q));
    }
    final union = _boundsOfPoints(
      visibleLineRects.expand((r) => [r.topLeft, r.bottomRight]),
    );
    return _PickedText(
      text: pickedText.isEmpty
          ? '${doc.shortName ?? doc.name}, p. $page'
          : pickedText,
      rectNorm: [union.left, union.top, union.width, union.height],
      lineRects: [
        for (final r in visibleLineRects) [r.left, r.top, r.width, r.height],
      ],
    );
  }

  void _setPendingSelectionDoc(
    _PickedText picked,
    MatterDoc doc,
    int page, {
    List<Offset>? polygon,
  }) {
    setState(() {
      _pendingSelection = _TextSel(
        docId: doc.id,
        page: page,
        text: picked.text,
        rectNorm: picked.rectNorm,
        lineRects: picked.lineRects.isEmpty ? null : picked.lineRects,
        polygon: polygon,
      );
    });
  }

  /// Lazily extracts PDF line geometry once per document for saved/older docs
  /// that only carry plain page text.
  void _ensureDocTextLines(MatterDoc doc) {
    if (_textLinesRequested.contains(doc.id)) return;
    _textLinesRequested.add(doc.id);
    if (doc.kind == 'web') return;
    final bytes = _lib.pdfBytesFor(doc);
    if (bytes == null || bytes.isEmpty) return;
    final textPages = doc.pageTexts.keys
        .where((p) => (doc.pageTexts[p] ?? '').trim().isNotEmpty)
        .toList();
    if (textPages.isEmpty) return;
    final missing =
        textPages.any((p) => (doc.pageTextLines[p] ?? const []).isEmpty);
    if (!missing) return;
    unawaited(() async {
      try {
        final data = await extractPdfTextData(bytes);
        if (!mounted) return;
        if (data.lines.isEmpty) return;
        var changed = false;
        for (final e in data.lines.entries) {
          if ((doc.pageTextLines[e.key] ?? const []).isEmpty) {
            doc.pageTextLines[e.key] = e.value;
            changed = true;
          }
        }
        for (final e in data.texts.entries) {
          if ((doc.pageTexts[e.key] ?? '').trim().isEmpty) {
            doc.pageTexts[e.key] = e.value;
            changed = true;
          }
        }
        if (changed && mounted) {
          unawaited(_lib.saveMatter(widget.matter, notify: false));
          setState(() {});
        }
      } catch (_) {
      }
    }());
  }

  bool _isClosedLoop(List<Offset> pts) => isClosedNormLoop(pts);

  bool _eraseDocInkAt(
    MatterDoc doc,
    int page,
    Offset norm, {
    bool persist = true,
    bool notify = true,
  }) {
    final result = eraseDocumentAnnotationsAt(
      strokes: widget.matter.strokes,
      highlights: widget.matter.highlights,
      docLinks: widget.matter.docLinks,
      docId: doc.id,
      page: page,
      norm: norm,
      partialInk: _partialEraser,
      eraseHighlights: true,
      eraseLinks: true,
    );
    if (result.changed) {
      if (persist) _lib.saveMatter(widget.matter);
      if (notify || result.highlightsChanged || result.linksChanged) {
        setState(() {});
      } else {
        _docInkRepaint.value++;
      }
    }
    return result.changed;
  }

  // -------------------------------------------------------------------------
  // Two-finger pan / pinch-zoom on the document pane (works in draw mode)
  // -------------------------------------------------------------------------

  ({Offset focal, double span})? _docTouchMetrics() {
    if (_docTouchPointers.length < 2) return null;
    final pts = _docTouchPointers.values.take(2).toList();
    final focal = Offset(
      (pts[0].dx + pts[1].dx) * 0.5,
      (pts[0].dy + pts[1].dy) * 0.5,
    );
    final span = math.max(1.0, (pts[0] - pts[1]).distance);
    return (focal: focal, span: span);
  }

  void _beginDocTransform() {
    final m = _docTouchMetrics();
    if (m == null) return;
    _docTransforming = true;
    _docLastFocal = m.focal;
    _docLastSpan = m.span;
    _docInkCtrl.clearAll();
    if (_docEraseDirty) {
      _docEraseDirty = false;
      _lib.saveMatter(widget.matter, notify: false);
    }
    _marqueePage = null;
    _lassoPage = null;
    _pdfDrawingPage = null;
    _pdfDrawingDocId = null;
    _stylusDrawingActive = false;
    _docScrollLock.value = false;
    _docActivePointer = null;
    _docActivePointerKind = null;
  }

  void _updateDocTransform() {
    final m = _docTouchMetrics();
    if (m == null) return;
    final focal = m.focal;
    final span = m.span;
    final ratio = span / _docLastSpan;
    final panDelta = focal - _docLastFocal;
    final oldZoom = _docZoom;
    final newZoom = (oldZoom * ratio).clamp(0.6, 1.8).toDouble();
    final actualRatio = newZoom / oldZoom;

    if (_docScrollCtrl.hasClients) {
      final pos = _docScrollCtrl.position;
      final next = (pos.pixels - panDelta.dy + focal.dy * (actualRatio - 1))
          .clamp(pos.minScrollExtent, pos.maxScrollExtent)
          .toDouble();
      _docScrollCtrl.jumpTo(next);
    }
    if (actualRatio != 1.0) {
      setState(() => _docZoom = newZoom);
    }
    _docLastFocal = focal;
    _docLastSpan = span;
  }

  void _endDocTransform() {
    _docTransforming = false;
    if ((_lib.settings.pdfZoom - _docZoom).abs() > 0.005) {
      unawaited(_lib.updateSettings((s) => s.pdfZoom = _docZoom));
    }
  }

  void _docPanePointerDown(PointerDownEvent e) {
    if (!_isTouch(e.kind)) return;
    if (_docActivePointer != null &&
        _isStylus(_docActivePointerKind ?? PointerDeviceKind.touch)) {
      return; // palm/extra touch while stylus is down
    }
    _docTouchPointers[e.pointer] = e.position;
    if (_docTouchPointers.length >= 2) _beginDocTransform();
  }

  void _docPanePointerMove(PointerMoveEvent e) {
    if (!_isTouch(e.kind)) return;
    if (!_docTouchPointers.containsKey(e.pointer)) return;
    _docTouchPointers[e.pointer] = e.position;
    if (_docTransforming) _updateDocTransform();
  }

  void _docPanePointerEnd(PointerEvent e) {
    if (!_isTouch(e.kind)) return;
    _docTouchPointers.remove(e.pointer);
    if (_docTransforming && _docTouchPointers.length < 2) {
      _endDocTransform();
    }
  }

  bool _isTouch(PointerDeviceKind kind) =>
      kind == PointerDeviceKind.touch || kind == PointerDeviceKind.unknown;

  void _docPointerHover(
    PointerHoverEvent e,
    MatterDoc doc,
    int page,
    String keyStr,
    double w,
  ) {
    if (_docTransforming) return;
    final tool = _docTool;
    double? radius;
    if (tool == 'erase') {
      radius = _docHoverRadiusFor('erase', w);
    } else if (tool == 'draw' || tool == 'highlight') {
      radius = _docHoverRadiusFor(
        'draw',
        w,
        highlighter: tool == 'highlight' || _pdfInkHighlighter,
      );
    }
    if (radius == null) {
      _docInkCtrl.setHover(null);
      return;
    }
    final norm = _normForPage(keyStr, e.localPosition, w);
    _docInkCtrl.targetDocId = doc.id;
    _docInkCtrl.targetPage = page;
    _docInkCtrl.setHover(norm, radius: radius);
  }

  double? _docHoverRadiusFor(String tool, double w, {bool highlighter = false}) {
    if (tool == 'erase') return 0.045 * w;
    if (highlighter) return 6.5;
    if (tool == 'draw') return math.max(2.4, _pdfInkWidth * 0.85);
    return null;
  }

  // -------------------------------------------------------------------------
  // Document page pointer handling (raw pointer events for low-latency ink)
  // -------------------------------------------------------------------------

  bool _isStylus(PointerDeviceKind kind) =>
      kind == PointerDeviceKind.stylus ||
      kind == PointerDeviceKind.invertedStylus;

  void _docPointerDown(
    PointerDownEvent e,
    MatterDoc doc,
    int page,
    String bodyKeyStr,
    double w,
    bool interactiveOverlay,
    bool hasPdf,
  ) {
    final isStylus = _isStylus(e.kind);
    if (_isTouch(e.kind)) {
      _docPanePointerDown(e);
      if (_docTransforming) return;
    }
    if (!isStylus) {
      if (_docActivePointer != null) return;
      final isDrawTool =
          _docTool == 'draw' || _docTool == 'highlight' || _docTool == 'erase';
      if (isDrawTool && nowMs() - _docLastStylusUpMs < 600) return;
    } else if (_docActivePointer != null &&
        _docActivePointerKind != null &&
        !_isStylus(_docActivePointerKind!)) {
      // Apple Pencil always preempts an accidental palm/touch pointer.
      _docInkCtrl.clearAll();
      _docEraseDirty = false;
      _docActivePointer = null;
      _docActivePointerKind = null;
    } else if (_docActivePointer != null) {
      return;
    }

    final bodyBox =
        _pageBodyKeys[bodyKeyStr]?.currentContext?.findRenderObject()
            as RenderBox?;
    if (bodyBox != null &&
        bodyBox.hasSize &&
        bodyBox.size.width > 10 &&
        bodyBox.size.height > 10) {
      _docGestureBodyW = bodyBox.size.width;
      _docGestureBodyH = bodyBox.size.height;
    } else {
      _docGestureBodyW = w;
      _docGestureBodyH = math.max(400.0, w * 1.28);
    }
    final norm = Offset(
      (e.localPosition.dx / _docGestureBodyW).clamp(0.0, 1.0),
      (e.localPosition.dy / _docGestureBodyH).clamp(0.0, 1.0),
    );
    if (e.kind == PointerDeviceKind.invertedStylus) {
      _docActivePointer = e.pointer;
      _docActivePointerKind = e.kind;
      _docEraseDirty = false;
      _stylusDrawingActive = true;
      _docScrollLock.value = true;
      _recordUndo();
      final removed = _eraseDocInkAt(
        doc,
        page,
        norm,
        persist: false,
        notify: false,
      );
      _docEraseDirty = removed;
      return;
    }
    if (e.kind == PointerDeviceKind.stylus &&
        (_docTool == 'select' ||
            _docTool == 'hand' ||
            _docTool == 'lasso')) {
      // Pen marks text with a clean selection lasso — never leaves ink loops
      // on the page and picks the real laid-out lines on release.
      _docActivePointer = e.pointer;
      _docActivePointerKind = e.kind;
      _stylusDrawingActive = true;
      _docScrollLock.value = true;
      _activePage = page;
      _lassoPage = page;
      _docInkCtrl.beginLasso(norm, docId: doc.id, page: page);
      _ensureDocTextLines(doc);
      return;
    }
    if (!interactiveOverlay) return;

    if (_docTool == 'clip' ||
        (_docTool == 'select' && hasPdf && !_docTextLayerMode)) {
      _docActivePointer = e.pointer;
      _docActivePointerKind = e.kind;
      _activePage = page;
      _marqueePage = page;
      _docInkCtrl.beginMarquee(norm, docId: doc.id, page: page);
      return;
    }
    if (_docTool == 'lasso') {
      _docActivePointer = e.pointer;
      _docActivePointerKind = e.kind;
      _activePage = page;
      _lassoPage = page;
      _docInkCtrl.beginLasso(norm, docId: doc.id, page: page);
      return;
    }
    if (_docTool == 'draw' || _docTool == 'highlight') {
      _docActivePointer = e.pointer;
      _docActivePointerKind = e.kind;
      final hl = _docTool == 'highlight' || _pdfInkHighlighter;
      _activePage = page;
      _pdfDrawingPage = page;
      _pdfDrawingDocId = doc.id;
      _docInkCtrl.beginStroke(
        norm,
        color: _docTool == 'highlight' ? Color(_selectionColor) : _pdfInkColor,
        width: hl ? 13.0 : _pdfInkWidth,
        highlighter: hl,
        docId: doc.id,
        page: page,
        pressure: normalizedPointerPressure(e),
      );
      return;
    }
    if (_docTool == 'erase') {
      _docActivePointer = e.pointer;
      _docActivePointerKind = e.kind;
      _docEraseDirty = false;
      _activePage = page;
      _recordUndo();
      final removed = _eraseDocInkAt(
        doc,
        page,
        norm,
        persist: false,
        notify: false,
      );
      _docEraseDirty = removed;
    }
  }

  void _docPointerMove(
    PointerMoveEvent e,
    MatterDoc doc,
    int page,
    String bodyKeyStr,
    double w,
    bool interactiveOverlay,
  ) {
    if (_isTouch(e.kind)) {
      _docPanePointerMove(e);
      if (_docTransforming) return;
    }
    if (_docActivePointer != e.pointer) return;
    final double gw = _docGestureBodyW > 10 ? _docGestureBodyW : w;
    final double gh = _docGestureBodyH > 10
        ? _docGestureBodyH
        : math.max(400.0, w * 1.28);
    final norm = Offset(
      (e.localPosition.dx / gw).clamp(0.0, 1.0),
      (e.localPosition.dy / gh).clamp(0.0, 1.0),
    );
    if (e.kind == PointerDeviceKind.invertedStylus) {
      _docInkCtrl.setHover(norm, radius: 0.045 * gw);
      if (_eraseDocInkAt(doc, page, norm, persist: false, notify: false)) {
        _docEraseDirty = true;
      }
      return;
    }
    if (_lassoPage == page && _docInkCtrl.lassoPoints.isNotEmpty) {
      _docInkCtrl.addLassoPoint(norm, minDistance: 0.0011);
      return;
    }
    if (_marqueePage == page && _docInkCtrl.marqueeStart != null) {
      _docInkCtrl.updateMarquee(norm);
      return;
    }
    if (_pdfDrawingPage == page &&
        _pdfDrawingDocId == doc.id &&
        _docInkCtrl.isDrawing) {
      _docInkCtrl.addPoint(
        norm,
        minDistance: 0.0005,
        pressure: normalizedPointerPressure(e),
      );
      return;
    }
    if (_docTool == 'erase') {
      _docInkCtrl.setHover(norm, radius: 0.045 * gw);
      if (interactiveOverlay &&
          _eraseDocInkAt(doc, page, norm, persist: false, notify: false)) {
        _docEraseDirty = true;
      }
    }
  }

  void _docPointerUp(PointerUpEvent e, MatterDoc doc, int page) {
    var wasTransforming = false;
    if (_isTouch(e.kind)) {
      wasTransforming = _docTransforming;
      _docPanePointerEnd(e);
      if (wasTransforming) return;
    }
    if (_docActivePointer != e.pointer) return;
    if (_isStylus(e.kind)) {
      _docLastStylusUpMs = nowMs();
      _stylusDrawingActive = false;
      _docScrollLock.value = false;
    }
    _docActivePointer = null;
    _docActivePointerKind = null;

    if (e.kind == PointerDeviceKind.invertedStylus) {
      if (_docEraseDirty) {
        _docInkRepaint.value++;
        _lib.saveMatter(widget.matter, notify: false);
        _docEraseDirty = false;
      }
      return;
    }

    if (_lassoPage == page) {
      final pts = _docInkCtrl.takeLasso();
      _lassoPage = null;
      _PickedText? picked;
      List<Offset>? closedPoly;
      if (pts.length >= 2) {
        final r = _boundsOfPoints(pts);
        if (r.width > 0.008 || r.height > 0.006) {
          final closed = _isClosedLoop(pts);
          if (closed) closedPoly = pts;
          final padded = Rect.fromLTRB(
            (r.left - 0.006).clamp(0.0, 1.0),
            (r.top - 0.006).clamp(0.0, 1.0),
            (r.right + 0.006).clamp(0.0, 1.0),
            (r.bottom + 0.006).clamp(0.0, 1.0),
          );
          picked = _pickTextForSelection(
            doc,
            page,
            padded,
            polygon: closedPoly,
          );
        }
      }
      if (picked != null) {
        _setPendingSelectionDoc(picked, doc, page, polygon: closedPoly);
      }
      return;
    }

    if (_marqueePage == page) {
      final start = _docInkCtrl.marqueeStart;
      final end = _docInkCtrl.marqueeEnd;
      _docInkCtrl.clearMarquee();
      _marqueePage = null;
      _PickedText? picked;
      if (start != null && end != null) {
        final r = Rect.fromPoints(start, end);
        if (r.width > 0.008 || r.height > 0.006) {
          picked = _pickTextForSelection(doc, page, r);
        }
      }
      if (picked != null) _setPendingSelectionDoc(picked, doc, page);
      return;
    }

    if (_pdfDrawingPage == page && _pdfDrawingDocId == doc.id) {
      final data = _docInkCtrl.takeStrokeDetailed();
      final pts = data.points;
      _pdfDrawingPage = null;
      _pdfDrawingDocId = null;
      if (pts.isNotEmpty) {
        _recordUndo();
        widget.matter.strokes.add(
          CanvasStroke(
            points: pts,
            pressures: data.pressures,
            color: _docInkCtrl.color.toARGB32(),
            width: _docInkCtrl.width,
            highlighter: _docInkCtrl.highlighter,
            docId: doc.id,
            page: page,
          ),
        );
        _docInkRepaint.value++;
        _lib.saveMatter(widget.matter, notify: false);
      }
      return;
    }

    if (_docEraseDirty) {
      _docInkRepaint.value++;
      _lib.saveMatter(widget.matter, notify: false);
      _docEraseDirty = false;
    }
  }

  void _docPointerCancel(PointerCancelEvent e, MatterDoc doc, int page) {
    if (_isTouch(e.kind)) {
      final wasTransforming = _docTransforming;
      _docPanePointerEnd(e);
      if (wasTransforming) return;
    }
    if (_docActivePointer != e.pointer) return;
    if (_isStylus(e.kind)) _docLastStylusUpMs = nowMs();
    _docActivePointer = null;
    _docActivePointerKind = null;
    if (_docEraseDirty) {
      _lib.saveMatter(widget.matter, notify: false);
      _docEraseDirty = false;
    }
    _docInkCtrl.clearAll();
    if (_marqueePage == page) _marqueePage = null;
    if (_lassoPage == page) _lassoPage = null;
    if (_pdfDrawingDocId == doc.id) {
      _pdfDrawingPage = null;
      _pdfDrawingDocId = null;
    }
    _stylusDrawingActive = false;
    _docScrollLock.value = false;
  }

  Widget _buildPageCard(MatterDoc doc, int page, {required bool isCompare}) {
    if (!_textLinesRequested.contains(doc.id) && doc.kind != 'web') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ensureDocTextLines(doc);
      });
    }
    final key = isCompare
        ? null
        : _pageKeys.putIfAbsent('${doc.id}_$page', () => GlobalKey());
    final bodyKeyStr = '${isCompare ? "cmp_" : ""}${doc.id}_$page';
    final bodyKey = _pageBodyKeys.putIfAbsent(bodyKeyStr, () => GlobalKey());
    final rawPdf = _lib.pdfBytesFor(doc);
    final hasPdf = rawPdf != null && rawPdf.isNotEmpty;
    final rot = doc.pageRotations[page] ?? 0;
    final night = _lib.settings.pdfNight;
    final bates = doc.batesFor(page);
    final label = doc.pageLabelFor(page);
    final pageText = doc.pageTexts[page] ?? '';
    final isBm = widget.matter.bookmarks.any(
      (b) => b.docId == doc.id && b.page == page,
    );
    final pageHighlights = widget.matter.highlights
        .where((h) => h.docId == doc.id && h.page == page)
        .toList();
    final pageExcerpts = widget.matter.excerpts
        .where((e) => e.docId == doc.id && e.page == page)
        .toList();

    final maxPageW = math.max(220.0, MediaQuery.sizeOf(context).width - 68);
    return Container(
      key: key,
      margin: const EdgeInsets.only(bottom: 16),
      child: Center(
        child: SizedBox(
          width: (680 * _docZoom)
              .clamp(220.0, maxPageW < 680 ? maxPageW : 1100.0),
          child: ColorFiltered(
            colorFilter: night
                ? const ColorFilter.matrix([
                    -1,
                    0,
                    0,
                    0,
                    255,
                    0,
                    -1,
                    0,
                    0,
                    255,
                    0,
                    0,
                    -1,
                    0,
                    255,
                    0,
                    0,
                    0,
                    1,
                    0,
                  ])
                : const ColorFilter.mode(Colors.transparent, BlendMode.dst),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: _activePage == page
                      ? AppTheme.brand
                      : const Color(0xFFDCE2EC),
                  width: _activePage == page ? 1.5 : 1,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x14000000),
                    blurRadius: 16,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Page header bar
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 7,
                    ),
                    decoration: const BoxDecoration(
                      color: Color(0xFFF8FAFC),
                      border: Border(
                        bottom: BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${doc.shortName ?? doc.name}  ·  Page ${label ?? page}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF475569),
                            ),
                          ),
                        ),
                        if (_isDesktopMousePlatform &&
                            hasPdf &&
                            pageText.trim().isNotEmpty)
                          Tooltip(
                            message: _docTextLayerMode
                                ? 'Show rendered PDF page'
                                : 'Switch to selectable text layer',
                            child: InkWell(
                              onTap: () => setState(
                                () => _docTextLayerMode = !_docTextLayerMode,
                              ),
                              borderRadius: BorderRadius.circular(4),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                margin: const EdgeInsets.only(right: 6),
                                decoration: BoxDecoration(
                                  color: _docTextLayerMode
                                      ? AppTheme.brand
                                      : const Color(0xFFE2E8F0),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  _docTextLayerMode
                                      ? 'PDF View'
                                      : 'Text Select',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: _docTextLayerMode
                                        ? Colors.white
                                        : const Color(0xFF334155),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (bates != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            margin: const EdgeInsets.only(right: 6),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEEF2FF),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              bates,
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.brand,
                              ),
                            ),
                          ),
                        if (isBm)
                          const Icon(
                            Icons.bookmark_border_rounded,
                            size: 13,
                            color: AppTheme.brand,
                          ),
                      ],
                    ),
                  ),
                  // Page body with cross-platform Stylus (Apple Pencil/S-Pen), Lasso, Ink, Highlighter, & Text selection
                  LayoutBuilder(
                    builder: (ctx, box) {
                      final w = box.maxWidth;
                      final interactiveOverlay =
                          _docTool == 'clip' ||
                          _docTool == 'lasso' ||
                          _docTool == 'draw' ||
                          _docTool == 'highlight' ||
                          _docTool == 'erase' ||
                          (_docTool == 'select' &&
                              hasPdf &&
                              !_docTextLayerMode);

                      return MouseRegion(
                        onExit: (_) {
                          if (_docInkCtrl.targetDocId == doc.id &&
                              _docInkCtrl.targetPage == page) {
                            _docInkCtrl.setHover(null);
                          }
                        },
                        child: Listener(
                        behavior: HitTestBehavior.opaque,
                        onPointerDown: (e) => _docPointerDown(
                          e,
                          doc,
                          page,
                          bodyKeyStr,
                          w,
                          interactiveOverlay,
                          hasPdf,
                        ),
                        onPointerMove: (e) => _docPointerMove(
                          e,
                          doc,
                          page,
                          bodyKeyStr,
                          w,
                          interactiveOverlay,
                        ),
                        onPointerUp: (e) => _docPointerUp(e, doc, page),
                        onPointerCancel: (e) =>
                            _docPointerCancel(e, doc, page),
                        onPointerHover: (e) => _docPointerHover(
                          e,
                          doc,
                          page,
                          bodyKeyStr,
                          w,
                        ),
                        child: GestureDetector(
                          key: bodyKey,
                          behavior: interactiveOverlay
                              ? HitTestBehavior.opaque
                              : HitTestBehavior.translucent,
                          onTap: () => setState(() => _activePage = page),
                          child: Stack(
                            children: [
                              // Underlying PDF raster OR text layer (non-interactive whenever Draw/Lasso/Clip/Erase/Hand is active so SelectableText never steals ink strokes)
                              IgnorePointer(
                                ignoring: interactiveOverlay || _docTool == 'hand',
                                child: RotatedBox(
                                  quarterTurns: (rot ~/ 90) % 4,
                                  child: (hasPdf && !_docTextLayerMode)
                                      ? FutureBuilder<RenderedPage>(
                                          future: _pageFuture(
                                            doc,
                                            page,
                                            rawPdf,
                                          ),
                                          builder: (c, snap) {
                                            if (snap.hasData) {
                                              return Image.memory(
                                                snap.data!.bytes,
                                                fit: BoxFit.fitWidth,
                                                gaplessPlayback: true,
                                              );
                                            }
                                            return _buildTypesetPage(
                                              doc,
                                              page,
                                              pageText,
                                              selectable: _docTool == 'select',
                                            );
                                          },
                                        )
                                      : _buildTypesetPage(
                                          doc,
                                          page,
                                          pageText,
                                          selectable: _docTool == 'select',
                                        ),
                                ),
                              ),

                              // Search hit highlight boxes on active PDF page
                              if (_searchQuery.trim().length >= 2)
                                for (final line
                                    in (doc.pageTextLines[page] ?? const []))
                                  if (line.text.toLowerCase().contains(
                                        _searchQuery.trim().toLowerCase(),
                                      ))
                                    Positioned.fill(
                                      child: IgnorePointer(
                                        child: CustomPaint(
                                          painter: _RectOverlayPainter(
                                            Rect.fromLTWH(
                                              line.left,
                                              line.top,
                                              line.width,
                                              line.height,
                                            ),
                                            AppTheme.brand
                                                .withValues(alpha: 0.25),
                                            stroke: true,
                                          ),
                                        ),
                                      ),
                                    ),

                              // Highlight boxes (per-line rects when available)
                              for (final h in pageHighlights)
                                for (final hr in h.effectiveRects)
                                  Positioned.fill(
                                    child: IgnorePointer(
                                      child: CustomPaint(
                                        painter: _RectOverlayPainter(
                                          hr,
                                          colorFromInt(h.color)
                                              .withValues(alpha: 0.28),
                                          stroke: false,
                                        ),
                                      ),
                                    ),
                                  ),

                              // Pending text selection overlay (actual marked lines)
                              if (_pendingSelection != null &&
                                  _pendingSelection!.docId == doc.id &&
                                  _pendingSelection!.page == page &&
                                  ((_pendingSelection!.lineRects?.isNotEmpty ??
                                          false) ||
                                      _pendingSelection!.rectNorm != null))
                                Positioned.fill(
                                  child: IgnorePointer(
                                    child: CustomPaint(
                                      painter: _TextSelectionPainter(
                                        lineRects: _pendingSelection!.lineRects,
                                        rectNorm: _pendingSelection!.rectNorm,
                                      ),
                                    ),
                                  ),
                                ),

                              // Active card point-out: temporary 3s soft small box + continuous pointer pin
                              for (final e in pageExcerpts)
                                if (_focusedExcerptId == e.id)
                                  Positioned.fill(
                                    child: IgnorePointer(
                                      child: LayoutBuilder(
                                        builder: (ctx, box) {
                                          final showingTypeset =
                                              !hasPdf || _docTextLayerMode;
                                          Rect? targetRect;
                                          if (showingTypeset && rot % 180 == 0) {
                                            targetRect =
                                                _measureTypesetExcerptRect(
                                                  ctx,
                                                  pageText,
                                                  e.extractedText,
                                                  box,
                                                );
                                          }
                                          if (targetRect == null) {
                                            final hasCropRect =
                                                e.rectNorm != null &&
                                                e.rectNorm!.length >= 4 &&
                                                _lib.imageFor(e) != null;
                                            final rn = hasCropRect
                                                ? e.rectNorm!
                                                : _estimateRectNormForText(
                                                    doc,
                                                    page,
                                                    e.extractedText,
                                                  );
                                            final lN = rn[0].clamp(0.0, 0.92);
                                            final tN = rn[1].clamp(0.0, 0.94);
                                            final wN = rn[2].clamp(
                                              0.06,
                                              1.0 - lN,
                                            );
                                            final hN = rn[3].clamp(
                                              0.03,
                                              1.0 - tN,
                                            );
                                            targetRect = Rect.fromLTWH(
                                              lN * box.maxWidth,
                                              tN * box.maxHeight,
                                              (wN * box.maxWidth).clamp(
                                                24.0,
                                                math.max(
                                                  24.0,
                                                  box.maxWidth -
                                                      lN * box.maxWidth,
                                                ),
                                              ),
                                              (hN * box.maxHeight).clamp(
                                                22.0,
                                                math.max(
                                                  22.0,
                                                  box.maxHeight -
                                                      tN * box.maxHeight,
                                                ),
                                              ),
                                            );
                                          }
                                          final left = targetRect.left;
                                          final top = targetRect.top;
                                          final width = targetRect.width;
                                          final height = targetRect.height;
                                          final pointerTop = (top - 22)
                                              .clamp(
                                                4.0,
                                                math.max(
                                                  4.0,
                                                  box.maxHeight - 24,
                                                ),
                                              )
                                              .toDouble();
                                          final pointerLeft = (left - 2)
                                              .clamp(
                                                4.0,
                                                math.max(
                                                  4.0,
                                                  box.maxWidth - 135,
                                                ),
                                              )
                                              .toDouble();
                                          final pinDotTop = (top + 8)
                                              .clamp(
                                                6.0,
                                                math.max(
                                                  6.0,
                                                  box.maxHeight - 12,
                                                ),
                                              )
                                              .toDouble();
                                          final pinDotLeft = (left - 12)
                                              .clamp(
                                                2.0,
                                                math.max(
                                                  2.0,
                                                  box.maxWidth - 14,
                                                ),
                                              )
                                              .toDouble();
                                          return Stack(
                                            clipBehavior: Clip.none,
                                            children: [
                                              // Small light box that fades away after 3s
                                              Positioned(
                                                left: left,
                                                top: top,
                                                width: width,
                                                height: height,
                                                child: AnimatedOpacity(
                                                  opacity: _showPointOutFlash
                                                      ? 1.0
                                                      : 0.0,
                                                  duration: const Duration(
                                                    milliseconds: 350,
                                                  ),
                                                  child: Container(
                                                    decoration: BoxDecoration(
                                                      color: AppTheme.brand
                                                          .withValues(
                                                            alpha: 0.11,
                                                          ),
                                                      border: Border.all(
                                                        color: AppTheme.brand
                                                            .withValues(
                                                              alpha: 0.38,
                                                            ),
                                                        width: 1.2,
                                                      ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            4,
                                                          ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              // Continuous point-out dot right next to the text
                                              Positioned(
                                                left: pinDotLeft,
                                                top: pinDotTop,
                                                child: Container(
                                                  width: 9,
                                                  height: 9,
                                                  decoration: BoxDecoration(
                                                    color: AppTheme.brand,
                                                    shape: BoxShape.circle,
                                                    border: Border.all(
                                                      color: Colors.white,
                                                      width: 1.5,
                                                    ),
                                                    boxShadow: [
                                                      BoxShadow(
                                                        color: AppTheme.brand
                                                            .withValues(
                                                              alpha: 0.35,
                                                            ),
                                                        blurRadius: 6,
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                              // Continuous pointer callout pill
                                              Positioned(
                                                left: pointerLeft,
                                                top: pointerTop,
                                                child: Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 7,
                                                        vertical: 2,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: AppTheme.brand
                                                        .withValues(
                                                          alpha: 0.92,
                                                        ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          999,
                                                        ),
                                                    boxShadow: const [
                                                      BoxShadow(
                                                        color: Color(
                                                          0x22000000,
                                                        ),
                                                        blurRadius: 5,
                                                        offset: Offset(0, 1.5),
                                                      ),
                                                    ],
                                                  ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      const Icon(
                                                        Icons
                                                            .subdirectory_arrow_right_rounded,
                                                        size: 11,
                                                        color: Colors.white,
                                                      ),
                                                      const SizedBox(width: 3),
                                                      Text(
                                                        '${AppTheme.tagSpec(e.tag).label} card',
                                                        style: const TextStyle(
                                                          color: Colors.white,
                                                          fontSize: 10,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ],
                                          );
                                        },
                                      ),
                                    ),
                                  ),

                              // Committed normalized ink strokes on PDF page
                              Positioned.fill(
                                child: IgnorePointer(
                                  child: RepaintBoundary(
                                    child: CustomPaint(
                                      painter: _NormStrokePainter(
                                        allStrokes: widget.matter.strokes,
                                        docId: doc.id,
                                        page: page,
                                        cache: _docInkCache,
                                        darkBackground: night,
                                        repaint: _docInkRepaint,
                                      ),
                                    ),
                                  ),
                                ),
                              ),

                              // Live ink / lasso / marquee (always mounted; repaints via controller, zero setState on pen down)
                              Positioned.fill(
                                child: IgnorePointer(
                                  child: RepaintBoundary(
                                    child: CustomPaint(
                                      painter: LiveInkPainter(
                                        controller: _docInkCtrl,
                                        normalized: true,
                                        squareHighlighterCap: true,
                                        multiplyHighlighter: !night,
                                        targetDocId: doc.id,
                                        targetPage: page,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTypesetPage(
    MatterDoc doc,
    int page,
    String pageText, {
    bool selectable = true,
  }) {
    final lines = pageText.split('\n');
    final joined = lines
        .map((l) => l.startsWith('## ') ? l.substring(3).toUpperCase() : l)
        .join('\n\n');
    return Container(
      constraints: const BoxConstraints(minHeight: 540),
      padding: const EdgeInsets.fromLTRB(44, 34, 44, 40),
      child: selectable
          ? SelectableText(
              joined,
              style: _docTypesetStyle,
              onSelectionChanged: (sel, _) {
                if (!sel.isCollapsed &&
                    sel.start >= 0 &&
                    sel.end <= joined.length) {
                  final picked = joined.substring(sel.start, sel.end).trim();
                  if (picked.length >= 3) {
                    setState(() {
                      _pendingSelection = _TextSel(
                        docId: doc.id,
                        page: page,
                        text: picked,
                      );
                    });
                  }
                }
              },
            )
          : Text(joined, style: _docTypesetStyle),
    );
  }

  Widget _frostedPanel({
    required Widget child,
    double radius = 14,
    EdgeInsetsGeometry? padding,
  }) {
    final r = BorderRadius.circular(radius);
    return Container(
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: const [
          BoxShadow(
            color: Color(0x1A000000),
            blurRadius: 18,
            offset: Offset(0, 7),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: r,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            padding: padding ??
                const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            decoration: BoxDecoration(
              color: context.surface.withValues(
                alpha: context.isDark ? 0.72 : 0.78,
              ),
              borderRadius: r,
              border: Border.all(
                color: context.border.withValues(alpha: 0.9),
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }

  Widget _buildDocumentDock(MatterDoc doc) {
    final rawPdf = _lib.pdfBytesFor(doc);
    final hasPdf = rawPdf != null && rawPdf.isNotEmpty;
    return _frostedPanel(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _dockBtn(
              Icons.pan_tool_alt_outlined,
              'Scroll / Pan pages',
              _docTool == 'hand',
              () => setState(() {
                _docTool = 'hand';
                _pendingSelection = null;
              }),
            ),
            if (_isDesktopMousePlatform)
              _dockBtn(
                Icons.near_me_outlined,
                'Select text with mouse (Desktop)',
                _docTool == 'select',
                () => setState(() => _docTool = 'select'),
              ),
            _dockBtn(
              Icons.gesture_rounded,
              'Circle / Lasso to select & extract (iPad / Android / Web)',
              _docTool == 'lasso',
              () => setState(() {
                _docTool = 'lasso';
                _pendingSelection = null;
              }),
            ),
            _dockBtn(
              Icons.crop_rounded,
              'Clip excerpt box onto workspace',
              _docTool == 'clip',
              () => setState(() {
                _docTool = 'clip';
                _pendingSelection = null;
              }),
            ),
            _dockBtn(
              Icons.draw_outlined,
              'Draw pen ink on page',
              _docTool == 'draw',
              () => setState(() {
                _docTool = 'draw';
                _pdfInkHighlighter = false;
                _pendingSelection = null;
              }),
            ),
            _dockBtn(
              Icons.highlight_rounded,
              'Freehand highlighter on page',
              _docTool == 'highlight',
              () => setState(() {
                _docTool = 'highlight';
                _pdfInkHighlighter = true;
                _pendingSelection = null;
              }),
            ),
            _dockBtn(
              Icons.cleaning_services_outlined,
              'Erase page ink',
              _docTool == 'erase',
              () => setState(() {
                _docTool = 'erase';
                _pendingSelection = null;
              }),
            ),
            if (_docTool == 'erase')
              _dockBtn(
                Icons.auto_fix_high_outlined,
                _partialEraser
                    ? 'Eraser: Partial stroke (tap to switch to whole stroke)'
                    : 'Eraser: Whole stroke (tap to switch to partial)',
                _partialEraser,
                () => setState(() => _partialEraser = !_partialEraser),
              ),
            const SizedBox(height: 6),
            Divider(height: 1, color: context.border),
            const SizedBox(height: 6),
            _dockBtn(
              Icons.edit_outlined,
              'Stylus auto-ink on workspace canvas (${_stylusAutoDraw ? "ON" : "OFF"})',
              _stylusAutoDraw,
              () => setState(() => _stylusAutoDraw = !_stylusAutoDraw),
            ),
            if (_isDesktopMousePlatform && hasPdf)
              _dockBtn(
                Icons.title_rounded,
                'Toggle Desktop Selectable Text / PDF view',
                _docTextLayerMode,
                () => setState(() => _docTextLayerMode = !_docTextLayerMode),
              ),
            _dockBtn(
              Icons.zoom_in_rounded,
              'Zoom in',
              false,
              () {
                final next = (_docZoom + 0.1).clamp(0.6, 1.8).toDouble();
                setState(() => _docZoom = next);
                unawaited(_lib.updateSettings((s) => s.pdfZoom = next));
              },
            ),
            _dockBtn(
              Icons.zoom_out_rounded,
              'Zoom out',
              false,
              () {
                final next = (_docZoom - 0.1).clamp(0.6, 1.8).toDouble();
                setState(() => _docZoom = next);
                unawaited(_lib.updateSettings((s) => s.pdfZoom = next));
              },
            ),
            _dockBtn(
              Icons.dark_mode_outlined,
              'PDF night mode',
              _lib.settings.pdfNight,
              () => _lib.updateSettings((s) => s.pdfNight = !s.pdfNight),
            ),
            _dockBtn(
              Icons.view_column_outlined,
              'Compare side-by-side (up to $_maxReaderPanes panes)',
              _compareDocs.isNotEmpty,
              () {
                if (_compareDocs.isNotEmpty &&
                    _compareDocs.length >= math.max(0, _maxReaderPanes - 1)) {
                  setState(() => _compareDocs.clear());
                } else {
                  final next = widget.matter.docs
                      .where(
                        (d) =>
                            d.id != doc.id &&
                            !_compareDocs.any((c) => c.id == d.id),
                      )
                      .firstOrNull;
                  _openCompareDoc(next ?? doc);
                }
              },
            ),
            _dockBtn(
              Icons.auto_awesome_rounded,
              'Document intelligence',
              _showDocIntel,
              () => setState(() => _showDocIntel = !_showDocIntel),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dockBtn(IconData icon, String tip, bool active, VoidCallback onTap) {
    return Tooltip(
      message: tip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 32,
          height: 32,
          margin: const EdgeInsets.symmetric(vertical: 2),
          decoration: BoxDecoration(
            color: active
                ? AppTheme.brand.withValues(alpha: 0.15)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            icon,
            size: 15,
            color: active ? AppTheme.brand : context.textSoft,
          ),
        ),
      ),
    );
  }

  Widget _buildSelectionToolbar(_TextSel sel) {
    final doc = widget.matter.docs.where((d) => d.id == sel.docId).firstOrNull;
    final cite = _lib.formatCitation(doc, sel.page);

    return _frostedPanel(
      radius: 14,
      padding: EdgeInsets.zero,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppTheme.brand.withValues(alpha: 0.35)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '"${sel.text}"',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontStyle: FontStyle.italic,
                      color: context.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => _pendingSelection = null),
                  icon: const Icon(Icons.close_rounded, size: 14),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                // 8 Highlight swatches
                for (final c in AppTheme.highlightPresets)
                  GestureDetector(
                    onTap: () => setState(() => _selectionColor = c.toARGB32()),
                    child: Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        color: c,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _selectionColor == c.toARGB32()
                              ? Colors.black
                              : Colors.black26,
                          width: _selectionColor == c.toARGB32() ? 2 : 1,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(width: 4),
                // 20 Issue Tag picker
                DropdownButton<String>(
                  value: _selectionTag,
                  isDense: true,
                  underline: const SizedBox.shrink(),
                  items: [
                    for (final t in AppTheme.issueTags)
                      DropdownMenuItem(
                        value: t.id,
                        child: Text(
                          t.label,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _selectionTag = v);
                  },
                ),
                Draggable<_TextSel>(
                  data: sel,
                  feedback: Material(
                    color: Colors.transparent,
                    child: Opacity(
                      opacity: 0.88,
                      child: Container(
                        width: 240,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: context.surface,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: AppTheme.brand,
                            width: 1.5,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x28000000),
                              blurRadius: 14,
                              offset: Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Text(
                          sel.text.isEmpty ? 'Drop excerpt card' : sel.text,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: context.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                  childWhenDragging: const SizedBox.shrink(),
                  child: FilledButton.icon(
                    onPressed: () => _createCardFromSelection(sel),
                    icon: const Icon(Icons.drag_indicator_rounded, size: 13),
                    label: const Text(
                      'Create / Drag card',
                      style: TextStyle(fontSize: 12),
                    ),
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => _highlightSelection(sel),
                  icon: const Icon(Icons.highlight_rounded, size: 13),
                  label: const Text(
                    'Highlight',
                    style: TextStyle(fontSize: 12),
                  ),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => _linkSelectionAcrossDocs(sel),
                  icon: const Icon(Icons.link_rounded, size: 13),
                  label: Text(
                    _docLinkStart == null ? 'Link to...' : 'Complete link',
                    style: const TextStyle(fontSize: 12),
                  ),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    Clipboard.setData(
                      ClipboardData(text: '"${sel.text}" ($cite)'),
                    );
                    showAppToast(context, 'Copied with citation.');
                  },
                  icon: const Icon(Icons.copy_rounded, size: 13),
                  label: const Text(
                    'Copy w/ cite',
                    style: TextStyle(fontSize: 12),
                  ),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Right Workspace Pane (Tabs + Dot-grid Canvas / TimelineView + WorkspaceDock)
  // -------------------------------------------------------------------------

  Widget _buildWorkspacePane() {
    return Container(
      color: context.isDark ? const Color(0xFF0C1423) : const Color(0xFFF6F8FC),
      child: Column(
        children: [
          _buildWorkspaceTabsBar(),
          Expanded(
            child: _workspaceView == 'timeline'
                ? _buildTimelineView()
                : _buildCanvasViewport(),
          ),
        ],
      ),
    );
  }

  Widget _buildWorkspaceTabsBar() {
    final tabs = widget.matter.workspaces;
    final activeId = widget.matter.activeWorkspaceId;

    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: context.surface,
        border: Border(bottom: BorderSide(color: context.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final t in tabs)
                  GestureDetector(
                    onTap: () {
                      widget.matter.activeWorkspaceId = t.id;
                      _lib.saveMatter(widget.matter);
                    },
                    child: Container(
                      margin: const EdgeInsets.only(
                        right: 4,
                        top: 4,
                        bottom: 4,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: t.id == activeId
                            ? AppTheme.brandSoft
                            : context.surface2,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: t.id == activeId
                              ? AppTheme.brand
                              : context.border,
                        ),
                      ),
                      child: Row(
                        children: [
                          Text(
                            t.name,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: t.id == activeId
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: t.id == activeId
                                  ? AppTheme.brand
                                  : context.textPrimary,
                            ),
                          ),
                          if (tabs.length > 1) ...[
                            const SizedBox(width: 4),
                            InkWell(
                              onTap: () {
                                tabs.removeWhere((x) => x.id == t.id);
                                if (widget.matter.activeWorkspaceId == t.id) {
                                  widget.matter.activeWorkspaceId =
                                      tabs.first.id;
                                }
                                _lib.saveMatter(widget.matter);
                              },
                              child: Icon(
                                Icons.close_rounded,
                                size: 11,
                                color: context.textMuted,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                IconButton(
                  tooltip: 'New workspace tab',
                  onPressed: () async {
                    final name = await promptText(
                      context,
                      title: 'New workspace tab',
                      label: 'Tab name',
                      initial: 'Sheet ${tabs.length + 1}',
                    );
                    if (name == null || name.trim().isEmpty) return;
                    final tab = WorkspaceTab(
                      id: newId('ws_'),
                      name: name.trim(),
                    );
                    tabs.add(tab);
                    widget.matter.activeWorkspaceId = tab.id;
                    _lib.saveMatter(widget.matter);
                  },
                  icon: const Icon(Icons.add_rounded, size: 14),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),
          if (_linkingFromId != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AppTheme.brand,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                children: [
                  const Text(
                    'Click target card to connect',
                    style: TextStyle(color: Colors.white, fontSize: 11),
                  ),
                  const SizedBox(width: 6),
                  InkWell(
                    onTap: () => setState(() => _linkingFromId = null),
                    child: const Icon(
                      Icons.close_rounded,
                      size: 12,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTimelineView() {
    final nodes = IntelService.instance.buildMatterTimeline(widget.matter);
    if (nodes.isEmpty) {
      return Center(
        child: EmptyState(
          icon: Icons.timeline_rounded,
          title: 'No dated events found',
          message: 'Import documents with dates or create cards with dates (e.g., March 4, 2023) to populate the timeline.',
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(24),
      itemCount: nodes.length,
      itemBuilder: (ctx, i) {
        final n = nodes[i];
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 110,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      n.dateLabel,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.brand,
                      ),
                    ),
                    Text(
                      n.kind == 'card' ? 'Workpad' : 'Document',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: context.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Column(
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: n.kind == 'card'
                          ? AppTheme.violet
                          : AppTheme.brand,
                      shape: BoxShape.circle,
                    ),
                  ),
                  if (i < nodes.length - 1)
                    Container(width: 2, height: 64, color: context.border),
                ],
              ),
              const SizedBox(width: 14),
              Expanded(
                child: InkWell(
                  onTap: n.docId != null && n.page != null
                      ? () => _jumpToDocPage(n.docId!, n.page!)
                      : null,
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: context.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: context.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                n.title,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: context.textPrimary,
                                ),
                              ),
                            ),
                            if (n.page != null) Pill('p. ${n.page}'),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          n.text,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.45,
                            color: context.textSoft,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // -------------------------------------------------------------------------
  // Workspace canvas pointer handling (raw pointer events for low-latency ink)
  // -------------------------------------------------------------------------

  bool _wsEraseAt(String ws, Offset pt, {double radius = 18}) {
    final changed = eraseWorkspaceInkAt(
      strokes: widget.matter.strokes,
      workspaceId: ws,
      worldPt: pt,
      radius: radius,
      partialInk: _partialEraser,
    );
    if (changed) _wsInkRepaint.value++;
    return changed;
  }

  Offset _wsWorldPoint(Offset local) => _wsCamera.screenToWorld(local);

  // -------------------------------------------------------------------------
  // Two-finger pan / pinch-zoom on the workspace canvas
  // -------------------------------------------------------------------------

  ({Offset focal, double span})? _wsTouchMetrics() {
    if (_wsTouchPointers.length < 2) return null;
    final pts = _wsTouchPointers.values.take(2).toList();
    final focal = Offset(
      (pts[0].dx + pts[1].dx) * 0.5,
      (pts[0].dy + pts[1].dy) * 0.5,
    );
    final span = math.max(1.0, (pts[0] - pts[1]).distance);
    return (focal: focal, span: span);
  }

  void _beginWsTransform() {
    final m = _wsTouchMetrics();
    if (m == null) return;
    _wsTransforming = true;
    _wsLastFocal = m.focal;
    _wsLastSpan = m.span;
    _wsInkCtrl.clearAll();
    if (_wsEraseDirty) {
      _wsEraseDirty = false;
      _lib.saveMatter(widget.matter, notify: false);
    }
    _wsActivePointer = null;
    _wsActivePointerKind = null;
  }

  void _updateWsTransform() {
    final m = _wsTouchMetrics();
    if (m == null) return;
    final focal = m.focal;
    final span = m.span;
    final ratio = span / _wsLastSpan;
    final panDelta = focal - _wsLastFocal;
    final oldZoom = _wsZoom;
    final newZoom = (oldZoom * ratio).clamp(0.3, 2.6).toDouble();
    final oldFocal = focal - panDelta;
    final worldUnderOldFocal = (oldFocal - _wsPan) / oldZoom;
    final nextPan = focal - worldUnderOldFocal * newZoom;
    if (newZoom != oldZoom || nextPan != _wsPan) {
      setState(() {
        _wsZoom = newZoom;
        _wsPan = nextPan;
      });
    }
    _wsLastFocal = focal;
    _wsLastSpan = span;
  }

  void _wsPointerHover(PointerHoverEvent e, String ws) {
    if (_wsTransforming) return;
    Offset? hover;
    var radius = 9.0;
    if (_wsTool == 'erase') {
      hover = _wsWorldPoint(e.localPosition);
      radius = 18.0 / _wsZoom;
    } else if (_wsTool == 'draw' ||
        (_isStylus(e.kind) && _stylusAutoDraw)) {
      hover = _wsWorldPoint(e.localPosition);
      radius = math.max(2.4, _wsInkWidth * 0.85);
    }
    _wsInkCtrl.setHover(hover, radius: radius);
  }

  void _wsPointerDown(PointerDownEvent e, String ws) {
    final isStylus = _isStylus(e.kind);
    if (_isTouch(e.kind)) {
      _wsTouchPointers[e.pointer] = e.localPosition;
      final stylusDrawing =
          _wsActivePointer != null &&
          _isStylus(_wsActivePointerKind ?? PointerDeviceKind.touch);
      if (_wsTouchPointers.length >= 2 && !stylusDrawing) {
        _beginWsTransform();
        return;
      }
    }
    if (!isStylus) {
      if (_wsActivePointer != null) return;
      final isDrawTool = _wsTool == 'draw' || _wsTool == 'erase';
      if (isDrawTool && nowMs() - _wsLastStylusUpMs < 600) return;
    } else if (_wsActivePointer != null &&
        _wsActivePointerKind != null &&
        !_isStylus(_wsActivePointerKind!)) {
      // Apple Pencil always preempts an accidental palm/touch pointer.
      _wsInkCtrl.clearAll();
      _wsEraseDirty = false;
      _wsActivePointer = null;
      _wsActivePointerKind = null;
    } else if (_wsActivePointer != null) {
      return;
    }

    final pt = _wsWorldPoint(e.localPosition);
    if (e.kind == PointerDeviceKind.invertedStylus) {
      _wsActivePointer = e.pointer;
      _wsActivePointerKind = e.kind;
      _wsEraseDirty = false;
      _recordUndo();
      if (_wsEraseAt(ws, pt, radius: 20)) _wsEraseDirty = true;
      return;
    }
    if (e.kind == PointerDeviceKind.stylus &&
        _stylusAutoDraw &&
        _wsTool == 'move') {
      _wsActivePointer = e.pointer;
      _wsActivePointerKind = e.kind;
      _wsInkCtrl.beginStroke(
        pt,
        color: _wsInkColor,
        width: _wsHighlighter ? _wsInkWidth * 3.2 : _wsInkWidth,
        highlighter: _wsHighlighter,
        pressure: normalizedPointerPressure(e),
      );
      return;
    }
    if (_wsTool == 'draw') {
      _wsActivePointer = e.pointer;
      _wsActivePointerKind = e.kind;
      _wsInkCtrl.beginStroke(
        pt,
        color: _wsInkColor,
        width: _wsHighlighter ? _wsInkWidth * 3.2 : _wsInkWidth,
        highlighter: _wsHighlighter,
        pressure: normalizedPointerPressure(e),
      );
      return;
    }
    if (_wsTool == 'erase') {
      _wsActivePointer = e.pointer;
      _wsActivePointerKind = e.kind;
      _wsEraseDirty = false;
      _wsInkCtrl.setHover(pt, radius: 18.0 / _wsZoom);
      _recordUndo();
      if (_wsEraseAt(ws, pt)) _wsEraseDirty = true;
    }
  }

  void _wsPointerMove(PointerMoveEvent e, String ws) {
    if (_isTouch(e.kind) && _wsTouchPointers.containsKey(e.pointer)) {
      _wsTouchPointers[e.pointer] = e.localPosition;
      if (_wsTransforming) {
        _updateWsTransform();
        return;
      }
    }
    if (_wsActivePointer != e.pointer) return;
    final pt = _wsWorldPoint(e.localPosition);
    if (e.kind == PointerDeviceKind.invertedStylus) {
      _wsInkCtrl.setHover(pt, radius: 20.0 / _wsZoom);
      if (_wsEraseAt(ws, pt, radius: 20)) _wsEraseDirty = true;
      return;
    }
    if (_wsInkCtrl.isDrawing) {
      _wsInkCtrl.addPoint(
        pt,
        minDistance: 1.2,
        pressure: normalizedPointerPressure(e),
      );
      return;
    }
    if (_wsTool == 'erase') {
      _wsInkCtrl.setHover(pt, radius: 18.0 / _wsZoom);
      if (_wsEraseAt(ws, pt)) _wsEraseDirty = true;
    }
  }

  void _wsPointerUp(PointerUpEvent e, String ws) {
    if (_isTouch(e.kind)) {
      _wsTouchPointers.remove(e.pointer);
      if (_wsTransforming) {
        if (_wsTouchPointers.length < 2) _wsTransforming = false;
        return;
      }
    }
    if (_wsActivePointer != e.pointer) return;
    if (_isStylus(e.kind)) _wsLastStylusUpMs = nowMs();
    _wsActivePointer = null;
    _wsActivePointerKind = null;
    if (e.kind == PointerDeviceKind.invertedStylus) {
      if (_wsEraseDirty) {
        _wsInkRepaint.value++;
        _lib.saveMatter(widget.matter, notify: false);
        _wsEraseDirty = false;
      }
      return;
    }
    if (_wsInkCtrl.isDrawing) {
      final data = _wsInkCtrl.takeStrokeDetailed();
      final pts = data.points;
      if (pts.isNotEmpty) {
        // Phase 2.2: detect straight pen stroke connecting two cards and turn
        // it into a persistent anchored link instead of dead ink.
        if (!_wsInkCtrl.highlighter && pts.length >= 2) {
          final cardBoxes = <LinkCardBox>[
            for (final ex in widget.matter.excerpts)
              if (ex.workspaceId == ws)
                LinkCardBox(id: ex.id, rect: Rect.fromLTWH(ex.x, ex.y, ex.w, ex.h)),
            for (final n in widget.matter.notes)
              if (n.workspaceId == ws && !n.isFrame)
                LinkCardBox(id: n.id, rect: Rect.fromLTWH(n.x, n.y, n.width, n.height)),
          ];
          final detected = detectInkLink(points: pts, cards: cardBoxes);
          if (detected != null) {
            _recordUndo();
            widget.matter.links.add(
              CanvasLink(
                id: newId('l_'),
                fromId: detected.fromId,
                toId: detected.toId,
                workspaceId: ws,
                fromAnchor: detected.fromAnchor,
                toAnchor: detected.toAnchor,
              ),
            );
            _lib.saveMatter(widget.matter);
            if (mounted) {
              showAppToast(context, 'Connected cards with ink link.');
            }
            return;
          }
        }
        var finalPts = pts;
        if (_shapeSnapEnabled && !_wsInkCtrl.highlighter && pts.length >= 6) {
          final snapped = recognizeShape(pts);
          if (snapped != null) {
            finalPts = snapped.points;
          }
        }
        _recordUndo();
        widget.matter.strokes.add(
          CanvasStroke(
            points: finalPts,
            pressures: identical(finalPts, pts) ? data.pressures : null,
            color: _wsInkCtrl.color.toARGB32(),
            width: _wsInkCtrl.width,
            highlighter: _wsInkCtrl.highlighter,
            workspaceId: ws,
          ),
        );
        _wsInkRepaint.value++;
        _lib.saveMatter(widget.matter, notify: false);
      }
      return;
    }
    if (_wsEraseDirty) {
      _wsInkRepaint.value++;
      _lib.saveMatter(widget.matter, notify: false);
      _wsEraseDirty = false;
    }
  }

  void _wsPointerCancel(PointerCancelEvent e, String ws) {
    if (_isTouch(e.kind)) {
      _wsTouchPointers.remove(e.pointer);
      if (_wsTransforming) {
        if (_wsTouchPointers.length < 2) _wsTransforming = false;
        return;
      }
    }
    if (_wsActivePointer != e.pointer) return;
    if (_isStylus(e.kind)) _wsLastStylusUpMs = nowMs();
    _wsActivePointer = null;
    _wsActivePointerKind = null;
    _wsInkCtrl.cancelStroke();
    if (_wsEraseDirty) {
      _lib.saveMatter(widget.matter, notify: false);
      _wsEraseDirty = false;
    }
  }

  Widget _buildCanvasViewport() {
    final ws = widget.matter.activeWorkspaceId;
    bool matchesTag(String t, List<String> tags) =>
        _activeTagFilter == null ||
        t == _activeTagFilter ||
        tags.contains(_activeTagFilter);

    final frames = widget.matter.notes
        .where((n) => n.workspaceId == ws && n.isFrame)
        .toList();
    final notes = widget.matter.notes
        .where(
          (n) => n.workspaceId == ws && !n.isFrame && matchesTag(n.tag, n.tags),
        )
        .toList();
    final excerpts = widget.matter.excerpts
        .where((e) => e.workspaceId == ws && matchesTag(e.tag, e.tags))
        .toList();
    final links = widget.matter.links
        .where((l) => l.workspaceId == ws)
        .toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        _wsViewportSize = constraints.biggest;
        // Cull off-screen cards so large matters stay at 60/120fps.
        final view = Rect.fromLTRB(
          (-_wsPan.dx - 160) / _wsZoom,
          (-_wsPan.dy - 160) / _wsZoom,
          (constraints.maxWidth - _wsPan.dx + 160) / _wsZoom,
          (constraints.maxHeight - _wsPan.dy + 160) / _wsZoom,
        );
        bool visible(Rect r) => r.overlaps(view);
        final visibleFrames = frames.where((f) {
          return visible(Rect.fromLTWH(f.x, f.y, f.width, f.height)) ||
              f.id == _selectedCardId;
        }).toList();
        // Collapse stacked excerpts into a single representative card and
        // cull off-screen cards so large matters stay at 60/120fps.
        final visibleExcerpts = <Excerpt>[];
        final seenCollapsedStacks = <String>{};
        for (final e in excerpts) {
          if (e.stackId != null) {
            final members = _stackMembers(e.stackId!);
            if (members.length >= 2 && members.first.stackCollapsed) {
              if (!seenCollapsedStacks.add(e.stackId!)) continue;
              final rep = members.first;
              if (visible(Rect.fromLTWH(rep.x, rep.y, rep.w, rep.h)) ||
                  rep.id == _selectedCardId ||
                  rep.id == _focusedExcerptId ||
                  rep.id == _linkingFromId ||
                  rep.id == _stackDropTargetId) {
                visibleExcerpts.add(rep);
              }
              continue;
            }
          }
          if (visible(Rect.fromLTWH(e.x, e.y, e.w, e.h)) ||
              e.id == _selectedCardId ||
              e.id == _focusedExcerptId ||
              e.id == _linkingFromId ||
              e.id == _stackDropTargetId) {
            visibleExcerpts.add(e);
          }
        }
        final excerptOrder = <String, int>{
          for (var i = 0; i < visibleExcerpts.length; i++)
            visibleExcerpts[i].id: i,
        };
        int excerptZ(Excerpt e) {
          if (e.id == _selectedCardId ||
              e.id == _focusedExcerptId ||
              e.id == _linkingFromId) {
            return 2;
          }
          if (e.id == _stackDropTargetId) return 1;
          return 0;
        }
        visibleExcerpts.sort((a, b) {
          final byZ = excerptZ(a).compareTo(excerptZ(b));
          if (byZ != 0) return byZ;
          if (a.stackId != null && a.stackId == b.stackId) {
            final byOrder = b.stackOrder.compareTo(a.stackOrder);
            if (byOrder != 0) return byOrder;
          }
          return (excerptOrder[a.id] ?? 0).compareTo(excerptOrder[b.id] ?? 0);
        });
        final visibleNotes = notes.where((n) {
          return visible(Rect.fromLTWH(n.x, n.y, n.width, n.height)) ||
              n.id == _selectedCardId ||
              n.id == _linkingFromId;
        }).toList();
        return DragTarget<_TextSel>(
          onAcceptWithDetails: (details) {
            final box = context.findRenderObject() as RenderBox?;
            final local = box != null
                ? box.globalToLocal(details.offset)
                : details.offset;
            final world = _wsCamera.screenToWorld(local);
            _createCardFromSelection(details.data, dropWorldPosition: world);
          },
          builder: (context, candidates, _) => Stack(
          children: [
            // Infinite dot-grid + Stylus auto-draw + pan/draw surface
            MouseRegion(
              onExit: (_) => _wsInkCtrl.setHover(null),
              child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) => _wsPointerDown(e, ws),
              onPointerMove: (e) => _wsPointerMove(e, ws),
              onPointerUp: (e) => _wsPointerUp(e, ws),
              onPointerCancel: (e) => _wsPointerCancel(e, ws),
              onPointerHover: (e) => _wsPointerHover(e, ws),
              onPointerSignal: (event) {
                if (event is! PointerScrollEvent) return;
                // Let an inner scrollable (note editor, card list) win the
                // gesture; otherwise the wheel pans / zooms the workpad.
                GestureBinding.instance.pointerSignalResolver.register(event, (
                  raw,
                ) {
                  if (raw is! PointerScrollEvent) return;
                  final zoomModifier =
                      HardwareKeyboard.instance.isControlPressed ||
                      HardwareKeyboard.instance.isMetaPressed;
                  if (zoomModifier) {
                    final factor = raw.scrollDelta.dy < 0 ? 1.08 : 0.92;
                    final next = (_wsZoom * factor).clamp(0.3, 2.6);
                    if (next == _wsZoom) return;
                    final focal = raw.localPosition;
                    setState(() {
                      // Zoom around the pointer so the spot under the cursor
                      // stays put.
                      _wsPan = focal - (focal - _wsPan) * (next / _wsZoom);
                      _wsZoom = next;
                    });
                    return;
                  }
                  final shift = HardwareKeyboard.instance.isShiftPressed;
                  final dx = shift ? raw.scrollDelta.dy : raw.scrollDelta.dx;
                  final dy = shift ? 0.0 : raw.scrollDelta.dy;
                  setState(() => _wsPan -= Offset(dx, dy));
                });
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _wsTool == 'move'
                    ? () => setState(() {
                        _selectedCardId = null;
                        _linkingFromId = null;
                      })
                    : null,
                onPanStart: _wsTool == 'move'
                    ? (d) {
                        if (_wsTransforming ||
                            _wsTouchPointers.length >= 2 ||
                            _wsActivePointer != null ||
                            _wsInkCtrl.isActive) {
                          return;
                        }
                      }
                    : null,
                onPanUpdate: _wsTool == 'move'
                    ? (d) {
                        if (_wsTransforming ||
                            _wsTouchPointers.length >= 2 ||
                            _wsActivePointer != null ||
                            _wsInkCtrl.isActive) {
                          return;
                        }
                        setState(() => _wsPan += d.delta);
                      }
                    : null,
                onPanEnd: _wsTool == 'move' ? (_) {} : null,
                child: ClipRect(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _lib.settings.showWorkspaceGrid
                          ? _DotGridPainter(
                              pan: _wsPan,
                              zoom: _wsZoom,
                              dotColor: context.isDark
                                  ? const Color(0xFF23324D)
                                  : const Color(0xFFCBD5E1),
                            )
                          : null,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          // Section frames (background layer)
                          for (final f in visibleFrames) _buildSectionFrame(f),

                          // Card-to-card connections
                          if (links.isNotEmpty)
                            Positioned.fill(
                              child: IgnorePointer(
                                child: CustomPaint(
                                  painter: _ConnectionPainter(
                                    links: links,
                                    excerpts: excerpts,
                                    notes: notes,
                                    lineColor: AppTheme.brand,
                                    pan: _wsPan,
                                    zoom: _wsZoom,
                                    highlightId:
                                        _focusedExcerptId ??
                                        _selectedCardId ??
                                        _linkingFromId,
                                  ),
                                ),
                              ),
                            ),

                          // Excerpt cards
                          for (final e in visibleExcerpts) _buildExcerptCard(e),

                          // Sticky / Video cards
                          for (final n in visibleNotes) _buildNoteCard(n),

                          // Committed freehand workspace ink strokes (always mounted so first stroke shows with zero setState)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: RepaintBoundary(
                                child: CustomPaint(
                                  painter: _CanvasStrokePainter(
                                    allStrokes: widget.matter.strokes,
                                    workspaceId: ws,
                                    pan: _wsPan,
                                    zoom: _wsZoom,
                                    cache: _wsInkCache,
                                    darkBackground: context.isDark,
                                    repaint: _wsInkRepaint,
                                  ),
                                ),
                              ),
                            ),
                          ),

                          // Live workspace ink (repaints via controller, no setState per move)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: RepaintBoundary(
                                child: CustomPaint(
                                  painter: LiveInkPainter(
                                    controller: _wsInkCtrl,
                                    worldSpace: true,
                                    pan: _wsPan,
                                    zoom: _wsZoom,
                                    multiplyHighlighter: !context.isDark,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            ),

            // Right-edge floating WorkspaceDock
            Positioned(
              right: 12,
              top: 18,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: math.max(180, _wsViewportSize.height - 36),
                ),
                child: SingleChildScrollView(child: _buildWorkspaceDock()),
              ),
            ),

            // Link mode hint banner
            if (_linkingFromId != null)
              Positioned(
                top: 14,
                left: 14,
                right: 76,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: _frostedPanel(
                    radius: 999,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.link_rounded,
                          size: 14,
                          color: AppTheme.brand,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Select a card to link',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: context.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        InkWell(
                          onTap: () => setState(() => _linkingFromId = null),
                          borderRadius: BorderRadius.circular(999),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            child: Text(
                              'Cancel',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.brand,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
          ),
        );
      },
    );
  }

  void _clearTransientState() {
    if (_pendingSelection == null &&
        _linkingFromId == null &&
        _selectedCardId == null &&
        _stackDropTargetId == null &&
        _docLinkStart == null) {
      return;
    }
    setState(() {
      _pendingSelection = null;
      _linkingFromId = null;
      _selectedCardId = null;
      _stackDropTargetId = null;
      _docLinkStart = null;
    });
  }

  // ---------------------------------------------------------------------------
  // Excerpt stacks (LiquidText-style grouped cards)
  // ---------------------------------------------------------------------------

  List<Excerpt> _stackMembers(String stackId) {
    final members = widget.matter.excerpts
        .where((e) => e.stackId == stackId)
        .toList();
    members.sort((a, b) {
      final byOrder = a.stackOrder.compareTo(b.stackOrder);
      if (byOrder != 0) return byOrder;
      final byTime = a.createdAt.compareTo(b.createdAt);
      if (byTime != 0) return byTime;
      return a.id.compareTo(b.id);
    });
    return members;
  }

  Excerpt _stackRepresentative(Excerpt e) {
    final id = e.stackId;
    if (id == null) return e;
    final members = _stackMembers(id);
    if (members.length < 2) return e;
    return members.first;
  }

  void _stackExcerpts(Excerpt dragged, Excerpt target) {
    final targetRep = _stackRepresentative(target);
    final draggedRep = _stackRepresentative(dragged);
    if (targetRep.id == draggedRep.id) return;
    if (targetRep.stackId != null &&
        targetRep.stackId == draggedRep.stackId) {
      return;
    }
    final targetStack = targetRep.stackId != null
        ? _stackMembers(targetRep.stackId!)
        : <Excerpt>[targetRep];
    final draggedStack = draggedRep.stackId != null
        ? _stackMembers(draggedRep.stackId!)
        : <Excerpt>[draggedRep];
    final merged = <Excerpt>[
      ...targetStack,
      ...draggedStack.where(
        (m) => !targetStack.any((t) => t.id == m.id),
      ),
    ];
    _recordUndo();
    final stackId = targetRep.stackId ?? newId('st_');
    final baseX = targetRep.x;
    final baseY = targetRep.y;
    for (var i = 0; i < merged.length; i++) {
      final m = merged[i];
      m.stackId = stackId;
      m.stackOrder = i;
      m.stackCollapsed = true;
      m.x = baseX + i * 22.0;
      m.y = baseY + i * 22.0;
    }
    _lib.saveMatter(widget.matter);
    showAppToast(
      context,
      'Stacked ${merged.length} cards. Tap the stack badge to expand.',
    );
  }

  void _toggleStackCollapsed(Excerpt e) {
    final stackId = e.stackId;
    if (stackId == null) return;
    final members = _stackMembers(stackId);
    if (members.length < 2) return;
    final next = !members.first.stackCollapsed;
    _recordUndo();
    for (final m in members) {
      m.stackCollapsed = next;
    }
    _lib.saveMatter(widget.matter);
    showAppToast(context, next ? 'Stack collapsed.' : 'Stack expanded.');
  }

  void _ungroupStack(Excerpt e) {
    final stackId = e.stackId;
    if (stackId == null) return;
    final members = _stackMembers(stackId);
    if (members.length < 2) return;
    _recordUndo();
    final wasCollapsed = members.first.stackCollapsed;
    final baseX = members.first.x;
    final baseY = members.first.y;
    for (var i = 0; i < members.length; i++) {
      final m = members[i];
      if (wasCollapsed) {
        m.x = baseX + i * 28.0;
        m.y = baseY + i * 28.0;
      }
      m.stackId = null;
      m.stackOrder = 0;
      m.stackCollapsed = false;
    }
    _lib.saveMatter(widget.matter);
    showAppToast(context, 'Ungrouped stack.');
  }

  void _fitWorkspaceToContent() {
    final ws = widget.matter.activeWorkspaceId;
    final rects = <Rect>[];
    for (final f in widget.matter.notes.where(
      (n) => n.workspaceId == ws && n.isFrame,
    )) {
      rects.add(Rect.fromLTWH(f.x, f.y, f.width, f.height));
    }
    for (final n in widget.matter.notes.where(
      (n) => n.workspaceId == ws && !n.isFrame,
    )) {
      rects.add(Rect.fromLTWH(n.x, n.y, n.width, n.height));
    }
    for (final e in widget.matter.excerpts.where((e) => e.workspaceId == ws)) {
      rects.add(Rect.fromLTWH(e.x, e.y, e.w, e.h));
    }
    for (final s in widget.matter.strokes.where(
      (s) => s.docId == null && s.workspaceId == ws,
    )) {
      for (final p in s.points) {
        rects.add(Rect.fromCircle(center: p, radius: 2));
      }
    }
    if (rects.isEmpty ||
        _wsViewportSize.width <= 0 ||
        _wsViewportSize.height <= 0) {
      setState(() {
        _wsPan = Offset.zero;
        _wsZoom = 1.0;
      });
      return;
    }
    var bounds = rects.first;
    for (final r in rects.skip(1)) {
      bounds = bounds.expandToInclude(r);
    }
    bounds = bounds.inflate(48);
    final zoom = math
        .min(
          _wsViewportSize.width / bounds.width,
          _wsViewportSize.height / bounds.height,
        )
        .clamp(0.3, 1.4)
        .toDouble();
    setState(() {
      _wsZoom = zoom;
      _wsPan = Offset(
        _wsViewportSize.width / 2 - bounds.center.dx * zoom,
        _wsViewportSize.height / 2 - bounds.center.dy * zoom,
      );
    });
  }

  Widget _buildSectionFrame(StickyNote frame) {
    return Positioned(
      left: frame.x * _wsZoom + _wsPan.dx,
      top: frame.y * _wsZoom + _wsPan.dy,
      child: IgnorePointer(
        ignoring: _wsTool != 'move',
        child: GestureDetector(
        onPanUpdate: (d) {
          if (_wsInkCtrl.isActive || _wsActivePointer != null) return;
          setState(() {
            frame.x += d.delta.dx / _wsZoom;
            frame.y += d.delta.dy / _wsZoom;
          });
        },
        onPanEnd: (_) => _lib.saveMatter(widget.matter),
        child: Transform.scale(
          scale: _wsZoom,
          alignment: Alignment.topLeft,
          child: Container(
            width: frame.width,
            height: frame.height,
          decoration: BoxDecoration(
            color: colorFromInt(frame.color).withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: colorFromInt(frame.color).withValues(alpha: 0.45),
              width: 1.5,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: colorFromInt(frame.color).withValues(alpha: 0.25),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(12),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        frame.text.isEmpty ? 'Section frame' : frame.text,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: context.textPrimary,
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: () async {
                        final title = await promptText(
                          context,
                          title: 'Rename section',
                          initial: frame.text,
                        );
                        if (title != null) {
                          frame.text = title;
                          _lib.saveMatter(widget.matter);
                        }
                      },
                      child: const Icon(Icons.edit_outlined, size: 12),
                    ),
                    const SizedBox(width: 8),
                    InkWell(
                      onTap: () {
                        _recordUndo();
                        _lib.deleteSticky(widget.matter, frame);
                      },
                      child: const Icon(Icons.close_rounded, size: 13),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Align(
                alignment: Alignment.bottomRight,
                child: GestureDetector(
                  onPanUpdate: (d) {
                    if (_wsInkCtrl.isActive || _wsActivePointer != null) {
                      return;
                    }
                    setState(() {
                      frame.width = (frame.width + d.delta.dx / _wsZoom).clamp(
                        240,
                        1200,
                      );
                      frame.height = (frame.height + d.delta.dy / _wsZoom)
                          .clamp(180, 900);
                    });
                  },
                  onPanEnd: (_) => _lib.saveMatter(widget.matter),
                  child: const Padding(
                    padding: EdgeInsets.all(6),
                    child: Icon(Icons.open_in_full_rounded, size: 13),
                  ),
                ),
              ),
            ],
          ),
        ),
        ),
        ),
      ),
    );
  }

  Widget _buildExcerptCard(Excerpt e) {
    final spec = AppTheme.tagSpec(e.tag);
    final selected = _selectedCardId == e.id;
    final img = _lib.imageFor(e);
    final doc = widget.matter.docs.where((d) => d.id == e.docId).firstOrNull;
    final cite = _lib.formatCitation(doc, e.page, fallbackDocName: e.docName);
    final bgColor = e.cardColor != null
        ? colorFromInt(e.cardColor!)
        : (context.isDark ? const Color(0xFF151F33) : Colors.white);
    final stackMembers = e.stackId != null
        ? _stackMembers(e.stackId!)
        : const <Excerpt>[];
    final inStack = stackMembers.length > 1;
    final stackCollapsed = inStack && stackMembers.first.stackCollapsed;
    final moveTargets = inStack ? stackMembers : <Excerpt>[e];
    final stackRep = _stackRepresentative(e);
    final isDropTarget = _stackDropTargetId != null &&
        _stackDropTargetId == stackRep.id;
    final linkingTarget = _linkingFromId != null && _linkingFromId != e.id;

    Widget wrapCardInk(Widget card) {
      final hasCardInk = widget.matter.strokes.any(
        (s) => s.targetKind == 'card' && s.targetId == e.id,
      );
      if (!hasCardInk) return card;
      return Stack(
        children: [
          card,
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _CardInkPainter(
                  allStrokes: widget.matter.strokes,
                  cardId: e.id,
                  cache: _wsInkCache,
                  repaint: _wsInkRepaint,
                ),
              ),
            ),
          ),
        ],
      );
    }

    Widget wrapStackShell(Widget card) {
      final inked = wrapCardInk(card);
      if (!stackCollapsed) return inked;
      Widget edge(double offset, double opacity) {
        return Positioned(
          left: offset,
          top: offset,
          right: -offset,
          bottom: -offset,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: bgColor.withValues(alpha: opacity),
                borderRadius: BorderRadius.circular(3),
                border: Border.all(
                  color: spec.color.withValues(alpha: 0.32),
                ),
              ),
            ),
          ),
        );
      }

      return Stack(
        clipBehavior: Clip.none,
        children: [
          edge(10, context.isDark ? 0.45 : 0.72),
          edge(5, context.isDark ? 0.62 : 0.88),
          inked,
        ],
      );
    }

    return Positioned(
      left: e.x * _wsZoom + _wsPan.dx,
      top: e.y * _wsZoom + _wsPan.dy,
      child: IgnorePointer(
        ignoring: _wsTool != 'move',
        child: GestureDetector(
        onTap: () {
          if (_linkingFromId != null) {
            if (_linkingFromId != e.id) {
              _recordUndo();
              _lib.addLink(widget.matter, _linkingFromId!, e.id);
              showAppToast(context, 'Cards connected.');
            }
            setState(() => _linkingFromId = null);
          } else {
            _jumpToDocPage(e.docId, e.page, focusCardId: e.id);
          }
        },
        onPanStart: (_) {
          if (_selectedCardId != e.id) {
            setState(() => _selectedCardId = e.id);
          }
        },
        onPanUpdate: (d) {
          if (_wsInkCtrl.isActive || _wsActivePointer != null) return;
          final dx = d.delta.dx / _wsZoom;
          final dy = d.delta.dy / _wsZoom;
          String? dropId;
          setState(() {
            for (final m in moveTargets) {
              m.x += dx;
              m.y += dy;
            }
            final center = Offset(e.x + e.w / 2, e.y + e.h / 2);
            for (final o in widget.matter.excerpts) {
              if (o.workspaceId != e.workspaceId) continue;
              if (o.id == e.id) continue;
              if (e.stackId != null && o.stackId == e.stackId) continue;
              final oRep = _stackRepresentative(o);
              if (e.stackId != null && oRep.stackId == e.stackId) continue;
              final oCollapsed = o.stackId != null &&
                  oRep.id != o.id &&
                  _stackMembers(o.stackId!).first.stackCollapsed;
              final anchor = oCollapsed ? oRep : o;
              final rect = Rect.fromLTWH(
                anchor.x,
                anchor.y,
                anchor.w,
                anchor.h,
              );
              if (rect.contains(center)) {
                dropId = oRep.id;
                break;
              }
            }
            if (dropId != _stackDropTargetId) {
              _stackDropTargetId = dropId;
            }
          });
        },
        onPanCancel: () {
          if (_stackDropTargetId != null) {
            setState(() => _stackDropTargetId = null);
          }
        },
        onPanEnd: (_) {
          final dropId = _stackDropTargetId;
          if (dropId != null) {
            setState(() => _stackDropTargetId = null);
            final target = widget.matter.excerpts
                .where((x) => x.id == dropId)
                .firstOrNull;
            if (target != null) {
              _stackExcerpts(e, target);
              return;
            }
          } else if (_stackDropTargetId != null) {
            setState(() => _stackDropTargetId = null);
          }
          if (_lib.settings.snapToGrid) {
            for (final m in moveTargets) {
              m.x = (m.x / 28).round() * 28.0;
              m.y = (m.y / 28).round() * 28.0;
            }
          }
          _lib.saveMatter(widget.matter);
        },
        child: Transform.scale(
          scale: _wsZoom,
          alignment: Alignment.topLeft,
          child: wrapStackShell(
            Container(
            width: e.w,
            constraints: BoxConstraints(minHeight: e.collapsed ? 0 : e.h),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(3),
            border: Border.all(
              color: isDropTarget || selected
                  ? AppTheme.brand
                  : linkingTarget
                  ? AppTheme.brand.withValues(alpha: 0.55)
                  : spec.color.withValues(alpha: 0.45),
              width: isDropTarget || selected ? 2 : 1,
            ),
            boxShadow: [
              const BoxShadow(
                color: Color(0x18000000),
                blurRadius: 12,
                offset: Offset(0, 5),
              ),
              if (isDropTarget)
                BoxShadow(
                  color: AppTheme.brand.withValues(alpha: 0.35),
                  blurRadius: 16,
                  spreadRadius: 2,
                ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Accent top bar
              Container(height: 3.5, color: spec.color),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 9, 8, 6),
                child: Row(
                  children: [
                    // Source jump link
                    Expanded(
                      child: InkWell(
                        onTap: () => _jumpToDocPage(
                          e.docId,
                          e.page,
                          focusCardId: e.id,
                        ),
                        child: Text(
                          cite,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.brand,
                          ),
                        ),
                      ),
                    ),
                    if (inStack)
                      Tooltip(
                        message: stackCollapsed
                            ? 'Expand stack (${stackMembers.length} cards)'
                            : 'Collapse stack (${stackMembers.length} cards)',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () => _toggleStackCollapsed(e),
                          child: Container(
                            margin: const EdgeInsets.only(right: 4),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.brand.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  stackCollapsed
                                      ? Icons.layers_rounded
                                      : Icons.layers_outlined,
                                  size: 11,
                                  color: AppTheme.brand,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  '${stackMembers.length}',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.brand,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (doc != null &&
                        (doc.pageTextLines[e.page]?.isNotEmpty ?? false) &&
                        e.rectNorm != null) ...[
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints(minWidth: 22, minHeight: 24),
                        tooltip: 'Grow excerpt upward by 1 line',
                        onPressed: () =>
                            _resizeExcerptEdge(e, ExcerptEdge.top, 1),
                        icon: const Icon(Icons.vertical_align_top_rounded,
                            size: 13),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints(minWidth: 22, minHeight: 24),
                        tooltip: 'Shrink excerpt from bottom by 1 line',
                        onPressed: () =>
                            _resizeExcerptEdge(e, ExcerptEdge.bottom, -1),
                        icon: const Icon(Icons.remove_rounded, size: 13),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints(minWidth: 22, minHeight: 24),
                        tooltip: 'Grow excerpt downward by 1 line',
                        onPressed: () =>
                            _resizeExcerptEdge(e, ExcerptEdge.bottom, 1),
                        icon: const Icon(Icons.vertical_align_bottom_rounded,
                            size: 13),
                      ),
                    ],
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints:
                          const BoxConstraints(minWidth: 24, minHeight: 24),
                      tooltip: e.collapsed
                          ? 'Expand excerpt'
                          : 'Collapse excerpt',
                      onPressed: () {
                        _recordUndo();
                        setState(() => e.collapsed = !e.collapsed);
                        _lib.saveMatter(widget.matter);
                      },
                      icon: Icon(
                        e.collapsed
                            ? Icons.expand_more_rounded
                            : Icons.expand_less_rounded,
                        size: 15,
                      ),
                    ),
                    // Issue tag dropdown chip
                    PopupMenuButton<String>(
                      tooltip: 'Issue tag',
                      onSelected: (v) {
                        _recordUndo();
                        e.tag = v;
                        e.color = AppTheme.tagSpec(v).color.toARGB32();
                        _lib.saveMatter(widget.matter);
                      },
                      itemBuilder: (_) => [
                        for (final t in AppTheme.issueTags)
                          PopupMenuItem(
                            value: t.id,
                            child: Row(
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: t.color,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  t.label,
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                      ],
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: spec.color.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          spec.label,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: spec.color,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (!e.collapsed && img != null && img.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: (e.shape == 'polygon' &&
                          e.polygon != null &&
                          e.polygon!.length >= 3)
                      ? ClipPath(
                          clipper: _PolygonClipper(e.polygon!),
                          child: Image.memory(
                            img,
                            fit: BoxFit.contain,
                            height: 110,
                          ),
                        )
                      : ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: Image.memory(
                            img,
                            fit: BoxFit.contain,
                            height: 110,
                          ),
                        ),
                ),
              if (e.extractedText.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                  child: Container(
                    padding: const EdgeInsets.only(left: 8),
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(color: spec.color, width: 2.5),
                      ),
                    ),
                    child: Text(
                      e.extractedText,
                      maxLines: e.collapsed ? 2 : 5,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Source Serif 4',
                        fontSize: 13.5,
                        height: 1.48,
                        color: context.textPrimary,
                      ),
                    ),
                  ),
                ),
              if (!e.collapsed && e.note.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
                  child: Text(
                    e.note,
                    style: TextStyle(fontSize: 13, color: context.textSoft),
                  ),
                ),
              // Card action footer
              if (!e.collapsed)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: context.border)),
                ),
                child: Row(
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Edit note',
                      onPressed: () async {
                        final text = await promptText(
                          context,
                          title: 'Analysis note',
                          label: 'Note',
                          initial: e.note,
                          maxLines: 4,
                        );
                        if (text != null) {
                          _recordUndo();
                          e.note = text;
                          _lib.saveMatter(widget.matter);
                        }
                      },
                      icon: const Icon(Icons.edit_outlined, size: 12.5),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Link to another card',
                      onPressed: () => setState(() => _linkingFromId = e.id),
                      icon: Icon(
                        Icons.link_rounded,
                        size: 12.5,
                        color: _linkingFromId == e.id ? AppTheme.brand : null,
                      ),
                    ),
                    if (inStack)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Ungroup stack',
                        onPressed: () => _ungroupStack(e),
                        icon: const Icon(Icons.layers_clear_rounded, size: 12.5),
                      ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Copy with citation',
                      onPressed: () {
                        Clipboard.setData(
                          ClipboardData(text: '"${e.displayText}" ($cite)'),
                        );
                        showAppToast(context, 'Copied card with citation.');
                      },
                      icon: const Icon(Icons.copy_rounded, size: 12.5),
                    ),
                    const Spacer(),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Point out in PDF',
                      onPressed: () =>
                          _jumpToDocPage(e.docId, e.page, focusCardId: e.id),
                      icon: Icon(
                        Icons.my_location_rounded,
                        size: 12.5,
                        color: _focusedExcerptId == e.id
                            ? AppTheme.brand
                            : null,
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Delete card',
                      onPressed: () {
                        _recordUndo();
                        if (_focusedExcerptId == e.id) {
                          _pointOutTimer?.cancel();
                          _focusedExcerptId = null;
                          _showPointOutFlash = false;
                        }
                        if (_selectedCardId == e.id) _selectedCardId = null;
                        if (_stackDropTargetId == e.id) {
                          _stackDropTargetId = null;
                        }
                        _lib.deleteExcerpt(widget.matter, e);
                      },
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        size: 12.5,
                      ),
                    ),
                    MouseRegion(
                      cursor: SystemMouseCursors.resizeDownRight,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onPanUpdate: (d) {
                          setState(() {
                            e.w = (e.w + d.delta.dx / _wsZoom)
                                .clamp(200.0, 680.0);
                            e.h = (e.h + d.delta.dy / _wsZoom)
                                .clamp(110.0, 900.0);
                          });
                        },
                        onPanEnd: (_) => _lib.saveMatter(widget.matter),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(
                            Icons.south_east_rounded,
                            size: 13,
                            color: context.textMuted,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          ),
        ),
      ),
    ),
    ),
    );
  }

  Widget _buildNoteCard(StickyNote n) {
    final selected = _selectedCardId == n.id;
    final cardBg = context.isDark
        ? colorFromInt(n.color).withValues(alpha: 0.18)
        : colorFromInt(n.color);

    return Positioned(
      left: n.x * _wsZoom + _wsPan.dx,
      top: n.y * _wsZoom + _wsPan.dy,
      child: IgnorePointer(
        ignoring: _wsTool != 'move',
        child: GestureDetector(
        onTap: () {
          if (_linkingFromId != null) {
            if (_linkingFromId != n.id) {
              _recordUndo();
              _lib.addLink(widget.matter, _linkingFromId!, n.id);
              showAppToast(context, 'Cards connected.');
            }
            setState(() => _linkingFromId = null);
          } else {
            setState(() => _selectedCardId = n.id);
          }
        },
        onPanStart: (_) {
          if (_selectedCardId != n.id) {
            setState(() => _selectedCardId = n.id);
          }
        },
        onPanUpdate: (d) {
          if (_wsInkCtrl.isActive || _wsActivePointer != null) return;
          setState(() {
            n.x += d.delta.dx / _wsZoom;
            n.y += d.delta.dy / _wsZoom;
          });
        },
        onPanEnd: (_) {
          if (_lib.settings.snapToGrid) {
            n.x = (n.x / 28).round() * 28.0;
            n.y = (n.y / 28).round() * 28.0;
          }
          _lib.saveMatter(widget.matter);
        },
        child: Transform.scale(
          scale: _wsZoom,
          alignment: Alignment.topLeft,
          child: Container(
            width: n.width,
            constraints: BoxConstraints(minHeight: n.height),
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 8),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? AppTheme.brand : Colors.black12,
              width: selected ? 2 : 1,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x16000000),
                blurRadius: 10,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    n.videoUrl != null
                        ? Icons.videocam_outlined
                        : Icons.sticky_note_2_outlined,
                    size: 13,
                    color: context.textSoft,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    n.videoUrl != null ? 'Video evidence' : 'Note',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: context.textSoft,
                    ),
                  ),
                  const Spacer(),
                  for (final preset in AppTheme.cardColorPresets.take(4))
                    GestureDetector(
                      onTap: () {
                        n.color = preset.toARGB32();
                        _lib.saveMatter(widget.matter);
                      },
                      child: Container(
                        width: 11,
                        height: 11,
                        margin: const EdgeInsets.only(left: 3),
                        decoration: BoxDecoration(
                          color: preset,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.black26),
                        ),
                      ),
                    ),
                ],
              ),
              if (n.videoUrl != null) ...[
                const SizedBox(height: 6),
                SelectableText(
                  n.videoUrl!,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppTheme.brand,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ],
              const SizedBox(height: 6),
              TextFormField(
                key: ValueKey('note_input_${n.id}'),
                initialValue: n.text,
                maxLines: null,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.45,
                  color: context.textPrimary,
                ),
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  isDense: true,
                  hintText: 'Write note or legal analysis...',
                  contentPadding: EdgeInsets.zero,
                ),
                onChanged: (v) {
                  n.text = v;
                  _lib.saveMatter(widget.matter, notify: false);
                },
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  InkWell(
                    onTap: () => setState(() => _linkingFromId = n.id),
                    child: Icon(
                      Icons.link_rounded,
                      size: 12.5,
                      color: _linkingFromId == n.id
                          ? AppTheme.brand
                          : context.textMuted,
                    ),
                  ),
                  const Spacer(),
                  InkWell(
                    onTap: () {
                      _recordUndo();
                      _lib.deleteSticky(widget.matter, n);
                    },
                    child: Icon(
                      Icons.delete_outline_rounded,
                      size: 12.5,
                      color: context.textMuted,
                    ),
                  ),
                  const SizedBox(width: 6),
                  MouseRegion(
                    cursor: SystemMouseCursors.resizeDownRight,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanUpdate: (d) {
                        setState(() {
                          n.width = (n.width + d.delta.dx / _wsZoom)
                              .clamp(180.0, 640.0);
                          n.height = (n.height + d.delta.dy / _wsZoom)
                              .clamp(100.0, 800.0);
                        });
                      },
                      onPanEnd: (_) => _lib.saveMatter(widget.matter),
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: Icon(
                          Icons.south_east_rounded,
                          size: 12.5,
                          color: context.textMuted,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
    ),
    );
  }

  Widget _buildWorkspaceDock() {
    return _frostedPanel(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _dockBtn(
            Icons.open_with_rounded,
            'Pan / Move cards',
            _wsTool == 'move',
            () => setState(() => _wsTool = 'move'),
          ),
          _dockBtn(
            Icons.draw_outlined,
            'Draw on workspace',
            _wsTool == 'draw' && !_wsHighlighter,
            () => setState(() {
              _wsTool = 'draw';
              _wsHighlighter = false;
            }),
          ),
          _dockBtn(
            Icons.highlight_rounded,
            'Highlighter ink',
            _wsTool == 'draw' && _wsHighlighter,
            () => setState(() {
              _wsTool = 'draw';
              _wsHighlighter = true;
            }),
          ),
          _dockBtn(
            Icons.cleaning_services_outlined,
            'Erase workspace ink',
            _wsTool == 'erase',
            () => setState(() => _wsTool = 'erase'),
          ),
          if (_wsTool == 'erase')
            _dockBtn(
              Icons.auto_fix_high_outlined,
              _partialEraser
                  ? 'Eraser: Partial stroke (tap to switch to whole stroke)'
                  : 'Eraser: Whole stroke (tap to switch to partial)',
              _partialEraser,
              () => setState(() => _partialEraser = !_partialEraser),
            ),
          // Ink color dots for workspace pen / highlighter
          if (_wsTool == 'draw') ...[
            const SizedBox(height: 4),
            for (final c in const [
              Color(0xFF152238),
              Color(0xFF2563EB),
              Color(0xFFDC2626),
              Color(0xFF16A34A),
              Color(0xFFF59E0B),
            ])
              GestureDetector(
                onTap: () => setState(() => _wsInkColor = c),
                child: Container(
                  width: 14,
                  height: 14,
                  margin: const EdgeInsets.symmetric(vertical: 2),
                  decoration: BoxDecoration(
                    color: c,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: _wsInkColor.toARGB32() == c.toARGB32()
                          ? AppTheme.brand
                          : Colors.black26,
                      width: _wsInkColor.toARGB32() == c.toARGB32() ? 2 : 1,
                    ),
                  ),
                ),
              ),
          ],
          const SizedBox(height: 6),
          Divider(height: 1, color: context.border),
          const SizedBox(height: 6),
          _dockBtn(
            Icons.sticky_note_2_outlined,
            'Add note card',
            false,
            () => _createNote(),
          ),
          _dockBtn(
            Icons.select_all_rounded,
            'Add section frame',
            false,
            () => _createNote(isFrame: true, text: 'Section'),
          ),
          _dockBtn(
            Icons.videocam_outlined,
            'Add video evidence card',
            false,
            _addVideoCardDialog,
          ),
          _dockBtn(
            Icons.grid_on_rounded,
            'Toggle dot grid',
            _lib.settings.showWorkspaceGrid,
            () => _lib.updateSettings(
              (s) => s.showWorkspaceGrid = !s.showWorkspaceGrid,
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Auto-arrange cards',
            onSelected: (mode) {
              _recordUndo();
              _lib.autoArrangeWorkspace(widget.matter, mode);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'page', child: Text('Arrange by page')),
              PopupMenuItem(value: 'tag', child: Text('Arrange by issue tag')),
              PopupMenuItem(
                value: 'document',
                child: Text('Arrange by document'),
              ),
            ],
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Icon(
                Icons.view_agenda_outlined,
                size: 15,
                color: context.textSoft,
              ),
            ),
          ),
          _dockBtn(
            Icons.fit_screen_outlined,
            'Fit all cards to view (Ctrl+0)',
            false,
            _fitWorkspaceToContent,
          ),
          _dockBtn(
            Icons.zoom_in_rounded,
            'Zoom canvas in',
            false,
            () => setState(() => _wsZoom = (_wsZoom + 0.12).clamp(0.3, 2.6)),
          ),
          _dockBtn(
            Icons.zoom_out_rounded,
            'Zoom canvas out',
            false,
            () => setState(() => _wsZoom = (_wsZoom - 0.12).clamp(0.3, 2.6)),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// CustomPainters for Dot Grid, Connections, Page Highlights, and Ink
// ---------------------------------------------------------------------------

class _DotGridPainter extends CustomPainter {
  final Offset pan;
  final double zoom;
  final Color dotColor;

  _DotGridPainter({
    required this.pan,
    required this.zoom,
    required this.dotColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final step = (28 * zoom).clamp(10.0, 90.0);
    final ox = pan.dx % step;
    final oy = pan.dy % step;
    final paint = Paint()..color = dotColor;
    for (var x = ox; x < size.width; x += step) {
      for (var y = oy; y < size.height; y += step) {
        canvas.drawCircle(Offset(x, y), 1.15, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DotGridPainter old) =>
      old.pan != pan || old.zoom != zoom || old.dotColor != dotColor;
}

class _TextSelectionPainter extends CustomPainter {
  final List<List<double>>? lineRects;
  final List<double>? rectNorm;

  _TextSelectionPainter({this.lineRects, this.rectNorm});

  Rect _toRect(List<double> r, Size size) => Rect.fromLTWH(
        r[0] * size.width,
        r[1] * size.height,
        r[2] * size.width,
        r[3] * size.height,
      );

  @override
  void paint(Canvas canvas, Size size) {
    final rects = <Rect>[];
    if (lineRects != null && lineRects!.isNotEmpty) {
      for (final r in lineRects!) {
        if (r.length >= 4) rects.add(_toRect(r, size));
      }
    } else if (rectNorm != null && rectNorm!.length >= 4) {
      rects.add(_toRect(rectNorm!, size));
    }
    if (rects.isEmpty) return;
    final fill = Paint()
      ..color = AppTheme.brand.withValues(alpha: 0.17)
      ..style = PaintingStyle.fill;
    final stroke = Paint()
      ..color = AppTheme.brand.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    for (final r in rects) {
      final rr = RRect.fromRectAndRadius(r, const Radius.circular(3));
      canvas.drawRRect(rr, fill);
      canvas.drawRRect(rr, stroke);
    }
  }

  @override
  bool shouldRepaint(covariant _TextSelectionPainter old) =>
      old.lineRects != lineRects || old.rectNorm != rectNorm;
}

class _PolygonClipper extends CustomClipper<Path> {
  final List<Offset> normalizedPoints;

  _PolygonClipper(this.normalizedPoints);

  @override
  Path getClip(Size size) {
    final path = Path();
    if (normalizedPoints.length < 3) {
      return path..addRect(Offset.zero & size);
    }
    var minX = double.infinity;
    var maxX = double.negativeInfinity;
    var minY = double.infinity;
    var maxY = double.negativeInfinity;
    for (final p in normalizedPoints) {
      if (p.dx < minX) minX = p.dx;
      if (p.dx > maxX) maxX = p.dx;
      if (p.dy < minY) minY = p.dy;
      if (p.dy > maxY) maxY = p.dy;
    }
    final w = math.max(1e-4, maxX - minX);
    final h = math.max(1e-4, maxY - minY);
    for (var i = 0; i < normalizedPoints.length; i++) {
      final p = normalizedPoints[i];
      final x = ((p.dx - minX) / w) * size.width;
      final y = ((p.dy - minY) / h) * size.height;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    return path..close();
  }

  @override
  bool shouldReclip(covariant _PolygonClipper oldClipper) =>
      oldClipper.normalizedPoints != normalizedPoints;
}

class _CardInkPainter extends CustomPainter {
  final List<CanvasStroke> allStrokes;
  final String cardId;
  final InkPathCache cache;

  _CardInkPainter({
    required this.allStrokes,
    required this.cardId,
    required this.cache,
    super.repaint,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width;
    final sy = size.height;
    final key = '${sx.round()}x${sy.round()}';
    for (final s in allStrokes) {
      if (s.targetKind != 'card' || s.targetId != cardId || s.points.isEmpty) {
        continue;
      }
      final hl = s.highlighter;
      final color = hl ? s.ink.withValues(alpha: 0.34) : s.ink;
      if (s.points.length == 1) {
        canvas.drawCircle(
          Offset(s.points[0].dx * sx, s.points[0].dy * sy),
          s.width * 0.5,
          Paint()
            ..color = color
            ..style = PaintingStyle.fill,
        );
        continue;
      }
      final path = cache.fetch(
        'card_${s.id}_$key',
        () => buildSmoothInkPath(s.points, scaleX: sx, scaleY: sy),
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..strokeWidth = s.width
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CardInkPainter old) =>
      old.cardId != cardId ||
      old.cache != cache ||
      !sameInkStrokes(old.allStrokes, allStrokes);
}

class _RectOverlayPainter extends CustomPainter {
  final Rect rectNorm;
  final Color color;
  final bool stroke;

  _RectOverlayPainter(this.rectNorm, this.color, {required this.stroke});

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(
      rectNorm.left * size.width,
      rectNorm.top * size.height,
      rectNorm.width * size.width,
      rectNorm.height * size.height,
    );
    final paint = Paint()
      ..color = color
      ..style = stroke ? PaintingStyle.stroke : PaintingStyle.fill
      ..strokeWidth = 2;
    canvas.drawRect(r, paint);
  }

  @override
  bool shouldRepaint(covariant _RectOverlayPainter old) =>
      old.rectNorm != rectNorm || old.color != color || old.stroke != stroke;
}

class _NormStrokePainter extends CustomPainter {
  final List<CanvasStroke> allStrokes;
  final String docId;
  final int page;
  final InkPathCache cache;
  final bool darkBackground;

  _NormStrokePainter({
    required this.allStrokes,
    required this.docId,
    required this.page,
    required this.cache,
    this.darkBackground = false,
    super.repaint,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width;
    final sy = size.height;
    final sizeKey = '${sx.round()}x${sy.round()}';
    for (final s in allStrokes) {
      if (s.docId != docId || s.page != page || s.points.isEmpty) continue;
      final hl = s.highlighter;
      paintInkStroke(
        canvas,
        points: s.points,
        pressures: s.highlighter ? null : s.pressures,
        color: s.ink,
        width: s.width,
        highlighter: hl,
        highlighterAlpha: 0.34,
        scaleX: sx,
        scaleY: sy,
        squareCap: true,
        usePressure: !hl,
        forceTaper: !hl,
        multiplyHighlighter: hl && !darkBackground,
        pathCache: cache,
        pathCacheKey:
            '${s.id}_$sizeKey${s.pressures != null ? '_p${s.pressures!.length}' : ''}',
      );
    }
  }

  @override
  bool shouldRepaint(covariant _NormStrokePainter old) =>
      old.cache != cache ||
      old.darkBackground != darkBackground ||
      old.docId != docId ||
      old.page != page ||
      !sameInkStrokes(old.allStrokes, allStrokes);
}

class _CanvasStrokePainter extends CustomPainter {
  final List<CanvasStroke> allStrokes;
  final String workspaceId;
  final Offset pan;
  final double zoom;
  final InkPathCache cache;
  final bool darkBackground;

  _CanvasStrokePainter({
    required this.allStrokes,
    required this.workspaceId,
    required this.cache,
    this.pan = Offset.zero,
    this.zoom = 1.0,
    this.darkBackground = false,
    super.repaint,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // World-space viewport for off-screen stroke culling.
    final visibleWorld = Rect.fromLTRB(
      -pan.dx / zoom - 24,
      -pan.dy / zoom - 24,
      (size.width - pan.dx) / zoom + 24,
      (size.height - pan.dy) / zoom + 24,
    );
    canvas.save();
    canvas.translate(pan.dx, pan.dy);
    canvas.scale(zoom);
    for (final s in allStrokes) {
      if (s.docId != null || s.workspaceId != workspaceId || s.points.isEmpty) {
        continue;
      }
      if (!s.bounds.overlaps(visibleWorld)) continue;
      final hl = s.highlighter;
      paintInkStroke(
        canvas,
        points: s.points,
        pressures: hl ? null : s.pressures,
        color: s.ink,
        width: s.width,
        highlighter: hl,
        highlighterAlpha: 0.34,
        squareCap: true,
        usePressure: !hl,
        forceTaper: !hl,
        multiplyHighlighter: hl && !darkBackground,
        pathCache: cache,
        pathCacheKey: s.id,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CanvasStrokePainter old) =>
      old.pan != pan ||
      old.zoom != zoom ||
      old.cache != cache ||
      old.darkBackground != darkBackground ||
      old.workspaceId != workspaceId ||
      !sameInkStrokes(old.allStrokes, allStrokes);
}

class _ConnectionPainter extends CustomPainter {
  final List<CanvasLink> links;
  final List<Excerpt> excerpts;
  final List<StickyNote> notes;
  final Color lineColor;
  final Offset pan;
  final double zoom;
  final String? highlightId;

  _ConnectionPainter({
    required this.links,
    required this.excerpts,
    required this.notes,
    required this.lineColor,
    this.pan = Offset.zero,
    this.zoom = 1.0,
    this.highlightId,
  });

  LinkCardBox? _cardBoxFor(String id) {
    final e = excerpts.where((x) => x.id == id).firstOrNull;
    if (e != null) {
      return LinkCardBox(id: e.id, rect: Rect.fromLTWH(e.x, e.y, e.w, e.h));
    }
    final n = notes.where((x) => x.id == id).firstOrNull;
    if (n != null) {
      return LinkCardBox(id: n.id, rect: Rect.fromLTWH(n.x, n.y, n.width, n.height));
    }
    return null;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(pan.dx, pan.dy);
    canvas.scale(zoom);
    for (final link in links) {
      final boxA = _cardBoxFor(link.fromId);
      final boxB = _cardBoxFor(link.toId);
      if (boxA == null || boxB == null) continue;
      final a = boxA.resolveAnchor(link.fromAnchor);
      final b = boxB.resolveAnchor(link.toAnchor);
      final related = highlightId == null ||
          link.fromId == highlightId ||
          link.toId == highlightId;
      final dist = (b - a).distance;
      final baseAlpha = linkFadeOpacity(
        dist,
        selected: highlightId != null && related,
      );
      final alpha = highlightId == null
          ? baseAlpha
          : (related ? 0.96 : 0.16);
      final paint = Paint()
        ..color = lineColor.withValues(alpha: alpha)
        ..strokeWidth = highlightId != null && related ? 2.6 : 2.0
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      final path = buildConnectionCurve(a, b);
      if (link.fromAnchor != null || link.toAnchor != null) {
        drawDashedPath(canvas, path, paint, dash: 7, gap: 4);
      } else {
        canvas.drawPath(path, paint);
      }
      final dotAlpha = highlightId == null ? 0.95 : (related ? 1.0 : 0.25);
      final dotPaint = Paint()..color = lineColor.withValues(alpha: dotAlpha);
      final pinRadius = related ? 4.5 : 3.0;
      canvas.drawCircle(a, pinRadius, dotPaint);
      canvas.drawCircle(b, pinRadius, dotPaint);
      canvas.drawCircle(
        a,
        pinRadius * 0.45,
        Paint()..color = Colors.white.withValues(alpha: dotAlpha),
      );
      canvas.drawCircle(
        b,
        pinRadius * 0.45,
        Paint()..color = Colors.white.withValues(alpha: dotAlpha),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ConnectionPainter old) =>
      links.isNotEmpty ||
      old.links.isNotEmpty ||
      old.highlightId != highlightId ||
      old.pan != pan ||
      old.zoom != zoom ||
      old.lineColor != lineColor;
}
