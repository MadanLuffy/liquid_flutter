import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/app_models.dart';
import '../../services/api_service.dart';
import '../../services/auth_service.dart';
import '../../services/intel_service.dart';
import '../../theme/app_theme.dart';

class CounselChatDrawer extends StatefulWidget {
  final Matter matter;
  final MatterDoc? activeDoc;
  final int currentPage;
  final VoidCallback onClose;
  final void Function(String docId, int page, String? quote) onJump;
  final void Function(String text) onPinNote;

  const CounselChatDrawer({
    super.key,
    required this.matter,
    required this.activeDoc,
    required this.currentPage,
    required this.onClose,
    required this.onJump,
    required this.onPinNote,
  });

  @override
  State<CounselChatDrawer> createState() => _CounselChatDrawerState();
}

class _CounselChatDrawerState extends State<CounselChatDrawer> {
  final TextEditingController _ctrl = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<CounselChatMsg> _messages = [];
  bool _sending = false;

  List<ApiAiPassage> _passagesForServer() {
    final out = <ApiAiPassage>[];
    for (final ex in widget.matter.excerpts) {
      final text = ex.displayText.trim();
      if (text.isEmpty) continue;
      out.add(ApiAiPassage(
        label: '${ex.docName}, p. ${ex.page}',
        text: text.length > 1200 ? text.substring(0, 1200) : text,
        docId: ex.docId,
        page: ex.page,
      ));
      if (out.length >= 6) return out;
    }
    for (final doc in widget.matter.docs) {
      final entries = doc.pageTexts.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
      for (final entry in entries) {
        final text = entry.value.trim();
        if (text.isEmpty) continue;
        out.add(ApiAiPassage(
          label: '${doc.shortName ?? doc.name}, p. ${entry.key}',
          text: text.length > 1200 ? text.substring(0, 1200) : text,
          docId: doc.id,
          page: entry.key,
        ));
        if (out.length >= 6) return out;
      }
    }
    return out;
  }

  List<ChatCitation> _citationsFrom(String answer, List<ApiAiPassage> passages) {
    final numbers = RegExp(r'\[(\d+)\]')
        .allMatches(answer)
        .map((m) => int.tryParse(m.group(1) ?? ''))
        .whereType<int>()
        .toSet()
        .toList()
      ..sort();
    return [
      for (final n in numbers)
        if (n >= 1 && n <= passages.length)
          ChatCitation(
            n: n,
            label: passages[n - 1].label,
            docId: passages[n - 1].docId,
            page: passages[n - 1].page,
          ),
    ];
  }

  Future<void> _send(String text) async {
    final q = text.trim();
    if (q.isEmpty || _sending) return;
    setState(() {
      _messages.add(CounselChatMsg(id: newId('cm_'), isUser: true, text: q));
      _sending = true;
    });
    _ctrl.clear();
    _scrollToEnd();

    var answered = false;
    if (AuthService.instance.online) {
      try {
        final enabled = await ApiService.aiEnabled();
        if (enabled) {
          final passages = _passagesForServer();
          if (passages.isNotEmpty) {
            final lower = q.toLowerCase();
            final mode = (lower.contains('summar') || lower.contains('brief') || lower.contains('this page'))
                ? 'brief'
                : (lower.contains('list') || lower.contains('key facts'))
                    ? 'list'
                    : 'answer';
            final answer = await ApiService.aiChat(
              question: q,
              mode: mode,
              matterName: widget.matter.name,
              client: widget.matter.client,
              passages: passages,
            );
            if (!mounted) return;
            setState(() {
              _messages.add(CounselChatMsg(
                id: newId('cm_'),
                isUser: false,
                text: answer,
                citations: _citationsFrom(answer, passages),
              ));
            });
            answered = true;
          }
        }
      } catch (e) {
        debugPrint('Server AI answer unavailable: $e');
      }
    }

    if (!answered) {
      final reply = IntelService.instance.askCounsel(
        query: q,
        matter: widget.matter,
        activeDoc: widget.activeDoc,
        currentPage: widget.currentPage,
      );
      if (!mounted) return;
      setState(() {
        _messages.add(
          CounselChatMsg(
            id: newId('cm_'),
            isUser: false,
            text: reply.text,
            citations: reply.citations,
          ),
        );
      });
    }

    if (mounted) setState(() => _sending = false);
    _scrollToEnd();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  static const _starters = [
    ('Explain this page', 'Brief this page'),
    ('Deadlines', 'What deadlines apply in this matter?'),
    ('Key facts', 'What are the key facts?'),
    ('Any conflict?', 'What contradictions appear in the clippings?'),
    ('Investigate', 'What is supported, contradicted, or missing for the key claims in this matter?'),
  ];

  @override
  void dispose() {
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final drawerWidth = math.min(390.0, MediaQuery.sizeOf(context).width);
    return Container(
      width: drawerWidth,
      decoration: BoxDecoration(
        color: context.surface,
        border: Border(left: BorderSide(color: context.border)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: context.isDark ? 0.45 : 0.16),
            blurRadius: 28,
            offset: const Offset(-6, 0),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.border))),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.auto_awesome_rounded, size: 15, color: context.accent),
                          const SizedBox(width: 6),
                          Text('Counsel', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: context.textPrimary)),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Ask about this matter, or paste text to brief',
                        style: TextStyle(fontSize: 11.5, color: context.textMuted),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Clear chat',
                  onPressed: _messages.isEmpty ? null : () => setState(() => _messages.clear()),
                  icon: const Icon(Icons.delete_outline_rounded, size: 17),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: widget.onClose,
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              ],
            ),
          ),
          Expanded(
            child: _messages.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.chat_bubble_outline_rounded, size: 26, color: context.textMuted),
                          const SizedBox(height: 10),
                          Text(
                            'Ask one focused question about ${widget.matter.name}. I answer from your PDFs, clippings, and notes — not a dump of everything.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 13, height: 1.5, color: context.textSoft),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.all(14),
                    itemCount: _messages.length,
                    itemBuilder: (_, i) {
                      final m = _messages[i];
                      return Align(
                        alignment: m.isUser ? Alignment.centerRight : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          constraints: const BoxConstraints(maxWidth: 330),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: m.isUser
                                ? context.accent
                                : context.surface2,
                            borderRadius: BorderRadius.circular(14),
                            border: m.isUser ? null : Border.all(color: context.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                m.text,
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.48,
                                  color: m.isUser ? Colors.white : context.textPrimary,
                                ),
                              ),
                              if (!m.isUser && m.citations.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    for (final c in m.citations)
                                      InkWell(
                                        onTap: c.docId != null && c.page != null
                                            ? () => widget.onJump(c.docId!, c.page!, c.quote)
                                            : null,
                                        borderRadius: BorderRadius.circular(6),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: context.surface,
                                            borderRadius: BorderRadius.circular(6),
                                            border: Border.all(color: context.border),
                                          ),
                                          child: Text(
                                            '[${c.n}] ${c.label}',
                                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: context.accent),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                              if (!m.isUser) ...[
                                const SizedBox(height: 6),
                                InkWell(
                                  onTap: () => widget.onPinNote(m.text),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.sticky_note_2_outlined, size: 12, color: context.textMuted),
                                      const SizedBox(width: 4),
                                      Text('Pin to workspace', style: TextStyle(fontSize: 11.5, color: context.textMuted)),
                                    ],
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
          if (_messages.isEmpty)
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final s in _starters)
                    ActionChip(
                      label: Text(s.$1, style: const TextStyle(fontSize: 12)),
                      onPressed: () => _send(s.$2),
                    ),
                ],
              ),
            ),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: context.border))),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: _ctrl,
                    minLines: 2,
                    maxLines: 4,
                    decoration: const InputDecoration(hintText: 'Ask one precise question…'),
                    onSubmitted: _send,
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _sending ? null : () => _send(_ctrl.text),
                  style: ElevatedButton.styleFrom(padding: const EdgeInsets.all(12)),
                  child: _sending
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send_rounded, size: 16),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
