import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/app_models.dart';
import '../theme/app_theme.dart';
import 'api_service.dart';
import 'auth_service.dart';
import 'pdf_service.dart';
import 'pdf_text_extractor.dart';
import 'storage_service.dart';

class PdfInput {
  final String name;
  final Uint8List bytes;

  PdfInput(this.name, this.bytes);
}

class StudyStreakState {
  int goal;
  int best;
  Map<String, int> days;

  StudyStreakState({this.goal = 10, this.best = 0, Map<String, int>? days})
      : days = days ?? {};

  Map<String, dynamic> toJson() => {'goal': goal, 'best': best, 'days': days};

  factory StudyStreakState.fromJson(Map<String, dynamic> json) {
    final raw = json['days'];
    final map = <String, int>{};
    if (raw is Map) {
      for (final e in raw.entries) {
        if (e.value is num) map['${e.key}'] = (e.value as num).toInt();
      }
    }
    return StudyStreakState(
      goal: (json['goal'] as num?)?.toInt() ?? 10,
      best: (json['best'] as num?)?.toInt() ?? 0,
      days: map,
    );
  }
}

class LibraryService extends ChangeNotifier {
  LibraryService._();

  static final LibraryService instance = LibraryService._();

  static const String _foldersKey = 'lib_folders';
  static const String _mattersKey = 'lib_matters';
  static const String _notebooksKey = 'lib_notebooks';
  static const String _sharesKey = 'lib_shares';
  static const String _settingsKey = 'app_settings_v1';
  static const String _streakKey = 'study_streak_v1';
  static const String _matterPrefix = 'matter_';
  static const String _notebookPrefix = 'nb_';

  final List<Folder> _folders = [];
  final List<Matter> _matters = [];
  final List<Notebook> _notebooks = [];
  final List<Share> _shares = [];
  AppSettings settings = AppSettings();
  StudyStreakState streak = StudyStreakState();

  bool _loaded = false;
  String sortBy = 'modified'; // 'name' | 'modified' | 'opened' | 'created'
  bool sortAsc = false;

  Timer? _saveTimer;
  bool _dirty = false;
  bool _dirtyIndex = false;
  bool _dirtyAllItems = false;
  final Set<String> _dirtyMatterIds = <String>{};
  final Set<String> _dirtyNotebookIds = <String>{};

  bool get loaded => _loaded;
  String get owner => AuthService.instance.ownerKey;
  bool get isGuest => AuthService.instance.guestMode;
  List<Folder> get folders => List.unmodifiable(_folders);
  List<Matter> get allMatters => List.unmodifiable(_matters);
  List<Notebook> get allNotebooks => List.unmodifiable(_notebooks);
  List<Share> get shares => List.unmodifiable(_shares);

  Future<void> init() async {
    if (_loaded) return;
    _decode(
      StorageService.instance.getString(_foldersKey),
      (json) => _folders.add(Folder.fromJson(json)),
    );
    var migrated = false;
    migrated |= _loadCollection(
      StorageService.instance.getString(_mattersKey),
      itemPrefix: _matterPrefix,
      legacyDetector: (json) =>
          json.containsKey('docs') ||
          json.containsKey('excerpts') ||
          json.containsKey('strokes') ||
          json.containsKey('notes') ||
          json.containsKey('tasks'),
      fromJson: Matter.fromJson,
      add: _matters.add,
    );
    migrated |= _loadCollection(
      StorageService.instance.getString(_notebooksKey),
      itemPrefix: _notebookPrefix,
      legacyDetector: (json) =>
          json.containsKey('pages') || json.containsKey('marks'),
      fromJson: Notebook.fromJson,
      add: _notebooks.add,
    );
    _decode(
      StorageService.instance.getString(_sharesKey),
      (json) => _shares.add(Share.fromJson(json)),
    );
    if (migrated) {
      await _migrateLegacyCollections();
    }
    final rawSettings = StorageService.instance.getString(_settingsKey);
    if (rawSettings != null && rawSettings.isNotEmpty) {
      try {
        settings = AppSettings.fromJson(Map<String, dynamic>.from(jsonDecode(rawSettings) as Map));
      } catch (_) {}
    }
    final rawStreak = StorageService.instance.getString(_streakKey);
    if (rawStreak != null && rawStreak.isNotEmpty) {
      try {
        streak = StudyStreakState.fromJson(Map<String, dynamic>.from(jsonDecode(rawStreak) as Map));
      } catch (_) {}
    }

    AuthService.instance.addListener(_onAuthChanged);
    await ensureSeedForCurrentOwner();
    _loaded = true;
    notifyListeners();
    unawaited(refreshSharesFromServer());
  }

  void _decode(String? raw, void Function(Map<String, dynamic>) add) {
    if (raw == null || raw.isEmpty) return;
    try {
      final list = jsonDecode(raw) as List;
      for (final item in list.whereType<Map>()) {
        add(Map<String, dynamic>.from(item));
      }
    } catch (_) {}
  }

  /// Loads a collection whose index (`lib_matters` / `lib_notebooks`) may be
  /// either the legacy full-object array or the new lightweight metadata index
  /// pointing at per-item keys (`matter_<id>` / `nb_<id>`).
  ///
  /// Returns true when legacy full objects were encountered and need migrating.
  bool _loadCollection<T>(
    String? raw, {
    required String itemPrefix,
    required bool Function(Map<String, dynamic>) legacyDetector,
    required T Function(Map<String, dynamic>) fromJson,
    required void Function(T) add,
  }) {
    if (raw == null || raw.isEmpty) return false;
    var foundLegacy = false;
    try {
      final list = jsonDecode(raw) as List;
      for (final item in list.whereType<Map>()) {
        final json = Map<String, dynamic>.from(item);
        if (legacyDetector(json)) {
          foundLegacy = true;
          add(fromJson(json));
          continue;
        }
        final id = json['id'] as String?;
        T? loaded;
        if (id != null) {
          final itemRaw = StorageService.instance.getString('$itemPrefix$id');
          if (itemRaw != null && itemRaw.isNotEmpty) {
            try {
              loaded = fromJson(
                Map<String, dynamic>.from(jsonDecode(itemRaw) as Map),
              );
            } catch (_) {}
          }
        }
        add(loaded ?? fromJson(json));
      }
    } catch (_) {}
    return foundLegacy;
  }

  Map<String, dynamic> _matterIndexEntry(Matter m) => {
        'id': m.id,
        'name': m.name,
        'owner': m.owner,
        'folderId': m.folderId,
        'createdAt': m.createdAt,
        'updatedAt': m.updatedAt,
        'lastOpenedAt': m.lastOpenedAt,
      };

  Map<String, dynamic> _notebookIndexEntry(Notebook n) => {
        'id': n.id,
        'title': n.title,
        'owner': n.owner,
        'tag': n.tag,
        'mode': n.mode.name,
        'coverColor': n.coverColor,
        'createdAt': n.createdAt,
        'updatedAt': n.updatedAt,
        'lastOpenedAt': n.lastOpenedAt,
      };

  Future<void> _migrateLegacyCollections() async {
    final writes = <Future<void>>[];
    for (final m in _matters) {
      writes.add(
        StorageService.instance.setString(
          '$_matterPrefix${m.id}',
          jsonEncode(m.toJson()),
        ),
      );
    }
    for (final n in _notebooks) {
      writes.add(
        StorageService.instance.setString(
          '$_notebookPrefix${n.id}',
          jsonEncode(n.toJson()),
        ),
      );
    }
    writes.add(
      StorageService.instance.setString(
        _mattersKey,
        jsonEncode(_matters.map(_matterIndexEntry).toList()),
      ),
    );
    writes.add(
      StorageService.instance.setString(
        _notebooksKey,
        jsonEncode(_notebooks.map(_notebookIndexEntry).toList()),
      ),
    );
    await Future.wait(writes);
  }

  void _onAuthChanged() {
    unawaited(ensureSeedForCurrentOwner());
    unawaited(refreshSharesFromServer());
    notifyListeners();
  }

  // -------------------------------------------------------------------------
  // Reads
  // -------------------------------------------------------------------------

  List<Folder> get visibleFolders =>
      _folders.where((f) => f.owner == owner).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  List<Matter> get visibleMatters =>
      _matters.where((m) => m.owner == owner).toList();

  List<Notebook> get visibleNotebooks =>
      _notebooks.where((n) => n.owner == owner).toList();

  List<Matter> sortedMatters(Iterable<Matter> source) {
    final list = source.toList();
    list.sort((a, b) {
      int cmp;
      switch (sortBy) {
        case 'name':
          cmp = a.name.toLowerCase().compareTo(b.name.toLowerCase());
          break;
        case 'created':
          cmp = a.createdAt.compareTo(b.createdAt);
          break;
        case 'opened':
          cmp = (a.lastOpenedAt ?? 0).compareTo(b.lastOpenedAt ?? 0);
          break;
        default:
          cmp = a.updatedAt.compareTo(b.updatedAt);
      }
      if (cmp == 0) cmp = a.name.compareTo(b.name);
      return sortAsc ? cmp : -cmp;
    });
    return list;
  }

  int get documentTotal =>
      visibleMatters.fold(0, (sum, m) => sum + m.documentCount);

  int get excerptTotal =>
      visibleMatters.fold(0, (sum, m) => sum + m.excerptCount);

  List<Share> get receivedShares {
    final me = AuthService.instance.user?.email;
    if (me == null) return [];
    return _shares
        .where((s) => s.toEmail == me && s.fromEmail != me)
        .toList()
      ..sort((a, b) => b.sharedAt.compareTo(a.sharedAt));
  }

  List<Share> get sentShares {
    final me = AuthService.instance.user?.email;
    if (me == null) return [];
    return _shares.where((s) => s.fromEmail == me).toList()
      ..sort((a, b) => b.sharedAt.compareTo(a.sharedAt));
  }

  int get unreadShareCount => receivedShares.where((s) => s.openedAt == null).length;

  Matter? matterById(String id) => _matters.where((m) => m.id == id).firstOrNull;
  Notebook? notebookById(String id) => _notebooks.where((n) => n.id == id).firstOrNull;

  // -------------------------------------------------------------------------
  // Settings & Study Streak
  // -------------------------------------------------------------------------

  Future<void> updateSettings(void Function(AppSettings s) fn) async {
    fn(settings);
    await StorageService.instance.setString(_settingsKey, jsonEncode(settings.toJson()));
    notifyListeners();
  }

  String _dayKey(DateTime dt) =>
      '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

  int get todayMarksCount => streak.days[_dayKey(DateTime.now())] ?? 0;

  int get currentStreakDays {
    var count = 0;
    var cursor = DateTime.now();
    for (var i = 0; i < 60; i++) {
      final k = _dayKey(cursor);
      final n = streak.days[k] ?? 0;
      if (n >= streak.goal) {
        count++;
        cursor = cursor.subtract(const Duration(days: 1));
      } else if (i == 0) {
        cursor = cursor.subtract(const Duration(days: 1));
      } else {
        break;
      }
    }
    return count;
  }

  List<({String key, String label, int count, bool met})> get lastWeekStreak {
    const labels = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    final now = DateTime.now();
    return List.generate(7, (i) {
      final d = now.subtract(Duration(days: 6 - i));
      final k = _dayKey(d);
      final c = streak.days[k] ?? 0;
      return (key: k, label: labels[d.weekday - 1], count: c, met: c >= streak.goal);
    });
  }

  Future<void> recordStudyMark([int delta = 1]) async {
    final k = _dayKey(DateTime.now());
    streak.days[k] = (streak.days[k] ?? 0) + delta;
    final cur = currentStreakDays;
    if (cur > streak.best) streak.best = cur;
    await StorageService.instance.setString(_streakKey, jsonEncode(streak.toJson()));
    notifyListeners();
  }

  // -------------------------------------------------------------------------
  // Seeding (Exact Apex Holdings v. Meridian Logistics from liquidtt)
  // -------------------------------------------------------------------------

  Future<void> ensureSeedForCurrentOwner() async {
    if (!AuthService.instance.ready) return;
    final me = owner;
    final seededKey = 'seeded_v3_$me';
    if (StorageService.instance.getString(seededKey) == '1') return;
    if (_matters.any((m) => m.owner == me) || _notebooks.any((n) => n.owner == me)) {
      await StorageService.instance.setString(seededKey, '1');
      return;
    }
    try {
      await _seedDemo(me);
      await StorageService.instance.setString(seededKey, '1');
      _dirty = true;
      _dirtyAllItems = true;
      _dirtyIndex = true;
      await _flush();
      notifyListeners();
    } catch (e) {
      debugPrint('Seed failed: $e');
    }
  }

  Future<Matter> loadSampleMatter() async {
    final matter = await _buildSampleMatter(owner);
    _matters.add(matter);
    _scheduleSave(matterId: matter.id);
    await _flush();
    notifyListeners();
    return matter;
  }

  Future<void> _seedDemo(String me) async {
    final matter = await _buildSampleMatter(me);
    _matters.add(matter);

    final notebook = Notebook(
      id: newId('nb_'),
      title: 'Civil Procedure — Hearing Notes',
      owner: me,
      tag: 'Litigation',
      coverColor: 0xFFF59E0B,
      createdAt: nowMs() - const Duration(days: 2).inMilliseconds,
      updatedAt: nowMs() - const Duration(hours: 5).inMilliseconds,
      lastOpenedAt: nowMs() - const Duration(hours: 5).inMilliseconds,
      pages: [
        NotebookPage(
          pageNumber: 1,
          pattern: PaperPattern.ruled,
          tint: NotebookTint.white,
          stickies: [
            NotebookSticky(
              id: newId('ns_'),
              position: const Offset(72, 96),
              style: 'sticky',
              color: 0xFFFFF3BF,
              width: 310,
              text: 'Hearing prep\n• §9.1 Limitation of liability carveout\n• Feb 11, 2023 Chen email vs. telemetry\n• Load ML-4419 damages (\$2.4M insulin)',
            ),
            NotebookSticky(
              id: newId('ns_'),
              position: const Offset(72, 310),
              style: 'text',
              color: 0xFF1E293B,
              width: 580,
              text: 'Willful misconduct :: Concealing 14 prior excursions & FDA warning letter\nNotice period :: 4 hours written notice under Section 4.2',
            ),
          ],
        ),
      ],
    );
    _notebooks.add(notebook);
  }

  Future<Matter> _buildSampleMatter(String me) async {
    final complaintPages = [
      [
        'UNITED STATES DISTRICT COURT  //  NORTHERN DISTRICT OF ILLINOIS',
        'Apex Holdings LLC, Plaintiff, v. Meridian Logistics, Inc., Defendant.  Case No. 24-cv-1184.',
        '## Nature of the Action',
        '1. This is an action for breach of contract, fraudulent inducement, and violation of the Illinois Consumer Fraud and Deceptive Business Practices Act arising from Defendant\'s failure to perform under the Master Supply and Logistics Agreement dated March 4, 2023 (the "Agreement").',
        '2. Plaintiff trusted Defendant to move refrigerated pharmaceutical cargo from Chicago to regional hospitals. Defendant instead rerouted loads, falsified temperature logs, and concealed a prior FDA warning letter.',
        '## Parties',
        '3. Apex Holdings LLC is a Delaware limited liability company with its principal place of business in Chicago, Illinois.',
        '4. Meridian Logistics, Inc. is an Illinois corporation with its principal place of business in Joliet, Illinois.',
        '## Facts',
        '5. On February 11, 2023, Meridian\'s Vice President of Operations, Elena Chen, represented in writing that Meridian maintained validated cold-chain equipment on every tractor assigned to pharmaceutical work and that "no load has exceeded 8 C in the last twenty-four months."',
        '6. Those representations were false. Internal telemetry produced in a parallel state investigation shows at least fourteen loads exceeded 8 C between June 2021 and January 2023.',
      ],
      [
        '7. Apex executed the Agreement on March 4, 2023, in reliance on Chen\'s written assurances and on Exhibit B, which listed twelve refrigerated trailers as dedicated to Apex.',
        '8. Section 4.2 of the Agreement required Meridian to notify Apex in writing within four hours of any temperature excursion above 8 C.',
        '9. On August 19, 2023, Load ML-4419, carrying \$2.4 million of insulin, sat unattended at a Joliet yard for eleven hours. Yard cameras show the reefer unit powered down at 2:14 a.m. Meridian never sent the required notice.',
        '10. Apex discovered the excursion only after a hospital pharmacist rejected the shipment on August 20, 2023. The product was destroyed.',
        '11. Section 9.1 of the Agreement caps consequential damages except in cases of willful misconduct or fraud. Apex alleges that concealing telemetry and the FDA warning letter constitutes willful misconduct.',
        '## Claims',
        '12. Count I - Breach of contract. Meridian breached Sections 4.2, 5.1, and Exhibit B by failing to maintain dedicated equipment, failing to notify, and delivering adulterated goods.',
        '13. Count II - Fraudulent inducement. Chen\'s February 11 email was a knowing misrepresentation of present fact, made to induce Apex to sign.',
        '14. Count III - Illinois Consumer Fraud Act. Meridian\'s temperature-log practice was a deceptive act in the conduct of trade or commerce.',
      ],
      [
        'WHEREFORE, Plaintiff respectfully requests that the Court enter judgment in its favor and award: (a) compensatory damages in an amount to be proved at trial, believed to exceed \$6,800,000; (b) a declaration that the consequential-damages cap in Section 9.1 does not apply; (c) punitive damages; (d) attorneys\' fees under 815 ILCS 505/10a; and (e) such other relief as the Court deems just.',
        'Jury demand. Plaintiff demands a trial by jury on all issues so triable.',
        'Dated: April 2, 2024.  Respectfully submitted,  /s/ Priya Raman  HARPER RAMAN LLP  Counsel for Apex Holdings LLC',
        '## Exhibit list referenced herein',
        'Exhibit A - Master Supply and Logistics Agreement (March 4, 2023). Exhibit B - Dedicated equipment schedule. Exhibit C - Chen email dated February 11, 2023. Exhibit D - Load ML-4419 telemetry extract.',
      ],
    ];

    final agreementPages = [
      [
        'This Master Supply and Logistics Agreement (the "Agreement") is entered into as of March 4, 2023, by and between Apex Holdings LLC ("Shipper") and Meridian Logistics, Inc. ("Carrier").',
        '## 1. Scope',
        '1.1 Carrier shall provide refrigerated motor-carrier services for pharmaceutical products designated by Shipper from time to time, including pickup, linehaul, and delivery to licensed pharmacies and hospital loading docks.',
        '## 4. Temperature control',
        '4.1 Carrier shall maintain product temperature between 2 C and 8 C at all times while goods are in Carrier\'s care, custody, or control.',
        '4.2 Carrier shall notify Shipper in writing within four (4) hours of any temperature excursion above 8 C or below 2 C, and shall retain telemetry files for thirty-six (36) months.',
        '4.3 Failure to provide notice under Section 4.2 is a material breach. Shipper may, without prejudice to other remedies, reject the affected load and charge Carrier the landed cost of the goods plus reasonable disposal fees.',
      ],
      [
        '## 5. Dedicated equipment',
        '5.1 Carrier represents that the trailers listed on Exhibit B are dedicated to Shipper\'s account and shall not be used for other customers without prior written consent.',
        '5.2 Carrier shall not power down a refrigeration unit while pharmaceutical cargo is aboard except for documented mechanical failure, in which case Section 4.2 notice is still required.',
        '## 9. Limitation of liability',
        '9.1 Except in cases of willful misconduct, gross negligence, or fraud, neither party shall be liable for consequential, incidental, or punitive damages, including lost profits.',
        '9.2 The cap in Section 9.1 shall not apply to Carrier\'s indemnity obligations for third-party bodily injury or to any claim arising from falsified records.',
        '## 12. Entire agreement',
        '12.1 This Agreement, including Exhibits A through D, constitutes the entire agreement of the parties and supersedes all prior negotiations. No amendment is effective unless in a writing signed by both parties.',
        'IN WITNESS WHEREOF, the parties have executed this Agreement as of the date first written above.',
      ],
    ];

    final depositionPages = [
      [
        'Taken April 18, 2024  //  Chicago, Illinois  //  Reported by M. Okonkwo, CSR.',
        '## Appearance',
        'Q. (by Ms. Raman) Ms. Chen, you were Vice President of Operations at Meridian from 2021 through February 2024, correct?',
        'A. Yes.',
        'Q. I am showing you Exhibit C, an email you sent to Apex on February 11, 2023. You wrote, quote, no load has exceeded 8 C in the last twenty-four months, unquote. Did I read that correctly?',
        'A. That is what the email says.',
        'Q. At the time you sent that email, you had access to Meridian\'s reefer telemetry dashboard, correct?',
        'A. I could log in, yes.',
        'Q. And that dashboard would have shown you the fourteen excursions between June 2021 and January 2023 that Apex later obtained from the state file, true?',
        'A. I did not review the dashboard before I sent the email. I relied on what dispatch told me.',
      ],
      [
        'Q. Dispatch reported to you, yes?',
        'A. They reported weekly exception summaries.',
        'Q. Those summaries listed temperature exceptions, did they not?',
        'A. Sometimes. Not always in a form I would call complete.',
        'Q. Turning to Load ML-4419. You were the on-call operations lead the night of August 19, 2023?',
        'A. I was on the rotation. I do not recall being called.',
        'Q. Section 4.2 of the Agreement required written notice within four hours of an excursion. Did Meridian send that notice?',
        'A. I do not believe a notice went out that night. I learned about the load the next afternoon.',
        'Q. Did anyone at Meridian power down the reefer on ML-4419?',
        'A. Units sometimes cycle. I would not call that powering down. I have not seen the yard video.',
        'Q. Have you seen the telemetry that shows the unit at ambient from 2:14 a.m. until 1:03 p.m.?',
        'A. I saw a chart in my lawyer\'s office last week. I am not a telemetry expert.',
      ],
    ];

    final complaintBytes = await _buildSamplePdf('First Amended Complaint', complaintPages);
    final agreementBytes = await _buildSamplePdf('Master Supply and Logistics Agreement', agreementPages);
    final depositionBytes = await _buildSamplePdf('Videotaped Deposition of Elena Chen', depositionPages);

    Map<int, String> toPageMap(List<List<String>> pages) => {
          for (var i = 0; i < pages.length; i++) i + 1: pages[i].join('\n'),
        };

    final doc1 = MatterDoc(
      id: newId('d_'),
      name: 'First Amended Complaint.pdf',
      shortName: 'Complaint',
      exhibit: 'Ex. 1',
      pageCount: complaintPages.length,
      size: complaintBytes.length,
      importedAt: nowMs(),
      pageTexts: toPageMap(complaintPages),
      toc: [
        DocTocEntry(title: 'Nature of the Action', page: 1),
        DocTocEntry(title: 'Parties & Facts', page: 1),
        DocTocEntry(title: 'Claims (Counts I–III)', page: 2),
        DocTocEntry(title: 'Prayer for Relief', page: 3),
      ],
    );
    final doc2 = MatterDoc(
      id: newId('d_'),
      name: 'Supply and Logistics Agreement.pdf',
      shortName: 'Supply Agreement',
      exhibit: 'Ex. A',
      pageCount: agreementPages.length,
      size: agreementBytes.length,
      importedAt: nowMs(),
      pageTexts: toPageMap(agreementPages),
      toc: [
        DocTocEntry(title: '1. Scope & 4. Temperature control', page: 1),
        DocTocEntry(title: '5. Dedicated equipment', page: 2),
        DocTocEntry(title: '9. Limitation of liability', page: 2),
      ],
    );
    final doc3 = MatterDoc(
      id: newId('d_'),
      name: 'Chen Deposition Excerpts.pdf',
      shortName: 'Chen Dep.',
      exhibit: 'Ex. C',
      pageCount: depositionPages.length,
      size: depositionBytes.length,
      importedAt: nowMs(),
      pageTexts: toPageMap(depositionPages),
      toc: [
        DocTocEntry(title: 'Appearance & Feb 11 Email', page: 1),
        DocTocEntry(title: 'Load ML-4419 Excursion', page: 2),
      ],
    );

    await Future.wait([
      StorageService.instance.setBytes(doc1.pdfKey, complaintBytes),
      StorageService.instance.setBytes(doc2.pdfKey, agreementBytes),
      StorageService.instance.setBytes(doc3.pdfKey, depositionBytes),
    ]);

    final matter = Matter(
      id: newId('m_'),
      name: 'Apex Holdings v. Meridian Logistics',
      client: 'Apex Holdings LLC',
      docket: '24-cv-1184',
      owner: me,
      createdAt: nowMs() - const Duration(days: 4).inMilliseconds,
      updatedAt: nowMs() - const Duration(hours: 1).inMilliseconds,
      lastOpenedAt: nowMs(),
      docs: [doc1, doc2, doc3],
      bookmarks: [
        DocBookmark(id: newId('bm_'), docId: doc1.id, page: 2, label: 'Load ML-4419 & Claims'),
        DocBookmark(id: newId('bm_'), docId: doc2.id, page: 2, label: '§9.1 Liability Cap'),
      ],
    );

    try {
      final rendered1 = await PdfService.instance.renderPage(
        doc1.id,
        complaintBytes,
        1,
        targetWidth: 1100,
      );
      final rendered2 = await PdfService.instance.renderPage(
        doc2.id,
        agreementBytes,
        2,
        targetWidth: 1100,
      );
      final crop1 = await PdfService.instance.cropPng(
        rendered1.bytes,
        const Rect.fromLTWH(0.08, 0.56, 0.84, 0.14),
      );
      final crop2 = await PdfService.instance.cropPng(
        rendered2.bytes,
        const Rect.fromLTWH(0.08, 0.34, 0.84, 0.14),
      );

      final e1 = Excerpt(
        id: newId('e_'),
        docId: doc1.id,
        docName: doc1.name,
        page: 1,
        x: 310,
        y: 42,
        w: 280,
        h: 210,
        extractedText:
            'On February 11, 2023, Meridian\'s VP Elena Chen represented in writing that "no load has exceeded 8 C in the last twenty-four months." Internal telemetry shows at least fourteen loads exceeded 8 C.',
        note:
            'On February 11, 2023, Meridian\'s VP Elena Chen represented in writing that "no load has exceeded 8 C in the last twenty-four months." Internal telemetry shows at least fourteen loads exceeded 8 C.',
        tag: 'contradiction',
        tags: ['Feb 11 email', 'Telemetry'],
        color: 0xFFA33B3B,
        cardColor: 0xFFFFE3E3,
        rectNorm: [0.08, 0.56, 0.84, 0.14],
        createdAt: nowMs(),
      );
      final e2 = Excerpt(
        id: newId('e_'),
        docId: doc2.id,
        docName: doc2.name,
        page: 2,
        x: 310,
        y: 288,
        w: 280,
        h: 200,
        extractedText:
            'Section 9.1: Except in cases of willful misconduct, gross negligence, or fraud, neither party shall be liable for consequential, incidental, or punitive damages.',
        note:
            'Section 9.1: Except in cases of willful misconduct, gross negligence, or fraud, neither party shall be liable for consequential, incidental, or punitive damages.',
        tag: 'hot',
        tags: ['Damages cap'],
        color: 0xFFC45C26,
        cardColor: 0xFFFFF3BF,
        rectNorm: [0.08, 0.34, 0.84, 0.14],
        createdAt: nowMs(),
      );
      await StorageService.instance.setBytes(e1.imageKey, crop1);
      await StorageService.instance.setBytes(e2.imageKey, crop2);
      matter.excerpts.addAll([e1, e2]);

      matter.highlights.addAll([
        PdfHighlight(
          id: newId('hl_'),
          docId: doc1.id,
          page: 1,
          text: e1.extractedText,
          rectNorm: [0.08, 0.56, 0.84, 0.14],
          tag: 'contradiction',
          color: 0xFFFCA5A5,
        ),
        PdfHighlight(
          id: newId('hl_'),
          docId: doc2.id,
          page: 2,
          text: e2.extractedText,
          rectNorm: [0.08, 0.34, 0.84, 0.14],
          tag: 'hot',
          color: 0xFFFFE566,
        ),
      ]);

      final sticky = StickyNote(
        id: newId('n_'),
        x: 32,
        y: 120,
        width: 244,
        height: 148,
        tag: 'to-do',
        color: 0xFFD0EBFF,
        text: 'Cap does not apply to willful misconduct.\nConfirm notice period in §4.2 & §9.2 against Chen deposition admissions.',
        createdAt: nowMs(),
      );
      matter.notes.add(sticky);
      matter.links.addAll([
        CanvasLink(id: newId('l_'), fromId: sticky.id, toId: e1.id, label: 'Falsified log'),
        CanvasLink(id: newId('l_'), fromId: sticky.id, toId: e2.id, label: 'Carveout'),
      ]);
      matter.docLinks.add(
        DocLink(
          id: newId('dl_'),
          docAId: doc1.id,
          pageA: 1,
          textA: 'Chen Feb 11 representation vs 14 excursions',
          docBId: doc3.id,
          pageB: 1,
          textB: 'Chen admits access to telemetry dashboard',
          createdAt: nowMs(),
        ),
      );
    } catch (e) {
      debugPrint('Demo excerpt seeding skipped: $e');
    }

    return matter;
  }

  Future<Uint8List> _buildSamplePdf(String title, List<List<String>> pages) async {
    final doc = pw.Document();
    for (var i = 0; i < pages.length; i++) {
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.letter,
          margin: const pw.EdgeInsets.fromLTRB(54, 48, 54, 48),
          build: (context) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                'APEX HOLDINGS v. MERIDIAN LOGISTICS  //  WORK PRODUCT',
                style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey600),
              ),
              pw.SizedBox(height: 6),
              pw.Text(
                title,
                style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                'Page ${i + 1} of ${pages.length}',
                style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
              ),
              pw.Divider(height: 14),
              ...pages[i].map(
                (paragraph) {
                  final isHeading = paragraph.startsWith('## ');
                  return pw.Padding(
                    padding: pw.EdgeInsets.only(bottom: isHeading ? 5 : 8, top: isHeading ? 4 : 0),
                    child: pw.Text(
                      isHeading ? paragraph.substring(3) : paragraph,
                      style: pw.TextStyle(
                        fontSize: isHeading ? 12 : 10.5,
                        fontWeight: isHeading ? pw.FontWeight.bold : pw.FontWeight.normal,
                        lineSpacing: 3.5,
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      );
    }
    return doc.save();
  }

  // -------------------------------------------------------------------------
  // Mutations
  // -------------------------------------------------------------------------

  /// Schedules a debounced save.
  ///
  /// Passing [matterId] or [notebookId] only rewrites that item's per-item key
  /// plus the tiny metadata index, instead of re-encoding every matter/notebook
  /// on each ink stroke. Calls without an id (folders, shares, deletes) refresh
  /// the index/collections; `_dirtyAllItems` is reserved as a safe fallback for
  /// bulk mutations.
  void _scheduleSave({
    String? matterId,
    String? notebookId,
    bool allItems = false,
  }) {
    _dirty = true;
    if (matterId != null) _dirtyMatterIds.add(matterId);
    if (notebookId != null) _dirtyNotebookIds.add(notebookId);
    // Fallback for unscoped mutations: persist every item so nothing is lost.
    if (matterId == null && notebookId == null && !allItems) allItems = true;
    if (allItems) _dirtyAllItems = true;
    _dirtyIndex = true;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 650), () {
      unawaited(_flush());
    });
  }

  Future<void> _flush() async {
    if (!_dirty) return;
    _dirty = false;
    final matterIds = _dirtyMatterIds.toList();
    final notebookIds = _dirtyNotebookIds.toList();
    final allItems = _dirtyAllItems;
    final writeIndex = _dirtyIndex;
    _dirtyMatterIds.clear();
    _dirtyNotebookIds.clear();
    _dirtyAllItems = false;
    _dirtyIndex = false;

    final writes = <Future<void>>[];
    final matterById = {for (final m in _matters) m.id: m};
    final notebookById = {for (final n in _notebooks) n.id: n};

    if (allItems) {
      matterIds
        ..clear()
        ..addAll(matterById.keys);
      notebookIds
        ..clear()
        ..addAll(notebookById.keys);
    }
    for (final id in matterIds) {
      final m = matterById[id];
      if (m != null) {
        writes.add(
          StorageService.instance.setString(
            '$_matterPrefix$id',
            jsonEncode(m.toJson()),
          ),
        );
      }
    }
    for (final id in notebookIds) {
      final n = notebookById[id];
      if (n != null) {
        writes.add(
          StorageService.instance.setString(
            '$_notebookPrefix$id',
            jsonEncode(n.toJson()),
          ),
        );
      }
    }

    writes.addAll([
      StorageService.instance.setString(
        _foldersKey,
        jsonEncode(_folders.map((f) => f.toJson()).toList()),
      ),
      StorageService.instance.setString(
        _sharesKey,
        jsonEncode(_shares.map((s) => s.toJson()).toList()),
      ),
    ]);
    if (writeIndex) {
      writes.addAll([
        StorageService.instance.setString(
          _mattersKey,
          jsonEncode(_matters.map(_matterIndexEntry).toList()),
        ),
        StorageService.instance.setString(
          _notebooksKey,
          jsonEncode(_notebooks.map(_notebookIndexEntry).toList()),
        ),
      ]);
    }
    await Future.wait(writes);
  }

  Future<void> flushNow() async {
    _dirty = true;
    _dirtyIndex = true;
    _saveTimer?.cancel();
    await _flush();
  }

  void refreshSort() => notifyListeners();

  void markChanged([Matter? matter]) {
    if (matter != null) {
      matter.updatedAt = nowMs();
      _scheduleSave(matterId: matter.id);
    } else {
      _scheduleSave();
    }
    notifyListeners();
  }

  Future<Matter> createMatter({
    required String name,
    String client = '',
    String docket = '',
    String? folderId,
    List<PdfInput> pdfs = const [],
  }) async {
    final matter = Matter(
      id: newId('m_'),
      name: name.trim().isEmpty ? 'Untitled matter' : name.trim(),
      client: client.trim(),
      docket: docket.trim(),
      folderId: folderId,
      owner: owner,
      createdAt: nowMs(),
      updatedAt: nowMs(),
      lastOpenedAt: nowMs(),
    );
    _matters.add(matter);
    for (final pdf in pdfs) {
      await addPdfToMatter(matter, pdf.name, pdf.bytes, notify: false);
    }
    _scheduleSave(matterId: matter.id);
    await _flush();
    notifyListeners();
    return matter;
  }

  Future<MatterDoc?> addPdfToMatter(
    Matter matter,
    String name,
    Uint8List bytes, {
    bool notify = true,
  }) async {
    // Keep an untouched copy because pdf.js transfers/detaches passed buffers.
    final storedBytes = Uint8List.fromList(bytes);
    int pages = 1;
    try {
      pages = await PdfService.instance.pageCount(Uint8List.fromList(storedBytes));
    } catch (_) {
      pages = 1;
    }
    Map<int, String> extractedTexts = const {};
    Map<int, List<DocTextLine>> extractedLines = const {};
    try {
      final data = await extractPdfTextData(Uint8List.fromList(storedBytes));
      extractedTexts = data.texts;
      extractedLines = data.lines;
      if (extractedTexts.isNotEmpty) {
        final maxExtracted = extractedTexts.keys.reduce(math.max);
        if (maxExtracted > pages) pages = maxExtracted;
      }
    } catch (_) {}
    final doc = MatterDoc(
      id: newId('d_'),
      name: name.trim().isEmpty ? 'Document.pdf' : name.trim(),
      pageCount: pages,
      size: storedBytes.length,
      importedAt: nowMs(),
      pageTexts: extractedTexts,
      pageTextLines: extractedLines,
    );
    await StorageService.instance.setBytes(doc.pdfKey, storedBytes);
    matter.docs.add(doc);
    matter.updatedAt = nowMs();
    _scheduleSave(matterId: matter.id);
    if (notify) {
      await _flush();
      notifyListeners();
    }
    return doc;
  }

  Future<void> moveMatterToFolder(Matter matter, String? folderId) async {
    matter.folderId = folderId;
    matter.updatedAt = nowMs();
    _scheduleSave(matterId: matter.id);
    notifyListeners();
  }

  Future<MatterDoc> addWebDocToMatter(Matter matter, String url) async {
    final clean = url.trim();
    final uri = Uri.tryParse(clean);
    final doc = MatterDoc(
      id: newId('d_'),
      name: uri?.host.isNotEmpty == true ? uri!.host : clean,
      kind: 'web',
      source: 'web',
      sourceUrl: clean,
      pageCount: 1,
      importedAt: nowMs(),
      pageTexts: {1: 'Web page source: $clean'},
    );
    matter.docs.add(doc);
    matter.updatedAt = nowMs();
    _scheduleSave(matterId: matter.id);
    notifyListeners();
    return doc;
  }

  Future<void> removePdfFromMatter(Matter matter, MatterDoc doc) async {
    matter.docs.removeWhere((d) => d.id == doc.id);
    final removed = matter.excerpts.where((e) => e.docId == doc.id).toList();
    for (final excerpt in removed) {
      matter.excerpts.remove(excerpt);
      matter.links.removeWhere((l) => l.fromId == excerpt.id || l.toId == excerpt.id);
      await StorageService.instance.remove(excerpt.imageKey);
    }
    matter.highlights.removeWhere((h) => h.docId == doc.id);
    matter.bookmarks.removeWhere((b) => b.docId == doc.id);
    matter.strokes.removeWhere((s) => s.docId == doc.id);
    matter.docLinks.removeWhere((dl) => dl.docAId == doc.id || dl.docBId == doc.id);
    await StorageService.instance.remove(doc.pdfKey);
    PdfService.instance.evictDocument(doc.id);
    matter.updatedAt = nowMs();
    _scheduleSave(matterId: matter.id);
    notifyListeners();
  }

  Future<void> renameMatter(Matter matter, String name) async {
    if (name.trim().isEmpty) return;
    matter.name = name.trim();
    matter.updatedAt = nowMs();
    _scheduleSave(matterId: matter.id);
    notifyListeners();
  }

  Future<void> updateMatterDetails(
    Matter matter, {
    String? name,
    String? client,
    String? docket,
  }) async {
    if (name != null && name.trim().isNotEmpty) matter.name = name.trim();
    if (client != null) matter.client = client.trim();
    if (docket != null) matter.docket = docket.trim();
    matter.updatedAt = nowMs();
    _scheduleSave(matterId: matter.id);
    notifyListeners();
  }

  Future<void> touchMatter(Matter matter) async {
    matter.lastOpenedAt = nowMs();
    matter.updatedAt = nowMs();
    _scheduleSave(matterId: matter.id);
    notifyListeners();
  }

  Future<void> deleteMatter(Matter matter) async {
    for (final doc in matter.docs) {
      await StorageService.instance.remove(doc.pdfKey);
      PdfService.instance.evictDocument(doc.id);
    }
    for (final excerpt in matter.excerpts) {
      await StorageService.instance.remove(excerpt.imageKey);
    }
    _matters.removeWhere((m) => m.id == matter.id);
    _shares.removeWhere((s) => s.matterId == matter.id);
    _dirtyMatterIds.remove(matter.id);
    await StorageService.instance.remove('$_matterPrefix${matter.id}');
    _scheduleSave();
    notifyListeners();
  }

  Future<Matter> duplicateMatter(Matter matter) async {
    final clone = await _cloneMatter(matter, owner, name: '${matter.name} (copy)');
    _matters.add(clone);
    _scheduleSave(matterId: clone.id);
    notifyListeners();
    return clone;
  }

  Future<Matter> _cloneMatter(
    Matter source,
    String targetOwner, {
    String? name,
  }) async {
    final docIdMap = <String, String>{};
    final docs = <MatterDoc>[];
    for (final doc in source.docs) {
      final newDoc = MatterDoc(
        id: newId('d_'),
        name: doc.name,
        kind: doc.kind,
        source: doc.source,
        sourceUrl: doc.sourceUrl,
        pageCount: doc.pageCount,
        size: doc.size,
        importedAt: nowMs(),
        shortName: doc.shortName,
        exhibit: doc.exhibit,
        batesPrefix: doc.batesPrefix,
        batesStart: doc.batesStart,
        batesDigits: doc.batesDigits,
        pageTexts: Map<int, String>.from(doc.pageTexts),
        pageTextLines: {
          for (final e in doc.pageTextLines.entries)
            e.key: [for (final l in e.value) DocTextLine.fromJson(l.toJson())!],
        },
        pageRotations: Map<int, int>.from(doc.pageRotations),
        hiddenPages: [...doc.hiddenPages],
        pageOrder: [...doc.pageOrder],
        toc: [...doc.toc],
      );
      docIdMap[doc.id] = newDoc.id;
      final bytes = StorageService.instance.getBytes(doc.pdfKey);
      if (bytes != null) {
        await StorageService.instance.setBytes(newDoc.pdfKey, bytes);
      }
      docs.add(newDoc);
    }

    final excerpts = <Excerpt>[];
    for (final excerpt in source.excerpts) {
      final newExcerpt = Excerpt(
        id: newId('e_'),
        docId: docIdMap[excerpt.docId] ?? excerpt.docId,
        docName: excerpt.docName,
        page: excerpt.page,
        x: excerpt.x,
        y: excerpt.y,
        w: excerpt.w,
        h: excerpt.h,
        note: excerpt.note,
        extractedText: excerpt.extractedText,
        tag: excerpt.tag,
        tags: [...excerpt.tags],
        color: excerpt.color,
        cardColor: excerpt.cardColor,
        workspaceId: excerpt.workspaceId,
        rectNorm: excerpt.rectNorm == null ? null : [...excerpt.rectNorm!],
        createdAt: nowMs(),
      );
      final image = StorageService.instance.getBytes(excerpt.imageKey);
      if (image != null) {
        await StorageService.instance.setBytes(newExcerpt.imageKey, image);
      }
      excerpts.add(newExcerpt);
    }

    final noteIdMap = <String, String>{};
    final notes = <StickyNote>[];
    for (final note in source.notes) {
      final newNote = StickyNote(
        id: newId('n_'),
        x: note.x,
        y: note.y,
        text: note.text,
        tag: note.tag,
        tags: [...note.tags],
        color: note.color,
        width: note.width,
        height: note.height,
        workspaceId: note.workspaceId,
        isFrame: note.isFrame,
        videoUrl: note.videoUrl,
        createdAt: nowMs(),
      );
      noteIdMap[note.id] = newNote.id;
      notes.add(newNote);
    }

    final excerptIdMap = <String, String>{
      for (var i = 0; i < source.excerpts.length; i++) source.excerpts[i].id: excerpts[i].id,
    };

    final links = <CanvasLink>[];
    for (final link in source.links) {
      final from = noteIdMap[link.fromId] ?? excerptIdMap[link.fromId];
      final to = noteIdMap[link.toId] ?? excerptIdMap[link.toId];
      if (from != null && to != null) {
        links.add(
          CanvasLink(
            id: newId('l_'),
            fromId: from,
            toId: to,
            label: link.label,
            workspaceId: link.workspaceId,
          ),
        );
      }
    }

    return Matter(
      id: newId('m_'),
      name: name ?? source.name,
      client: source.client,
      docket: source.docket,
      folderId: null,
      owner: targetOwner,
      createdAt: nowMs(),
      updatedAt: nowMs(),
      lastOpenedAt: nowMs(),
      docs: docs,
      excerpts: excerpts,
      notes: notes,
      strokes: [...source.strokes],
      links: links,
      highlights: [
        for (final h in source.highlights)
          PdfHighlight(
            id: newId('hl_'),
            docId: docIdMap[h.docId] ?? h.docId,
            page: h.page,
            text: h.text,
            rectNorm: [...h.rectNorm],
            tag: h.tag,
            color: h.color,
          ),
      ],
      bookmarks: [
        for (final b in source.bookmarks)
          DocBookmark(
            id: newId('bm_'),
            docId: docIdMap[b.docId] ?? b.docId,
            page: b.page,
            label: b.label,
          ),
      ],
      workspaces: [for (final w in source.workspaces) WorkspaceTab(id: w.id, name: w.name)],
      activeWorkspaceId: source.activeWorkspaceId,
    );
  }

  Future<void> saveMatter(Matter matter, {bool notify = true}) async {
    matter.updatedAt = nowMs();
    _scheduleSave(matterId: matter.id);
    if (notify) notifyListeners();
  }

  Future<Folder> createFolder(String name, {String? parentId}) async {
    final folder = Folder(
      id: newId('f_'),
      name: name.trim().isEmpty ? 'New folder' : name.trim(),
      parentId: parentId,
      owner: owner,
      createdAt: nowMs(),
    );
    _folders.add(folder);
    _scheduleSave();
    notifyListeners();
    return folder;
  }

  Future<void> renameFolder(Folder folder, String name) async {
    if (name.trim().isEmpty) return;
    folder.name = name.trim();
    _scheduleSave();
    notifyListeners();
  }

  Future<void> deleteFolder(Folder folder) async {
    _folders.removeWhere((f) => f.id == folder.id);
    for (final matter in _matters.where((m) => m.folderId == folder.id)) {
      matter.folderId = null;
      matter.updatedAt = nowMs();
    }
    _scheduleSave();
    notifyListeners();
  }

  Future<Notebook> createNotebook(
    String title, {
    String? tag,
    NotebookMode mode = NotebookMode.pages,
    int? coverColor,
  }) async {
    final idx = _notebooks.length % AppTheme.notebookCovers.length;
    final notebook = Notebook(
      id: newId('nb_'),
      title: title.trim().isEmpty
          ? (mode == NotebookMode.freehand ? 'Freehand workspace' : 'Untitled notebook')
          : title.trim(),
      owner: owner,
      tag: tag ?? 'Notes',
      mode: mode,
      coverColor: coverColor ?? AppTheme.notebookCovers[idx].toARGB32(),
      createdAt: nowMs(),
      updatedAt: nowMs(),
      lastOpenedAt: nowMs(),
    );
    _notebooks.add(notebook);
    _scheduleSave(notebookId: notebook.id);
    notifyListeners();
    return notebook;
  }

  Future<void> saveNotebook(Notebook notebook, {bool notify = true}) async {
    notebook.updatedAt = nowMs();
    _scheduleSave(notebookId: notebook.id);
    if (notify) notifyListeners();
  }

  Future<void> deleteNotebook(Notebook notebook) async {
    _notebooks.removeWhere((n) => n.id == notebook.id);
    _dirtyNotebookIds.remove(notebook.id);
    await StorageService.instance.remove('$_notebookPrefix${notebook.id}');
    _scheduleSave();
    notifyListeners();
  }

  Offset nextCanvasPosition(Matter matter, {String workspaceId = 'main'}) {
    final ex = matter.excerpts.where((e) => e.workspaceId == workspaceId);
    final ns = matter.notes.where((n) => n.workspaceId == workspaceId);
    final count = ex.length + ns.length;
    const columns = 3;
    const cardWidth = 300.0;
    const cardHeight = 250.0;
    const originX = 36.0;
    const originY = 56.0;
    for (var i = count; i < count + 200; i++) {
      final offset = Offset(
        originX + (i % columns) * cardWidth,
        originY + (i ~/ columns) * cardHeight,
      );
      final occupied = [
        ...ex.map((e) => Offset(e.x, e.y)),
        ...ns.map((n) => Offset(n.x, n.y)),
      ].any((p) => (p - offset).distance < 70);
      if (!occupied) return offset;
    }
    return const Offset(originX, originY);
  }

  Future<Excerpt> addExcerpt({
    required Matter matter,
    required MatterDoc doc,
    required int page,
    required Uint8List croppedPng,
    String note = '',
    String extractedText = '',
    String? tag,
    int? color,
    List<double>? rectNorm,
    Offset? at,
  }) async {
    final ws = matter.activeWorkspaceId;
    final position = at ?? nextCanvasPosition(matter, workspaceId: ws);
    final resolvedTag = tag ?? settings.defaultIssueTag;
    final spec = AppTheme.tagSpec(resolvedTag);
    final excerpt = Excerpt(
      id: newId('e_'),
      docId: doc.id,
      docName: doc.name,
      page: page,
      x: position.dx,
      y: position.dy,
      note: note,
      extractedText: extractedText,
      tag: resolvedTag,
      color: color ?? spec.color.toARGB32(),
      workspaceId: ws,
      rectNorm: rectNorm,
      createdAt: nowMs(),
    );
    await StorageService.instance.setBytes(excerpt.imageKey, croppedPng);
    matter.excerpts.add(excerpt);
    matter.updatedAt = nowMs();
    _scheduleSave(matterId: matter.id);
    notifyListeners();
    return excerpt;
  }

  Future<void> deleteExcerpt(Matter matter, Excerpt excerpt) async {
    final stackId = excerpt.stackId;
    final wasStackRep = stackId != null && excerpt.stackOrder == 0;
    final wasCollapsed = excerpt.stackCollapsed;
    final baseX = excerpt.x;
    final baseY = excerpt.y;
    matter.excerpts.removeWhere((e) => e.id == excerpt.id);
    if (stackId != null) {
      final remaining = matter.excerpts
          .where((e) => e.stackId == stackId)
          .toList()
        ..sort((a, b) => a.stackOrder.compareTo(b.stackOrder));
      if (remaining.length <= 1) {
        for (final e in remaining) {
          e.stackId = null;
          e.stackOrder = 0;
          e.stackCollapsed = false;
        }
      } else {
        if (wasStackRep && wasCollapsed) {
          final dx = baseX - remaining.first.x;
          final dy = baseY - remaining.first.y;
          for (final e in remaining) {
            e.x += dx;
            e.y += dy;
          }
        }
        for (var i = 0; i < remaining.length; i++) {
          remaining[i].stackOrder = i;
        }
      }
    }
    matter.links.removeWhere((l) => l.fromId == excerpt.id || l.toId == excerpt.id);
    await StorageService.instance.remove(excerpt.imageKey);
    matter.updatedAt = nowMs();
    _scheduleSave(matterId: matter.id);
    notifyListeners();
  }

  Future<StickyNote> addSticky(
    Matter matter, {
    Offset? position,
    String text = '',
    bool isFrame = false,
    String? videoUrl,
    int? color,
    double? width,
    double? height,
  }) async {
    final ws = matter.activeWorkspaceId;
    final spot = position ?? nextCanvasPosition(matter, workspaceId: ws);
    final note = StickyNote(
      id: newId('n_'),
      x: spot.dx,
      y: spot.dy,
      text: text,
      tag: settings.defaultIssueTag,
      color: color ?? (isFrame ? 0xFFEAF1FF : 0xFFFFF3BF),
      width: width ?? (isFrame ? 460 : 252),
      height: height ?? (isFrame ? 320 : 148),
      workspaceId: ws,
      isFrame: isFrame,
      videoUrl: videoUrl,
      createdAt: nowMs(),
    );
    matter.notes.add(note);
    matter.updatedAt = nowMs();
    _scheduleSave(matterId: matter.id);
    notifyListeners();
    return note;
  }

  Future<void> deleteSticky(Matter matter, StickyNote note) async {
    matter.notes.removeWhere((n) => n.id == note.id);
    matter.links.removeWhere((l) => l.fromId == note.id || l.toId == note.id);
    matter.updatedAt = nowMs();
    _scheduleSave(matterId: matter.id);
    notifyListeners();
  }

  Future<void> addLink(Matter matter, String fromId, String toId, {String label = ''}) async {
    if (fromId == toId) return;
    final exists = matter.links.any(
      (l) =>
          (l.fromId == fromId && l.toId == toId) ||
          (l.fromId == toId && l.toId == fromId),
    );
    if (exists) return;
    matter.links.add(
      CanvasLink(
        id: newId('l_'),
        fromId: fromId,
        toId: toId,
        label: label,
        workspaceId: matter.activeWorkspaceId,
      ),
    );
    matter.updatedAt = nowMs();
    _scheduleSave(matterId: matter.id);
    notifyListeners();
  }

  void autoArrangeWorkspace(Matter matter, String mode) {
    final ws = matter.activeWorkspaceId;
    final excerpts = matter.excerpts.where((e) => e.workspaceId == ws).toList();
    final notes = matter.notes.where((n) => n.workspaceId == ws && !n.isFrame).toList();

    excerpts.sort((a, b) {
      if (mode == 'tag') return a.tag.compareTo(b.tag);
      if (mode == 'document') {
        final c = a.docName.compareTo(b.docName);
        return c != 0 ? c : a.page.compareTo(b.page);
      }
      return a.page.compareTo(b.page);
    });

    const startX = 36.0;
    const startY = 56.0;
    const colW = 304.0;
    const rowH = 240.0;
    const cols = 3;

    for (var i = 0; i < excerpts.length; i++) {
      excerpts[i].x = startX + (i % cols) * colW;
      excerpts[i].y = startY + (i ~/ cols) * rowH;
    }
    final noteOffset = ((excerpts.length + cols - 1) ~/ cols) * rowH;
    for (var i = 0; i < notes.length; i++) {
      notes[i].x = startX + (i % cols) * colW;
      notes[i].y = startY + noteOffset + (i ~/ cols) * 185.0;
    }
    markChanged(matter);
  }

  Future<void> clearCanvas(Matter matter) async {
    final ws = matter.activeWorkspaceId;
    final toRemove = matter.excerpts.where((e) => e.workspaceId == ws).toList();
    for (final excerpt in toRemove) {
      await StorageService.instance.remove(excerpt.imageKey);
    }
    matter.excerpts.removeWhere((e) => e.workspaceId == ws);
    matter.notes.removeWhere((n) => n.workspaceId == ws);
    matter.strokes.removeWhere((s) => s.docId == null && s.workspaceId == ws);
    matter.links.removeWhere((l) => l.workspaceId == ws);
    matter.updatedAt = nowMs();
    _scheduleSave(matterId: matter.id);
    notifyListeners();
  }

  /// Human-readable reason the last share/accept call failed.
  String? lastShareError;

  /// Pulls the signed-in account's inbox and outbox from the API.
  ///
  /// Remote records are mirrored into the local list so the inbox still shows
  /// after a reload; legacy device-local shares are left untouched.
  Future<void> refreshSharesFromServer() async {
    final auth = AuthService.instance;
    final me = auth.user?.email;
    if (me == null || !auth.online) return;
    try {
      final pending = await ApiService.pendingShares();
      final sent = await ApiService.sentShares();
      final previous = {
        for (final s in _shares)
          if (s.remote) s.id: s,
      };
      _shares.removeWhere((s) => s.remote && (s.toEmail == me || s.fromEmail == me));
      for (final p in pending) {
        _shares.add(Share(
          id: p.id,
          matterId: '',
          matterName: p.matterName,
          fromEmail: p.fromEmail,
          toEmail: me,
          role: previous[p.id]?.role ?? 'edit',
          sharedAt: p.sharedAt,
          openedAt: p.openedAt,
          remote: true,
        ));
      }
      for (final s in sent) {
        _shares.add(Share(
          id: s.id,
          matterId: '',
          matterName: s.matterName,
          fromEmail: me,
          toEmail: s.toEmail,
          role: previous[s.id]?.role ?? 'edit',
          sharedAt: s.sharedAt,
          openedAt: s.openedAt,
          remote: true,
        ));
      }
      _scheduleSave();
      notifyListeners();
    } on ApiException catch (e) {
      debugPrint('Could not refresh shares: ${e.message}');
    } catch (e) {
      debugPrint('Could not refresh shares: $e');
    }
  }

  /// Builds the transfer package the API stores for a share.
  ///
  /// The React app embeds PDF bytes in its package too; excerpt thumbnails are
  /// added so the recipient's cards render before the PDF is opened.
  Future<String> buildSharePackageJson(Matter matter) async {
    final files = <String, String>{};
    for (final doc in matter.docs) {
      final bytes = StorageService.instance.getBytes(doc.pdfKey);
      if (bytes != null && bytes.isNotEmpty) files[doc.id] = base64Encode(bytes);
    }
    final images = <String, String>{};
    for (final excerpt in matter.excerpts) {
      final bytes = StorageService.instance.getBytes(excerpt.imageKey);
      if (bytes != null && bytes.isNotEmpty) images[excerpt.id] = base64Encode(bytes);
    }
    return jsonEncode({
      'format': 'briefly-matter-package',
      'version': 1,
      'exportedAt': nowMs(),
      'matter': matter.toJson(),
      'files': files,
      'images': images,
    });
  }

  Future<Share?> shareMatter(Matter matter, String email, {String role = 'edit'}) async {
    lastShareError = null;
    final clean = email.trim().toLowerCase();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(clean)) {
      lastShareError = 'Enter a valid colleague email.';
      return null;
    }
    final auth = AuthService.instance;
    final from = auth.user?.email;
    if (from == null) {
      lastShareError = 'Sign in to send matters to colleagues.';
      return null;
    }
    if (clean == from) {
      lastShareError = 'You cannot share a matter with yourself.';
      return null;
    }
    if (!auth.online) {
      lastShareError = 'The Briefly server is not connected. Start it on port 3002 and try again.';
      return null;
    }

    try {
      final packageJson = await buildSharePackageJson(matter);
      final id = await ApiService.uploadShare(
            toEmail: clean,
            matterName: matter.name,
            packageJson: packageJson,
          ) ??
          newId('s_');
      final share = Share(
        id: id,
        matterId: matter.id,
        matterName: matter.name,
        fromEmail: from,
        toEmail: clean,
        role: role,
        sharedAt: nowMs(),
        remote: true,
      );
      _shares.add(share);
      _scheduleSave();
      notifyListeners();
      return share;
    } on ApiException catch (e) {
      lastShareError = e.message;
      return null;
    } catch (e) {
      lastShareError = 'Could not share the matter: $e';
      return null;
    }
  }

  Future<Matter?> acceptShare(Share share) async {
    lastShareError = null;

    if (share.remote) {
      final auth = AuthService.instance;
      if (!auth.online) {
        lastShareError = 'Sign in again to open shared matters.';
        return null;
      }
      try {
        final raw = await ApiService.downloadShare(share.id);
        final decoded = jsonDecode(raw);
        if (decoded is! Map) {
          lastShareError = 'That shared matter could not be read.';
          return null;
        }
        final imported = await _importSharedPackage(Map<String, dynamic>.from(decoded));
        if (imported == null) {
          lastShareError = 'That shared matter did not contain a workspace.';
          return null;
        }
        try {
          await ApiService.markShareOpened(share.id);
        } catch (e) {
          debugPrint('Could not mark share opened: $e');
        }
        share.openedAt = nowMs();
        _scheduleSave();
        await flushNow();
        notifyListeners();
        return imported;
      } on ApiException catch (e) {
        lastShareError = e.message;
        return null;
      } catch (e) {
        lastShareError = 'Could not open the shared matter: $e';
        return null;
      }
    }

    // Legacy device-local share: the source matter lives in this store.
    final source = _matters.where((m) => m.id == share.matterId).firstOrNull;
    if (source == null) {
      lastShareError = 'The original matter is not on this device.';
      _shares.removeWhere((s) => s.id == share.id);
      _scheduleSave();
      notifyListeners();
      return null;
    }
    final clone = await _cloneMatter(source, owner, name: source.name);
    clone.updatedAt = nowMs();
    clone.lastOpenedAt = nowMs();
    _matters.add(clone);
    share.openedAt = nowMs();
    _scheduleSave(matterId: clone.id);
    notifyListeners();
    return clone;
  }

  /// Imports a share package as a fresh matter for the current account.
  ///
  /// Ids are remapped so receiving the same matter twice (or from an account
  /// already on this device) never collides with the original rows.
  Future<Matter?> _importSharedPackage(Map<String, dynamic> pkg) async {
    final rawMatter = pkg['matter'] is Map
        ? Map<String, dynamic>.from(pkg['matter'] as Map)
        : (pkg['id'] is String ? Map<String, dynamic>.from(pkg) : null);
    if (rawMatter == null) return null;

    final oldMatterId = rawMatter['id'] as String?;
    final matterId = newId('m_');
    final docIds = <String, String>{};
    final excerptIds = <String, String>{};
    final rawDocs = (rawMatter['docs'] as List?) ?? const [];
    for (final doc in rawDocs.whereType<Map>()) {
      final id = doc['id'];
      if (id is String && id.isNotEmpty) docIds[id] = newId('d_');
    }
    final rawExcerpts = (rawMatter['excerpts'] as List?) ?? const [];
    for (final ex in rawExcerpts.whereType<Map>()) {
      final id = ex['id'];
      if (id is String && id.isNotEmpty) excerptIds[id] = newId('e_');
    }
    final replacements = <String, String>{
      ...docIds,
      ...excerptIds,
      if (oldMatterId != null && oldMatterId.isNotEmpty) oldMatterId: matterId,
    };

    dynamic remap(dynamic value) {
      if (value is String) return replacements[value] ?? value;
      if (value is List) return value.map(remap).toList();
      if (value is Map) {
        return {
          for (final entry in value.entries) entry.key: remap(entry.value),
        };
      }
      return value;
    }

    final matterJson = Map<String, dynamic>.from(remap(rawMatter) as Map);
    final now = nowMs();
    matterJson['id'] = matterId;
    matterJson['owner'] = owner;
    matterJson['folderId'] = null;
    matterJson['createdAt'] = now;
    matterJson['updatedAt'] = now;
    matterJson['lastOpenedAt'] = now;

    // Persist the PDFs under the new document ids.
    final files = pkg['files'];
    if (files is Map) {
      for (final entry in files.entries) {
        final target = docIds[entry.key];
        final encoded = entry.value;
        if (target == null || encoded is! String || encoded.isEmpty) continue;
        try {
          await StorageService.instance.setBytes('pdf_$target', base64Decode(encoded));
        } catch (e) {
          debugPrint('Could not import PDF $target: $e');
        }
      }
    }

    // Persist excerpt thumbnails under the new excerpt ids.
    final images = pkg['images'];
    if (images is Map) {
      for (final entry in images.entries) {
        final target = excerptIds[entry.key];
        final encoded = entry.value;
        if (target == null || encoded is! String || encoded.isEmpty) continue;
        try {
          await StorageService.instance.setBytes('excerpt_$target', base64Decode(encoded));
        } catch (e) {
          debugPrint('Could not import excerpt image $target: $e');
        }
      }
    }

    final matter = Matter.fromJson(matterJson);
    _matters.add(matter);
    _scheduleSave(matterId: matter.id);
    await _flush();
    notifyListeners();
    return matter;
  }

  Future<void> dismissShare(Share share) async {
    if (share.remote) {
      // The server keeps the inbox history; dismissing just marks it read.
      share.openedAt ??= nowMs();
    } else {
      _shares.removeWhere((s) => s.id == share.id);
    }
    _scheduleSave();
    notifyListeners();
  }

  Uint8List? pdfBytesFor(MatterDoc doc) => StorageService.instance.getBytes(doc.pdfKey);
  Uint8List? imageFor(Excerpt excerpt) => StorageService.instance.getBytes(excerpt.imageKey);

  String exportBackupJson(Matter matter) => jsonEncode({
        'format': 'briefly-backup-v1',
        'exportedAt': nowMs(),
        'matter': matter.toJson(),
      });

  Future<Matter?> importBackupJson(String raw) async {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final matterJson = decoded['matter'] is Map
          ? Map<String, dynamic>.from(decoded['matter'] as Map)
          : Map<String, dynamic>.from(decoded);
      final imported = Matter.fromJson(matterJson);
      final cloned = Matter(
        id: newId('m_'),
        name: '${imported.name} (restored)',
        client: imported.client,
        docket: imported.docket,
        owner: owner,
        createdAt: nowMs(),
        updatedAt: nowMs(),
        lastOpenedAt: nowMs(),
        docs: imported.docs,
        excerpts: imported.excerpts,
        notes: imported.notes,
        strokes: imported.strokes,
        links: imported.links,
        highlights: imported.highlights,
        bookmarks: imported.bookmarks,
        docLinks: imported.docLinks,
        workspaces: imported.workspaces,
        tasks: imported.tasks,
        authorities: imported.authorities,
      );
      _matters.add(cloned);
      _scheduleSave(matterId: cloned.id);
      notifyListeners();
      return cloned;
    } catch (_) {
      return null;
    }
  }

  Future<void> resetCurrentLibrary() async {
    final mine = _matters.where((m) => m.owner == owner).toList();
    for (final matter in mine) {
      for (final doc in matter.docs) {
        await StorageService.instance.remove(doc.pdfKey);
      }
      for (final excerpt in matter.excerpts) {
        await StorageService.instance.remove(excerpt.imageKey);
      }
      _matters.removeWhere((m) => m.id == matter.id);
      _dirtyMatterIds.remove(matter.id);
      await StorageService.instance.remove('$_matterPrefix${matter.id}');
    }
    final myNotebooks = _notebooks.where((n) => n.owner == owner).toList();
    for (final notebook in myNotebooks) {
      _notebooks.removeWhere((n) => n.id == notebook.id);
      _dirtyNotebookIds.remove(notebook.id);
      await StorageService.instance.remove('$_notebookPrefix${notebook.id}');
    }
    _folders.removeWhere((f) => f.owner == owner);
    _shares.removeWhere((s) => s.fromEmail == owner || s.toEmail == owner);
    await StorageService.instance.remove('seeded_v3_$owner');
    await flushNow();
    notifyListeners();
    await ensureSeedForCurrentOwner();
  }

  String formatCitation(MatterDoc? doc, int page, {String? fallbackDocName}) {
    final docName = doc?.shortName?.trim().isNotEmpty == true
        ? doc!.shortName!
        : (doc?.name ?? fallbackDocName ?? 'Document').replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
    final printed = doc?.pageLabelFor(page) ?? '$page';
    final bates = doc?.batesFor(page) ?? '';
    switch (settings.citationStyle) {
      case 'pageLine':
        return '$docName, p. $printed';
      case 'custom':
        return settings.citationTemplate
            .replaceAll('{doc}', doc?.name ?? docName)
            .replaceAll('{short}', docName)
            .replaceAll('{page}', printed)
            .replaceAll('{bates}', bates);
      default:
        return bates.isNotEmpty ? '$docName, p. $printed ($bates)' : '$docName, p. $printed';
    }
  }
}
