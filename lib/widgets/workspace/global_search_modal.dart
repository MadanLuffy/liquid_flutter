import 'package:flutter/material.dart';

import '../../models/app_models.dart';
import '../../services/search_service.dart';
import '../../theme/app_theme.dart';

/// Phase 5 Global Library Search modal searching across all matters, documents,
/// excerpts, and notes.
Future<void> showGlobalSearchModal(
  BuildContext context, {
  required List<Matter> matters,
  required void Function(Matter matter, String? docId, int? page) onOpenResult,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => _GlobalSearchDialog(
      matters: matters,
      onOpenResult: onOpenResult,
    ),
  );
}

class _GlobalSearchDialog extends StatefulWidget {
  final List<Matter> matters;
  final void Function(Matter matter, String? docId, int? page) onOpenResult;

  const _GlobalSearchDialog({
    required this.matters,
    required this.onOpenResult,
  });

  @override
  State<_GlobalSearchDialog> createState() => _GlobalSearchDialogState();
}

class _GlobalSearchDialogState extends State<_GlobalSearchDialog> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final hits = _query.trim().length >= 2
        ? SearchService.instance.searchLibrary(widget.matters, _query)
        : const <({
            Matter matter,
            String? docId,
            int? page,
            String label,
            String snippet,
          })>[];

    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.travel_explore_rounded, size: 18, color: AppTheme.brand),
          SizedBox(width: 8),
          Text('Search All Matters'),
        ],
      ),
      content: SizedBox(
        width: 500,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              autofocus: true,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search_rounded, size: 16),
                hintText: 'Search matters, documents, excerpts, notes…',
                isDense: true,
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 340),
              child: _query.trim().length < 2
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text(
                        'Type at least 2 characters to search across ${widget.matters.length} matter(s).',
                        style: TextStyle(fontSize: 12, color: context.textMuted),
                      ),
                    )
                  : hits.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Text(
                            'No matches for "$_query".',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: context.textMuted,
                            ),
                          ),
                        )
                      : ListView.separated(
                          shrinkWrap: true,
                          itemCount: hits.length,
                          separatorBuilder: (_, _) =>
                              Divider(height: 1, color: context.border),
                          itemBuilder: (_, i) {
                            final h = hits[i];
                            return ListTile(
                              dense: true,
                              title: Text(
                                h.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                h.snippet,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: context.textSoft,
                                ),
                              ),
                              onTap: () {
                                Navigator.pop(context);
                                widget.onOpenResult(h.matter, h.docId, h.page);
                              },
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
