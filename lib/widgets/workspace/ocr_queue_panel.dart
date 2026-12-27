import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../models/app_models.dart';
import '../../services/ocr_service.dart';
import '../../theme/app_theme.dart';

Future<void> showOcrQueuePanel(
  BuildContext context, {
  required Matter matter,
  required MatterDoc? activeDoc,
  required Future<Uint8List?> Function(String docId, int page) renderPagePng,
  required void Function(String docId, int page, OcrPageResult result)
      onPageResult,
}) {
  OcrService.instance.init();
  return showDialog<void>(
    context: context,
    builder: (ctx) => _OcrQueueDialog(
      matter: matter,
      activeDoc: activeDoc,
      renderPagePng: renderPagePng,
      onPageResult: onPageResult,
    ),
  );
}

class _OcrQueueDialog extends StatefulWidget {
  final Matter matter;
  final MatterDoc? activeDoc;
  final Future<Uint8List?> Function(String docId, int page) renderPagePng;
  final void Function(String docId, int page, OcrPageResult result)
      onPageResult;

  const _OcrQueueDialog({
    required this.matter,
    required this.activeDoc,
    required this.renderPagePng,
    required this.onPageResult,
  });

  @override
  State<_OcrQueueDialog> createState() => _OcrQueueDialogState();
}

class _OcrQueueDialogState extends State<_OcrQueueDialog> {
  final _ocr = OcrService.instance;

  @override
  void initState() {
    super.initState();
    _ocr.addListener(_onChanged);
  }

  @override
  void dispose() {
    _ocr.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  String _docName(String docId) {
    final doc = widget.matter.docs.where((d) => d.id == docId).firstOrNull;
    return doc?.shortName ?? doc?.name ?? docId;
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'done':
        return AppTheme.secondary;
      case 'running':
        return AppTheme.brand;
      case 'failed':
        return const Color(0xFFDC2626);
      default:
        return context.textMuted;
    }
  }

  @override
  Widget build(BuildContext context) {
    final jobs = _ocr.jobs.where((j) => j.matterId == widget.matter.id).toList();
    final active = widget.activeDoc;

    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.document_scanner_outlined,
              size: 18, color: AppTheme.brand),
          const SizedBox(width: 8),
          const Expanded(child: Text('OCR Queue')),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: _ocr.hasBackend
                  ? AppTheme.secondary.withValues(alpha: 0.14)
                  : const Color(0xFFF59E0B).withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              _ocr.hasBackend ? _ocr.backend.name : 'No worker loaded',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: _ocr.hasBackend
                    ? AppTheme.secondary
                    : const Color(0xFFD97706),
              ),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!_ocr.hasBackend)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: context.surface2,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: context.border),
                ),
                child: Text(
                  'Pages without text can still be queued now. To run OCR locally, vendor tesseract.js under web/ocr/ (or attach a native Vision/ML Kit backend).',
                  style: TextStyle(fontSize: 11.5, color: context.textSoft),
                ),
              ),
            Row(
              children: [
                Text(
                  'Language:',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: context.textSoft,
                  ),
                ),
                const SizedBox(width: 8),
                DropdownButton<String>(
                  value: _ocr.language,
                  isDense: true,
                  items: const [
                    DropdownMenuItem(value: 'eng', child: Text('English (eng)')),
                    DropdownMenuItem(value: 'hin', child: Text('Hindi (hin)')),
                    DropdownMenuItem(value: 'spa', child: Text('Spanish (spa)')),
                    DropdownMenuItem(value: 'fra', child: Text('French (fra)')),
                    DropdownMenuItem(value: 'deu', child: Text('German (deu)')),
                  ],
                  onChanged: (v) {
                    if (v != null) _ocr.setLanguage(v);
                  },
                ),
                const Spacer(),
                if (active != null)
                  OutlinedButton.icon(
                    onPressed: () {
                      final added = _ocr.enqueueEmptyPages(widget.matter, active);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            added > 0
                                ? 'Queued $added empty page(s) in ${active.name}.'
                                : 'All pages already have text or are queued.',
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.playlist_add_rounded, size: 15),
                    label: const Text('Queue empty', style: TextStyle(fontSize: 12)),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Text(
                  '${jobs.where((j) => j.status == 'queued').length} queued · '
                  '${jobs.where((j) => j.status == 'done').length} done',
                  style: TextStyle(fontSize: 11.5, color: context.textMuted),
                ),
                const Spacer(),
                if (active != null && jobs.any((j) => j.status == 'queued' || j.status == 'running'))
                  TextButton(
                    onPressed: () => _ocr.cancelDocument(active.id),
                    child: const Text('Cancel', style: TextStyle(fontSize: 11.5)),
                  ),
                TextButton(
                  onPressed: _ocr.clearCompleted,
                  child: const Text('Clear done', style: TextStyle(fontSize: 11.5)),
                ),
                const SizedBox(width: 6),
                FilledButton.icon(
                  onPressed: _ocr.hasBackend && !_ocr.isRunning && _ocr.queuedCount > 0
                      ? () => _ocr.processQueue(
                            renderPagePng: widget.renderPagePng,
                            onPageResult: widget.onPageResult,
                          )
                      : null,
                  icon: Icon(
                    _ocr.isRunning ? Icons.hourglass_top_rounded : Icons.play_arrow_rounded,
                    size: 15,
                  ),
                  label: Text(_ocr.isRunning ? 'Running…' : 'Run OCR',
                      style: const TextStyle(fontSize: 12)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240),
              child: jobs.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Center(
                        child: Text(
                          'No OCR jobs queued for this matter.',
                          style: TextStyle(fontSize: 12, color: context.textMuted),
                        ),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: jobs.length,
                      separatorBuilder: (_, _) =>
                          Divider(height: 1, color: context.border),
                      itemBuilder: (_, i) {
                        final j = jobs[i];
                        return ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                          title: Text(
                            '${_docName(j.docId)} · p. ${j.page}',
                            style: const TextStyle(fontSize: 12.5),
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            j.error != null ? '${j.status}: ${j.error}' : '${j.language} · ${j.status}',
                            style: TextStyle(
                              fontSize: 11,
                              color: _statusColor(j.status),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: j.status == 'running'
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : Icon(
                                  j.status == 'done'
                                      ? Icons.check_circle_outline_rounded
                                      : j.status == 'failed'
                                          ? Icons.error_outline_rounded
                                          : Icons.schedule_rounded,
                                  size: 16,
                                  color: _statusColor(j.status),
                                ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
