import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/gestures.dart' show GestureBinding, PointerScrollEvent;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/app_models.dart';
import '../services/auth_service.dart';
import '../services/export_service.dart';
import '../services/file_pick_helper.dart';
import '../services/intel_service.dart';
import '../services/library_service.dart';
import '../services/pdf_service.dart';
import '../services/theme_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/app_modals.dart';
import '../widgets/app_widgets.dart';
import '../widgets/brand_mark.dart';
import '../widgets/workspace/case_intel_drawer.dart';
import '../widgets/workspace/counsel_chat.dart';
import '../widgets/workspace/export_modals.dart';
import '../widgets/workspace/page_editor_modal.dart';

class _TextSel {
  final String docId;
  final int page;
  final String text;
  final List<double>? rectNorm;
  const _TextSel({
    required this.docId,
    required this.page,
    required this.text,
    this.rectNorm,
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
  MatterDoc? _compareDoc;
  int _activePage = 1;
  String _docTool = 'select'; // 'select' | 'hand' | 'lasso' | 'clip' | 'draw' | 'highlight' | 'erase'
  bool _stylusAutoDraw = true;
  bool _docTextLayerMode = false;
  bool _pdfInkHighlighter = false;
  Color _pdfInkColor = const Color(0xFFDC2626);
  final double _pdfInkWidth = 2.6;
  bool _stylusDrawingActive = false;
  bool _wsStylusDrawing = false;
  bool _viewportChecked = false;
  bool _squeeze = false;
  final int _squeezeContext = 1;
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
  Offset? _marqueeStartNorm;
  Offset? _marqueeEndNorm;
  int? _lassoPage;
  List<Offset> _lassoPointsNorm = [];
  int? _pdfDrawingPage;
  List<Offset> _pdfLivePoints = [];
  bool _pdfLiveHighlighter = false;
  Color _pdfLiveColor = const Color(0xFFDC2626);

  // Workspace canvas state
  String _workspaceView = 'canvas'; // 'canvas' | 'timeline'
  String _wsTool = 'move'; // 'move' | 'draw' | 'erase'
  Offset _wsPan = Offset.zero;
  double _wsZoom = 1.0;
  Size _wsViewportSize = Size.zero;
  String? _activeTagFilter;
  String? _selectedCardId;
  String? _focusedExcerptId;
  bool _showPointOutFlash = false;
  Timer? _pointOutTimer;
  String? _linkingFromId;
  int _cachedBadgeCount = 0;
  String? _cachedDocIntelKey;
  DocumentIntelligence? _cachedDocIntel;
  List<Offset> _wsLivePoints = [];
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
    if (widget.matter.docs.isNotEmpty) {
      _activeDoc = widget.matter.docs.first;
      final vis = _activeDoc!.visiblePages;
      _activePage = vis.isNotEmpty ? vis.first : 1;
    }
    _refreshIntelCaches();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _lib.touchMatter(widget.matter);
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
    _lib.removeListener(_onLibChanged);
    _searchCtrl.dispose();
    _topBarScroll.dispose();
    _titleCtrl.dispose();
    _docScrollCtrl.dispose();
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
    _refreshIntelCaches();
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

  ({int start, int end})? _findJoinedRange(String joined, String snippet) {
    final clean = snippet.trim();
    if (clean.isEmpty || joined.isEmpty) return null;
    final lowerJoined = joined.toLowerCase();
    final lowerClean = clean.toLowerCase();
    final direct = lowerJoined.indexOf(lowerClean);
    if (direct >= 0) {
      return (start: direct, end: direct + clean.length);
    }
    final words = clean.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return null;
    final headCount = math.min(4, words.length);
    final headPat = words.take(headCount).map(RegExp.escape).join(r'\s+');
    final headMatch = RegExp(headPat, caseSensitive: false).firstMatch(joined);
    if (headMatch == null) return null;
    var end = headMatch.end;
    if (words.length > headCount) {
      final tailCount = math.min(3, words.length);
      final tailPat = words
          .sublist(words.length - tailCount)
          .map(RegExp.escape)
          .join(r'\s+');
      final tailMatch = RegExp(tailPat, caseSensitive: false)
          .firstMatch(joined.substring(headMatch.start));
      if (tailMatch != null) {
        end = headMatch.start + tailMatch.end;
      } else {
        end = math.min(joined.length, headMatch.start + clean.length + 12);
      }
    }
    return (start: headMatch.start, end: end.clamp(headMatch.start, joined.length));
  }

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
  }

  Future<void> _pickAndImportPdfs() async {
    try {
      final files = await pickDocumentFiles(
        dialogTitle: 'Import PDFs',
        extensions: const ['pdf'],
        allowMultiple: true,
      );
      if (files.isEmpty) return;
      if (mounted) showAppToast(context, 'Importing ${files.length} PDF(s)...');
      MatterDoc? firstImported;
      var importedCount = 0;
      for (final f in files) {
        if (f.bytes.isEmpty) continue;
        final doc = await _lib.addPdfToMatter(widget.matter, f.name, f.bytes);
        if (doc != null) {
          firstImported ??= doc;
          importedCount++;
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

  Offset _canvasCenterForNewCard(double w, double h) {
    final size = _wsViewportSize;
    if (size.width <= 0 || size.height <= 0) return Offset(120, 120);
    final world = (Offset(size.width / 2, size.height / 2) - _wsPan) / _wsZoom;
    return Offset(world.dx - w / 2, world.dy - h / 2);
  }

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

  Future<void> _createCardFromSelection(_TextSel sel) async {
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
    widget.matter.highlights.add(
      PdfHighlight(
        id: newId('hl_'),
        docId: sel.docId,
        page: sel.page,
        text: sel.text,
        rectNorm: sel.rectNorm ?? const [0.08, 0.25, 0.84, 0.05],
        tag: _selectionTag,
        color: _selectionColor,
      ),
    );
    await _lib.saveMatter(widget.matter);
    setState(() => _pendingSelection = null);
    if (mounted) showAppToast(context, 'Highlight saved.');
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

        return Container(
          height: 56,
          padding: EdgeInsets.symmetric(
            horizontal: tight ? 6 : (compact ? 8 : 12),
            vertical: 6,
          ),
          decoration: BoxDecoration(
            color: context.surface,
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
    final q = _searchQuery.trim().toLowerCase();
    final cardHits = <({String label, String sub, VoidCallback onTap})>[];

    for (final e in widget.matter.excerpts) {
      if (e.displayText.toLowerCase().contains(q) ||
          e.docName.toLowerCase().contains(q)) {
        cardHits.add((
          label: e.displayText.isEmpty ? e.docName : e.displayText,
          sub: 'Card · ${e.docName} p. ${e.page}',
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

    for (final d in widget.matter.docs) {
      for (final entry in d.pageTexts.entries) {
        final idx = entry.value.toLowerCase().indexOf(q);
        if (idx >= 0) {
          final start = math.max(0, idx - 24);
          final end = math.min(entry.value.length, idx + 80);
          cardHits.add((
            label:
                '...${entry.value.substring(start, end).replaceAll('\n', ' ')}...',
            sub: 'Text · ${d.name} p. ${entry.key}',
            onTap: () {
              _jumpToDocPage(d.id, entry.key);
              setState(() {
                _searchCtrl.clear();
                _searchQuery = '';
              });
            },
          ));
          if (cardHits.length >= 16) break;
        }
      }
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
          width: narrow ? null : 400,
          constraints: const BoxConstraints(maxHeight: 340),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: context.border),
          ),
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
                      title: Text(
                        h.label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                      subtitle: Text(
                        h.sub,
                        style: TextStyle(fontSize: 11, color: context.accent),
                      ),
                    );
                  },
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
                    _compareDoc = dB;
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
                  setState(() => _compareDoc = d);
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
    final doc = _activeDoc;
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
                    Expanded(child: _buildSingleReader(doc, isCompare: false)),
                    if (_compareDoc != null) ...[
                      Container(
                        width: 2,
                        color: AppTheme.brand.withValues(alpha: 0.4),
                      ),
                      Expanded(
                        child: _buildSingleReader(
                          _compareDoc!,
                          isCompare: true,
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
                child: Material(
                  elevation: 8,
                  borderRadius: BorderRadius.circular(999),
                  color: context.surface,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: context.border),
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

  Widget _buildSingleReader(MatterDoc doc, {required bool isCompare}) {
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
                        onPressed: () => setState(() => _compareDoc = null),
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
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => _compareDoc = null),
                  icon: const Icon(Icons.close_rounded, size: 15),
                ),
              ],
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
            child: Scrollbar(
              controller: isCompare ? null : _docScrollCtrl,
              child: ListView.builder(
              controller: isCompare ? null : _docScrollCtrl,
              physics:
                  ((_docTool == 'select' || _docTool == 'hand') &&
                      !_stylusDrawingActive)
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
    for (final e in widget.matter.excerpts) {
      if (e.docId == doc.id) marked.add(e.page);
    }
    for (final h in widget.matter.highlights) {
      if (h.docId == doc.id) marked.add(h.page);
    }
    for (final b in widget.matter.bookmarks) {
      if (b.docId == doc.id) marked.add(b.page);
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

  String _pickTextForNormRect(MatterDoc doc, int page, Rect rectNorm) {
    final raw = (doc.pageTexts[page] ?? '').trim();
    if (raw.isEmpty) {
      return '${doc.shortName ?? doc.name}, p. $page (circled region)';
    }
    final lines = raw
        .split('\n')
        .map((l) => l.startsWith('## ') ? l.substring(3).trim() : l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.isEmpty) return '${doc.shortName ?? doc.name}, p. $page';
    // Map vertical selection [top..bottom] proportionally across lines inside readable body area (~0.06..0.94)
    final topFrac = ((rectNorm.top - 0.06) / 0.88).clamp(0.0, 0.99);
    final botFrac = ((rectNorm.bottom - 0.06) / 0.88).clamp(topFrac, 1.0);
    final startIdx = (topFrac * lines.length).floor().clamp(
      0,
      lines.length - 1,
    );
    final endIdx = (botFrac * lines.length).ceil().clamp(
      startIdx + 1,
      lines.length,
    );
    return lines.sublist(startIdx, endIdx).join(' ');
  }

  bool _isClosedLoop(List<Offset> pts) {
    if (pts.length < 10) return false;
    var minX = 1.0, maxX = 0.0, minY = 1.0, maxY = 0.0;
    for (final p in pts) {
      if (p.dx < minX) minX = p.dx;
      if (p.dx > maxX) maxX = p.dx;
      if (p.dy < minY) minY = p.dy;
      if (p.dy > maxY) maxY = p.dy;
    }
    final diag = (maxX - minX) + (maxY - minY);
    final endDist = (pts.first - pts.last).distance;
    return diag > 0.14 &&
        (maxX - minX) > 0.06 &&
        (maxY - minY) > 0.025 &&
        endDist < 0.14;
  }

  void _eraseDocInkAt(MatterDoc doc, int page, Offset norm) {
    final before = widget.matter.strokes.length;
    widget.matter.strokes.removeWhere(
      (s) =>
          s.docId == doc.id &&
          s.page == page &&
          s.points.any((pt) => (pt - norm).distance < 0.045),
    );
    if (widget.matter.strokes.length != before) {
      _lib.saveMatter(widget.matter);
      setState(() {});
    }
  }

  Widget _buildPageCard(MatterDoc doc, int page, {required bool isCompare}) {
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
    final pageStrokes = widget.matter.strokes
        .where((s) => s.docId == doc.id && s.page == page)
        .toList();

    final maxPageW = math.max(220.0, MediaQuery.sizeOf(context).width - 68);
    return Container(
      key: key,
      margin: const EdgeInsets.only(bottom: 16),
      child: Center(
        child: SizedBox(
          width: (680 * _lib.settings.pdfZoom)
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

                      return Listener(
                        onPointerDown: (e) {
                          if (e.kind == PointerDeviceKind.invertedStylus) {
                            setState(() => _stylusDrawingActive = true);
                            _recordUndo();
                            _eraseDocInkAt(
                              doc,
                              page,
                              _normForPage(bodyKeyStr, e.localPosition, w),
                            );
                            return;
                          }
                          if (e.kind == PointerDeviceKind.stylus &&
                              _stylusAutoDraw &&
                              (_docTool == 'select' || _docTool == 'hand')) {
                            final norm = _normForPage(
                              bodyKeyStr,
                              e.localPosition,
                              w,
                            );
                            setState(() {
                              _stylusDrawingActive = true;
                              _activePage = page;
                              _pdfDrawingPage = page;
                              _pdfLivePoints = [norm];
                              _pdfLiveHighlighter = _pdfInkHighlighter;
                              _pdfLiveColor = _pdfInkColor;
                            });
                          }
                        },
                        onPointerMove: (e) {
                          if (e.kind == PointerDeviceKind.invertedStylus) {
                            _eraseDocInkAt(
                              doc,
                              page,
                              _normForPage(bodyKeyStr, e.localPosition, w),
                            );
                            return;
                          }
                          if (_stylusDrawingActive &&
                              e.kind == PointerDeviceKind.stylus &&
                              _pdfDrawingPage == page) {
                            setState(
                              () => _pdfLivePoints.add(
                                _normForPage(bodyKeyStr, e.localPosition, w),
                              ),
                            );
                          }
                        },
                        onPointerUp: (e) {
                          if (_stylusDrawingActive &&
                              e.kind == PointerDeviceKind.stylus) {
                            if (_pdfDrawingPage == page &&
                                _pdfLivePoints.length >= 2) {
                              if (_isClosedLoop(_pdfLivePoints)) {
                                // Apple Pencil closed circle -> auto-select enclosed content + offer SelectionToolbar!
                                var minX = 1.0,
                                    maxX = 0.0,
                                    minY = 1.0,
                                    maxY = 0.0;
                                for (final p in _pdfLivePoints) {
                                  if (p.dx < minX) minX = p.dx;
                                  if (p.dx > maxX) maxX = p.dx;
                                  if (p.dy < minY) minY = p.dy;
                                  if (p.dy > maxY) maxY = p.dy;
                                }
                                final r = Rect.fromLTRB(minX, minY, maxX, maxY);
                                setState(() {
                                  _pendingSelection = _TextSel(
                                    docId: doc.id,
                                    page: page,
                                    text: _pickTextForNormRect(doc, page, r),
                                    rectNorm: [
                                      r.left,
                                      r.top,
                                      r.width,
                                      r.height,
                                    ],
                                  );
                                  _pdfDrawingPage = null;
                                  _pdfLivePoints = [];
                                });
                              } else {
                                _recordUndo();
                                widget.matter.strokes.add(
                                  CanvasStroke(
                                    points: [..._pdfLivePoints],
                                    color: _pdfLiveColor.toARGB32(),
                                    width: _pdfLiveHighlighter
                                        ? 12.0
                                        : _pdfInkWidth,
                                    highlighter: _pdfLiveHighlighter,
                                    docId: doc.id,
                                    page: page,
                                  ),
                                );
                                _lib.saveMatter(widget.matter);
                                setState(() {
                                  _pdfDrawingPage = null;
                                  _pdfLivePoints = [];
                                });
                              }
                            }
                            setState(() => _stylusDrawingActive = false);
                          }
                        },
                        onPointerCancel: (_) =>
                            setState(() => _stylusDrawingActive = false),
                        child: GestureDetector(
                          key: bodyKey,
                          behavior: interactiveOverlay
                              ? HitTestBehavior.opaque
                              : HitTestBehavior.translucent,
                          onTap: () => setState(() => _activePage = page),
                          onPanStart: interactiveOverlay
                              ? (d) {
                                  if (_stylusDrawingActive) return;
                                  final norm = _normForPage(
                                    bodyKeyStr,
                                    d.localPosition,
                                    w,
                                  );
                                  setState(() {
                                    _activePage = page;
                                    if (_docTool == 'clip' ||
                                        (_docTool == 'select' &&
                                            hasPdf &&
                                            !_docTextLayerMode)) {
                                      _marqueePage = page;
                                      _marqueeStartNorm = norm;
                                      _marqueeEndNorm = norm;
                                    } else if (_docTool == 'lasso') {
                                      _lassoPage = page;
                                      _lassoPointsNorm = [norm];
                                    } else if (_docTool == 'draw' ||
                                        _docTool == 'highlight') {
                                      _pdfDrawingPage = page;
                                      _pdfLivePoints = [norm];
                                      _pdfLiveHighlighter =
                                          _docTool == 'highlight' ||
                                          _pdfInkHighlighter;
                                      _pdfLiveColor = _docTool == 'highlight'
                                          ? Color(_selectionColor)
                                          : _pdfInkColor;
                                    } else if (_docTool == 'erase') {
                                      _recordUndo();
                                      _eraseDocInkAt(doc, page, norm);
                                    }
                                  });
                                }
                              : null,
                          onPanUpdate: interactiveOverlay
                              ? (d) {
                                  if (_stylusDrawingActive) return;
                                  final norm = _normForPage(
                                    bodyKeyStr,
                                    d.localPosition,
                                    w,
                                  );
                                  setState(() {
                                    if ((_docTool == 'clip' ||
                                            (_docTool == 'select' &&
                                                hasPdf &&
                                                !_docTextLayerMode)) &&
                                        _marqueePage == page) {
                                      _marqueeEndNorm = norm;
                                    } else if (_docTool == 'lasso' &&
                                        _lassoPage == page) {
                                      _lassoPointsNorm.add(norm);
                                    } else if ((_docTool == 'draw' ||
                                            _docTool == 'highlight') &&
                                        _pdfDrawingPage == page) {
                                      _pdfLivePoints.add(norm);
                                    } else if (_docTool == 'erase') {
                                      _eraseDocInkAt(doc, page, norm);
                                    }
                                  });
                                }
                              : null,
                          onPanEnd: interactiveOverlay
                              ? (_) {
                                  if (_stylusDrawingActive) return;
                                  if ((_docTool == 'clip' ||
                                          (_docTool == 'select' &&
                                              hasPdf &&
                                              !_docTextLayerMode)) &&
                                      _marqueePage == page &&
                                      _marqueeStartNorm != null &&
                                      _marqueeEndNorm != null) {
                                    final r = Rect.fromPoints(
                                      _marqueeStartNorm!,
                                      _marqueeEndNorm!,
                                    );
                                    if (r.width > 0.025 && r.height > 0.012) {
                                      setState(() {
                                        _pendingSelection = _TextSel(
                                          docId: doc.id,
                                          page: page,
                                          text: _pickTextForNormRect(
                                            doc,
                                            page,
                                            r,
                                          ),
                                          rectNorm: [
                                            r.left,
                                            r.top,
                                            r.width,
                                            r.height,
                                          ],
                                        );
                                      });
                                    }
                                    setState(() {
                                      _marqueePage = null;
                                      _marqueeStartNorm = null;
                                      _marqueeEndNorm = null;
                                    });
                                  } else if (_docTool == 'lasso' &&
                                      _lassoPage == page &&
                                      _lassoPointsNorm.length >= 4) {
                                    var minX = 1.0,
                                        maxX = 0.0,
                                        minY = 1.0,
                                        maxY = 0.0;
                                    for (final p in _lassoPointsNorm) {
                                      if (p.dx < minX) minX = p.dx;
                                      if (p.dx > maxX) maxX = p.dx;
                                      if (p.dy < minY) minY = p.dy;
                                      if (p.dy > maxY) maxY = p.dy;
                                    }
                                    final r = Rect.fromLTRB(
                                      minX,
                                      minY,
                                      maxX,
                                      maxY,
                                    );
                                    if (r.width > 0.025 || r.height > 0.015) {
                                      final padded = Rect.fromLTRB(
                                        (r.left - 0.005).clamp(0.0, 1.0),
                                        (r.top - 0.005).clamp(0.0, 1.0),
                                        (r.right + 0.005).clamp(0.0, 1.0),
                                        (r.bottom + 0.005).clamp(0.0, 1.0),
                                      );
                                      setState(() {
                                        _pendingSelection = _TextSel(
                                          docId: doc.id,
                                          page: page,
                                          text: _pickTextForNormRect(
                                            doc,
                                            page,
                                            padded,
                                          ),
                                          rectNorm: [
                                            padded.left,
                                            padded.top,
                                            padded.width,
                                            padded.height,
                                          ],
                                        );
                                      });
                                    }
                                    setState(() {
                                      _lassoPage = null;
                                      _lassoPointsNorm = [];
                                    });
                                  } else if ((_docTool == 'draw' ||
                                          _docTool == 'highlight') &&
                                      _pdfDrawingPage == page &&
                                      _pdfLivePoints.length >= 2) {
                                    _recordUndo();
                                    widget.matter.strokes.add(
                                      CanvasStroke(
                                        points: [..._pdfLivePoints],
                                        color: _pdfLiveColor.toARGB32(),
                                        width: _pdfLiveHighlighter
                                            ? 13.0
                                            : _pdfInkWidth,
                                        highlighter: _pdfLiveHighlighter,
                                        docId: doc.id,
                                        page: page,
                                      ),
                                    );
                                    _lib.saveMatter(widget.matter);
                                    setState(() {
                                      _pdfDrawingPage = null;
                                      _pdfLivePoints = [];
                                    });
                                  }
                                }
                              : null,
                          child: Stack(
                            children: [
                              // Underlying PDF raster OR text layer (non-interactive whenever Draw/Lasso/Clip/Erase/Hand is active so SelectableText never steals ink strokes)
                              IgnorePointer(
                                ignoring: interactiveOverlay || _docTool == 'hand',
                                child: RotatedBox(
                                  quarterTurns: (rot ~/ 90) % 4,
                                  child: (hasPdf && !_docTextLayerMode)
                                      ? FutureBuilder<RenderedPage>(
                                          future: _pageRenderCache.putIfAbsent(
                                            '${doc.id}_$page',
                                            () => _pdf.renderPage(
                                              doc.id,
                                              rawPdf,
                                              page,
                                              targetWidth: 1400,
                                            ),
                                          ),
                                          builder: (c, snap) {
                                            if (snap.hasData) {
                                              return Image.memory(
                                                snap.data!.bytes,
                                                fit: BoxFit.fitWidth,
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

                              // Highlight boxes
                              for (final h in pageHighlights)
                                Positioned.fill(
                                  child: FractionallySizedBox(
                                    alignment: Alignment.topLeft,
                                    widthFactor: 1,
                                    heightFactor: 1,
                                    child: IgnorePointer(
                                      child: CustomPaint(
                                        painter: _RectOverlayPainter(
                                          h.rect,
                                          colorFromInt(h.color)
                                              .withValues(alpha: 0.28),
                                          stroke: false,
                                        ),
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

                              // Active clip / drag selection marquee
                              if (_marqueePage == page &&
                                  _marqueeStartNorm != null &&
                                  _marqueeEndNorm != null)
                                Positioned.fill(
                                  child: IgnorePointer(
                                    child: CustomPaint(
                                      painter: _RectOverlayPainter(
                                        Rect.fromPoints(
                                          _marqueeStartNorm!,
                                          _marqueeEndNorm!,
                                        ),
                                        AppTheme.brand,
                                        stroke: true,
                                      ),
                                    ),
                                  ),
                                ),

                              // Active Lasso / Circle loop
                              if (_lassoPage == page &&
                                  _lassoPointsNorm.length >= 2)
                                Positioned.fill(
                                  child: IgnorePointer(
                                    child: CustomPaint(
                                      painter: _LassoPainter(_lassoPointsNorm),
                                    ),
                                  ),
                                ),

                              // Normalized ink strokes on PDF page
                              if (pageStrokes.isNotEmpty ||
                                  (_pdfDrawingPage == page &&
                                      _pdfLivePoints.isNotEmpty))
                                Positioned.fill(
                                  child: IgnorePointer(
                                    child: CustomPaint(
                                      painter: _NormStrokePainter(
                                        strokes: pageStrokes,
                                        livePoints: _pdfDrawingPage == page
                                            ? _pdfLivePoints
                                            : const [],
                                        liveColor: _pdfLiveColor,
                                        liveWidth: _pdfLiveHighlighter
                                            ? 13.0
                                            : _pdfInkWidth,
                                        liveHighlighter: _pdfLiveHighlighter,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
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

  Widget _buildDocumentDock(MatterDoc doc) {
    final rawPdf = _lib.pdfBytesFor(doc);
    final hasPdf = rawPdf != null && rawPdf.isNotEmpty;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      decoration: BoxDecoration(
        color: context.surface.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.border),
        boxShadow: const [
          BoxShadow(
            color: Color(0x16000000),
            blurRadius: 14,
            offset: Offset(0, 6),
          ),
        ],
      ),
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
            const SizedBox(height: 6),
            Divider(height: 1, color: context.border),
            const SizedBox(height: 6),
            _dockBtn(
              Icons.edit_outlined,
              'Apple Pencil / Stylus auto-draw (${_stylusAutoDraw ? "ON" : "OFF"})',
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
              () => _lib.updateSettings(
                (s) => s.pdfZoom = (s.pdfZoom + 0.1).clamp(0.6, 1.8),
              ),
            ),
            _dockBtn(
              Icons.zoom_out_rounded,
              'Zoom out',
              false,
              () => _lib.updateSettings(
                (s) => s.pdfZoom = (s.pdfZoom - 0.1).clamp(0.6, 1.8),
              ),
            ),
            _dockBtn(
              Icons.dark_mode_outlined,
              'PDF night mode',
              _lib.settings.pdfNight,
              () => _lib.updateSettings((s) => s.pdfNight = !s.pdfNight),
            ),
            _dockBtn(
              Icons.view_column_outlined,
              'Compare side-by-side',
              _compareDoc != null,
              () {
                if (_compareDoc != null) {
                  setState(() => _compareDoc = null);
                } else {
                  final other = widget.matter.docs
                      .where((d) => d.id != doc.id)
                      .firstOrNull;
                  setState(() => _compareDoc = other ?? doc);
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

    return Material(
      elevation: 10,
      borderRadius: BorderRadius.circular(14),
      color: context.surface,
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
                FilledButton.icon(
                  onPressed: () => _createCardFromSelection(sel),
                  icon: const Icon(Icons.add_box_outlined, size: 13),
                  label: const Text(
                    'Create card',
                    style: TextStyle(fontSize: 12),
                  ),
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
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
    final strokes = widget.matter.strokes
        .where((s) => s.docId == null && s.workspaceId == ws)
        .toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        _wsViewportSize = constraints.biggest;
        return Stack(
          children: [
            // Infinite dot-grid + Stylus auto-draw + pan/draw surface
            Listener(
              onPointerDown: (e) {
                if (e.kind == PointerDeviceKind.invertedStylus) {
                  final pt = (e.localPosition - _wsPan) / _wsZoom;
                  _wsStylusDrawing = true;
                  _recordUndo();
                  widget.matter.strokes.removeWhere(
                    (s) =>
                        s.docId == null &&
                        s.workspaceId == ws &&
                        s.points.any((p) => (p - pt).distance < 20),
                  );
                  _lib.saveMatter(widget.matter);
                  setState(() {});
                } else if (e.kind == PointerDeviceKind.stylus &&
                    _stylusAutoDraw &&
                    _wsTool == 'move') {
                  setState(() {
                    _wsStylusDrawing = true;
                    _wsLivePoints = [(e.localPosition - _wsPan) / _wsZoom];
                  });
                }
              },
              onPointerMove: (e) {
                if (e.kind == PointerDeviceKind.invertedStylus) {
                  final pt = (e.localPosition - _wsPan) / _wsZoom;
                  widget.matter.strokes.removeWhere(
                    (s) =>
                        s.docId == null &&
                        s.workspaceId == ws &&
                        s.points.any((p) => (p - pt).distance < 20),
                  );
                  setState(() {});
                } else if (_wsStylusDrawing &&
                    e.kind == PointerDeviceKind.stylus) {
                  setState(
                    () =>
                        _wsLivePoints.add((e.localPosition - _wsPan) / _wsZoom),
                  );
                }
              },
              onPointerUp: (e) {
                if (_wsStylusDrawing && e.kind == PointerDeviceKind.stylus) {
                  if (_wsLivePoints.length >= 2) {
                    _recordUndo();
                    widget.matter.strokes.add(
                      CanvasStroke(
                        points: [..._wsLivePoints],
                        color: _wsInkColor.toARGB32(),
                        width: _wsHighlighter ? _wsInkWidth * 3.2 : _wsInkWidth,
                        highlighter: _wsHighlighter,
                        workspaceId: ws,
                      ),
                    );
                    _lib.saveMatter(widget.matter);
                  }
                  setState(() {
                    _wsStylusDrawing = false;
                    _wsLivePoints = [];
                  });
                }
              },
              onPointerCancel: (_) => setState(() {
                _wsStylusDrawing = false;
                _wsLivePoints = [];
              }),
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
                onTap: () => setState(() {
                  _selectedCardId = null;
                  _linkingFromId = null;
                }),
                onPanStart: (d) {
                  if (_wsStylusDrawing) return;
                  if (_wsTool == 'draw') {
                    final pt = (d.localPosition - _wsPan) / _wsZoom;
                    setState(() => _wsLivePoints = [pt]);
                  } else if (_wsTool == 'erase') {
                    final pt = (d.localPosition - _wsPan) / _wsZoom;
                    _recordUndo();
                    widget.matter.strokes.removeWhere(
                      (s) =>
                          s.docId == null &&
                          s.workspaceId == ws &&
                          s.points.any((p) => (p - pt).distance < 18),
                    );
                    _lib.saveMatter(widget.matter);
                  }
                },
                onPanUpdate: (d) {
                  if (_wsStylusDrawing) return;
                  if (_wsTool == 'move') {
                    setState(() => _wsPan += d.delta);
                  } else if (_wsTool == 'draw') {
                    setState(
                      () => _wsLivePoints.add(
                        (d.localPosition - _wsPan) / _wsZoom,
                      ),
                    );
                  }
                },
                onPanEnd: (_) {
                  if (_wsStylusDrawing) return;
                  if (_wsTool == 'draw' && _wsLivePoints.length >= 2) {
                    _recordUndo();
                    widget.matter.strokes.add(
                      CanvasStroke(
                        points: [..._wsLivePoints],
                        color: _wsInkColor.toARGB32(),
                        width: _wsHighlighter ? _wsInkWidth * 3.2 : _wsInkWidth,
                        highlighter: _wsHighlighter,
                        workspaceId: ws,
                      ),
                    );
                    _lib.saveMatter(widget.matter);
                    setState(() => _wsLivePoints = []);
                  }
                },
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
                          for (final f in frames) _buildSectionFrame(f),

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
                                  ),
                                ),
                              ),
                            ),

                          // Excerpt cards
                          for (final e in excerpts) _buildExcerptCard(e),

                          // Sticky / Video cards
                          for (final n in notes) _buildNoteCard(n),

                          // Freehand workspace ink strokes
                          if (strokes.isNotEmpty || _wsLivePoints.isNotEmpty)
                            Positioned.fill(
                              child: IgnorePointer(
                                child: CustomPaint(
                                  painter: _CanvasStrokePainter(
                                    strokes: strokes,
                                    livePoints: _wsLivePoints,
                                    liveColor: _wsInkColor,
                                    liveWidth: _wsHighlighter
                                        ? _wsInkWidth * 3.2
                                        : _wsInkWidth,
                                    liveHighlighter: _wsHighlighter,
                                    pan: _wsPan,
                                    zoom: _wsZoom,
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
          ],
        );
      },
    );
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
      child: GestureDetector(
        onPanUpdate: (d) {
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

    return Positioned(
      left: e.x * _wsZoom + _wsPan.dx,
      top: e.y * _wsZoom + _wsPan.dy,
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
        onPanUpdate: (d) {
          setState(() {
            e.x += d.delta.dx / _wsZoom;
            e.y += d.delta.dy / _wsZoom;
          });
        },
        onPanEnd: (_) {
          if (_lib.settings.snapToGrid) {
            e.x = (e.x / 28).round() * 28.0;
            e.y = (e.y / 28).round() * 28.0;
          }
          _lib.saveMatter(widget.matter);
        },
        child: Transform.scale(
          scale: _wsZoom,
          alignment: Alignment.topLeft,
          child: Container(
            width: e.w,
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(3),
            border: Border.all(
              color: selected
                  ? AppTheme.brand
                  : spec.color.withValues(alpha: 0.45),
              width: selected ? 2 : 1,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x18000000),
                blurRadius: 12,
                offset: Offset(0, 5),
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
              if (img != null && img.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: Image.memory(img, fit: BoxFit.contain, height: 110),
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
                      maxLines: 5,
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
              if (e.note.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
                  child: Text(
                    e.note,
                    style: TextStyle(fontSize: 13, color: context.textSoft),
                  ),
                ),
              // Card action footer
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
                        _lib.deleteExcerpt(widget.matter, e);
                      },
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        size: 12.5,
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
        onPanUpdate: (d) {
          setState(() {
            n.x += d.delta.dx / _wsZoom;
            n.y += d.delta.dy / _wsZoom;
          });
        },
        onPanEnd: (_) => _lib.saveMatter(widget.matter),
        child: Transform.scale(
          scale: _wsZoom,
          alignment: Alignment.topLeft,
          child: Container(
            width: n.width,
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
                ],
              ),
            ],
          ),
        ),
      ),
    ),
    );
  }

  Widget _buildWorkspaceDock() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      decoration: BoxDecoration(
        color: context.surface.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.border),
        boxShadow: const [
          BoxShadow(
            color: Color(0x16000000),
            blurRadius: 14,
            offset: Offset(0, 6),
          ),
        ],
      ),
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
  bool shouldRepaint(covariant _RectOverlayPainter old) => true;
}

class _NormStrokePainter extends CustomPainter {
  final List<CanvasStroke> strokes;
  final List<Offset> livePoints;
  final Color liveColor;
  final double liveWidth;
  final bool liveHighlighter;

  _NormStrokePainter({
    required this.strokes,
    required this.livePoints,
    this.liveColor = const Color(0xFFDC2626),
    this.liveWidth = 2.6,
    this.liveHighlighter = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    void draw(List<Offset> pts, Color c, double w, bool hl) {
      if (pts.length < 2) return;
      final path = Path()
        ..moveTo(pts.first.dx * size.width, pts.first.dy * size.height);
      for (var i = 1; i < pts.length; i++) {
        path.lineTo(pts[i].dx * size.width, pts[i].dy * size.height);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = hl ? c.withValues(alpha: 0.34) : c
          ..strokeWidth = w
          ..style = PaintingStyle.stroke
          ..strokeCap = hl ? StrokeCap.square : StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    for (final s in strokes) {
      draw(s.points, s.ink, s.width, s.highlighter);
    }
    draw(livePoints, liveColor, liveWidth, liveHighlighter);
  }

  @override
  bool shouldRepaint(covariant _NormStrokePainter old) => true;
}

class _LassoPainter extends CustomPainter {
  final List<Offset> pointsNorm;

  _LassoPainter(this.pointsNorm);

  @override
  void paint(Canvas canvas, Size size) {
    if (pointsNorm.length < 2) return;
    final path = Path()
      ..moveTo(
        pointsNorm.first.dx * size.width,
        pointsNorm.first.dy * size.height,
      );
    for (var i = 1; i < pointsNorm.length; i++) {
      path.lineTo(
        pointsNorm[i].dx * size.width,
        pointsNorm[i].dy * size.height,
      );
    }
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

  @override
  bool shouldRepaint(covariant _LassoPainter old) => true;
}

class _CanvasStrokePainter extends CustomPainter {
  final List<CanvasStroke> strokes;
  final List<Offset> livePoints;
  final Color liveColor;
  final double liveWidth;
  final bool liveHighlighter;
  final Offset pan;
  final double zoom;

  _CanvasStrokePainter({
    required this.strokes,
    required this.livePoints,
    required this.liveColor,
    required this.liveWidth,
    required this.liveHighlighter,
    this.pan = Offset.zero,
    this.zoom = 1.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(pan.dx, pan.dy);
    canvas.scale(zoom);
    void draw(List<Offset> pts, Color c, double w, bool hl) {
      if (pts.length < 2) return;
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (var i = 1; i < pts.length; i++) {
        path.lineTo(pts[i].dx, pts[i].dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = hl ? c.withValues(alpha: 0.34) : c
          ..strokeWidth = w
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    for (final s in strokes) {
      draw(s.points, s.ink, s.width, s.highlighter);
    }
    draw(livePoints, liveColor, liveWidth, liveHighlighter);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CanvasStrokePainter old) =>
      livePoints.isNotEmpty ||
      old.livePoints.isNotEmpty ||
      old.strokes.length != strokes.length ||
      old.pan != pan ||
      old.zoom != zoom ||
      old.liveColor != liveColor ||
      old.liveWidth != liveWidth ||
      old.liveHighlighter != liveHighlighter;
}

class _ConnectionPainter extends CustomPainter {
  final List<CanvasLink> links;
  final List<Excerpt> excerpts;
  final List<StickyNote> notes;
  final Color lineColor;
  final Offset pan;
  final double zoom;

  _ConnectionPainter({
    required this.links,
    required this.excerpts,
    required this.notes,
    required this.lineColor,
    this.pan = Offset.zero,
    this.zoom = 1.0,
  });

  Offset? _centerFor(String id) {
    final e = excerpts.where((x) => x.id == id).firstOrNull;
    if (e != null) return Offset(e.x + e.w / 2, e.y + e.h / 2);
    final n = notes.where((x) => x.id == id).firstOrNull;
    if (n != null) return Offset(n.x + n.width / 2, n.y + 60);
    return null;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(pan.dx, pan.dy);
    canvas.scale(zoom);
    final paint = Paint()
      ..color = lineColor.withValues(alpha: 0.65)
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;

    for (final link in links) {
      final a = _centerFor(link.fromId);
      final b = _centerFor(link.toId);
      if (a == null || b == null) continue;
      final dx = (b.dx - a.dx).abs() * 0.45;
      final path = Path()
        ..moveTo(a.dx, a.dy)
        ..cubicTo(a.dx + dx, a.dy, b.dx - dx, b.dy, b.dx, b.dy);
      canvas.drawPath(path, paint);
      canvas.drawCircle(a, 4, Paint()..color = lineColor);
      canvas.drawCircle(b, 4, Paint()..color = lineColor);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ConnectionPainter old) =>
      links.isNotEmpty ||
      old.links.length != links.length ||
      old.pan != pan ||
      old.zoom != zoom ||
      old.lineColor != lineColor;
}
