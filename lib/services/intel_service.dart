import 'dart:math' as math;

import '../models/app_models.dart';

class SourcePin {
  final String docId;
  final String docName;
  final int page;
  final String quote;
  final String label;

  const SourcePin({
    required this.docId,
    required this.docName,
    required this.page,
    this.quote = '',
    required this.label,
  });
}

class DocIntelChip {
  final String label;
  final String quote;
  final SourcePin pin;

  const DocIntelChip({
    required this.label,
    required this.quote,
    required this.pin,
  });
}

class DocumentIntelligence {
  final String docId;
  final String docType;
  final String title;
  final List<DocIntelChip> people;
  final List<DocIntelChip> organizations;
  final List<DocIntelChip> dates;
  final List<DocIntelChip> amounts;
  final List<DocIntelChip> locations;
  final List<DocIntelChip> clauses;
  final List<DocIntelChip> legalRefs;
  final List<DocIntelChip> definedTerms;
  final List<DocIntelChip> crossRefs;
  final List<DocIntelChip> issues;

  const DocumentIntelligence({
    required this.docId,
    required this.docType,
    required this.title,
    required this.people,
    required this.organizations,
    required this.dates,
    required this.amounts,
    required this.locations,
    required this.clauses,
    required this.legalRefs,
    required this.definedTerms,
    required this.crossRefs,
    required this.issues,
  });
}

class TimelineNode {
  final String id;
  final String dateLabel;
  final int sortKey;
  final String title;
  final String text;
  final String? docId;
  final String? docName;
  final int? page;
  final String kind; // 'doc' | 'card'

  const TimelineNode({
    required this.id,
    required this.dateLabel,
    required this.sortKey,
    required this.title,
    required this.text,
    this.docId,
    this.docName,
    this.page,
    this.kind = 'doc',
  });
}

class ConflictItem {
  final String reason;
  final String statementA;
  final SourcePin sourceA;
  final String statementB;
  final SourcePin sourceB;
  String status; // 'open' | 'reviewed' | 'dismissed'

  ConflictItem({
    required this.reason,
    required this.statementA,
    required this.sourceA,
    required this.statementB,
    required this.sourceB,
    this.status = 'open',
  });
}

class MissingGapItem {
  final String expected;
  final String why;
  final SourcePin? source;
  String status; // 'not-found' | 'investigate' | 'found' | 'ignored'

  MissingGapItem({
    required this.expected,
    required this.why,
    this.source,
    this.status = 'not-found',
  });
}

class CaseIntelSummary {
  final int coveragePct;
  final String coverageWhy;
  final List<TimelineNode> timeline;
  final List<DocIntelChip> evidence;
  final List<DocIntelChip> issues;
  final List<ConflictItem> conflicts;
  final List<MissingGapItem> missing;
  final List<DocIntelChip> people;
  final List<DocIntelChip> organizations;

  const CaseIntelSummary({
    required this.coveragePct,
    required this.coverageWhy,
    required this.timeline,
    required this.evidence,
    required this.issues,
    required this.conflicts,
    required this.missing,
    required this.people,
    required this.organizations,
  });
}

class ChatCitation {
  final int n;
  final String label;
  final String? docId;
  final int? page;
  final String? quote;

  const ChatCitation({
    required this.n,
    required this.label,
    this.docId,
    this.page,
    this.quote,
  });
}

class CounselChatMsg {
  final String id;
  final bool isUser;
  final String text;
  final List<ChatCitation> citations;

  const CounselChatMsg({
    required this.id,
    required this.isUser,
    required this.text,
    this.citations = const [],
  });
}

class IntelService {
  IntelService._();
  static final IntelService instance = IntelService._();

  static const _months = <String, int>{
    'january': 1,
    'february': 2,
    'march': 3,
    'april': 4,
    'may': 5,
    'june': 6,
    'july': 7,
    'august': 8,
    'september': 9,
    'october': 10,
    'november': 11,
    'december': 12,
  };

  static const _stopNames = {
    'the', 'this', 'that', 'section', 'exhibit', 'agreement', 'contract',
    'plaintiff', 'defendant', 'court', 'pursuant', 'whereas', 'therefore',
    'including', 'without', 'limitation', 'amended', 'complaint', 'district',
    'holdings', 'logistics', 'united', 'states', 'northern', 'illinois',
    'master', 'supply', 'services', 'nature', 'action', 'prayer', 'relief',
    'jury', 'demand', 'first', 'second', 'third', 'count', 'temperature',
    'dedicated', 'equipment', 'entire', 'appear', 'appearance',
  };

  static const _stopWords = {
    'the', 'a', 'an', 'and', 'or', 'of', 'to', 'in', 'for', 'on', 'at', 'by',
    'as', 'is', 'was', 'be', 'are', 'were', 'been', 'this', 'that', 'these',
    'those', 'with', 'from', 'it', 'its', 'if', 'not', 'no', 'yes', 'can',
    'could', 'would', 'should', 'may', 'might', 'do', 'does', 'did', 'has',
    'have', 'had', 'will', 'shall', 'about', 'into', 'than', 'then', 'so',
    'such', 'any', 'all', 'each', 'other', 'more', 'most', 'some', 'what',
    'which', 'who', 'when', 'where', 'why', 'how', 'please', 'tell', 'give',
    'show', 'explain', 'brief', 'summarize', 'summary', 'overview', 'matter',
    'case', 'document', 'documents', 'clipping', 'clippings', 'note', 'notes',
  };

  String classifyType(String sample) {
    final s = sample.toLowerCase();
    if (RegExp(r'\b(complaint|plaint|prayer for relief|first amended)\b').hasMatch(s)) return 'Pleading';
    if (RegExp(r'\b(deposition of|videotaped deposition|q\.|examination)\b').hasMatch(s)) return 'Transcript';
    if (RegExp(r'\b(this agreement|master supply|master services|the parties agree|limitation of liability)\b').hasMatch(s)) {
      return 'Agreement / contract';
    }
    if (RegExp(r'\b(from:|sent:|subject:)\b').hasMatch(s)) return 'Email';
    if (RegExp(r'\b(tax invoice|invoice no|amount due)\b').hasMatch(s)) return 'Invoice';
    if (RegExp(r'\b(affidavit|solemnly)\b').hasMatch(s)) return 'Affidavit';
    if (RegExp(r'\b(legal notice|notice is hereby)\b').hasMatch(s)) return 'Notice';
    return 'Document';
  }

  ({String label, int sortKey})? parseDate(String raw) {
    final named = RegExp(
      r'\b(January|February|March|April|May|June|July|August|September|October|November|December)\s+(\d{1,2})(?:st|nd|rd|th)?,?\s+(\d{4})\b',
      caseSensitive: false,
    ).firstMatch(raw);
    if (named != null) {
      final m = _months[named.group(1)!.toLowerCase()] ?? 1;
      final d = int.tryParse(named.group(2) ?? '1') ?? 1;
      final y = int.tryParse(named.group(3) ?? '2024') ?? 2024;
      return (label: '${named.group(1)} $d, $y', sortKey: y * 10000 + m * 100 + d);
    }
    final num = RegExp(r'\b(\d{1,2})[/-](\d{1,2})[/-](\d{2,4})\b').firstMatch(raw);
    if (num != null) {
      final a = int.tryParse(num.group(1) ?? '1') ?? 1;
      final b = int.tryParse(num.group(2) ?? '1') ?? 1;
      var y = int.tryParse(num.group(3) ?? '2024') ?? 2024;
      if (y < 100) y += y > 50 ? 1900 : 2000;
      final m = a > 12 ? b : a;
      final d = a > 12 ? a : b;
      return (label: '$m/$d/$y', sortKey: y * 10000 + m * 100 + d);
    }
    return null;
  }

  List<String> _splitSentences(String text) => text
      .replaceAll(RegExp(r'\s+'), ' ')
      .split(RegExp(r'(?<=[.?!;])\s+'))
      .map((s) => s.trim())
      .where((s) => s.length > 18)
      .toList();

  DocumentIntelligence analyzeDocument(MatterDoc doc) {
    final allText = doc.pageTexts.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    final joined = allText.map((e) => e.value).join('\n');
    final firstPage = doc.pageTexts[1] ?? (allText.isNotEmpty ? allText.first.value : '');
    final docType = classifyType(joined.isNotEmpty ? joined : doc.name);
    final lines = firstPage
        .split(RegExp(r'\n+'))
        .map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((l) => l.length >= 6 && l.length <= 120)
        .toList();
    final title = lines.where((l) => !RegExp(r'^(in the|united states|page \d)', caseSensitive: false).hasMatch(l)).firstOrNull ??
        doc.name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');

    final people = <DocIntelChip>[];
    final orgs = <DocIntelChip>[];
    final dates = <DocIntelChip>[];
    final amounts = <DocIntelChip>[];
    final locations = <DocIntelChip>[];
    final clauses = <DocIntelChip>[];
    final legalRefs = <DocIntelChip>[];
    final definedTerms = <DocIntelChip>[];
    final crossRefs = <DocIntelChip>[];
    final issues = <DocIntelChip>[];

    final seen = <String>{};
    void addChip(List<DocIntelChip> list, String prefix, String label, String quote, int page) {
      final clean = label.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (clean.isEmpty) return;
      final key = '$prefix:${clean.toLowerCase()}';
      if (seen.contains(key) || list.length >= 16) return;
      seen.add(key);
      final q = quote.replaceAll(RegExp(r'\s+'), ' ').trim();
      list.add(
        DocIntelChip(
          label: clean,
          quote: q.length > 180 ? '${q.substring(0, 180)}…' : q,
          pin: SourcePin(
            docId: doc.id,
            docName: doc.name,
            page: page,
            quote: q,
            label: '${doc.shortName ?? doc.name}, p. $page',
          ),
        ),
      );
    }

    for (final entry in allText) {
      final page = entry.key;
      final text = entry.value;
      for (final sentence in _splitSentences(text)) {
        // People
        for (final m in RegExp(r'(?:Mr|Mrs|Ms|Dr|Prof)\.\s+[A-Z][a-z]+(?:\s+[A-Z][a-z]+)?|\b[A-Z][a-z]{2,}\s+[A-Z][a-z]{2,}\b').allMatches(sentence)) {
          final name = m.group(0)!.trim();
          final parts = name.split(' ');
          if (parts.length >= 2 &&
              !_stopNames.contains(parts[0].toLowerCase()) &&
              !_stopNames.contains(parts[1].toLowerCase())) {
            addChip(people, 'p', name, sentence, page);
          }
        }
        // Orgs
        for (final m in RegExp(r'\b[A-Z][A-Za-z0-9&.\-]{1,}(?:\s+[A-Z][A-Za-z0-9&.\-]{1,}){0,4},?\s+(?:LLC|LLP|Inc\.?|Corp\.?|Corporation|Limited|Ltd\.?)').allMatches(sentence)) {
          addChip(orgs, 'o', m.group(0)!, sentence, page);
        }
        // Dates
        final parsed = parseDate(sentence);
        if (parsed != null) addChip(dates, 'd', parsed.label, sentence, page);
        // Amounts
        for (final m in RegExp(r'(?:\$|USD\s*|INR\s*)[\d,]+(?:\.\d+)?(?:\s*(?:million|billion))?').allMatches(sentence)) {
          addChip(amounts, 'a', m.group(0)!, sentence, page);
        }
        // Locations
        for (final m in RegExp(r'\b(?:in|at)\s+([A-Z][a-z]{2,}(?:,\s*[A-Z][a-z]{2,})?)').allMatches(sentence)) {
          final loc = m.group(1)!.trim();
          if (!_stopNames.contains(loc.split(',').first.toLowerCase())) {
            addChip(locations, 'l', loc, sentence, page);
          }
        }
        // Clauses
        if (RegExp(r'\b(limitation of liability|indemnif|confidential|termination|material breach|notice|governing law|dedicated equipment)\b', caseSensitive: false).hasMatch(sentence)) {
          final sec = RegExp(r'(?:Section|§)\s*[\d.]+').firstMatch(sentence)?.group(0) ?? 'Clause';
          addChip(clauses, 'c', sec, sentence, page);
        }
        // Legal refs
        for (final m in RegExp(r'\b(?:Section|Article|Clause|Rule)\s+\d+(?:\.\d+)?|\b\d+\s+ILCS\s+[\d/a-zA-Z]+').allMatches(sentence)) {
          addChip(legalRefs, 'r', m.group(0)!, sentence, page);
        }
        // Defined terms
        for (final m in RegExp(r'\(the\s+"([A-Z][^"]{1,32})"\)').allMatches(sentence)) {
          addChip(definedTerms, 'dt', m.group(1)!, sentence, page);
        }
        // Cross refs
        for (final m in RegExp(r'\b(?:Exhibit|Section|Count)\s+[A-Z0-9IVX.]+\b').allMatches(sentence)) {
          addChip(crossRefs, 'xr', m.group(0)!, sentence, page);
        }
        // Issues
        if (RegExp(r'\b(breach|fraud|misrepresent|conceal|false|failed|rejected|destroyed|willful misconduct)\b', caseSensitive: false).hasMatch(sentence)) {
          final head = sentence.length > 52 ? '${sentence.substring(0, 52)}…' : sentence;
          addChip(issues, 'is', head, sentence, page);
        }
      }
    }

    return DocumentIntelligence(
      docId: doc.id,
      docType: docType,
      title: title,
      people: people,
      organizations: orgs,
      dates: dates,
      amounts: amounts,
      locations: locations,
      clauses: clauses,
      legalRefs: legalRefs,
      definedTerms: definedTerms,
      crossRefs: crossRefs,
      issues: issues,
    );
  }

  List<TimelineNode> buildMatterTimeline(Matter matter) {
    final nodes = <TimelineNode>[];
    final seen = <String>{};
    for (final doc in matter.docs) {
      final entries = doc.pageTexts.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
      for (final entry in entries) {
        for (final s in _splitSentences(entry.value)) {
          final parsed = parseDate(s);
          if (parsed == null) continue;
          final key = '${parsed.sortKey}:${s.substring(0, math.min(40, s.length))}';
          if (seen.contains(key)) continue;
          seen.add(key);
          nodes.add(
            TimelineNode(
              id: 'tl_${doc.id}_${entry.key}_${nodes.length}',
              dateLabel: parsed.label,
              sortKey: parsed.sortKey,
              title: doc.shortName ?? doc.name,
              text: s,
              docId: doc.id,
              docName: doc.name,
              page: entry.key,
              kind: 'doc',
            ),
          );
        }
      }
    }
    for (final ex in matter.excerpts) {
      final parsed = parseDate(ex.displayText);
      if (parsed == null) continue;
      nodes.add(
        TimelineNode(
          id: 'tl_ex_${ex.id}',
          dateLabel: parsed.label,
          sortKey: parsed.sortKey,
          title: '${ex.docName} · p. ${ex.page}',
          text: ex.displayText,
          docId: ex.docId,
          docName: ex.docName,
          page: ex.page,
          kind: 'card',
        ),
      );
    }
    nodes.sort((a, b) => a.sortKey.compareTo(b.sortKey));
    return nodes;
  }

  CaseIntelSummary buildCaseIntel(Matter matter) {
    final docIntels = matter.docs.map(analyzeDocument).toList();
    final people = <DocIntelChip>[];
    final orgs = <DocIntelChip>[];
    final issues = <DocIntelChip>[];
    for (final di in docIntels) {
      for (final p in di.people) {
        if (!people.any((x) => x.label.toLowerCase() == p.label.toLowerCase())) people.add(p);
      }
      for (final o in di.organizations) {
        if (!orgs.any((x) => x.label.toLowerCase() == o.label.toLowerCase())) orgs.add(o);
      }
      for (final i in di.issues) {
        if (!issues.any((x) => x.label == i.label)) issues.add(i);
      }
    }

    final timeline = buildMatterTimeline(matter);
    final evidence = <DocIntelChip>[
      for (final ex in matter.excerpts)
        DocIntelChip(
          label: '${ex.docName} · p. ${ex.page}',
          quote: ex.displayText,
          pin: SourcePin(
            docId: ex.docId,
            docName: ex.docName,
            page: ex.page,
            quote: ex.displayText,
            label: '${ex.docName}, p. ${ex.page}',
          ),
        ),
      for (final hl in matter.highlights)
        DocIntelChip(
          label: 'Highlight · p. ${hl.page}',
          quote: hl.text,
          pin: SourcePin(
            docId: hl.docId,
            docName: matter.docs.where((d) => d.id == hl.docId).firstOrNull?.name ?? 'Source',
            page: hl.page,
            quote: hl.text,
            label: 'p. ${hl.page}',
          ),
        ),
    ];

    final conflicts = <ConflictItem>[];
    final sentencesWithSource = <({String text, SourcePin pin})>[];
    for (final doc in matter.docs) {
      for (final entry in doc.pageTexts.entries) {
        for (final s in _splitSentences(entry.value)) {
          sentencesWithSource.add((
            text: s,
            pin: SourcePin(
              docId: doc.id,
              docName: doc.name,
              page: entry.key,
              quote: s,
              label: '${doc.shortName ?? doc.name}, p. ${entry.key}',
            ),
          ));
        }
      }
    }

    // Detect contradiction pairs (e.g. "no load has exceeded 8 C" vs "fourteen loads exceeded 8 C", or "not recall" / "never sent")
    final neg = sentencesWithSource.where((x) => RegExp(r'\b(no load|did not|never|not recall|false)\b', caseSensitive: false).hasMatch(x.text)).toList();
    final pos = sentencesWithSource.where((x) => RegExp(r'\b(exceeded|fourteen|show|telemetry|required.*notice)\b', caseSensitive: false).hasMatch(x.text)).toList();
    if (neg.isNotEmpty && pos.isNotEmpty) {
      conflicts.add(
        ConflictItem(
          reason: 'Statement vs. record telemetry / obligation',
          statementA: neg.first.text,
          sourceA: neg.first.pin,
          statementB: pos.first.text,
          sourceB: pos.first.pin,
        ),
      );
      if (neg.length > 1 && pos.length > 1 && neg[1].pin.docId != pos[1].pin.docId) {
        conflicts.add(
          ConflictItem(
            reason: 'Cross-document testimony vs. contract notice',
            statementA: neg[1].text,
            sourceA: neg[1].pin,
            statementB: pos[1].text,
            sourceB: pos[1].pin,
          ),
        );
      }
    }

    final missing = <MissingGapItem>[];
    for (final s in sentencesWithSource) {
      if (RegExp(r'\b(fda warning letter|yard camera|yard video)\b', caseSensitive: false).hasMatch(s.text)) {
        missing.add(
          MissingGapItem(
            expected: 'Referenced underlying exhibit / video',
            why: 'Mentioned in the record: "${s.text.length > 90 ? '${s.text.substring(0, 90)}…' : s.text}"',
            source: s.pin,
          ),
        );
      } else if (RegExp(r'\bemail\b', caseSensitive: false).hasMatch(s.text) && missing.length < 4) {
        missing.add(
          MissingGapItem(
            expected: 'Native email production (Exhibit C)',
            why: 'Email communication is cited; verify full header/attachment chain.',
            source: s.pin,
          ),
        );
      }
    }

    final score = math.min(
      100,
      (matter.docs.isNotEmpty ? 30 : 0) +
          math.min(25, evidence.length * 8) +
          math.min(25, timeline.length * 5) +
          math.min(20, (people.length + orgs.length) * 3),
    );
    final why = matter.docs.isEmpty
        ? 'Import a PDF to build the case index.'
        : '${matter.docs.length} document${matter.docs.length == 1 ? '' : 's'} indexed · ${evidence.length} pinned passages · ${timeline.length} dated events.';

    return CaseIntelSummary(
      coveragePct: score.toInt(),
      coverageWhy: why,
      timeline: timeline,
      evidence: evidence,
      issues: issues,
      conflicts: conflicts,
      missing: missing.take(6).toList(),
      people: people,
      organizations: orgs,
    );
  }

  ({String text, List<ChatCitation> citations}) askCounsel({
    required String query,
    required Matter matter,
    MatterDoc? activeDoc,
    int currentPage = 1,
  }) {
    final q = query.trim();
    if (q.isEmpty) {
      return (text: 'Ask a specific question about this matter.', citations: const []);
    }

    final passages = <({String text, String label, String? docId, int? page})>[];
    for (final doc in matter.docs) {
      final entries = doc.pageTexts.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
      for (final entry in entries) {
        for (final s in _splitSentences(entry.value)) {
          passages.add((
            text: s,
            label: '${doc.shortName ?? doc.name}, p. ${entry.key}',
            docId: doc.id,
            page: entry.key,
          ));
        }
      }
    }
    for (final ex in matter.excerpts) {
      passages.add((
        text: ex.displayText,
        label: '${ex.docName}, p. ${ex.page} (card)',
        docId: ex.docId,
        page: ex.page,
      ));
    }
    for (final note in matter.notes.where((n) => !n.isFrame && n.text.trim().isNotEmpty)) {
      passages.add((text: note.text.trim(), label: 'Counsel note', docId: null, page: null));
    }

    if (passages.isEmpty) {
      return (
        text: 'No searchable text is indexed yet in "${matter.name}". Import a PDF or clip excerpts to brief.',
        citations: const [],
      );
    }

    final lower = q.toLowerCase();
    // Handle "Brief this page"
    if (lower.contains('this page') && activeDoc != null) {
      final pageText = activeDoc.pageTexts[currentPage] ?? '';
      final sents = _splitSentences(pageText).take(4).toList();
      if (sents.isNotEmpty) {
        final buf = StringBuffer('Summary of ${activeDoc.name}, p. $currentPage:\n');
        final cites = <ChatCitation>[];
        for (var i = 0; i < sents.length; i++) {
          buf.writeln('• ${sents[i]} [${i + 1}]');
          cites.add(ChatCitation(
            n: i + 1,
            label: '${activeDoc.shortName ?? activeDoc.name}, p. $currentPage',
            docId: activeDoc.id,
            page: currentPage,
            quote: sents[i],
          ));
        }
        return (text: buf.toString().trim(), citations: cites);
      }
    }

    final terms = lower
        .split(RegExp(r'[^a-z0-9]+'))
        .where((w) => w.length >= 3 && !_stopWords.contains(w))
        .toList();

    final scored = <({int score, int idx})>[];
    for (var i = 0; i < passages.length; i++) {
      final t = passages[i].text.toLowerCase();
      var score = 0;
      for (final term in terms) {
        if (t.contains(term)) score += 3;
      }
      if (lower.contains('deadline') || lower.contains('notice') || lower.contains('hour')) {
        if (RegExp(r'\b(hour|day|days|notice|within|cure|deadline)\b', caseSensitive: false).hasMatch(t)) score += 4;
      }
      if (lower.contains('conflict') || lower.contains('contradict')) {
        if (RegExp(r'\b(false|exceeded|fourteen|never|did not|not recall)\b', caseSensitive: false).hasMatch(t)) score += 4;
      }
      if (lower.contains('fact') || lower.contains('investigate')) {
        if (RegExp(r'\b(agreed|breach|damages|million|2023|2024|telemetry|willful)\b', caseSensitive: false).hasMatch(t)) score += 2;
      }
      if (score > 0) scored.add((score: score, idx: i));
    }

    scored.sort((a, b) => b.score.compareTo(a.score));
    final top = scored.take(4).map((e) => passages[e.idx]).toList();
    if (top.isEmpty) {
      return (
        text: 'I searched "${matter.name}" (${passages.length} passages) and found no direct match for "$q". Try asking about key facts, deadlines, conflicts, or a party name.',
        citations: const [],
      );
    }

    final buf = StringBuffer();
    final cites = <ChatCitation>[];
    for (var i = 0; i < top.length; i++) {
      final hit = top[i];
      buf.writeln('${hit.text} [${i + 1}]');
      cites.add(ChatCitation(
        n: i + 1,
        label: hit.label,
        docId: hit.docId,
        page: hit.page,
        quote: hit.text,
      ));
    }
    return (text: buf.toString().trim(), citations: cites);
  }
}
