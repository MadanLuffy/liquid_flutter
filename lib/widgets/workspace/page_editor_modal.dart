import 'dart:convert';
import 'dart:typed_data';

import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';

import '../../models/app_models.dart';
import '../../services/library_service.dart';
import '../../services/pdf_service.dart';
import '../../services/storage_service.dart';
import '../../theme/app_theme.dart';

Future<void> showPageEditorModal(
  BuildContext context, {
  required Matter matter,
  required MatterDoc doc,
  required VoidCallback onUpdated,
  VoidCallback? onBeforeEdit,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => _PageEditorDialog(
      matter: matter,
      doc: doc,
      onUpdated: onUpdated,
      onBeforeEdit: onBeforeEdit,
    ),
  );
}

class _PageEditorDialog extends StatefulWidget {
  final Matter matter;
  final MatterDoc doc;
  final VoidCallback onUpdated;
  final VoidCallback? onBeforeEdit;

  const _PageEditorDialog({
    required this.matter,
    required this.doc,
    required this.onUpdated,
    this.onBeforeEdit,
  });

  @override
  State<_PageEditorDialog> createState() => _PageEditorDialogState();
}

class _PageEditorDialogState extends State<_PageEditorDialog> {
  final Set<int> _selected = <int>{};
  String _sideTool = 'bates'; // 'bates' | 'labels' | 'merge'
  late final TextEditingController _batesPrefixCtrl;
  late final TextEditingController _batesStartCtrl;
  int _batesDigits = 6;
  bool _showHidden = true;

  final Map<int, Future<RenderedPage>> _thumbFutures = {};

  @override
  void initState() {
    super.initState();
    _batesPrefixCtrl = TextEditingController(text: widget.doc.batesPrefix ?? 'APEX-');
    _batesStartCtrl = TextEditingController(text: '${widget.doc.batesStart ?? 1}');
    _batesDigits = widget.doc.batesDigits;
    _ensureOrder();
  }

  @override
  void dispose() {
    _batesPrefixCtrl.dispose();
    _batesStartCtrl.dispose();
    super.dispose();
  }

  void _ensureOrder() {
    if (widget.doc.pageOrder.isEmpty) {
      widget.doc.pageOrder = List<int>.generate(
        widget.doc.pageCount.clamp(1, 500),
        (i) => i + 1,
      );
    }
  }

  List<int> get _allOrderedPages {
    _ensureOrder();
    return _showHidden
        ? widget.doc.pageOrder
        : widget.doc.pageOrder.where((p) => !widget.doc.hiddenPages.contains(p)).toList();
  }

  Future<void> _save() async {
    await LibraryService.instance.saveMatter(widget.matter);
    widget.onUpdated();
    if (mounted) setState(() {});
  }

  void _recordBeforeEdit() => widget.onBeforeEdit?.call();

  void _rotateSelected(int delta) {
    if (_selected.isEmpty) return;
    _recordBeforeEdit();
    for (final p in _selected) {
      final cur = widget.doc.pageRotations[p] ?? 0;
      widget.doc.pageRotations[p] = ((cur + delta) % 360 + 360) % 360;
    }
    _save();
  }

  void _toggleHideSelected() {
    if (_selected.isEmpty) return;
    _recordBeforeEdit();
    for (final p in _selected) {
      if (widget.doc.hiddenPages.contains(p)) {
        widget.doc.hiddenPages.remove(p);
      } else {
        widget.doc.hiddenPages.add(p);
      }
    }
    _save();
  }

  void _moveSelected(int dir) {
    if (_selected.length != 1) return;
    _ensureOrder();
    final page = _selected.first;
    final idx = widget.doc.pageOrder.indexOf(page);
    if (idx < 0) return;
    final next = idx + dir;
    if (next < 0 || next >= widget.doc.pageOrder.length) return;
    _recordBeforeEdit();
    widget.doc.pageOrder.removeAt(idx);
    widget.doc.pageOrder.insert(next, page);
    _save();
  }

  void _insertBlankPage() {
    _ensureOrder();
    _recordBeforeEdit();
    widget.doc.pageCount += 1;
    final newPage = widget.doc.pageCount;
    widget.doc.pageTexts[newPage] = '(Blank inserted page $newPage)';
    if (_selected.length == 1) {
      final idx = widget.doc.pageOrder.indexOf(_selected.first);
      widget.doc.pageOrder.insert(idx >= 0 ? idx + 1 : widget.doc.pageOrder.length, newPage);
    } else {
      widget.doc.pageOrder.add(newPage);
    }
    _selected
      ..clear()
      ..add(newPage);
    _save();
  }

  void _duplicateSelected() {
    if (_selected.length != 1) return;
    _ensureOrder();
    final srcPage = _selected.first;
    _recordBeforeEdit();
    widget.doc.pageCount += 1;
    final newPage = widget.doc.pageCount;
    widget.doc.pageTexts[newPage] = widget.doc.pageTexts[srcPage] ?? '';
    final srcLines = widget.doc.pageTextLines[srcPage];
    if (srcLines != null && srcLines.isNotEmpty) {
      widget.doc.pageTextLines[newPage] = [
        for (final l in srcLines) DocTextLine.fromJson(l.toJson())!,
      ];
    }
    if (widget.doc.pageRotations.containsKey(srcPage)) {
      widget.doc.pageRotations[newPage] = widget.doc.pageRotations[srcPage]!;
    }
    final idx = widget.doc.pageOrder.indexOf(srcPage);
    widget.doc.pageOrder.insert(
      idx >= 0 ? idx + 1 : widget.doc.pageOrder.length,
      newPage,
    );
    _selected
      ..clear()
      ..add(newPage);
    _save();
  }

  void _deleteSelected() {
    if (_selected.isEmpty) return;
    _ensureOrder();
    if (_selected.length >= widget.doc.pageOrder.length) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cannot delete every page in a document.')),
      );
      return;
    }
    _recordBeforeEdit();
    widget.doc.pageOrder.removeWhere(_selected.contains);
    widget.doc.hiddenPages.removeWhere(_selected.contains);
    _selected.clear();
    _save();
  }

  Future<void> _splitToNewDoc() async {
    if (_selected.isEmpty) return;
    _recordBeforeEdit();
    final picked = _selected.toList()..sort();
    final texts = <int, String>{};
    final lines = <int, List<DocTextLine>>{};
    for (var i = 0; i < picked.length; i++) {
      texts[i + 1] = widget.doc.pageTexts[picked[i]] ?? '';
      final srcLines = widget.doc.pageTextLines[picked[i]];
      if (srcLines != null && srcLines.isNotEmpty) {
        lines[i + 1] = [
          for (final l in srcLines) DocTextLine.fromJson(l.toJson())!,
        ];
      }
    }
    final splitDoc = MatterDoc(
      id: newId('d_'),
      name: '${widget.doc.name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '')} (pp. ${picked.join(', ')})',
      kind: widget.doc.kind,
      source: widget.doc.source,
      pageCount: picked.length,
      importedAt: nowMs(),
      pageTexts: texts,
      pageTextLines: lines,
    );
    final raw = LibraryService.instance.pdfBytesFor(widget.doc);
    if (raw != null) {
      await StorageService.instance.setBytes(splitDoc.pdfKey, raw);
    }
    widget.matter.docs.add(splitDoc);
    await _save();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Split ${picked.length} page(s) into "${splitDoc.name}".')),
      );
    }
  }

  Future<void> _mergeDoc(MatterDoc other) async {
    _ensureOrder();
    _recordBeforeEdit();
    final baseCount = widget.doc.pageCount;
    for (var i = 1; i <= other.pageCount; i++) {
      final np = baseCount + i;
      widget.doc.pageTexts[np] = other.pageTexts[i] ?? 'Merged from ${other.name}, p. $i';
      final otherLines = other.pageTextLines[i];
      if (otherLines != null && otherLines.isNotEmpty) {
        widget.doc.pageTextLines[np] = [
          for (final l in otherLines) DocTextLine.fromJson(l.toJson())!,
        ];
      }
      widget.doc.pageOrder.add(np);
    }
    widget.doc.pageCount += other.pageCount;
    await _save();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Appended ${other.pageCount} page(s) from ${other.name}.')),
      );
    }
  }

  void _applyBates() {
    _recordBeforeEdit();
    widget.doc.batesPrefix = _batesPrefixCtrl.text.trim();
    widget.doc.batesStart = int.tryParse(_batesStartCtrl.text.trim()) ?? 1;
    widget.doc.batesDigits = _batesDigits;
    _save();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Bates numbering updated.')),
    );
  }

  void _clearBates() {
    _recordBeforeEdit();
    widget.doc.batesPrefix = null;
    widget.doc.batesStart = null;
    _save();
  }

  Future<void> _extractText() async {
    final buf = StringBuffer();
    for (final p in widget.doc.visiblePages) {
      final lbl = widget.doc.pageLabelFor(p);
      final bates = widget.doc.batesFor(p);
      buf.writeln('--- Page $p${lbl != null ? " ($lbl)" : ""}${bates != null ? " [$bates]" : ""} ---');
      buf.writeln(widget.doc.pageTexts[p] ?? '');
      buf.writeln();
    }
    await FileSaver.instance.saveFile(
      name: '${widget.doc.name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '')}-text',
      bytes: Uint8List.fromList(utf8.encode(buf.toString())),
      fileExtension: 'txt',
      mimeType: MimeType.text,
    );
  }

  Future<RenderedPage>? _thumbFor(int page) {
    final bytes = LibraryService.instance.pdfBytesFor(widget.doc);
    if (bytes == null || bytes.isEmpty || page > widget.doc.pageCount) return null;
    return _thumbFutures.putIfAbsent(
      page,
      () => PdfService.instance.renderPage(widget.doc.id, bytes, page, targetWidth: 260),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = _allOrderedPages;
    final otherDocs = widget.matter.docs.where((d) => d.id != widget.doc.id).toList();
    final previewNum = (int.tryParse(_batesStartCtrl.text.trim()) ?? 1)
        .toString()
        .padLeft(_batesDigits, '0');
    final previewBates = '${_batesPrefixCtrl.text.trim()}$previewNum';

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1080, maxHeight: 740),
        child: Container(
          decoration: BoxDecoration(
            color: context.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: context.border),
            boxShadow: const [BoxShadow(color: Color(0x30000000), blurRadius: 36, offset: Offset(0, 18))],
          ),
          child: Column(
            children: [
              // Header
              Container(
                padding: const EdgeInsets.fromLTRB(20, 14, 14, 14),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: context.border)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.grid_view_rounded, size: 18, color: AppTheme.brand),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Page editor — ${widget.doc.name}',
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: context.textPrimary),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            '${widget.doc.visiblePages.length} visible · ${widget.doc.hiddenPages.length} hidden · ${_selected.length} selected',
                            style: TextStyle(fontSize: 12, color: context.textSoft),
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _extractText,
                      icon: const Icon(Icons.article_outlined, size: 14),
                      label: const Text('Extract text'),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded, size: 18),
                    ),
                  ],
                ),
              ),
              // Action Toolbar
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: context.surface2,
                  border: Border(bottom: BorderSide(color: context.border)),
                ),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _toolBtn(
                      Icons.check_box_outlined,
                      _selected.length == pages.length ? 'Clear' : 'Select all',
                      () => setState(() {
                        if (_selected.length == pages.length) {
                          _selected.clear();
                        } else {
                          _selected
                            ..clear()
                            ..addAll(pages);
                        }
                      }),
                    ),
                    _toolBtn(Icons.rotate_left_rounded, 'Rotate L', () => _rotateSelected(-90),
                        enabled: _selected.isNotEmpty),
                    _toolBtn(Icons.rotate_right_rounded, 'Rotate R', () => _rotateSelected(90),
                        enabled: _selected.isNotEmpty),
                    _toolBtn(Icons.arrow_back_rounded, 'Earlier', () => _moveSelected(-1),
                        enabled: _selected.length == 1),
                    _toolBtn(Icons.arrow_forward_rounded, 'Later', () => _moveSelected(1),
                        enabled: _selected.length == 1),
                    _toolBtn(Icons.visibility_off_outlined, 'Hide / Restore', _toggleHideSelected,
                        enabled: _selected.isNotEmpty),
                    _toolBtn(Icons.add_box_outlined, 'Insert blank', _insertBlankPage),
                    _toolBtn(Icons.copy_all_outlined, 'Duplicate', _duplicateSelected,
                        enabled: _selected.length == 1),
                    _toolBtn(Icons.delete_outline_rounded, 'Delete', _deleteSelected,
                        enabled: _selected.isNotEmpty),
                    _toolBtn(Icons.content_cut_rounded, 'Split to new doc', _splitToNewDoc,
                        enabled: _selected.isNotEmpty),
                    const SizedBox(width: 8),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Checkbox(
                          value: _showHidden,
                          onChanged: (v) => setState(() => _showHidden = v ?? true),
                          visualDensity: VisualDensity.compact,
                        ),
                        Text('Show hidden', style: TextStyle(fontSize: 12, color: context.textSoft)),
                      ],
                    ),
                  ],
                ),
              ),
              // Main body: thumbnails + right tool drawer (Bates / Labels / Merge)
              Expanded(
                child: Row(
                  children: [
                    Expanded(
                      child: GridView.builder(
                        padding: const EdgeInsets.all(16),
                        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 190,
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 14,
                          childAspectRatio: 0.72,
                        ),
                        itemCount: pages.length,
                        itemBuilder: (context, index) {
                          final p = pages[index];
                          final isSel = _selected.contains(p);
                          final isHidden = widget.doc.hiddenPages.contains(p);
                          final rot = widget.doc.pageRotations[p] ?? 0;
                          final bates = widget.doc.batesFor(p);
                          final lbl = widget.doc.pageLabelFor(p);
                          final snippet = widget.doc.pageTexts[p] ?? '';
                          final future = _thumbFor(p);

                          return GestureDetector(
                            onTap: () => setState(() {
                              if (isSel) {
                                _selected.remove(p);
                              } else {
                                _selected.add(p);
                              }
                            }),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 120),
                              decoration: BoxDecoration(
                                color: context.cardBg,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: isSel ? AppTheme.brand : context.border,
                                  width: isSel ? 2 : 1,
                                ),
                              ),
                              child: Column(
                                children: [
                                  Expanded(
                                    child: ClipRRect(
                                      borderRadius: const BorderRadius.vertical(top: Radius.circular(9)),
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          Opacity(
                                            opacity: isHidden ? 0.35 : 1,
                                            child: RotatedBox(
                                              quarterTurns: (rot ~/ 90) % 4,
                                              child: future != null
                                                  ? FutureBuilder<RenderedPage>(
                                                      future: future,
                                                      builder: (ctx, snap) {
                                                        if (snap.hasData) {
                                                          return Image.memory(
                                                            snap.data!.bytes,
                                                            fit: BoxFit.contain,
                                                          );
                                                        }
                                                        return _textFallbackThumb(context, p, snippet);
                                                      },
                                                    )
                                                  : _textFallbackThumb(context, p, snippet),
                                            ),
                                          ),
                                          if (isHidden)
                                            Center(
                                              child: Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                                decoration: BoxDecoration(
                                                  color: Colors.black87,
                                                  borderRadius: BorderRadius.circular(999),
                                                ),
                                                child: const Text(
                                                  'HIDDEN',
                                                  style: TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          if (isSel)
                                            Positioned(
                                              top: 6,
                                              right: 6,
                                              child: Container(
                                                width: 22,
                                                height: 22,
                                                decoration: const BoxDecoration(
                                                  color: AppTheme.brand,
                                                  shape: BoxShape.circle,
                                                ),
                                                child: const Icon(Icons.check_rounded, size: 13, color: Colors.white),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                    decoration: BoxDecoration(
                                      border: Border(top: BorderSide(color: context.border)),
                                    ),
                                    child: Row(
                                      children: [
                                        Text(
                                          lbl != null ? 'p. $lbl (#$p)' : 'Page $p',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: context.textPrimary,
                                          ),
                                        ),
                                        const Spacer(),
                                        if (bates != null)
                                          Text(
                                            bates,
                                            style: const TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w700,
                                              color: AppTheme.brand,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    // Right Panel: Bates / Page Labels / Merge
                    Container(
                      width: 310,
                      decoration: BoxDecoration(
                        color: context.surface2,
                        border: Border(left: BorderSide(color: context.border)),
                      ),
                      child: Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(10),
                            child: Container(
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                color: context.surface,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: context.border),
                              ),
                              child: Row(
                                children: [
                                  for (final opt in const [('bates', 'Bates'), ('labels', 'Labels'), ('merge', 'Merge')])
                                    Expanded(
                                      child: GestureDetector(
                                        onTap: () => setState(() => _sideTool = opt.$1),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(vertical: 6),
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: _sideTool == opt.$1 ? AppTheme.brand : Colors.transparent,
                                            borderRadius: BorderRadius.circular(7),
                                          ),
                                          child: Text(
                                            opt.$2,
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: _sideTool == opt.$1 ? Colors.white : context.textSoft,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          Expanded(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
                              child: _sideTool == 'bates'
                                  ? _buildBatesPanel(previewBates)
                                  : _sideTool == 'labels'
                                      ? _buildLabelsPanel()
                                      : _buildMergePanel(otherDocs),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _textFallbackThumb(BuildContext context, int p, String snippet) {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'PAGE $p',
            style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: Text(
              snippet.isEmpty ? 'Document page $p' : snippet,
              maxLines: 8,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 9.5, height: 1.35, color: Color(0xFF1E293B)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBatesPanel(String previewBates) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Bates numbering', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: context.textPrimary)),
        const SizedBox(height: 6),
        Text(
          'Stamp sequential Bates numbers across visible pages of this document.',
          style: TextStyle(fontSize: 12, color: context.textSoft),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _batesPrefixCtrl,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(labelText: 'Prefix (e.g. APEX-)'),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _batesStartCtrl,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Start #'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<int>(
                initialValue: _batesDigits,
                decoration: const InputDecoration(labelText: 'Digits'),
                items: const [
                  DropdownMenuItem(value: 4, child: Text('4 (0001)')),
                  DropdownMenuItem(value: 5, child: Text('5 (00001)')),
                  DropdownMenuItem(value: 6, child: Text('6 (000001)')),
                  DropdownMenuItem(value: 8, child: Text('8')),
                ],
                onChanged: (v) => setState(() => _batesDigits = v ?? 6),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: context.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: context.border),
          ),
          child: Row(
            children: [
              Text('Preview:', style: TextStyle(fontSize: 12, color: context.textSoft)),
              const Spacer(),
              Text(
                previewBates,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.brand),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _applyBates,
          child: const Text('Apply Bates range'),
        ),
        const SizedBox(height: 6),
        OutlinedButton(
          onPressed: _clearBates,
          child: const Text('Clear Bates'),
        ),
      ],
    );
  }

  Widget _buildLabelsPanel() {
    final labels = widget.doc.pageLabels;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('Logical page labels',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: context.textPrimary)),
            ),
            TextButton.icon(
              onPressed: () {
                _recordBeforeEdit();
                labels.add(PageLabelRange(
                  startPage: labels.isEmpty ? 1 : (labels.last.startPage + 1),
                  style: 'D',
                  prefix: '',
                  start: 1,
                ));
                _save();
              },
              icon: const Icon(Icons.add_rounded, size: 14),
              label: const Text('Add'),
            ),
          ],
        ),
        Text(
          'Map physical pages to front-matter numerals (i, ii, iii) or exhibit prefixes.',
          style: TextStyle(fontSize: 12, color: context.textSoft),
        ),
        const SizedBox(height: 10),
        if (labels.isEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: context.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: context.border),
            ),
            child: Text(
              'No custom label ranges yet. Click "+ Add" to start numbering from any page.',
              style: TextStyle(fontSize: 12, color: context.textSoft),
            ),
          ),
        for (var i = 0; i < labels.length; i++)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: context.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: context.border),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Text('From physical page', style: TextStyle(fontSize: 11.5, color: context.textSoft)),
                    const Spacer(),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        _recordBeforeEdit();
                        labels.removeAt(i);
                        _save();
                      },
                      icon: const Icon(Icons.delete_outline_rounded, size: 14),
                    ),
                  ],
                ),
                Row(
                  children: [
                    SizedBox(
                      width: 64,
                      child: TextFormField(
                        initialValue: '${labels[i].startPage}',
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(isDense: true, labelText: 'Page'),
                        onChanged: (v) {
                          _recordBeforeEdit();
                          labels[i].startPage = (int.tryParse(v) ?? 1).clamp(1, 9999);
                          _save();
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: labels[i].style,
                        isDense: true,
                        decoration: const InputDecoration(isDense: true, labelText: 'Style'),
                        items: const [
                          DropdownMenuItem(value: 'D', child: Text('1, 2, 3')),
                          DropdownMenuItem(value: 'r', child: Text('i, ii, iii')),
                          DropdownMenuItem(value: 'R', child: Text('I, II, III')),
                          DropdownMenuItem(value: 'a', child: Text('a, b, c')),
                          DropdownMenuItem(value: 'A', child: Text('A, B, C')),
                          DropdownMenuItem(value: '', child: Text('Prefix only')),
                        ],
                        onChanged: (v) {
                          _recordBeforeEdit();
                          labels[i].style = v ?? 'D';
                          _save();
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        initialValue: labels[i].prefix,
                        decoration: const InputDecoration(isDense: true, labelText: 'Prefix'),
                        onChanged: (v) {
                          _recordBeforeEdit();
                          labels[i].prefix = v;
                          _save();
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 64,
                      child: TextFormField(
                        initialValue: '${labels[i].start}',
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(isDense: true, labelText: 'Start #'),
                        onChanged: (v) {
                          _recordBeforeEdit();
                          labels[i].start = int.tryParse(v) ?? 1;
                          _save();
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildMergePanel(List<MatterDoc> otherDocs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Merge another document',
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: context.textPrimary)),
        const SizedBox(height: 6),
        Text(
          'Append pages from another file in this matter to the end of ${widget.doc.name}.',
          style: TextStyle(fontSize: 12, color: context.textSoft),
        ),
        const SizedBox(height: 12),
        if (otherDocs.isEmpty)
          Text(
            'Add a second PDF to this matter first to merge documents.',
            style: TextStyle(fontSize: 12, color: context.textSoft),
          )
        else
          for (final other in otherDocs)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.article_outlined, size: 16),
                title: Text(other.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${other.visiblePages.length} pages'),
                trailing: TextButton(
                  onPressed: () => _mergeDoc(other),
                  child: const Text('Append'),
                ),
              ),
            ),
      ],
    );
  }

  Widget _toolBtn(IconData icon, String label, VoidCallback onTap, {bool enabled = true}) {
    return OutlinedButton.icon(
      onPressed: enabled ? onTap : null,
      icon: Icon(icon, size: 13),
      label: Text(label, style: const TextStyle(fontSize: 12)),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        minimumSize: Size.zero,
      ),
    );
  }
}
