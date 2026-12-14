import 'package:flutter/material.dart';

import '../../models/app_models.dart';
import '../../services/export_service.dart';
import '../../services/library_service.dart';
import '../../theme/app_theme.dart';

class _BriefPassage {
  final String id;
  final String title;
  final String body;
  final String cite;
  final String tag;
  bool included = true;

  _BriefPassage({
    required this.id,
    required this.title,
    required this.body,
    required this.cite,
    required this.tag,
  });
}

Future<void> showExportBriefModal(
  BuildContext context, {
  required Matter matter,
  String initialFormat = 'html',
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => _ExportBriefDialog(matter: matter, initialFormat: initialFormat),
  );
}

class _ExportBriefDialog extends StatefulWidget {
  final Matter matter;
  final String initialFormat;

  const _ExportBriefDialog({required this.matter, required this.initialFormat});

  @override
  State<_ExportBriefDialog> createState() => _ExportBriefDialogState();
}

class _ExportBriefDialogState extends State<_ExportBriefDialog> {
  late final List<_BriefPassage> _passages;
  bool _includeConnections = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _passages = [];
    for (final e in widget.matter.excerpts) {
      final doc = widget.matter.docs.where((d) => d.id == e.docId).firstOrNull;
      final cite = LibraryService.instance.formatCitation(doc, e.page, fallbackDocName: e.docName);
      _passages.add(
        _BriefPassage(
          id: e.id,
          title: e.docName,
          body: e.displayText,
          cite: cite,
          tag: e.tag,
        ),
      );
    }
    for (final n in widget.matter.notes) {
      if (n.text.trim().isEmpty) continue;
      _passages.add(
        _BriefPassage(
          id: n.id,
          title: n.isFrame ? 'Section' : 'Note',
          body: n.text,
          cite: 'Workspace note',
          tag: n.tag,
        ),
      );
    }
  }

  List<({String title, String body, String cite})> get _selectedPassages => _passages
      .where((p) => p.included)
      .map((p) => (title: p.title, body: p.body, cite: p.cite))
      .toList();

  Future<void> _runExport(String format) async {
    setState(() => _busy = true);
    try {
      if (format == 'word') {
        await ExportService.instance.exportBriefWord(
          widget.matter,
          passages: _selectedPassages,
          includeConnections: _includeConnections,
        );
      } else if (format == 'pdf') {
        await ExportService.instance.exportMatterPdf(widget.matter);
      } else {
        await ExportService.instance.exportBriefHtml(
          widget.matter,
          passages: _selectedPassages,
          includeConnections: _includeConnections,
        );
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Exported brief (${format.toUpperCase()}).')),
        );
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760, maxHeight: 680),
        child: Container(
          decoration: BoxDecoration(
            color: context.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: context.border),
            boxShadow: const [BoxShadow(color: Color(0x30000000), blurRadius: 32, offset: Offset(0, 16))],
          ),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(20, 14, 14, 14),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.border))),
                child: Row(
                  children: [
                    const Icon(Icons.description_outlined, size: 18, color: AppTheme.brand),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Build brief / Word outline',
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: context.textPrimary)),
                          Text(
                            'Reorder or uncheck cards before exporting ${_selectedPassages.length} passages.',
                            style: TextStyle(fontSize: 12, color: context.textSoft),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded, size: 18),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _passages.isEmpty
                    ? Center(
                        child: Text(
                          'No excerpts or notes in this matter yet.',
                          style: TextStyle(fontSize: 13, color: context.textSoft),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: _passages.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (ctx, i) {
                          final p = _passages[i];
                          final spec = AppTheme.tagSpec(p.tag);
                          return Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: p.included ? context.cardBg : context.surface2,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: context.border),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Checkbox(
                                  value: p.included,
                                  onChanged: (v) => setState(() => p.included = v ?? true),
                                ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: spec.color.withValues(alpha: 0.14),
                                              borderRadius: BorderRadius.circular(999),
                                            ),
                                            child: Text(
                                              spec.label,
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w700,
                                                color: spec.color,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              p.cite,
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w600,
                                                color: context.textSoft,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        p.body.isEmpty ? p.title : p.body,
                                        maxLines: 3,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontSize: 13, color: context.textPrimary, height: 1.4),
                                      ),
                                    ],
                                  ),
                                ),
                                Column(
                                  children: [
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      onPressed: i > 0
                                          ? () => setState(() {
                                                final item = _passages.removeAt(i);
                                                _passages.insert(i - 1, item);
                                              })
                                          : null,
                                      icon: const Icon(Icons.arrow_upward_rounded, size: 14),
                                    ),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      onPressed: i < _passages.length - 1
                                          ? () => setState(() {
                                                final item = _passages.removeAt(i);
                                                _passages.insert(i + 1, item);
                                              })
                                          : null,
                                      icon: const Icon(Icons.arrow_downward_rounded, size: 14),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
                decoration: BoxDecoration(
                  color: context.surface2,
                  border: Border(top: BorderSide(color: context.border)),
                  borderRadius: const BorderRadius.vertical(bottom: Radius.circular(18)),
                ),
                child: Row(
                  children: [
                    Checkbox(
                      value: _includeConnections,
                      onChanged: (v) => setState(() => _includeConnections = v ?? true),
                    ),
                    Text('Include connections summary',
                        style: TextStyle(fontSize: 12.5, color: context.textPrimary)),
                    const Spacer(),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : () => _runExport('html'),
                      icon: const Icon(Icons.public_rounded, size: 14),
                      label: const Text('Print / Save HTML'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : () => _runExport('pdf'),
                      icon: const Icon(Icons.article_outlined, size: 14),
                      label: const Text('PDF Brief'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: _busy ? null : () => _runExport('word'),
                      icon: const Icon(Icons.download_rounded, size: 14),
                      label: const Text('Export Word (.doc)'),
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
}

Future<void> showExhibitListModal(
  BuildContext context, {
  required Matter matter,
  required void Function(String docId) onOpenDoc,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => _ExhibitListDialog(matter: matter, onOpenDoc: onOpenDoc),
  );
}

class _ExhibitListDialog extends StatefulWidget {
  final Matter matter;
  final void Function(String docId) onOpenDoc;

  const _ExhibitListDialog({required this.matter, required this.onOpenDoc});

  @override
  State<_ExhibitListDialog> createState() => _ExhibitListDialogState();
}

class _ExhibitListDialogState extends State<_ExhibitListDialog> {
  @override
  Widget build(BuildContext context) {
    final docs = widget.matter.docs;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780, maxHeight: 620),
        child: Container(
          decoration: BoxDecoration(
            color: context.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: context.border),
            boxShadow: const [BoxShadow(color: Color(0x30000000), blurRadius: 32, offset: Offset(0, 16))],
          ),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(20, 14, 14, 14),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.border))),
                child: Row(
                  children: [
                    const Icon(Icons.table_chart_outlined, size: 18, color: AppTheme.brand),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Exhibit list (${docs.length})',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: context.textPrimary),
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: () async {
                        await ExportService.instance.exportExhibitListWord(widget.matter);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Downloaded exhibit list (.doc).')),
                          );
                        }
                      },
                      icon: const Icon(Icons.download_rounded, size: 14),
                      label: const Text('Download Word'),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded, size: 18),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: docs.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (ctx, i) {
                    final doc = docs[i];
                    final pages = doc.visiblePages;
                    final b0 = pages.isNotEmpty ? doc.batesFor(pages.first) : null;
                    final b1 = pages.isNotEmpty ? doc.batesFor(pages.last) : null;
                    final batesRange = (b0 != null && b1 != null) ? '$b0 – $b1' : 'Not stamped';
                    final clipCount = widget.matter.excerpts.where((e) => e.docId == doc.id).length;

                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: context.cardBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: context.border),
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 96,
                            child: TextFormField(
                              initialValue: doc.exhibit ?? 'Ex. ${i + 1}',
                              decoration: const InputDecoration(
                                isDense: true,
                                labelText: 'Exhibit',
                              ),
                              onChanged: (v) {
                                doc.exhibit = v;
                                LibraryService.instance.saveMatter(widget.matter, notify: false);
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: InkWell(
                              onTap: () {
                                Navigator.of(context).pop();
                                widget.onOpenDoc(doc.id);
                              },
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    doc.name,
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.brand,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${pages.length} pages · Bates: $batesRange · $clipCount excerpts',
                                    style: TextStyle(fontSize: 12, color: context.textSoft),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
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
}
