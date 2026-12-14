import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/app_models.dart';
import '../../services/export_service.dart';
import '../../services/intel_service.dart';
import '../../services/library_service.dart';
import '../../theme/app_theme.dart';
import '../app_widgets.dart';

class CaseIntelDrawer extends StatefulWidget {
  final Matter matter;
  final MatterDoc? activeDoc;
  final VoidCallback onClose;
  final void Function(String docId, int page, String? quote) onJump;

  const CaseIntelDrawer({
    super.key,
    required this.matter,
    required this.activeDoc,
    required this.onClose,
    required this.onJump,
  });

  @override
  State<CaseIntelDrawer> createState() => _CaseIntelDrawerState();
}

class _CaseIntelDrawerState extends State<CaseIntelDrawer> {
  String _tab = 'overview';
  final _taskCtrl = TextEditingController();
  final _issueCtrl = TextEditingController();
  final _partyCtrl = TextEditingController();
  final _questionCtrl = TextEditingController();
  final _conclusionCtrl = TextEditingController();
  final _argIssueCtrl = TextEditingController();
  final _authTitleCtrl = TextEditingController();
  final _authCiteCtrl = TextEditingController();
  final _authNotesCtrl = TextEditingController();

  final List<({String question, String answer, List<SourcePin> pins})> _investigations = [];
  final List<({String issue, String claim, List<String> support, List<String> contrary, String conclusion})> _arguments = [];

  static const _tabs = [
    ('overview', 'Overview'),
    ('timeline', 'Timeline'),
    ('evidence', 'Evidence'),
    ('issues', 'Issues'),
    ('contradictions', 'Conflicts'),
    ('people', 'Parties'),
    ('investigator', 'Investigate'),
    ('argument', 'Argument'),
    ('research', 'Authorities'),
    ('reports', 'Reports'),
  ];

  @override
  void dispose() {
    _taskCtrl.dispose();
    _issueCtrl.dispose();
    _partyCtrl.dispose();
    _questionCtrl.dispose();
    _conclusionCtrl.dispose();
    _argIssueCtrl.dispose();
    _authTitleCtrl.dispose();
    _authCiteCtrl.dispose();
    _authNotesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final intel = IntelService.instance.buildCaseIntel(widget.matter);
    final activeDi = widget.activeDoc != null ? IntelService.instance.analyzeDocument(widget.activeDoc!) : null;

    final drawerWidth = math.min(400.0, MediaQuery.sizeOf(context).width);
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
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.border))),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.balance_rounded, size: 15, color: context.accent),
                          const SizedBox(width: 6),
                          Text(
                            'Case command center',
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: context.textPrimary),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${widget.matter.name} — on-device review, not legal advice',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: context.textMuted),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: widget.onClose,
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: context.surface2,
              border: Border(bottom: BorderSide(color: context.border)),
            ),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in _tabs)
                  InkWell(
                    onTap: () => setState(() => _tab = t.$1),
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: _tab == t.$1 ? context.accent : context.surface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: _tab == t.$1 ? context.accent : context.border),
                      ),
                      child: Text(
                        t.$2,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: _tab == t.$1 ? Colors.white : context.textSoft,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: _buildTabBody(intel, activeDi),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabBody(CaseIntelSummary intel, DocumentIntelligence? activeDi) {
    switch (_tab) {
      case 'overview':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'File coverage aid: ${intel.coveragePct}%',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: context.textPrimary),
            ),
            const SizedBox(height: 4),
            Text(intel.coverageWhy, style: TextStyle(fontSize: 12.5, color: context.textSoft)),
            if (activeDi != null) ...[
              const SizedBox(height: 8),
              Text(
                'This document: ${activeDi.docType} — ${activeDi.people.length} people, ${activeDi.organizations.length} orgs, ${activeDi.amounts.length} amounts.',
                style: TextStyle(fontSize: 12, color: context.textMuted),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _statBadge('${widget.matter.docs.length} docs'),
                _statBadge('${intel.evidence.length} evidence'),
                _statBadge('${intel.timeline.length} dates'),
                _statBadge('${intel.people.length} people'),
                _statBadge('${intel.organizations.length} orgs'),
                _statBadge('${intel.issues.length} issues'),
                _statBadge('${intel.conflicts.length} open conflicts'),
                _statBadge('${intel.missing.length} possible gaps'),
                _statBadge('${widget.matter.userConclusions.length} conclusions'),
              ],
            ),
            const SizedBox(height: 16),
            Text('Follow-ups', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: context.textPrimary)),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _taskCtrl,
                    decoration: const InputDecoration(hintText: 'Add a task…'),
                    onSubmitted: (_) => _addTask(),
                  ),
                ),
                const SizedBox(width: 6),
                OutlinedButton(onPressed: _addTask, child: const Text('Add')),
              ],
            ),
            const SizedBox(height: 8),
            if (widget.matter.tasks.isEmpty)
              Text('No tasks yet.', style: TextStyle(fontSize: 12, color: context.textMuted))
            else
              for (final task in widget.matter.tasks)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: task.done,
                  title: Text(
                    task.text,
                    style: TextStyle(
                      fontSize: 13,
                      decoration: task.done ? TextDecoration.lineThrough : null,
                      color: task.done ? context.textMuted : context.textPrimary,
                    ),
                  ),
                  onChanged: (v) {
                    setState(() => task.done = v ?? false);
                    LibraryService.instance.markChanged(widget.matter);
                  },
                ),
            const SizedBox(height: 16),
            Text('Possible missing evidence', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: context.textPrimary)),
            const SizedBox(height: 8),
            if (intel.missing.isEmpty)
              Text('No missing evidence gaps flagged.', style: TextStyle(fontSize: 12, color: context.textMuted))
            else
              for (final m in intel.missing)
                _caseCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.shield_outlined, size: 14, color: AppTheme.warning),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(m.expected, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: context.textPrimary)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(m.why, style: TextStyle(fontSize: 12, color: context.textSoft)),
                      if (m.source != null)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: () => widget.onJump(m.source!.docId, m.source!.page, m.source!.quote),
                            child: Text(m.source!.label, style: const TextStyle(fontSize: 12)),
                          ),
                        ),
                    ],
                  ),
                ),
          ],
        );

      case 'timeline':
        if (intel.timeline.isEmpty) {
          return Text('No dated passages extracted yet. Import a PDF or tag dates.', style: TextStyle(fontSize: 12.5, color: context.textMuted));
        }
        return Column(
          children: [
            for (final ev in intel.timeline)
              _caseCard(
                child: InkWell(
                  onTap: ev.docId != null && ev.page != null
                      ? () => widget.onJump(ev.docId!, ev.page!, ev.text)
                      : null,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.event_note_outlined, size: 13, color: context.accent),
                          const SizedBox(width: 6),
                          Text(ev.dateLabel, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: context.accent)),
                          const Spacer(),
                          if (ev.page != null)
                            Text('p. ${ev.page}', style: TextStyle(fontSize: 11.5, color: context.textMuted)),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(ev.title, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: context.textPrimary)),
                      const SizedBox(height: 2),
                      Text(ev.text, style: TextStyle(fontSize: 12.5, color: context.textSoft)),
                    ],
                  ),
                ),
              ),
          ],
        );

      case 'evidence':
        if (intel.evidence.isEmpty) {
          return Text('Highlight or clip passages to build an evidence list.', style: TextStyle(fontSize: 12.5, color: context.textMuted));
        }
        return Column(
          children: [
            for (final ev in intel.evidence)
              _caseCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(ev.quote, style: TextStyle(fontSize: 12.5, color: context.textPrimary)),
                    const SizedBox(height: 4),
                    Text(ev.label, style: TextStyle(fontSize: 11.5, color: context.textMuted)),
                    TextButton(
                      onPressed: () => widget.onJump(ev.pin.docId, ev.pin.page, ev.pin.quote),
                      child: const Text('Open source', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
              ),
          ],
        );

      case 'issues':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _issueCtrl,
                    decoration: const InputDecoration(hintText: 'Add an issue…'),
                  ),
                ),
                const SizedBox(width: 6),
                OutlinedButton(
                  onPressed: () {
                    final v = _issueCtrl.text.trim();
                    if (v.isEmpty) return;
                    setState(() => widget.matter.userIssues.add(v));
                    _issueCtrl.clear();
                    LibraryService.instance.markChanged(widget.matter);
                  },
                  child: const Text('Add'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            for (final u in widget.matter.userIssues)
              _caseCard(child: Text(u, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: context.textPrimary))),
            for (final iss in intel.issues)
              _caseCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(iss.label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: context.textPrimary)),
                    const SizedBox(height: 3),
                    Text(iss.quote, style: TextStyle(fontSize: 12, color: context.textSoft)),
                    TextButton(
                      onPressed: () => widget.onJump(iss.pin.docId, iss.pin.page, iss.pin.quote),
                      child: Text(iss.pin.label, style: const TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
              ),
          ],
        );

      case 'contradictions':
        if (intel.conflicts.isEmpty) {
          return Text('No potential conflicts flagged in the current file.', style: TextStyle(fontSize: 12.5, color: context.textMuted));
        }
        return Column(
          children: [
            for (final c in intel.conflicts)
              _caseCard(
                highlightBorder: const Color(0xFFF59E0B),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.warning_amber_rounded, size: 15, color: Color(0xFFB45309)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(c.reason, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: context.textPrimary)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(c.statementA, style: TextStyle(fontSize: 12.5, color: context.textSoft)),
                    TextButton(
                      onPressed: () => widget.onJump(c.sourceA.docId, c.sourceA.page, c.sourceA.quote),
                      child: Text(c.sourceA.label, style: const TextStyle(fontSize: 12)),
                    ),
                    Text(c.statementB, style: TextStyle(fontSize: 12.5, color: context.textSoft)),
                    TextButton(
                      onPressed: () => widget.onJump(c.sourceB.docId, c.sourceB.page, c.sourceB.quote),
                      child: Text(c.sourceB.label, style: const TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
              ),
          ],
        );

      case 'people':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _partyCtrl,
                    decoration: const InputDecoration(hintText: 'Add a person or org…'),
                  ),
                ),
                const SizedBox(width: 6),
                OutlinedButton(
                  onPressed: () {
                    final v = _partyCtrl.text.trim();
                    if (v.isEmpty) return;
                    setState(() => widget.matter.userParties.add(v));
                    _partyCtrl.clear();
                    LibraryService.instance.markChanged(widget.matter);
                  },
                  child: const Text('Add'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (widget.matter.userParties.isNotEmpty) ...[
              Text('Added parties', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: context.textPrimary)),
              const SizedBox(height: 6),
              for (final p in widget.matter.userParties)
                _caseCard(child: Text(p, style: TextStyle(fontSize: 13, color: context.textPrimary))),
            ],
            Text('People', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: context.textPrimary)),
            const SizedBox(height: 6),
            for (final p in intel.people)
              _caseCard(
                child: Row(
                  children: [
                    Icon(Icons.person_outline_rounded, size: 15, color: context.textSoft),
                    const SizedBox(width: 8),
                    Expanded(child: Text(p.label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: context.textPrimary))),
                    TextButton(
                      onPressed: () => widget.onJump(p.pin.docId, p.pin.page, p.pin.quote),
                      child: Text(p.pin.label, style: const TextStyle(fontSize: 11.5)),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            Text('Organizations', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: context.textPrimary)),
            const SizedBox(height: 6),
            for (final o in intel.organizations)
              _caseCard(
                child: Row(
                  children: [
                    Expanded(child: Text(o.label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: context.textPrimary))),
                    TextButton(
                      onPressed: () => widget.onJump(o.pin.docId, o.pin.page, o.pin.quote),
                      child: Text(o.pin.label, style: const TextStyle(fontSize: 11.5)),
                    ),
                  ],
                ),
              ),
          ],
        );

      case 'investigator':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Answers only from this matter’s PDFs, highlights, and clippings. If the file is silent, it says so.',
              style: TextStyle(fontSize: 12, color: context.textMuted),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _questionCtrl,
                    decoration: const InputDecoration(hintText: 'Ask a sourced question…'),
                    onSubmitted: (_) => _runInvestigate(),
                  ),
                ),
                const SizedBox(width: 6),
                ElevatedButton(onPressed: _runInvestigate, child: const Icon(Icons.search_rounded, size: 17)),
              ],
            ),
            const SizedBox(height: 10),
            for (final inv in _investigations)
              _caseCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(inv.question, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: context.textPrimary)),
                    const SizedBox(height: 4),
                    Text(inv.answer, style: TextStyle(fontSize: 12.5, color: context.textSoft)),
                    for (final pin in inv.pins)
                      TextButton(
                        onPressed: () => widget.onJump(pin.docId, pin.page, pin.quote),
                        child: Text(pin.label, style: const TextStyle(fontSize: 11.5)),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 14),
            Text('Conclusions', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: context.textPrimary)),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _conclusionCtrl,
                    decoration: const InputDecoration(hintText: 'Add a user conclusion…'),
                  ),
                ),
                const SizedBox(width: 6),
                OutlinedButton(
                  onPressed: () {
                    final v = _conclusionCtrl.text.trim();
                    if (v.isEmpty) return;
                    setState(() => widget.matter.userConclusions.add(v));
                    _conclusionCtrl.clear();
                    LibraryService.instance.markChanged(widget.matter);
                  },
                  child: const Text('Add'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final c in widget.matter.userConclusions)
              _caseCard(child: Text(c, style: TextStyle(fontSize: 12.5, color: context.textPrimary))),
          ],
        );

      case 'argument':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _argIssueCtrl,
                    decoration: const InputDecoration(hintText: 'Issue to draft from sourced excerpts…'),
                    onSubmitted: (_) => _draftArg(intel),
                  ),
                ),
                const SizedBox(width: 6),
                OutlinedButton(onPressed: () => _draftArg(intel), child: const Text('Draft')),
              ],
            ),
            const SizedBox(height: 10),
            for (final arg in _arguments)
              _caseCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(arg.issue, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: context.textPrimary)),
                    const SizedBox(height: 4),
                    Text(arg.claim, style: TextStyle(fontSize: 12.5, color: context.textSoft)),
                    const SizedBox(height: 6),
                    Text('Support', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: context.accent)),
                    for (final s in arg.support)
                      Text('• $s', style: TextStyle(fontSize: 12, color: context.textSoft)),
                    const SizedBox(height: 6),
                    Text('Contrary / Risks', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppTheme.warning)),
                    for (final c in arg.contrary)
                      Text('• $c', style: TextStyle(fontSize: 12, color: context.textSoft)),
                    const SizedBox(height: 6),
                    Text(arg.conclusion, style: TextStyle(fontSize: 12.5, fontStyle: FontStyle.italic, color: context.textPrimary)),
                  ],
                ),
              ),
          ],
        );

      case 'research':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Authorities are entered by you. The app never invents a citation.', style: TextStyle(fontSize: 12, color: context.textMuted)),
            const SizedBox(height: 10),
            TextField(controller: _authTitleCtrl, decoration: const InputDecoration(hintText: 'Case or statute name')),
            const SizedBox(height: 8),
            TextField(controller: _authCiteCtrl, decoration: const InputDecoration(hintText: 'Citation (as printed)')),
            const SizedBox(height: 8),
            TextField(controller: _authNotesCtrl, decoration: const InputDecoration(hintText: 'Notes')),
            const SizedBox(height: 8),
            ElevatedButton(
              onPressed: () {
                if (_authTitleCtrl.text.trim().isEmpty && _authCiteCtrl.text.trim().isEmpty) return;
                setState(() {
                  widget.matter.authorities.add(
                    LegalAuthority(
                      id: newId('au_'),
                      title: _authTitleCtrl.text.trim().isEmpty ? _authCiteCtrl.text.trim() : _authTitleCtrl.text.trim(),
                      citation: _authCiteCtrl.text.trim(),
                      notes: _authNotesCtrl.text.trim(),
                    ),
                  );
                });
                _authTitleCtrl.clear();
                _authCiteCtrl.clear();
                _authNotesCtrl.clear();
                LibraryService.instance.markChanged(widget.matter);
              },
              child: const Text('Save authority'),
            ),
            const SizedBox(height: 12),
            for (final a in widget.matter.authorities)
              _caseCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.gavel_rounded, size: 14, color: context.accent),
                        const SizedBox(width: 6),
                        Expanded(child: Text(a.title, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: context.textPrimary))),
                      ],
                    ),
                    if (a.citation.isNotEmpty) Text(a.citation, style: TextStyle(fontSize: 12, color: context.textMuted)),
                    if (a.notes.isNotEmpty) Text(a.notes, style: TextStyle(fontSize: 12.5, color: context.textSoft)),
                  ],
                ),
              ),
          ],
        );

      case 'reports':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Downloads a case review chronology from this device. Verify every page before filing.',
              style: TextStyle(fontSize: 12.5, color: context.textSoft),
            ),
            const SizedBox(height: 14),
            ElevatedButton.icon(
              onPressed: () async {
                await ExportService.instance.exportBriefHtml(widget.matter);
                if (mounted) showAppToast(context, 'Downloaded case review HTML');
              },
              icon: const Icon(Icons.download_rounded, size: 16),
              label: const Text('Download case review'),
            ),
          ],
        );
      default:
        return const SizedBox.shrink();
    }
  }

  void _addTask() {
    final t = _taskCtrl.text.trim();
    if (t.isEmpty) return;
    setState(() => widget.matter.tasks.add(CaseTask(id: newId('t_'), text: t)));
    _taskCtrl.clear();
    LibraryService.instance.markChanged(widget.matter);
  }

  void _runInvestigate() {
    final q = _questionCtrl.text.trim();
    if (q.isEmpty) return;
    final reply = IntelService.instance.askCounsel(
      query: q,
      matter: widget.matter,
      activeDoc: widget.activeDoc,
    );
    setState(() {
      _investigations.insert(0, (
        question: q,
        answer: reply.text,
        pins: [
          for (final c in reply.citations)
            if (c.docId != null && c.page != null)
              SourcePin(docId: c.docId!, docName: c.label, page: c.page!, quote: c.quote ?? '', label: c.label),
        ],
      ));
    });
    _questionCtrl.clear();
  }

  void _draftArg(CaseIntelSummary intel) {
    final issue = _argIssueCtrl.text.trim().isEmpty ? 'Issue for analysis' : _argIssueCtrl.text.trim();
    setState(() {
      _arguments.insert(0, (
        issue: issue,
        claim: 'Based on ${widget.matter.docs.length} record documents and ${intel.evidence.length} pinned passages regarding $issue.',
        support: intel.evidence.take(3).map((e) => '${e.label}: ${e.quote}').toList(),
        contrary: intel.conflicts.take(2).map((c) => c.reason).toList(),
        conclusion: 'Counsel should verify each cited page against the original exhibits before filing.',
      ));
    });
    _argIssueCtrl.clear();
  }

  Widget _statBadge(String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: context.surface2,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: context.border),
        ),
        child: Text(text, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: context.textSoft)),
      );

  Widget _caseCard({required Widget child, Color? highlightBorder}) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: context.cardBg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: highlightBorder ?? context.border),
        ),
        child: child,
      );
}
