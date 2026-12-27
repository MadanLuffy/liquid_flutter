import 'dart:convert';

import 'package:flutter/material.dart';

import '../../legal/redaction.dart';
import '../../models/app_models.dart';
import '../../services/storage_service.dart';
import '../../theme/app_theme.dart';

/// Persists and loads per-matter redaction marks via [StorageService].
class RedactionStore {
  RedactionStore._();

  static String _key(String matterId) => 'redactions_$matterId';

  static List<RedactionMark> load(String matterId) {
    final raw = StorageService.instance.getString(_key(matterId));
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .whereType<Map>()
          .map((e) => RedactionMark.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> save(String matterId, List<RedactionMark> marks) async {
    await StorageService.instance.setString(
      _key(matterId),
      jsonEncode(marks.map((m) => m.toJson()).toList()),
    );
  }
}

/// Interactive modal for adding, applying, previewing, and deleting legal
/// redaction marks on the active document page.
Future<void> showRedactionModal(
  BuildContext context, {
  required Matter matter,
  required MatterDoc doc,
  required int page,
  List<double>? initialRectNorm,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => _RedactionDialog(
      matter: matter,
      doc: doc,
      page: page,
      initialRectNorm: initialRectNorm,
    ),
  );
}

class _RedactionDialog extends StatefulWidget {
  final Matter matter;
  final MatterDoc doc;
  final int page;
  final List<double>? initialRectNorm;

  const _RedactionDialog({
    required this.matter,
    required this.doc,
    required this.page,
    this.initialRectNorm,
  });

  @override
  State<_RedactionDialog> createState() => _RedactionDialogState();
}

class _RedactionDialogState extends State<_RedactionDialog> {
  late List<RedactionMark> _marks;
  final _reasonCtrl = TextEditingController(text: 'Confidential');

  @override
  void initState() {
    super.initState();
    _marks = RedactionStore.load(widget.matter.id);
  }

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  Future<void> _persist() async {
    await RedactionStore.save(widget.matter.id, _marks);
    if (mounted) setState(() {});
  }

  Future<void> _addMark() async {
    final rect = (widget.initialRectNorm != null &&
            widget.initialRectNorm!.length >= 4)
        ? List<double>.of(widget.initialRectNorm!)
        : <double>[0.08, 0.2, 0.84, 0.08];
    _marks.insert(
      0,
      RedactionMark(
        id: newId('red_'),
        docId: widget.doc.id,
        page: widget.page,
        rectNorm: rect,
        reason: _reasonCtrl.text.trim().isEmpty
            ? 'Confidential'
            : _reasonCtrl.text.trim(),
        applied: true,
        createdAt: nowMs(),
      ),
    );
    await _persist();
  }

  @override
  Widget build(BuildContext context) {
    final pageMarks = _marks
        .where((m) => m.docId == widget.doc.id && m.page == widget.page)
        .toList();
    final maskedLines = applyRedactionsToLines(
      lines: widget.doc.pageTextLines[widget.page] ?? const [],
      redactions: _marks,
      docId: widget.doc.id,
      page: widget.page,
    );
    final redactedLineCount =
        maskedLines.where((l) => l.text == '[REDACTED]').length;

    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.visibility_off_outlined,
              size: 18, color: Color(0xFFDC2626)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Redactions · ${widget.doc.shortName ?? widget.doc.name} p. ${widget.page}',
              overflow: TextOverflow.ellipsis,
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
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _reasonCtrl,
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Redaction reason',
                      hintText: 'e.g. PII, SSN, Privilege',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _addMark,
                  icon: const Icon(Icons.add_rounded, size: 15),
                  label: Text(
                    widget.initialRectNorm != null
                        ? 'Redact selection'
                        : 'Add mark',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
            if (redactedLineCount > 0) ...[
              const SizedBox(height: 8),
              Text(
                '$redactedLineCount line(s) currently masked on this page for exports.',
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFFDC2626),
                ),
              ),
            ],
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: pageMarks.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Text(
                        'No redactions on this page yet. Select a region first or click "Add mark".',
                        style: TextStyle(fontSize: 12, color: context.textMuted),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: pageMarks.length,
                      separatorBuilder: (_, _) =>
                          Divider(height: 1, color: context.border),
                      itemBuilder: (_, i) {
                        final m = pageMarks[i];
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Checkbox(
                            value: m.applied,
                            onChanged: (v) async {
                              m.applied = v ?? false;
                              await _persist();
                            },
                          ),
                          title: Text(
                            m.reason,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            'p.${m.page} · ${m.applied ? "Applied (masked)" : "Draft"}',
                            style: TextStyle(
                              fontSize: 11,
                              color: context.textMuted,
                            ),
                          ),
                          trailing: IconButton(
                            tooltip: 'Delete redaction',
                            iconSize: 16,
                            onPressed: () async {
                              _marks.removeWhere((x) => x.id == m.id);
                              await _persist();
                            },
                            icon: const Icon(Icons.delete_outline_rounded),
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
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
