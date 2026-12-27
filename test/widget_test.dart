import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_flutter/models/app_models.dart';
import 'package:liquid_flutter/screens/auth_screen.dart';
import 'package:liquid_flutter/screens/home_screen.dart';
import 'package:liquid_flutter/screens/landing_screen.dart';
import 'package:liquid_flutter/screens/notebook_screen.dart';
import 'package:liquid_flutter/screens/workspace_screen.dart';
import 'package:liquid_flutter/services/intel_service.dart';
import 'package:liquid_flutter/theme/app_theme.dart';

Widget _wrap(Widget child) {
  return MaterialApp(
    theme: AppTheme.lightTheme,
    home: child,
  );
}

Matter _sampleMatter() {
  final doc = MatterDoc(
    id: 'd1',
    name: 'Complaint — Apex Holdings v. Meridian.pdf',
    pageCount: 2,
    size: 2048,
    importedAt: 10,
    batesPrefix: 'APEX-',
    batesStart: 1,
    batesDigits: 6,
    pageLabels: [
      PageLabelRange(startPage: 1, style: 'r', prefix: '', start: 1),
      PageLabelRange(startPage: 2, style: 'D', prefix: '', start: 1),
    ],
    pageTexts: {
      1: 'Apex Holdings LLC, Plaintiff, v. Meridian Logistics, Inc., Defendant. Case No. 24-cv-1184.\nOn February 11, 2023, Elena Chen represented no load exceeded 8 C.',
      2: 'Section 9.1 of the Agreement caps consequential damages except for willful misconduct.\nOn August 19, 2023, Load ML-4419 carrying \$2.4 million of insulin suffered an excursion.',
    },
  );
  return Matter(
    id: 'm1',
    name: 'Apex Holdings v. Meridian Logistics',
    client: 'Apex Holdings LLC',
    docket: 'No. 24-cv-1184',
    owner: 'guest',
    createdAt: 1,
    updatedAt: 2,
    docs: [doc],
    excerpts: [
      Excerpt(
        id: 'e1',
        docId: 'd1',
        docName: doc.name,
        page: 2,
        x: 40,
        y: 60,
        extractedText: 'Section 9.1 of the Agreement caps consequential damages except for willful misconduct.',
        note: 'Core liability carveout',
        tag: 'hot',
        createdAt: 3,
      ),
    ],
    notes: [
      StickyNote(id: 'n1', x: 360, y: 60, text: 'Hearing prep checklist', createdAt: 4),
      StickyNote(id: 'f1', x: 24, y: 24, text: 'Liability Theory', isFrame: true, width: 620, height: 340, createdAt: 5),
    ],
  );
}

void main() {
  test('matter survives JSON round trip including Bates and page labels', () {
    final matter = _sampleMatter();
    final decoded = Matter.fromJson(matter.toJson());

    expect(decoded.name, 'Apex Holdings v. Meridian Logistics');
    expect(decoded.client, 'Apex Holdings LLC');
    expect(decoded.docket, 'No. 24-cv-1184');
    expect(decoded.docs.single.batesFor(1), 'APEX-000001');
    expect(decoded.docs.single.batesFor(2), 'APEX-000002');
    expect(decoded.docs.single.pageLabelFor(1), 'i');
    expect(decoded.docs.single.pageLabelFor(2), '1');
    expect(decoded.excerpts.single.tag, 'hot');
  });

  test('MatterDoc preserves optional PDF line geometry', () {
    final matter = _sampleMatter();
    matter.docs.first.pageTextLines[1] = [
      DocTextLine(text: 'Apex Holdings LLC', left: 0.1, top: 0.1, width: 0.3, height: 0.02),
    ];
    final decoded = Matter.fromJson(matter.toJson());
    final lines = decoded.docs.first.pageTextLines;
    expect(lines[1], isNotNull);
    expect(lines[1]!.single.text, 'Apex Holdings LLC');
    expect(lines[1]!.single.left, closeTo(0.1, 1e-9));
    expect(lines[1]!.single.height, closeTo(0.02, 1e-9));
  });

  test('IntelService extracts entities, timeline, and brief summary', () {
    final matter = _sampleMatter();
    final di = IntelService.instance.analyzeDocument(matter.docs.first);
    expect(di.dates, isNotEmpty);
    expect(di.amounts, isNotEmpty);
    expect(di.clauses, isNotEmpty);

    final summary = IntelService.instance.buildCaseIntel(matter);
    expect(summary.timeline, isNotEmpty);
    expect(summary.coveragePct, greaterThan(0));
  });

  test('notebook pages keep strokes, shapes, checklists and marks', () {
    final notebook = Notebook(
      id: 'nb1',
      title: 'Civil Procedure — Hearing Notes',
      owner: 'guest',
      createdAt: 1,
      updatedAt: 2,
      marks: [NotebookMark(id: 'nm1', text: 'Verify Section 9.1', pageId: 'np1', createdAt: 2)],
      pages: [
        NotebookPage(
          id: 'np1',
          pageNumber: 1,
          pattern: PaperPattern.cornell,
          tint: NotebookTint.cream,
          ruling: NotebookRuling.college,
          strokes: [
            NotebookStroke(
              points: [InkPointData(const Offset(1, 2)), InkPointData(const Offset(3, 4))],
              color: 0xFF152238,
              width: 3,
            ),
          ],
          shapes: [
            NotebookShape(
              id: 'sh1',
              kind: ShapeKind.arrow,
              start: const Offset(10, 10),
              end: const Offset(80, 60),
              color: 0xFF2563EB,
              width: 2,
            ),
          ],
          stickies: [
            NotebookSticky(id: 's1', position: const Offset(30, 30), style: 'checklist', text: '[ ] Check cite'),
          ],
        ),
      ],
    );

    final decoded = Notebook.fromJson(notebook.toJson());
    expect(decoded.marks.single.text, 'Verify Section 9.1');
    expect(decoded.pages.single.pattern, PaperPattern.cornell);
    expect(decoded.pages.single.tint, NotebookTint.cream);
    expect(decoded.pages.single.shapes.single.kind, ShapeKind.arrow);
    expect(decoded.pages.single.stickies.single.style, 'checklist');
  });

  testWidgets('LandingScreen, AuthScreen, HomeScreen, WorkspaceScreen & NotebookScreen render cleanly at 1440x900',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(_wrap(const LandingScreen()));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Briefly'), findsWidgets);

    await tester.pumpWidget(_wrap(const AuthScreen(initialRegister: false)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('Sign in'), findsWidgets);

    await tester.pumpWidget(_wrap(const HomeScreen()));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Matters'), findsWidgets);

    final matter = _sampleMatter();
    await tester.pumpWidget(_wrap(WorkspaceScreen(matter: matter)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Apex Holdings v. Meridian Logistics'), findsWidgets);
    expect(find.text('Main'), findsWidgets);

    final nb = Notebook(
      id: 'nb_test',
      title: 'Evidence Outline',
      owner: 'guest',
      createdAt: 1,
      updatedAt: 2,
    );
    await tester.pumpWidget(_wrap(NotebookScreen(notebook: nb)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Evidence Outline'), findsWidgets);
    expect(find.text('Notebooks'), findsWidgets);
  });
}
