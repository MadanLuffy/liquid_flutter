import 'package:flutter/material.dart';

import '../../models/app_models.dart';
import '../../models/sync_collab_models.dart';
import '../../theme/app_theme.dart';

/// Phase 4.2 comment threads modal anchored to cards or document pages.
Future<void> showCommentsPanel(
  BuildContext context, {
  required String matterId,
  required String currentAuthor,
  required List<MatterComment> comments,
  required VoidCallback onChanged,
  String? activeCardId,
  String? activeDocId,
  int? activePage,
  ShareRole role = ShareRole.edit,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => _CommentsDialog(
      matterId: matterId,
      currentAuthor: currentAuthor,
      comments: comments,
      onChanged: onChanged,
      activeCardId: activeCardId,
      activeDocId: activeDocId,
      activePage: activePage,
      role: role,
    ),
  );
}

class _CommentsDialog extends StatefulWidget {
  final String matterId;
  final String currentAuthor;
  final List<MatterComment> comments;
  final VoidCallback onChanged;
  final String? activeCardId;
  final String? activeDocId;
  final int? activePage;
  final ShareRole role;

  const _CommentsDialog({
    required this.matterId,
    required this.currentAuthor,
    required this.comments,
    required this.onChanged,
    this.activeCardId,
    this.activeDocId,
    this.activePage,
    required this.role,
  });

  @override
  State<_CommentsDialog> createState() => _CommentsDialogState();
}

class _CommentsDialogState extends State<_CommentsDialog> {
  final _newCtrl = TextEditingController();
  bool _showResolved = false;

  @override
  void dispose() {
    _newCtrl.dispose();
    super.dispose();
  }

  void _addComment() {
    final text = _newCtrl.text.trim();
    if (text.isEmpty || !widget.role.canComment) return;
    widget.comments.insert(
      0,
      MatterComment(
        id: newId('cmt_'),
        matterId: widget.matterId,
        cardId: widget.activeCardId,
        docId: widget.activeDocId,
        page: widget.activePage,
        author: widget.currentAuthor,
        text: text,
        createdAt: nowMs(),
      ),
    );
    _newCtrl.clear();
    widget.onChanged();
    setState(() {});
  }

  Future<void> _replyTo(MatterComment c) async {
    final ctrl = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reply to comment'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Write a reply…'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Reply')),
        ],
      ),
    );
    ctrl.dispose();
    if (text != null && text.isNotEmpty) {
      c.replies.add(
        CommentReply(
          id: newId('rpl_'),
          author: widget.currentAuthor,
          text: text,
          createdAt: nowMs(),
        ),
      );
      widget.onChanged();
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = widget.comments
        .where((c) => _showResolved || !c.resolved)
        .toList();

    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.forum_outlined, size: 18, color: AppTheme.brand),
          const SizedBox(width: 8),
          Expanded(child: Text('Comments (${visible.length})')),
          Text(
            widget.role.label,
            style: TextStyle(fontSize: 11, color: context.textMuted),
          ),
        ],
      ),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.role.canComment)
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _newCtrl,
                      decoration: const InputDecoration(
                        isDense: true,
                        hintText: 'Add a comment or @mention…',
                      ),
                      onSubmitted: (_) => _addComment(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(onPressed: _addComment, child: const Text('Post')),
                ],
              ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: FilterChip(
                label: const Text('Show resolved', style: TextStyle(fontSize: 11)),
                selected: _showResolved,
                visualDensity: VisualDensity.compact,
                onSelected: (v) => setState(() => _showResolved = v),
              ),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: visible.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Text(
                        'No comments yet.',
                        style: TextStyle(fontSize: 12, color: context.textMuted),
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: visible.length,
                      itemBuilder: (_, i) {
                        final c = visible[i];
                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      c.author,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    if (c.page != null) ...[
                                      const SizedBox(width: 6),
                                      Text(
                                        'p. ${c.page}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: context.textMuted,
                                        ),
                                      ),
                                    ],
                                    const Spacer(),
                                    IconButton(
                                      tooltip: c.resolved ? 'Reopen' : 'Resolve',
                                      iconSize: 15,
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () {
                                        c.resolved = !c.resolved;
                                        widget.onChanged();
                                        setState(() {});
                                      },
                                      icon: Icon(
                                        c.resolved
                                            ? Icons.replay_rounded
                                            : Icons.check_circle_outline_rounded,
                                        color: c.resolved
                                            ? AppTheme.secondary
                                            : context.textMuted,
                                      ),
                                    ),
                                    if (widget.role.canComment)
                                      IconButton(
                                        tooltip: 'Reply',
                                        iconSize: 15,
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () => _replyTo(c),
                                        icon: const Icon(Icons.reply_rounded),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(c.text, style: const TextStyle(fontSize: 12.5)),
                                if (c.replies.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  for (final r in c.replies)
                                    Padding(
                                      padding: const EdgeInsets.only(left: 12, top: 4),
                                      child: Text(
                                        '${r.author}: ${r.text}',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: context.textSoft,
                                        ),
                                      ),
                                    ),
                                ],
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
