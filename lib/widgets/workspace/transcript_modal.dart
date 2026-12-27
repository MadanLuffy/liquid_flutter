import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../legal/transcript.dart';
import '../../models/app_models.dart';
import '../../theme/app_theme.dart';

/// Phase 5 deposition transcript viewer modal powered by `transcript.dart`.
Future<void> showTranscriptModal(
  BuildContext context, {
  required MatterDoc doc,
  required int page,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => _TranscriptDialog(doc: doc, page: page),
  );
}

class _TranscriptDialog extends StatefulWidget {
  final MatterDoc doc;
  final int page;

  const _TranscriptDialog({required this.doc, required this.page});

  @override
  State<_TranscriptDialog> createState() => _TranscriptDialogState();
}

class _TranscriptDialogState extends State<_TranscriptDialog> {
  String _speakerFilter = '';

  @override
  Widget build(BuildContext context) {
    final text = widget.doc.pageTexts[widget.page] ?? '';
    final allLines = parseTranscriptPage(text);
    final speakers = <String>{
      for (final l in allLines)
        if (l.speaker != null && l.speaker!.isNotEmpty) l.speaker!,
    }.toList()
      ..sort();
    final visible = _speakerFilter.isEmpty
        ? allLines
        : filterTranscriptBySpeaker(allLines, _speakerFilter);

    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.subtitles_outlined, size: 18, color: AppTheme.brand),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Transcript · ${widget.doc.shortName ?? widget.doc.name} p. ${widget.page}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (speakers.isNotEmpty)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: const Text('All', style: TextStyle(fontSize: 11)),
                        selected: _speakerFilter.isEmpty,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => setState(() => _speakerFilter = ''),
                      ),
                    ),
                    for (final s in speakers)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(s, style: const TextStyle(fontSize: 11)),
                          selected: _speakerFilter == s,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => setState(() => _speakerFilter = s),
                        ),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 360),
              child: allLines.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text(
                        'This page does not appear to contain line-numbered deposition testimony.',
                        style: TextStyle(fontSize: 12.5, color: context.textMuted),
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: visible.length,
                      itemBuilder: (_, i) {
                        final l = visible[i];
                        final cite = formatPinCite(
                          page: widget.page,
                          lineStart: l.number,
                          prefix: widget.doc.shortName ?? widget.doc.name,
                        );
                        return InkWell(
                          onTap: () {
                            Clipboard.setData(ClipboardData(text: '"${l.text}" ($cite)'));
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Copied with pin cite: $cite')),
                            );
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  width: 28,
                                  child: Text(
                                    '${l.number}',
                                    textAlign: TextAlign.right,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: context.textMuted,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    l.text,
                                    style: TextStyle(
                                      fontSize: 13,
                                      height: 1.4,
                                      color: context.textPrimary,
                                    ),
                                  ),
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
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
      ],
    );
  }
}
