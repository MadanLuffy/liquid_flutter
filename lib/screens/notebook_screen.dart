import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show ImageFilter, PointerDeviceKind;

import 'package:file_saver/file_saver.dart';
import 'package:flutter/gestures.dart' show PointerHoverEvent;
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/app_models.dart';
import '../services/file_pick_helper.dart';
import '../services/library_service.dart';
import '../services/storage_service.dart';
import '../services/theme_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';
import '../widgets/brand_mark.dart';
import '../widgets/ink_painting.dart';

const double _nbPageW = 850;
const double _nbPageH = 1100;

class _PenSlot {
  final Color color;
  final double width;
  final String tip;
  const _PenSlot(this.color, this.width, this.tip);
}

class _FlashcardItem {
  final String front;
  final String back;
  final int pageNumber;
  const _FlashcardItem(this.front, this.back, this.pageNumber);
}

class NotebookScreen extends StatefulWidget {
  final Notebook notebook;

  const NotebookScreen({super.key, required this.notebook});

  @override
  State<NotebookScreen> createState() => _NotebookScreenState();
}

class _NotebookScreenState extends State<NotebookScreen> {
  final _lib = LibraryService.instance;
  final _scrollY = ScrollController();
  final _scrollX = ScrollController();

  Notebook get nb => widget.notebook;

  int _pageIndex = 0;
  PenToolType _tool = PenToolType.pen;
  ShapeKind _shapeKind = ShapeKind.rectangle;
  int _inkColor = 0xFF152238;
  double _strokeWidth = 3.2;
  bool _handwritingDefault = false;
  double _zoom = 0.92;
  bool _showPagesDrawer = true;
  bool _exporting = false;
  bool _editingTitle = false;
  late final TextEditingController _titleCtrl;

  // Pen Case (6 quick slots matching liquidtt NbToolbar)
  int _activePenSlot = 0;
  final List<_PenSlot> _penSlots = [
    const _PenSlot(Color(0xFF152238), 2.8, 'pen'),
    const _PenSlot(Color(0xFF2563EB), 3.0, 'pen'),
    const _PenSlot(Color(0xFFDC2626), 3.2, 'pen'),
    const _PenSlot(Color(0xFF0F766E), 4.0, 'marker'),
    const _PenSlot(Color(0xFFD97706), 14.0, 'highlighter'),
    const _PenSlot(Color(0xFF7C3AED), 2.2, 'pencil'),
  ];

  // Live drawing / shape state (controller-driven, no setState per pen move)
  final _inkCtrl = LiveInkController();
  final _inkCache = InkPathCache();
  final _inkRepaint = ValueNotifier<int>(0);
  int? _activePointer;
  PointerDeviceKind? _activePointerKind;
  int _lastStylusUpMs = 0;
  bool _eraseDirty = false;
  bool _partialEraser = true;
  final Map<int, Offset> _nbTouchPointers = <int, Offset>{};
  bool _nbTransforming = false;
  double _nbLastSpan = 1;
  Offset _nbLastFocal = Offset.zero;

  // Undo/redo snapshots of current notebook pages
  final List<String> _undoStack = [];
  final List<String> _redoStack = [];

  // Pomodoro Focus timer
  Timer? _focusTimer;
  int _focusPresetMin = 25;
  int _breakPresetMin = 5;
  int _focusRemainingSec = 25 * 60;
  bool _focusRunning = false;
  bool _focusOnBreak = false;

  NotebookPage get _page {
    if (nb.pages.isEmpty) {
      nb.pages.add(NotebookPage(pageNumber: 1));
    }
    return nb.pages[_pageIndex.clamp(0, nb.pages.length - 1)];
  }

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: nb.title);
    nb.lastOpenedAt = nowMs();
    _lib.saveNotebook(nb, notify: false);
    _lib.addListener(_onLib);
  }

  @override
  void dispose() {
    _lib.removeListener(_onLib);
    _focusTimer?.cancel();
    unawaited(_lib.flushNow());
    _inkCtrl.dispose();
    _inkRepaint.dispose();
    _titleCtrl.dispose();
    _scrollY.dispose();
    _scrollX.dispose();
    super.dispose();
  }

  void _onLib() {
    if (mounted) setState(() {});
  }

  // -------------------------------------------------------------------------
  // Undo / Redo
  // -------------------------------------------------------------------------

  String _pageSnap() => jsonEncode(nb.pages.map((p) => p.toJson()).toList());

  void _recordUndo() {
    _undoStack.add(_pageSnap());
    if (_undoStack.length > 30) _undoStack.removeAt(0);
    _redoStack.clear();
  }

  void _restoreSnap(String raw) {
    final decoded = jsonDecode(raw) as List;
    nb.pages = decoded
        .whereType<Map>()
        .map((p) => NotebookPage.fromJson(Map<String, dynamic>.from(p)))
        .toList();
    if (_pageIndex >= nb.pages.length) _pageIndex = math.max(0, nb.pages.length - 1);
    _lib.saveNotebook(nb);
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    _redoStack.add(_pageSnap());
    _restoreSnap(_undoStack.removeLast());
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    _undoStack.add(_pageSnap());
    _restoreSnap(_redoStack.removeLast());
  }

  // -------------------------------------------------------------------------
  // Pomodoro Focus Timer (NbStudy.tsx)
  // -------------------------------------------------------------------------

  void _toggleFocusTimer() {
    if (_focusRunning) {
      _focusTimer?.cancel();
      setState(() => _focusRunning = false);
      return;
    }
    setState(() => _focusRunning = true);
    _focusTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        if (_focusRemainingSec > 1) {
          _focusRemainingSec--;
        } else {
          _focusOnBreak = !_focusOnBreak;
          _focusRemainingSec = (_focusOnBreak ? _breakPresetMin : _focusPresetMin) * 60;
          _lib.recordStudyMark(2);
          showAppToast(context, _focusOnBreak ? 'Focus block done! Break started.' : 'Break finished! Back to focus.');
        }
      });
    });
  }

  String _formatMmSs(int totalSec) {
    final m = (totalSec ~/ 60).toString().padLeft(2, '0');
    final s = (totalSec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _showFocusModal() {
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.timer_outlined, size: 18, color: AppTheme.brand),
              SizedBox(width: 8),
              Text('Focus Pomodoro timer'),
            ],
          ),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _focusOnBreak ? 'BREAK INTERVAL' : 'DEEP STUDY INTERVAL',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.1, color: context.textMuted),
                ),
                const SizedBox(height: 8),
                Text(
                  _formatMmSs(_focusRemainingSec),
                  style: TextStyle(
                    fontSize: 44,
                    fontWeight: FontWeight.w800,
                    fontFamily: 'Plus Jakarta Sans',
                    color: _focusOnBreak ? AppTheme.secondary : AppTheme.brand,
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final preset in const [(25, 5), (50, 10), (15, 3)])
                      ChoiceChip(
                        label: Text('${preset.$1}/${preset.$2} min'),
                        selected: _focusPresetMin == preset.$1,
                        onSelected: (_) {
                          _focusTimer?.cancel();
                          setState(() {
                            _focusRunning = false;
                            _focusOnBreak = false;
                            _focusPresetMin = preset.$1;
                            _breakPresetMin = preset.$2;
                            _focusRemainingSec = preset.$1 * 60;
                          });
                          setS(() {});
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: () {
                        _toggleFocusTimer();
                        setS(() {});
                      },
                      icon: Icon(_focusRunning ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 15),
                      label: Text(_focusRunning ? 'Pause' : 'Start focus'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () {
                        _focusTimer?.cancel();
                        setState(() {
                          _focusRunning = false;
                          _focusOnBreak = false;
                          _focusRemainingSec = _focusPresetMin * 60;
                        });
                        setS(() {});
                      },
                      icon: const Icon(Icons.rotate_left_rounded, size: 15),
                      label: const Text('Reset'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Flashcards Study Mode (`::` / `Q:/A:` parser matching NbStudy.tsx)
  // -------------------------------------------------------------------------

  List<_FlashcardItem> _extractFlashcards() {
    final cards = <_FlashcardItem>[];
    for (final p in nb.pages) {
      for (final s in p.stickies) {
        final lines = s.text.split('\n');
        String? pendingQ;
        for (final raw in lines) {
          final line = raw.trim();
          if (line.contains('::')) {
            final idx = line.indexOf('::');
            final front = line.substring(0, idx).trim();
            final back = line.substring(idx + 2).trim();
            if (front.isNotEmpty && back.isNotEmpty) {
              cards.add(_FlashcardItem(front, back, p.pageNumber));
            }
          } else if (line.toLowerCase().startsWith('q:')) {
            pendingQ = line.substring(2).trim();
          } else if (line.toLowerCase().startsWith('a:') && pendingQ != null) {
            cards.add(_FlashcardItem(pendingQ, line.substring(2).trim(), p.pageNumber));
            pendingQ = null;
          }
        }
      }
    }
    return cards;
  }

  void _showFlashcardsModal() {
    final cards = _extractFlashcards();
    var idx = 0;
    var flipped = false;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          if (cards.isEmpty) {
            return AlertDialog(
              title: const Text('Flashcards'),
              content: const SizedBox(
                width: 400,
                child: Text(
                  'No flashcards detected yet.\n\nWrite lines like:\n"Term :: Definition"\nor\n"Q: Question\nA: Answer"\nin any text or note box to study them here.',
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
              ],
            );
          }
          final card = cards[idx];
          return AlertDialog(
            title: Row(
              children: [
                const Icon(Icons.layers_outlined, size: 18, color: AppTheme.brand),
                const SizedBox(width: 8),
                Text('Flashcards (${idx + 1} / ${cards.length})'),
                const Spacer(),
                IconButton(
                  tooltip: 'Shuffle deck',
                  onPressed: () {
                    cards.shuffle();
                    setS(() {
                      idx = 0;
                      flipped = false;
                    });
                  },
                  icon: const Icon(Icons.auto_fix_high_rounded, size: 16),
                ),
              ],
            ),
            content: SizedBox(
              width: 460,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GestureDetector(
                    onTap: () => setS(() => flipped = !flipped),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: double.infinity,
                      constraints: const BoxConstraints(minHeight: 190),
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: flipped ? AppTheme.brandSoft : context.surface2,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: flipped ? AppTheme.brand : context.borderStrong,
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Pill(flipped ? 'ANSWER · p. ${card.pageNumber}' : 'PROMPT · p. ${card.pageNumber}'),
                          const SizedBox(height: 14),
                          Text(
                            flipped ? card.back : card.front,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w600,
                              height: 1.45,
                              color: context.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            flipped ? 'Click card to see prompt' : 'Click card to flip',
                            style: TextStyle(fontSize: 11.5, color: context.textMuted),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  setS(() {
                    idx = (idx - 1 + cards.length) % cards.length;
                    flipped = false;
                  });
                },
                child: const Text('Previous'),
              ),
              FilledButton(
                onPressed: () {
                  _lib.recordStudyMark(1);
                  setS(() {
                    idx = (idx + 1) % cards.length;
                    flipped = false;
                  });
                },
                child: const Text('Next card'),
              ),
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done')),
            ],
          );
        },
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Study Streak, Bookmarks, Paper Settings, Search, PDF Export
  // -------------------------------------------------------------------------

  void _showStreakModal() {
    final days = _lib.lastWeekStreak;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.local_fire_department_rounded, size: 18, color: Color(0xFFF59E0B)),
            SizedBox(width: 8),
            Text('Study streak'),
          ],
        ),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _streakMetric('Current streak', '${_lib.currentStreakDays} day(s)'),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _streakMetric('Best streak', '${_lib.streak.best} day(s)'),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _streakMetric('Today marks', '${_lib.todayMarksCount} / ${_lib.streak.goal}'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text('Last 7 days', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: context.textSoft)),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final d in days)
                    Column(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: d.met ? AppTheme.secondary : context.surface2,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: d.met ? AppTheme.secondary : context.border),
                          ),
                          child: Text(
                            '${d.count}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: d.met ? Colors.white : context.textSoft,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(d.label, style: TextStyle(fontSize: 11, color: context.textMuted)),
                      ],
                    ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
  }

  Widget _streakMetric(String label, String val) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: context.surface2,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: context.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 10.5, color: context.textMuted)),
            const SizedBox(height: 3),
            Text(val, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: context.textPrimary)),
          ],
        ),
      );

  void _showPaperSettingsModal() {
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.article_outlined, size: 18, color: AppTheme.brand),
              SizedBox(width: 8),
              Text('Paper template & tint'),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Pattern', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: context.textSoft)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final p in PaperPattern.values)
                      ChoiceChip(
                        label: Text(paperPatternName(p)),
                        selected: _page.pattern == p,
                        onSelected: (_) {
                          setState(() => _page.pattern = p);
                          setS(() {});
                          _lib.saveNotebook(nb);
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Text('Paper tint', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: context.textSoft)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  children: [
                    for (final t in NotebookTint.values)
                      ChoiceChip(
                        avatar: CircleAvatar(backgroundColor: _tintBgColor(t), radius: 8),
                        label: Text(t.name[0].toUpperCase() + t.name.substring(1)),
                        selected: _page.tint == t,
                        onSelected: (_) {
                          setState(() => _page.tint = t);
                          setS(() {});
                          _lib.saveNotebook(nb);
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Text('Line spacing', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: context.textSoft)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final r in NotebookRuling.values)
                      ChoiceChip(
                        label: Text(r.name[0].toUpperCase() + r.name.substring(1)),
                        selected: _page.ruling == r,
                        onSelected: (_) {
                          setState(() => _page.ruling = r);
                          setS(() {});
                          _lib.saveNotebook(nb);
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done')),
          ],
        ),
      ),
    );
  }

  void _showBookmarksModal() {
    final addCtrl = TextEditingController(text: 'Page ${_page.pageNumber} key note');
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text('Bookmarks & action items (${nb.marks.length})'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: addCtrl,
                        decoration: const InputDecoration(
                          isDense: true,
                          hintText: 'Add mark on current page...',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () {
                        if (addCtrl.text.trim().isEmpty) return;
                        nb.marks.add(
                          NotebookMark(
                            id: newId('nm_'),
                            text: addCtrl.text.trim(),
                            pageId: _page.id,
                            createdAt: nowMs(),
                          ),
                        );
                        addCtrl.clear();
                        _lib.saveNotebook(nb);
                        setS(() {});
                      },
                      child: const Text('Add'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 280),
                  child: nb.marks.isEmpty
                      ? Text('No marks yet.', style: TextStyle(color: context.textSoft))
                      : ListView.builder(
                          shrinkWrap: true,
                          itemCount: nb.marks.length,
                          itemBuilder: (_, i) {
                            final m = nb.marks[i];
                            final pIdx = nb.pages.indexWhere((p) => p.id == m.pageId);
                            return CheckboxListTile(
                              dense: true,
                              value: m.done,
                              title: Text(
                                m.text,
                                style: TextStyle(
                                  decoration: m.done ? TextDecoration.lineThrough : null,
                                ),
                              ),
                              subtitle: pIdx >= 0 ? Text('Page ${nb.pages[pIdx].pageNumber}') : null,
                              secondary: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (pIdx >= 0)
                                    IconButton(
                                      icon: const Icon(Icons.north_east_rounded, size: 14),
                                      onPressed: () {
                                        Navigator.pop(ctx);
                                        setState(() => _pageIndex = pIdx);
                                      },
                                    ),
                                  IconButton(
                                    icon: const Icon(Icons.delete_outline_rounded, size: 14),
                                    onPressed: () {
                                      nb.marks.removeAt(i);
                                      _lib.saveNotebook(nb);
                                      setS(() {});
                                    },
                                  ),
                                ],
                              ),
                              onChanged: (v) {
                                m.done = v ?? false;
                                _lib.saveNotebook(nb);
                                setS(() {});
                              },
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          ],
        ),
      ),
    );
  }

  void _showSearchModal() {
    var query = '';
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final q = query.trim().toLowerCase();
          final hits = <({int pageIdx, String text})>[];
          if (q.isNotEmpty) {
            for (var i = 0; i < nb.pages.length; i++) {
              for (final s in nb.pages[i].stickies) {
                if (s.text.toLowerCase().contains(q)) {
                  hits.add((pageIdx: i, text: s.text));
                }
              }
            }
          }
          return AlertDialog(
            title: const Text('Search notebook'),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    autofocus: true,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search_rounded, size: 16),
                      hintText: 'Search text, notes, checklists...',
                    ),
                    onChanged: (v) => setS(() => query = v),
                  ),
                  const SizedBox(height: 12),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 260),
                    child: hits.isEmpty
                        ? Text(
                            q.isEmpty ? 'Type to search across ${nb.pages.length} page(s).' : 'No matches found.',
                            style: TextStyle(color: context.textSoft),
                          )
                        : ListView.builder(
                            shrinkWrap: true,
                            itemCount: hits.length,
                            itemBuilder: (_, i) => ListTile(
                              dense: true,
                              leading: Pill('p.${nb.pages[hits[i].pageIdx].pageNumber}'),
                              title: Text(hits[i].text, maxLines: 2, overflow: TextOverflow.ellipsis),
                              onTap: () {
                                Navigator.pop(ctx);
                                setState(() => _pageIndex = hits[i].pageIdx);
                              },
                            ),
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            ],
          );
        },
      ),
    );
  }

  Future<void> _exportNotebookPdf() async {
    setState(() => _exporting = true);
    try {
      final doc = pw.Document(title: nb.title, author: 'Briefly');
      for (final p in nb.pages) {
        doc.addPage(
          pw.Page(
            pageFormat: PdfPageFormat.letter,
            build: (ctx) => pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text('${nb.title}  ·  Page ${p.pageNumber}',
                    style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: PdfColors.grey700)),
                pw.Divider(),
                pw.SizedBox(height: 8),
                for (final s in p.stickies)
                  if (s.text.trim().isNotEmpty)
                    pw.Container(
                      margin: const pw.EdgeInsets.only(bottom: 10),
                      padding: const pw.EdgeInsets.all(10),
                      decoration: pw.BoxDecoration(
                        border: pw.Border.all(color: PdfColors.grey400),
                        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
                      ),
                      child: pw.Text(s.text, style: const pw.TextStyle(fontSize: 12)),
                    ),
                if (p.strokes.isNotEmpty)
                  pw.Text('[${p.strokes.length} handwritten ink stroke(s) recorded]',
                      style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey600)),
              ],
            ),
          ),
        );
      }
      final bytes = await doc.save();
      await FileSaver.instance.saveFile(
        name: nb.title.replaceAll(RegExp(r'[\\/:*?"<>|]+'), '-'),
        bytes: Uint8List.fromList(bytes),
        fileExtension: 'pdf',
        mimeType: MimeType.pdf,
      );
      if (mounted) showAppToast(context, 'Exported notebook PDF.');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  // -------------------------------------------------------------------------
  // Page Item Creation (Text, Note, Checklist, Sticker, Picture)
  // -------------------------------------------------------------------------

  void _addStickyBox(String style, {String initialText = '', int? color, String? imageKey}) {
    _recordUndo();
    final idx = _page.stickies.length;
    final box = NotebookSticky(
      id: newId('ns_'),
      position: Offset(80 + (idx % 3) * 44, 90 + (idx % 4) * 52),
      text: initialText,
      style: style,
      color: color ??
          (style == 'sticky'
              ? 0xFFFFF3BF
              : style == 'text'
                  ? 0xFF152238
                  : 0xFF2563EB),
      width: style == 'text' ? 420 : (style == 'sticker' ? 140 : 250),
      handwriting: _handwritingDefault,
      imageKey: imageKey,
    );
    _page.stickies.add(box);
    _lib.recordStudyMark(1);
    _lib.saveNotebook(nb);
    setState(() {});
  }

  Future<void> _addPictureBox() async {
    final file = await pickImageFile(dialogTitle: 'Pick an image');
    if (file == null || file.bytes.isEmpty) return;
    final key = 'nbimg_${newId('i_')}';
    await StorageService.instance.setBytes(key, file.bytes);
    _addStickyBox('sticky', initialText: file.name, imageKey: key, color: 0xFFFFFFFF);
  }

  // -------------------------------------------------------------------------
  // Build
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final cover = colorFromInt(nb.coverColor, fallback: const Color(0xFFF59E0B));
    final pageTint = _tintBgColor(_page.tint);

    return Scaffold(
      backgroundColor: context.dashBg,
      body: Column(
        children: [
          // 4px top notebook cover accent bar
          Container(height: 4, color: cover),
          _buildTopBar(cover),
          // Rainbow-bordered floating NbToolbar
          _buildRainbowToolbar(),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final narrow = constraints.maxWidth < 760;
                final isDrawMode = _tool != PenToolType.hand &&
                    _tool != PenToolType.text &&
                    _tool != PenToolType.sticky &&
                    _tool != PenToolType.sticker;
                final fitScale = narrow
                    ? ((constraints.maxWidth - 24) / _nbPageW).clamp(0.35, 1.0)
                    : 1.0;

                return Stack(
                  children: [
                    Row(
                      children: [
                        if (_showPagesDrawer && !narrow) _buildPagesDrawer(cover),
                        Expanded(
                          child: Center(
                            child: Scrollbar(
                              controller: _scrollY,
                              child: SingleChildScrollView(
                                controller: _scrollY,
                                physics: isDrawMode
                                    ? const NeverScrollableScrollPhysics()
                                    : const AlwaysScrollableScrollPhysics(),
                                padding: EdgeInsets.all(narrow ? 12 : 24),
                                child: SingleChildScrollView(
                                  controller: _scrollX,
                                  physics: isDrawMode
                                      ? const NeverScrollableScrollPhysics()
                                      : const AlwaysScrollableScrollPhysics(),
                                  scrollDirection: Axis.horizontal,
                                  child: Transform.scale(
                                    scale: fitScale,
                                    alignment: Alignment.topLeft,
                                    child: _buildPaperCanvas(pageTint),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_showPagesDrawer && narrow)
                      Positioned.fill(
                        child: Row(
                          children: [
                            _buildPagesDrawer(cover),
                            Expanded(
                              child: GestureDetector(
                                onTap: () => setState(() => _showPagesDrawer = false),
                                child: Container(color: Colors.black38),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar(Color cover) {
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
      height: 50,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: context.surface.withValues(alpha: context.isDark ? 0.78 : 0.86),
        border: Border(bottom: BorderSide(color: context.border)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            TextButton.icon(
              onPressed: () => Navigator.of(context).pop(),
              icon: const BrandMark(size: 20),
              label: Text(
                'Notebooks',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: context.textPrimary),
              ),
            ),
            const SizedBox(width: 4),
            // Cover color dot picker
            PopupMenuButton<Color>(
              tooltip: 'Notebook cover color',
              onSelected: (c) {
                nb.coverColor = c.toARGB32();
                _lib.saveNotebook(nb);
              },
              itemBuilder: (_) => [
                for (final c in AppTheme.notebookCovers)
                  PopupMenuItem(
                    value: c,
                    child: Row(
                      children: [
                        Container(width: 16, height: 16, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
                        const SizedBox(width: 8),
                        const Text('Cover color'),
                      ],
                    ),
                  ),
              ],
              child: Container(
                width: 16,
                height: 16,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(color: cover, shape: BoxShape.circle, border: Border.all(color: Colors.black26)),
              ),
            ),
            // Inline title edit
            if (_editingTitle)
              SizedBox(
                width: 210,
                height: 32,
                child: TextField(
                  controller: _titleCtrl,
                  autofocus: true,
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                  decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 6)),
                  onSubmitted: (v) {
                    if (v.trim().isNotEmpty) {
                      nb.title = v.trim();
                      _lib.saveNotebook(nb);
                    }
                    setState(() => _editingTitle = false);
                  },
                ),
              )
            else
              InkWell(
                onTap: () => setState(() {
                  _titleCtrl.text = nb.title;
                  _editingTitle = true;
                }),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Row(
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 190),
                        child: Text(
                          nb.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: context.textPrimary),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(Icons.edit_outlined, size: 11, color: context.textMuted),
                    ],
                  ),
                ),
              ),
            const SizedBox(width: 6),
            // Page nav
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              decoration: BoxDecoration(
                color: context.surface2,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: context.border),
              ),
              child: Row(
                children: [
                  InkWell(
                    onTap: _pageIndex > 0 ? () => setState(() => _pageIndex--) : null,
                    child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.chevron_left_rounded, size: 13)),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: Text(
                      'Page ${_pageIndex + 1} of ${nb.pages.length}',
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                  InkWell(
                    onTap: _pageIndex < nb.pages.length - 1 ? () => setState(() => _pageIndex++) : null,
                    child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.chevron_right_rounded, size: 13)),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'New page',
              onPressed: () {
                _recordUndo();
                nb.pages.add(
                  NotebookPage(
                    pageNumber: nb.pages.length + 1,
                    pattern: _page.pattern,
                    tint: _page.tint,
                    ruling: _page.ruling,
                  ),
                );
                _pageIndex = nb.pages.length - 1;
                _lib.saveNotebook(nb);
              },
              icon: const Icon(Icons.note_add_outlined, size: 15),
              visualDensity: VisualDensity.compact,
            ),
            IconButton(
              tooltip: 'Undo',
              onPressed: _undoStack.isNotEmpty ? _undo : null,
              icon: const Icon(Icons.undo_rounded, size: 15),
              visualDensity: VisualDensity.compact,
            ),
            IconButton(
              tooltip: 'Redo',
              onPressed: _redoStack.isNotEmpty ? _redo : null,
              icon: const Icon(Icons.redo_rounded, size: 15),
              visualDensity: VisualDensity.compact,
            ),
            // Zoom controls
            IconButton(
              tooltip: 'Zoom out',
              onPressed: () => setState(() => _zoom = (_zoom - 0.1).clamp(0.45, 1.8)),
              icon: const Icon(Icons.zoom_out_rounded, size: 14),
              visualDensity: VisualDensity.compact,
            ),
            InkWell(
              onTap: () => setState(() => _zoom = 0.92),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text('${(_zoom * 100).round()}%', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
              ),
            ),
            IconButton(
              tooltip: 'Zoom in',
              onPressed: () => setState(() => _zoom = (_zoom + 0.1).clamp(0.45, 1.8)),
              icon: const Icon(Icons.zoom_in_rounded, size: 14),
              visualDensity: VisualDensity.compact,
            ),
            const SizedBox(width: 6),
            // Paper button
            OutlinedButton.icon(
              onPressed: _showPaperSettingsModal,
              icon: const Icon(Icons.article_outlined, size: 13),
              label: Text(paperPatternName(_page.pattern), style: const TextStyle(fontSize: 11.5)),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                minimumSize: const Size(0, 31),
              ),
            ),
            const SizedBox(width: 6),
            // Streak pill
            OutlinedButton.icon(
              onPressed: _showStreakModal,
              icon: const Icon(Icons.local_fire_department_rounded, size: 13, color: Color(0xFFF59E0B)),
              label: Text('${_lib.currentStreakDays}d', style: const TextStyle(fontSize: 11.5)),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                minimumSize: const Size(0, 31),
              ),
            ),
            const SizedBox(width: 6),
            // Focus timer pill
            OutlinedButton.icon(
              onPressed: _showFocusModal,
              icon: Icon(
                Icons.timer_outlined,
                size: 13,
                color: _focusRunning ? AppTheme.brand : null,
              ),
              label: Text(
                _focusRunning ? _formatMmSs(_focusRemainingSec) : 'Focus',
                style: TextStyle(fontSize: 11.5, color: _focusRunning ? AppTheme.brand : null),
              ),
              style: OutlinedButton.styleFrom(
                backgroundColor: _focusRunning ? AppTheme.brandSoft : null,
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                minimumSize: const Size(0, 31),
              ),
            ),
            const SizedBox(width: 6),
            // Flashcards
            OutlinedButton.icon(
              onPressed: _showFlashcardsModal,
              icon: const Icon(Icons.layers_outlined, size: 13),
              label: const Text('Flashcards', style: TextStyle(fontSize: 11.5)),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                minimumSize: const Size(0, 31),
              ),
            ),
            IconButton(
              tooltip: 'Bookmarks & action items',
              onPressed: _showBookmarksModal,
              icon: const Icon(Icons.bookmark_border_rounded, size: 15),
              visualDensity: VisualDensity.compact,
            ),
            IconButton(
              tooltip: 'Search notebook',
              onPressed: _showSearchModal,
              icon: const Icon(Icons.search_rounded, size: 15),
              visualDensity: VisualDensity.compact,
            ),
            IconButton(
              tooltip: 'Export PDF',
              onPressed: _exporting ? null : _exportNotebookPdf,
              icon: const Icon(Icons.download_rounded, size: 15),
              visualDensity: VisualDensity.compact,
            ),
            IconButton(
              tooltip: 'Pages drawer',
              onPressed: () => setState(() => _showPagesDrawer = !_showPagesDrawer),
              icon: Icon(Icons.view_sidebar_outlined, size: 15, color: _showPagesDrawer ? AppTheme.brand : null),
              visualDensity: VisualDensity.compact,
            ),
            IconButton(
              tooltip: 'Toggle theme',
              onPressed: () => ThemeController.instance.toggle(),
              icon: Icon(context.isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined, size: 15),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
      ),
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Rainbow-bordered NbToolbar (matching liquidtt NbToolbar.tsx)
  // -------------------------------------------------------------------------

  Widget _buildRainbowToolbar() {
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 10, 14, 0),
      padding: const EdgeInsets.all(1.8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: const LinearGradient(
          colors: [
            Color(0xFF3B82F6),
            Color(0xFF8B5CF6),
            Color(0xFFEC4899),
            Color(0xFFF59E0B),
            Color(0xFF10B981),
          ],
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12.2),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: context.surface.withValues(alpha: context.isDark ? 0.78 : 0.86),
          borderRadius: BorderRadius.circular(12.2),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _nbToolBtn(PenToolType.hand, Icons.near_me_outlined, 'Select / Move'),
              _nbToolBtn(PenToolType.pen, Icons.draw_outlined, 'Pen'),
              _nbToolBtn(PenToolType.pencil, Icons.edit_outlined, 'Pencil'),
              _nbToolBtn(PenToolType.marker, Icons.brush_rounded, 'Marker'),
              _nbToolBtn(PenToolType.highlighter, Icons.highlight_rounded, 'Highlighter'),
              _nbToolBtn(PenToolType.eraser, Icons.cleaning_services_outlined, 'Eraser'),
              _nbToolBtn(PenToolType.shape, Icons.category_outlined, 'Shapes'),
              _nbToolBtn(PenToolType.lasso, Icons.gesture_rounded, 'Lasso'),
              _nbToolBtn(PenToolType.text, Icons.title_rounded, 'Text box',
                  onTap: () => _addStickyBox('text', initialText: 'Key takeaway :: Explanation here')),
              _nbToolBtn(PenToolType.sticky, Icons.sticky_note_2_outlined, 'Note box',
                  onTap: () => _addStickyBox('sticky', initialText: '')),
              _nbToolBtn(PenToolType.sticker, Icons.auto_awesome_rounded, 'Sticker',
                  onTap: () => _addStickyBox('sticker', initialText: '★ Important')),
              const SizedBox(width: 4),
              Container(width: 1, height: 22, color: context.border),
              const SizedBox(width: 4),
              TextButton.icon(
                onPressed: () => _addStickyBox('checklist', initialText: '[ ] Draft outline\n[ ] Review precedent\n[ ] Prepare exhibits'),
                icon: const Icon(Icons.check_box_outlined, size: 13),
                label: const Text('Checklist', style: TextStyle(fontSize: 11.5)),
                style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              ),
              TextButton.icon(
                onPressed: _addPictureBox,
                icon: const Icon(Icons.image_outlined, size: 13),
                label: const Text('Picture', style: TextStyle(fontSize: 11.5)),
                style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              ),
              if (_tool == PenToolType.shape) ...[
                const SizedBox(width: 4),
                DropdownButton<ShapeKind>(
                  value: _shapeKind,
                  isDense: true,
                  underline: const SizedBox.shrink(),
                  items: const [
                    DropdownMenuItem(value: ShapeKind.rectangle, child: Text('Rectangle', style: TextStyle(fontSize: 11.5))),
                    DropdownMenuItem(value: ShapeKind.circle, child: Text('Circle', style: TextStyle(fontSize: 11.5))),
                    DropdownMenuItem(value: ShapeKind.line, child: Text('Line', style: TextStyle(fontSize: 11.5))),
                    DropdownMenuItem(value: ShapeKind.arrow, child: Text('Arrow', style: TextStyle(fontSize: 11.5))),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _shapeKind = v);
                  },
                ),
              ],
              if (_tool == PenToolType.eraser) ...[
                const SizedBox(width: 4),
                ChoiceChip(
                  label: const Text('Partial', style: TextStyle(fontSize: 11)),
                  selected: _partialEraser,
                  onSelected: (_) => setState(() => _partialEraser = true),
                  visualDensity: VisualDensity.compact,
                ),
                const SizedBox(width: 4),
                ChoiceChip(
                  label: const Text('Whole stroke', style: TextStyle(fontSize: 11)),
                  selected: !_partialEraser,
                  onSelected: (_) => setState(() => _partialEraser = false),
                  visualDensity: VisualDensity.compact,
                ),
              ],
              const SizedBox(width: 6),
              Container(width: 1, height: 22, color: context.border),
              const SizedBox(width: 6),
              // Pen Case 1–6
              Text('Pen case:', style: TextStyle(fontSize: 11, color: context.textMuted)),
              const SizedBox(width: 6),
              for (var i = 0; i < _penSlots.length; i++)
                GestureDetector(
                  onTap: () {
                    final slot = _penSlots[i];
                    setState(() {
                      _activePenSlot = i;
                      _inkColor = slot.color.toARGB32();
                      _strokeWidth = slot.width;
                      _tool = slot.tip == 'highlighter'
                          ? PenToolType.highlighter
                          : slot.tip == 'marker'
                              ? PenToolType.marker
                              : slot.tip == 'pencil'
                                  ? PenToolType.pencil
                                  : PenToolType.pen;
                    });
                  },
                  child: Container(
                    width: 24,
                    height: 24,
                    margin: const EdgeInsets.only(right: 4),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _penSlots[i].color.withValues(alpha: _activePenSlot == i ? 0.25 : 0.1),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: _activePenSlot == i ? _penSlots[i].color : context.border,
                        width: _activePenSlot == i ? 1.8 : 1,
                      ),
                    ),
                    child: Text(
                      '${i + 1}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: _penSlots[i].color,
                      ),
                    ),
                  ),
                ),
              const SizedBox(width: 6),
              // Ink swatches
              for (final c in AppTheme.inkPalette)
                GestureDetector(
                  onTap: () => setState(() => _inkColor = c.toARGB32()),
                  child: Container(
                    width: 17,
                    height: 17,
                    margin: const EdgeInsets.only(right: 4),
                    decoration: BoxDecoration(
                      color: c,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: _inkColor == c.toARGB32() ? context.textPrimary : Colors.black12,
                        width: _inkColor == c.toARGB32() ? 2 : 1,
                      ),
                    ),
                  ),
                ),
              const SizedBox(width: 6),
              // Stroke widths
              for (final w in const [2.0, 3.5, 6.0, 11.0])
                GestureDetector(
                  onTap: () => setState(() => _strokeWidth = w),
                  child: Container(
                    width: 22,
                    height: 22,
                    margin: const EdgeInsets.only(right: 2),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: (_strokeWidth - w).abs() < 0.8 ? AppTheme.brandSoft : Colors.transparent,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Container(
                      width: (w * 0.9 + 3).clamp(4, 14),
                      height: (w * 0.9 + 3).clamp(4, 14),
                      decoration: BoxDecoration(
                        color: colorFromInt(_inkColor),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ),
              const SizedBox(width: 4),
              Tooltip(
                message: 'Serif handwriting style for new notes',
                child: ChoiceChip(
                  label: const Text('Serif', style: TextStyle(fontSize: 11, fontFamily: 'Source Serif 4')),
                  selected: _handwritingDefault,
                  onSelected: (v) => setState(() => _handwritingDefault = v),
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

  Widget _nbToolBtn(PenToolType type, IconData icon, String tip, {VoidCallback? onTap}) {
    final active = _tool == type;
    return Tooltip(
      message: tip,
      child: InkWell(
        onTap: () {
          _inkCtrl.setHover(null);
          setState(() => _tool = type);
          onTap?.call();
        },
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          margin: const EdgeInsets.only(right: 3),
          decoration: BoxDecoration(
            color: active ? AppTheme.brand.withValues(alpha: 0.14) : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: active ? AppTheme.brand.withValues(alpha: 0.4) : Colors.transparent),
          ),
          child: Icon(icon, size: 15, color: active ? AppTheme.brand : context.textSoft),
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Left Pages Thumbnail Drawer (NbPages.tsx)
  // -------------------------------------------------------------------------

  Widget _buildPagesDrawer(Color cover) {
    return Container(
      width: 174,
      decoration: BoxDecoration(
        color: context.surface,
        border: Border(right: BorderSide(color: context.border)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
            child: Row(
              children: [
                Text('PAGES (${nb.pages.length})',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: context.textSoft)),
                const Spacer(),
                IconButton(
                  tooltip: 'Add page',
                  onPressed: () {
                    _recordUndo();
                    nb.pages.add(
                      NotebookPage(
                        pageNumber: nb.pages.length + 1,
                        pattern: _page.pattern,
                        tint: _page.tint,
                        ruling: _page.ruling,
                      ),
                    );
                    _pageIndex = nb.pages.length - 1;
                    _lib.saveNotebook(nb);
                  },
                  icon: const Icon(Icons.add_rounded, size: 15),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(10),
              itemCount: nb.pages.length,
              itemBuilder: (_, i) {
                final p = nb.pages[i];
                final active = i == _pageIndex;
                return GestureDetector(
                  onTap: () => setState(() => _pageIndex = i),
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: active ? AppTheme.brandSoft : context.surface2,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: active ? AppTheme.brand : context.border, width: active ? 1.8 : 1),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          height: 92,
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: _tintBgColor(p.tint),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: context.border),
                          ),
                          child: CustomPaint(
                            painter: _PaperPatternPainter(
                              pattern: p.pattern,
                              ruling: p.ruling,
                              isDarkPaper: p.tint == NotebookTint.dark,
                              previewScale: 0.25,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Text('Page ${p.pageNumber}',
                                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: context.textPrimary)),
                            const Spacer(),
                            if (nb.pages.length > 1)
                              InkWell(
                                onTap: () {
                                  _recordUndo();
                                  nb.pages.removeAt(i);
                                  for (var k = 0; k < nb.pages.length; k++) {
                                    nb.pages[k].pageNumber = k + 1;
                                  }
                                  _pageIndex = _pageIndex.clamp(0, nb.pages.length - 1);
                                  _lib.saveNotebook(nb);
                                },
                                child: Icon(Icons.delete_outline_rounded, size: 12, color: context.textMuted),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Interactive Paper Canvas (NbPage.tsx)
  // -------------------------------------------------------------------------

  Color _tintBgColor(NotebookTint tint) {
    switch (tint) {
      case NotebookTint.white:
        return Colors.white;
      case NotebookTint.cream:
        return const Color(0xFFFEF9E7);
      case NotebookTint.blue:
        return const Color(0xFFEFF6FF);
      case NotebookTint.green:
        return const Color(0xFFECFDF5);
      case NotebookTint.dark:
        return const Color(0xFF0F172A);
    }
  }

  bool get _isInkTool =>
      _tool == PenToolType.pen ||
      _tool == PenToolType.pencil ||
      _tool == PenToolType.marker ||
      _tool == PenToolType.highlighter ||
      _tool == PenToolType.eraser ||
      _tool == PenToolType.shape ||
      _tool == PenToolType.lasso;

  bool _nbEraseAt(Offset pt) {
    var changed = false;
    final nextStrokes = <NotebookStroke>[];
    for (final s in _page.strokes) {
      final res = eraseNotebookStroke(
        s,
        pt,
        18.0,
        partial: _partialEraser,
      );
      if (res.length != 1 || !identical(res.first, s)) changed = true;
      nextStrokes.addAll(res);
    }
    if (changed) {
      _page.strokes
        ..clear()
        ..addAll(nextStrokes);
    }
    final beforeShapes = _page.shapes.length;
    _page.shapes.removeWhere(
      (sh) => (sh.start - pt).distance < 24 || (sh.end - pt).distance < 24,
    );
    if (_page.shapes.length != beforeShapes) changed = true;
    if (changed) _inkRepaint.value++;
    return changed;
  }

  bool _isStylus(PointerDeviceKind kind) =>
      kind == PointerDeviceKind.stylus ||
      kind == PointerDeviceKind.invertedStylus;

  bool _isTouch(PointerDeviceKind kind) =>
      kind == PointerDeviceKind.touch ||
      kind == PointerDeviceKind.unknown;

  bool get _palmRejectionActive =>
      nowMs() - _lastStylusUpMs < 600;

  ({Offset focal, double span})? _nbTouchMetrics() {
    if (_nbTouchPointers.length < 2) return null;
    final pts = _nbTouchPointers.values.take(2).toList();
    final focal = Offset(
      (pts[0].dx + pts[1].dx) * 0.5,
      (pts[0].dy + pts[1].dy) * 0.5,
    );
    final span = math.max(1.0, (pts[0] - pts[1]).distance);
    return (focal: focal, span: span);
  }

  void _beginNbTransform() {
    final m = _nbTouchMetrics();
    if (m == null) return;
    _nbTransforming = true;
    _nbLastFocal = m.focal;
    _nbLastSpan = m.span;
    _inkCtrl.clearAll();
    if (_eraseDirty) {
      _eraseDirty = false;
      _lib.saveNotebook(nb, notify: false);
    }
    _activePointer = null;
    _activePointerKind = null;
  }

  void _updateNbTransform() {
    final m = _nbTouchMetrics();
    if (m == null) return;
    final focal = m.focal;
    final span = m.span;
    final ratio = span / _nbLastSpan;
    final panDelta = focal - _nbLastFocal;
    final oldZoom = _zoom;
    final newZoom = (oldZoom * ratio).clamp(0.45, 1.8).toDouble();
    final actualRatio = newZoom / oldZoom;

    void scrollBy(ScrollController ctrl, double delta) {
      if (!ctrl.hasClients) return;
      final pos = ctrl.position;
      final next = (pos.pixels + delta)
          .clamp(pos.minScrollExtent, pos.maxScrollExtent)
          .toDouble();
      ctrl.jumpTo(next);
    }

    // Pan content with the focal point and keep the page point under the
    // fingers fixed while scaling.
    scrollBy(_scrollX, -panDelta.dx + focal.dx * (actualRatio - 1));
    scrollBy(_scrollY, -panDelta.dy + focal.dy * (actualRatio - 1));
    if (actualRatio != 1.0) {
      setState(() => _zoom = newZoom);
    }
    _nbLastFocal = focal;
    _nbLastSpan = span;
  }

  void _nbPointerHover(PointerHoverEvent e) {
    if (_nbTransforming) return;
    Offset? hover;
    var radius = 9.0;
    if (_tool == PenToolType.eraser) {
      hover = e.localPosition / _zoom;
      radius = 18.0;
    } else if (_tool == PenToolType.pen ||
        _tool == PenToolType.pencil ||
        _tool == PenToolType.marker) {
      hover = e.localPosition / _zoom;
      radius = math.max(3.5, _strokeWidth * 0.85);
    } else if (_tool == PenToolType.highlighter) {
      hover = e.localPosition / _zoom;
      radius = math.max(6, math.max(12, _strokeWidth * 3) * 0.5);
    }
    _inkCtrl.setHover(hover, radius: radius);
  }

  void _nbPointerDown(PointerDownEvent e) {
    final isStylus = _isStylus(e.kind);
    final isTouch = _isTouch(e.kind);
    if (isTouch) {
      _nbTouchPointers[e.pointer] = e.localPosition;
      // Two fingers always pan/pinch, even while an ink tool is selected.
      // While a stylus is actively drawing, extra touches are palm noise.
      final stylusDrawing =
          _activePointer != null && _isStylus(_activePointerKind ?? PointerDeviceKind.touch);
      if (_nbTouchPointers.length >= 2 && !stylusDrawing) {
        _beginNbTransform();
        return;
      }
    }
    // Reject stray touch/palm events immediately after stylus use or while a
    // stylus stroke is already active.
    if (!isStylus) {
      if (_activePointer != null) return;
      if (_isInkTool && _palmRejectionActive) return;
    } else if (_activePointer != null &&
        _activePointerKind != null &&
        !_isStylus(_activePointerKind!)) {
      // Apple Pencil always preempts an accidental palm/touch pointer.
      _inkCtrl.clearAll();
      _eraseDirty = false;
      _activePointer = null;
      _activePointerKind = null;
    } else if (_activePointer != null) {
      return;
    }

    final pt = e.localPosition / _zoom;
    if (_tool == PenToolType.eraser) {
      _inkCtrl.setHover(pt, radius: 18.0);
    } else if (_isInkTool) {
      _inkCtrl.setHover(pt, radius: math.max(3.5, _strokeWidth * 0.85));
    }

    // Eraser end of stylus always erases.
    if (e.kind == PointerDeviceKind.invertedStylus) {
      _activePointer = e.pointer;
      _activePointerKind = e.kind;
      _eraseDirty = false;
      _recordUndo();
      if (_nbEraseAt(pt)) _eraseDirty = true;
      return;
    }

    if (_tool == PenToolType.shape) {
      _activePointer = e.pointer;
      _activePointerKind = e.kind;
      _inkCtrl.beginShape(
        pt,
        _shapeKind,
        color: colorFromInt(_inkColor),
        width: _strokeWidth,
      );
      return;
    }
    if (_tool == PenToolType.eraser) {
      _activePointer = e.pointer;
      _activePointerKind = e.kind;
      _eraseDirty = false;
      _recordUndo();
      if (_nbEraseAt(pt)) _eraseDirty = true;
      return;
    }
    // Apple Pencil draws automatically even when Hand/Select mode is active.
    if (_tool == PenToolType.pen ||
        _tool == PenToolType.pencil ||
        _tool == PenToolType.marker ||
        _tool == PenToolType.highlighter ||
        isStylus) {
      _activePointer = e.pointer;
      _activePointerKind = e.kind;
      final hl = _tool == PenToolType.highlighter;
      final tip = (_tool == PenToolType.pen ||
              _tool == PenToolType.pencil ||
              _tool == PenToolType.marker ||
              _tool == PenToolType.highlighter)
          ? _tool.name
          : 'pen';
      _inkCtrl.beginStroke(
        pt,
        color: colorFromInt(_inkColor),
        width: hl ? math.max(12, _strokeWidth * 3) : _strokeWidth,
        highlighter: hl,
        tip: tip,
        pressure: normalizedPointerPressure(e),
      );
    }
  }

  void _nbPointerMove(PointerMoveEvent e) {
    if (_isTouch(e.kind) && _nbTouchPointers.containsKey(e.pointer)) {
      _nbTouchPointers[e.pointer] = e.localPosition;
      if (_nbTransforming) {
        _updateNbTransform();
        return;
      }
    }
    if (_activePointer != e.pointer) return;
    final pt = e.localPosition / _zoom;
    if (e.kind == PointerDeviceKind.invertedStylus) {
      _inkCtrl.setHover(pt, radius: 18.0);
      if (_nbEraseAt(pt)) _eraseDirty = true;
      return;
    }
    if (_tool == PenToolType.shape && _inkCtrl.shapeStart != null) {
      _inkCtrl.updateShape(pt);
      return;
    }
    if (_inkCtrl.isDrawing) {
      _inkCtrl.addPoint(
        pt,
        minDistance: 0.8,
        pressure: normalizedPointerPressure(e),
      );
      return;
    }
    if (_tool == PenToolType.eraser) {
      _inkCtrl.setHover(pt, radius: 18.0);
      if (_nbEraseAt(pt)) _eraseDirty = true;
    }
  }

  void _nbPointerUp(PointerUpEvent e) {
    if (_isTouch(e.kind)) {
      _nbTouchPointers.remove(e.pointer);
      if (_nbTransforming) {
        if (_nbTouchPointers.length < 2) _nbTransforming = false;
        return;
      }
    }
    if (_activePointer != e.pointer) return;
    if (_isStylus(e.kind)) _lastStylusUpMs = nowMs();
    _activePointer = null;
    _activePointerKind = null;
    if (e.kind == PointerDeviceKind.invertedStylus) {
      if (_eraseDirty) {
        _lib.saveNotebook(nb, notify: false);
        _eraseDirty = false;
        _inkRepaint.value++;
      }
      return;
    }
    if (_inkCtrl.shapeStart != null) {
      final a = _inkCtrl.shapeStart!;
      final b = _inkCtrl.shapeEnd ?? a;
      final kind = _inkCtrl.shapeKind;
      final color = _inkCtrl.color.toARGB32();
      final width = _inkCtrl.width;
      _inkCtrl.clearShape();
      if ((a - b).distance > 8) {
        _recordUndo();
        _page.shapes.add(
          NotebookShape(
            id: newId('sh_'),
            kind: kind,
            start: a,
            end: b,
            color: color,
            width: width,
          ),
        );
        _lib.recordStudyMark(1);
        _inkRepaint.value++;
        _lib.saveNotebook(nb, notify: false);
      }
      return;
    }
    if (_inkCtrl.isDrawing) {
      final data = _inkCtrl.takeStrokeDetailed();
      final pts = data.points;
      if (pts.isNotEmpty) {
        _recordUndo();
        _page.strokes.add(
          NotebookStroke(
            points: [
              for (var i = 0; i < pts.length; i++)
                InkPointData(
                  pts[i],
                  i < data.pressures.length ? data.pressures[i] : 0.6,
                ),
            ],
            color: _inkCtrl.color.toARGB32(),
            width: _inkCtrl.width,
            highlighter: _inkCtrl.highlighter,
            tip: _inkCtrl.tip,
          ),
        );
        _lib.recordStudyMark(1);
        _inkRepaint.value++;
        _lib.saveNotebook(nb, notify: false);
      }
      return;
    }
    if (_eraseDirty) {
      _lib.saveNotebook(nb, notify: false);
      _eraseDirty = false;
      _inkRepaint.value++;
    }
  }

  void _nbPointerCancel(PointerCancelEvent e) {
    if (_isTouch(e.kind)) {
      _nbTouchPointers.remove(e.pointer);
      if (_nbTransforming && _nbTouchPointers.length < 2) {
        _nbTransforming = false;
      }
    }
    if (_activePointer != e.pointer) return;
    if (_isStylus(e.kind)) _lastStylusUpMs = nowMs();
    _activePointer = null;
    _activePointerKind = null;
    _inkCtrl.cancelStroke();
    _inkCtrl.clearShape();
    if (_eraseDirty) {
      _lib.saveNotebook(nb, notify: false);
      _eraseDirty = false;
    }
  }

  Widget _buildPaperCanvas(Color paperBg) {
    final isDarkPaper = _page.tint == NotebookTint.dark;
    final w = _nbPageW * _zoom;
    final h = _nbPageH * _zoom;

    return MouseRegion(
      onExit: (_) => _inkCtrl.setHover(null),
      child: Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _nbPointerDown,
      onPointerMove: _nbPointerMove,
      onPointerUp: _nbPointerUp,
      onPointerCancel: _nbPointerCancel,
      onPointerHover: _nbPointerHover,
      child: Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          color: paperBg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: context.border),
          boxShadow: const [
            BoxShadow(
              color: Color(0x1C000000),
              blurRadius: 24,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Transform.scale(
          scale: _zoom,
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: _nbPageW,
            height: _nbPageH,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // Background paper ruling/grid/Cornell + spiral edge
                Positioned.fill(
                  child: CustomPaint(
                    painter: _PaperPatternPainter(
                      pattern: _page.pattern,
                      ruling: _page.ruling,
                      isDarkPaper: isDarkPaper,
                    ),
                  ),
                ),

                // Committed ink strokes & shapes
                Positioned.fill(
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: _NotebookInkPainter(
                          strokes: _page.strokes,
                          shapes: _page.shapes,
                          cache: _inkCache,
                          darkBackground: isDarkPaper,
                          repaint: _inkRepaint,
                        ),
                      ),
                    ),
                  ),
                ),

                // Live ink / shape (repaints via controller, no setState per move)
                Positioned.fill(
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: LiveInkPainter(
                          controller: _inkCtrl,
                          squareMarkerCap: true,
                          multiplyHighlighter: !isDarkPaper,
                        ),
                      ),
                    ),
                  ),
                ),

                // Draggable sticky / text / checklist / sticker / image items
                for (final s in _page.stickies)
                  _buildNotebookItem(s, isDarkPaper),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildNotebookItem(NotebookSticky s, bool isDarkPaper) {
    final isText = s.style == 'text';
    final isChecklist = s.style == 'checklist';
    final isSticker = s.style == 'sticker';
    final imgBytes = s.imageKey != null ? StorageService.instance.getBytes(s.imageKey!) : null;
    final lines = isChecklist ? s.text.split('\n') : const <String>[];

    return Positioned(
      left: s.position.dx,
      top: s.position.dy,
      child: IgnorePointer(
        ignoring: _isInkTool,
        child: GestureDetector(
        onPanUpdate: (d) {
          setState(() => s.position += d.delta);
        },
        onPanEnd: (_) => _lib.saveNotebook(nb),
        child: Container(
          width: s.width,
          padding: EdgeInsets.all(isSticker ? 10 : 12),
          decoration: BoxDecoration(
            color: isText
                ? Colors.transparent
                : isSticker
                    ? colorFromInt(s.color).withValues(alpha: 0.14)
                    : colorFromInt(s.color, fallback: const Color(0xFFFFF3BF)),
            borderRadius: BorderRadius.circular(isSticker ? 999 : 8),
            border: isText
                ? Border.all(color: Colors.black12)
                : Border.all(
                    color: isSticker ? colorFromInt(s.color) : Colors.black12,
                  ),
            boxShadow: isText
                ? null
                : const [BoxShadow(color: Color(0x14000000), blurRadius: 8, offset: Offset(0, 3))],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    isChecklist
                        ? Icons.check_box_outlined
                        : isSticker
                            ? Icons.star_border_rounded
                            : isText
                                ? Icons.title_rounded
                                : Icons.sticky_note_2_outlined,
                    size: 12,
                    color: isDarkPaper && isText ? Colors.white60 : Colors.black54,
                  ),
                  const Spacer(),
                  InkWell(
                    onTap: () {
                      setState(() => s.handwriting = !s.handwriting);
                      _lib.saveNotebook(nb);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Icon(
                        Icons.history_edu_rounded,
                        size: 12,
                        color: s.handwriting ? AppTheme.brand : Colors.black38,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: () {
                      _recordUndo();
                      _page.stickies.remove(s);
                      _lib.saveNotebook(nb);
                    },
                    child: Icon(Icons.close_rounded, size: 12, color: isDarkPaper && isText ? Colors.white60 : Colors.black45),
                  ),
                ],
              ),
              if (imgBytes != null && imgBytes.isNotEmpty) ...[
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.memory(imgBytes, fit: BoxFit.contain, height: 150),
                ),
              ],
              if (isChecklist) ...[
                const SizedBox(height: 4),
                for (var li = 0; li < lines.length; li++)
                  InkWell(
                    onTap: () {
                      final line = lines[li];
                      if (line.startsWith('[x] ')) {
                        lines[li] = '[ ] ${line.substring(4)}';
                      } else if (line.startsWith('[ ] ')) {
                        lines[li] = '[x] ${line.substring(4)}';
                      } else {
                        lines[li] = '[x] $line';
                      }
                      s.text = lines.join('\n');
                      _lib.recordStudyMark(1);
                      _lib.saveNotebook(nb);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          Icon(
                            lines[li].startsWith('[x]') ? Icons.check_box_outlined : Icons.crop_square_rounded,
                            size: 14,
                            color: lines[li].startsWith('[x]') ? AppTheme.secondary : Colors.black54,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              lines[li].replaceFirst(RegExp(r'^\[[ x]\]\s*'), ''),
                              style: TextStyle(
                                fontSize: 13,
                                decoration: lines[li].startsWith('[x]') ? TextDecoration.lineThrough : null,
                                color: const Color(0xFF0F172A),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ] else ...[
                const SizedBox(height: 4),
                TextFormField(
                  key: ValueKey('nb_box_${s.id}'),
                  initialValue: s.text,
                  maxLines: null,
                  style: TextStyle(
                    fontFamily: s.handwriting ? 'Source Serif 4' : 'Inter',
                    fontSize: isSticker ? 13.5 : 13.5,
                    fontWeight: isSticker ? FontWeight.w700 : FontWeight.w400,
                    height: 1.45,
                    color: (isText && isDarkPaper)
                        ? Colors.white
                        : isSticker
                            ? colorFromInt(s.color)
                            : const Color(0xFF0F172A),
                  ),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    isDense: true,
                    hintText: 'Write notes (use "Term :: Def" for flashcards)...',
                    contentPadding: EdgeInsets.zero,
                  ),
                  onChanged: (v) {
                    s.text = v;
                    _lib.saveNotebook(nb, notify: false);
                  },
                ),
              ],
            ],
          ),
        ),
      ),
        ),
    );
  }
}

// ---------------------------------------------------------------------------
// Paper Pattern & Notebook Ink Painters
// ---------------------------------------------------------------------------

class _PaperPatternPainter extends CustomPainter {
  final PaperPattern pattern;
  final NotebookRuling ruling;
  final bool isDarkPaper;
  final double previewScale;

  _PaperPatternPainter({
    required this.pattern,
    required this.ruling,
    required this.isDarkPaper,
    this.previewScale = 1.0,
  });

  double get _spacing {
    switch (ruling) {
      case NotebookRuling.narrow:
        return 22 * previewScale;
      case NotebookRuling.college:
        return 30 * previewScale;
      case NotebookRuling.wide:
        return 40 * previewScale;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final lineColor = isDarkPaper ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0);
    final accentRed = isDarkPaper ? const Color(0xFF7F1D1D) : const Color(0xFFFCA5A5);
    final step = _spacing;
    final p = Paint()..color = lineColor..strokeWidth = 1;

    if (pattern == PaperPattern.ruled || pattern == PaperPattern.cornell) {
      final startY = pattern == PaperPattern.cornell ? 90 * previewScale : 60 * previewScale;
      for (var y = startY; y < size.height - 20 * previewScale; y += step) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
      }
      final marginX = (pattern == PaperPattern.cornell ? 200 : 88) * previewScale;
      canvas.drawLine(
        Offset(marginX, 0),
        Offset(marginX, size.height),
        Paint()..color = accentRed..strokeWidth = 1.2,
      );
      if (pattern == PaperPattern.cornell) {
        final sumY = size.height - 160 * previewScale;
        canvas.drawLine(
          Offset(0, sumY),
          Offset(size.width, sumY),
          Paint()..color = accentRed..strokeWidth = 1.2,
        );
      }
    } else if (pattern == PaperPattern.grid || pattern == PaperPattern.graph) {
      final gStep = pattern == PaperPattern.graph ? step * 0.75 : step;
      for (var x = gStep; x < size.width; x += gStep) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), p);
      }
      for (var y = gStep; y < size.height; y += gStep) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
      }
    } else if (pattern == PaperPattern.dotted) {
      final dotP = Paint()..color = isDarkPaper ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
      for (var x = step; x < size.width; x += step) {
        for (var y = step; y < size.height; y += step) {
          canvas.drawCircle(Offset(x, y), 1.2 * previewScale.clamp(0.6, 1.0), dotP);
        }
      }
    }

    // Spiral rings on left margin (when full scale)
    if (previewScale >= 0.9) {
      final ringP = Paint()..color = isDarkPaper ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
      for (var y = 42.0; y < size.height - 24; y += 38) {
        canvas.drawCircle(Offset(18, y), 5.5, ringP);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PaperPatternPainter old) =>
      old.pattern != pattern || old.ruling != ruling || old.isDarkPaper != isDarkPaper;
}

class _NotebookInkPainter extends CustomPainter {
  final List<NotebookStroke> strokes;
  final List<NotebookShape> shapes;
  final InkPathCache cache;
  final bool darkBackground;

  _NotebookInkPainter({
    required this.strokes,
    required this.shapes,
    required this.cache,
    this.darkBackground = false,
    super.repaint,
  });

  void _drawStroke(Canvas canvas, NotebookStroke s) {
    if (s.points.isEmpty) return;
    final alpha = s.highlighter
        ? 0.34
        : s.tip == 'pencil'
            ? 0.72
            : s.tip == 'marker'
                ? 0.85
                : 1.0;
    final color = s.ink.withValues(alpha: alpha);
    if (s.points.length == 1) {
      canvas.drawCircle(
        s.points[0].offset,
        s.width * 0.5,
        Paint()
          ..color = color
          ..style = PaintingStyle.fill,
      );
      return;
    }
    final pts = s.points.map((p) => p.offset).toList();
    final pressures = s.points.map((p) => p.pressure).toList();
    final hasPressure = !s.highlighter &&
        pressures.any((p) => (p - 0.5).abs() > 0.001);
    if (hasPressure) {
      final path = cache.fetch(
        '${s.id}_taper',
        () => buildTaperedInkPath(
          pts,
          width: s.width,
          pressures: pressures,
        ),
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = s.ink.withValues(alpha: alpha)
          ..style = PaintingStyle.fill,
      );
      return;
    }
    final path = cache.fetch(
      s.id,
      () => buildSmoothInkPath(pts),
    );
    final paint = Paint()
      ..color = color
      ..strokeWidth = s.width
      ..style = PaintingStyle.stroke
      ..strokeCap = (s.tip == 'marker' || s.highlighter)
          ? StrokeCap.square
          : StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (s.highlighter && !darkBackground) {
      paint.blendMode = BlendMode.multiply;
    }
    canvas.drawPath(path, paint);
  }

  void _drawShape(
    Canvas canvas,
    ShapeKind kind,
    Offset a,
    Offset b,
    Color c,
    double w,
  ) {
    final paint = Paint()
      ..color = c
      ..strokeWidth = w
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    switch (kind) {
      case ShapeKind.rectangle:
        canvas.drawRect(Rect.fromPoints(a, b), paint);
        break;
      case ShapeKind.circle:
        canvas.drawOval(Rect.fromPoints(a, b), paint);
        break;
      case ShapeKind.line:
        canvas.drawLine(a, b, paint);
        break;
      case ShapeKind.arrow:
        canvas.drawLine(a, b, paint);
        final angle = math.atan2(b.dy - a.dy, b.dx - a.dx);
        const len = 14.0;
        canvas.drawLine(
          b,
          b - Offset(math.cos(angle - 0.45), math.sin(angle - 0.45)) * len,
          paint,
        );
        canvas.drawLine(
          b,
          b - Offset(math.cos(angle + 0.45), math.sin(angle + 0.45)) * len,
          paint,
        );
        break;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in strokes) {
      _drawStroke(canvas, s);
    }
    for (final sh in shapes) {
      _drawShape(canvas, sh.kind, sh.start, sh.end, sh.ink, sh.width);
    }
  }

  @override
  bool shouldRepaint(covariant _NotebookInkPainter old) =>
      old.cache != cache ||
      old.darkBackground != darkBackground ||
      !sameNotebookStrokes(old.strokes, strokes) ||
      !sameNotebookShapes(old.shapes, shapes);
}
