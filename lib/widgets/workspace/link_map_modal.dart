import 'package:flutter/material.dart';

import '../../models/app_models.dart';
import '../../theme/app_theme.dart';

/// Phase 2.4 Link Map / Connections viewer modal showing every card link and
/// document link with filtering, jump-to-both-ends, rename, and delete.
Future<void> showLinkMapModal(
  BuildContext context, {
  required Matter matter,
  required void Function(String cardId) onJumpCard,
  required void Function(String docId, int page) onJumpDoc,
  required void Function(CanvasLink link, String nextLabel) onRenameLink,
  required void Function(CanvasLink link) onDeleteLink,
  required void Function(DocLink link) onDeleteDocLink,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => _LinkMapDialog(
      matter: matter,
      onJumpCard: onJumpCard,
      onJumpDoc: onJumpDoc,
      onRenameLink: onRenameLink,
      onDeleteLink: onDeleteLink,
      onDeleteDocLink: onDeleteDocLink,
    ),
  );
}

class _LinkMapDialog extends StatefulWidget {
  final Matter matter;
  final void Function(String cardId) onJumpCard;
  final void Function(String docId, int page) onJumpDoc;
  final void Function(CanvasLink link, String nextLabel) onRenameLink;
  final void Function(CanvasLink link) onDeleteLink;
  final void Function(DocLink link) onDeleteDocLink;

  const _LinkMapDialog({
    required this.matter,
    required this.onJumpCard,
    required this.onJumpDoc,
    required this.onRenameLink,
    required this.onDeleteLink,
    required this.onDeleteDocLink,
  });

  @override
  State<_LinkMapDialog> createState() => _LinkMapDialogState();
}

class _LinkMapDialogState extends State<_LinkMapDialog> {
  String _filter = '';

  String _cardLabel(String id) {
    final ex = widget.matter.excerpts.where((e) => e.id == id).firstOrNull;
    if (ex != null) {
      final text = ex.displayText.trim();
      return text.isNotEmpty ? text : '${ex.docName} · p.${ex.page}';
    }
    final note = widget.matter.notes.where((n) => n.id == id).firstOrNull;
    if (note != null) {
      final text = note.text.trim();
      return text.isNotEmpty ? text : 'Sticky note';
    }
    return id;
  }

  String _docLabel(String docId, int page) {
    final d = widget.matter.docs.where((x) => x.id == docId).firstOrNull;
    return '${d?.shortName ?? d?.name ?? 'Document'} · p.$page';
  }

  Future<void> _rename(CanvasLink link) async {
    final ctrl = TextEditingController(text: link.label);
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename link'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'e.g. Supports, Contradicts'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Save')),
        ],
      ),
    );
    ctrl.dispose();
    if (res != null) {
      widget.onRenameLink(link, res);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _filter.trim().toLowerCase();
    final canvasLinks = widget.matter.links.where((l) {
      if (q.isEmpty) return true;
      return l.label.toLowerCase().contains(q) ||
          _cardLabel(l.fromId).toLowerCase().contains(q) ||
          _cardLabel(l.toId).toLowerCase().contains(q);
    }).toList();
    final docLinks = widget.matter.docLinks.where((d) {
      if (q.isEmpty) return true;
      return d.textA.toLowerCase().contains(q) ||
          d.textB.toLowerCase().contains(q) ||
          _docLabel(d.docAId, d.pageA).toLowerCase().contains(q) ||
          _docLabel(d.docBId, d.pageB).toLowerCase().contains(q);
    }).toList();

    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.hub_outlined, size: 18, color: AppTheme.brand),
          const SizedBox(width: 8),
          Text('Link Map (${canvasLinks.length + docLinks.length})'),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search_rounded, size: 16),
                hintText: 'Filter links by label, card, or document…',
                isDense: true,
              ),
              onChanged: (v) => setState(() => _filter = v),
            ),
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 360),
              child: canvasLinks.isEmpty && docLinks.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: Text(
                        'No links yet. Draw a straight pen stroke between two cards or use Link mode.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12.5, color: context.textMuted),
                      ),
                    )
                  : ListView(
                      shrinkWrap: true,
                      children: [
                        if (docLinks.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text(
                              'Document links (${docLinks.length})',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: context.textMuted,
                              ),
                            ),
                          ),
                          for (final dl in docLinks)
                            Card(
                              margin: const EdgeInsets.only(bottom: 6),
                              child: ListTile(
                                dense: true,
                                title: Text(
                                  '${_docLabel(dl.docAId, dl.pageA)} ↔ ${_docLabel(dl.docBId, dl.pageB)}',
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                ),
                                subtitle: Text(
                                  '${dl.textA} / ${dl.textB}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 11),
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'Jump to A',
                                      iconSize: 15,
                                      onPressed: () {
                                        Navigator.pop(context);
                                        widget.onJumpDoc(dl.docAId, dl.pageA);
                                      },
                                      icon: const Icon(Icons.open_in_new_rounded),
                                    ),
                                    IconButton(
                                      tooltip: 'Delete link',
                                      iconSize: 15,
                                      onPressed: () {
                                        widget.onDeleteDocLink(dl);
                                        setState(() {});
                                      },
                                      icon: const Icon(Icons.delete_outline_rounded),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                        if (canvasLinks.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text(
                              'Workspace card links (${canvasLinks.length})',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: context.textMuted,
                              ),
                            ),
                          ),
                          for (final l in canvasLinks)
                            Card(
                              margin: const EdgeInsets.only(bottom: 6),
                              child: ListTile(
                                dense: true,
                                title: Text(
                                  l.label.isNotEmpty ? l.label : 'Connection',
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                ),
                                subtitle: Text(
                                  '${_cardLabel(l.fromId)}  →  ${_cardLabel(l.toId)}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 11),
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'Jump to start card',
                                      iconSize: 15,
                                      onPressed: () {
                                        Navigator.pop(context);
                                        widget.onJumpCard(l.fromId);
                                      },
                                      icon: const Icon(Icons.north_west_rounded),
                                    ),
                                    IconButton(
                                      tooltip: 'Jump to end card',
                                      iconSize: 15,
                                      onPressed: () {
                                        Navigator.pop(context);
                                        widget.onJumpCard(l.toId);
                                      },
                                      icon: const Icon(Icons.south_east_rounded),
                                    ),
                                    IconButton(
                                      tooltip: 'Rename link',
                                      iconSize: 15,
                                      onPressed: () => _rename(l),
                                      icon: const Icon(Icons.edit_outlined),
                                    ),
                                    IconButton(
                                      tooltip: 'Delete link',
                                      iconSize: 15,
                                      onPressed: () {
                                        widget.onDeleteLink(l);
                                        setState(() {});
                                      },
                                      icon: const Icon(Icons.delete_outline_rounded),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ],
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
