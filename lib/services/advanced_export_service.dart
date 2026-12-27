import 'dart:typed_data';

import 'package:file_saver/file_saver.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../legal/redaction.dart';
import '../models/app_models.dart';
import '../widgets/workspace/redaction_modal.dart';

/// Builds and downloads an annotated PDF summary containing document text
/// (with applied redactions masked), highlights, excerpts, notes, and ink counts.
Future<Uint8List> buildAnnotatedPdfBytes(Matter matter) async {
  final doc = pw.Document(
    title: '${matter.name} — Annotated Export',
    author: 'Briefly',
  );
  final redactions = RedactionStore.load(matter.id);

  for (final d in matter.docs) {
    final visible = d.visiblePages;
    for (final page in visible) {
      final highlights = matter.highlights
          .where((h) => h.docId == d.id && h.page == page)
          .toList();
      final excerpts = matter.excerpts
          .where((e) => e.docId == d.id && e.page == page)
          .toList();
      final strokes = matter.strokes
          .where((s) => s.docId == d.id && s.page == page)
          .toList();
      final pageRedactions = redactions
          .where((r) => r.applied && r.docId == d.id && r.page == page)
          .toList();
      final hasLines = d.pageTextLines[page]?.isNotEmpty ?? false;
      final bodyText = hasLines
          ? applyRedactionsToLines(
              lines: d.pageTextLines[page]!,
              redactions: redactions,
              docId: d.id,
              page: page,
            ).map((l) => l.text).join('\n')
          : (d.pageTexts[page] ?? '');

      if (bodyText.trim().isEmpty &&
          highlights.isEmpty &&
          excerpts.isEmpty &&
          strokes.isEmpty) {
        continue;
      }

      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.letter,
          margin: const pw.EdgeInsets.all(38),
          build: (_) => [
            pw.Text(
              '${d.name} · Page $page${d.batesFor(page) != null ? " · ${d.batesFor(page)}" : ""}',
              style: pw.TextStyle(
                fontSize: 10,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.blueGrey700,
              ),
            ),
            pw.SizedBox(height: 6),
            if (pageRedactions.isNotEmpty)
              pw.Container(
                margin: const pw.EdgeInsets.only(bottom: 8),
                padding: const pw.EdgeInsets.all(6),
                color: PdfColors.red50,
                child: pw.Text(
                  '${pageRedactions.length} redaction(s) applied on this page.',
                  style: const pw.TextStyle(
                    fontSize: 9,
                    color: PdfColors.red800,
                  ),
                ),
              ),
            if (bodyText.trim().isNotEmpty)
              pw.Text(
                bodyText,
                style: const pw.TextStyle(fontSize: 9.5, lineSpacing: 2.5),
              ),
            if (highlights.isNotEmpty) ...[
              pw.SizedBox(height: 10),
              pw.Text(
                'Highlights (${highlights.length})',
                style: pw.TextStyle(
                  fontSize: 9.5,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              for (final h in highlights)
                pw.Container(
                  margin: const pw.EdgeInsets.only(top: 4),
                  padding: const pw.EdgeInsets.all(5),
                  color: PdfColors.amber50,
                  child: pw.Text(
                    '[${h.tag}] ${h.text}',
                    style: const pw.TextStyle(fontSize: 9),
                  ),
                ),
            ],
            if (excerpts.isNotEmpty) ...[
              pw.SizedBox(height: 10),
              pw.Text(
                'Excerpts (${excerpts.length})',
                style: pw.TextStyle(
                  fontSize: 9.5,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              for (final e in excerpts)
                pw.Container(
                  margin: const pw.EdgeInsets.only(top: 4),
                  padding: const pw.EdgeInsets.all(5),
                  decoration: pw.BoxDecoration(
                    border: pw.Border(
                      left: pw.BorderSide(color: PdfColors.blue, width: 2),
                    ),
                  ),
                  child: pw.Text(
                    '[${e.tag}] ${e.displayText}',
                    style: const pw.TextStyle(fontSize: 9),
                  ),
                ),
            ],
            if (strokes.isNotEmpty) ...[
              pw.SizedBox(height: 8),
              pw.Text(
                'Ink annotations on page: ${strokes.length} stroke(s).',
                style: const pw.TextStyle(
                  fontSize: 8.5,
                  color: PdfColors.grey600,
                ),
              ),
            ],
          ],
        ),
      );
    }
  }

  return doc.save();
}

/// Builds a Workspace Map PDF listing all excerpts, sticky notes, and links.
Future<Uint8List> buildWorkspaceMapPdfBytes(Matter matter) async {
  final doc = pw.Document(
    title: '${matter.name} — Workspace Map',
    author: 'Briefly',
  );
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.letter,
      margin: const pw.EdgeInsets.all(38),
      build: (_) => [
        pw.Text(
          '${matter.name} — Workspace Map',
          style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(height: 6),
        pw.Text(
          '${matter.excerpts.length} excerpt(s) · ${matter.notes.length} note(s) · ${matter.links.length} card link(s) · ${matter.docLinks.length} doc link(s)',
          style: const pw.TextStyle(fontSize: 9.5, color: PdfColors.grey700),
        ),
        pw.Divider(),
        pw.SizedBox(height: 6),
        pw.Text(
          'Excerpt Cards',
          style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(height: 4),
        for (final e in matter.excerpts)
          pw.Container(
            margin: const pw.EdgeInsets.only(bottom: 6),
            padding: const pw.EdgeInsets.all(6),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey300),
              borderRadius: pw.BorderRadius.circular(4),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  '${e.docName} · p.${e.page} [${e.tag}]  (${e.x.round()}, ${e.y.round()})',
                  style: pw.TextStyle(
                    fontSize: 8.5,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.blueGrey700,
                  ),
                ),
                pw.SizedBox(height: 2),
                pw.Text(
                  e.displayText,
                  style: const pw.TextStyle(fontSize: 9.5),
                ),
              ],
            ),
          ),
        if (matter.notes.isNotEmpty) ...[
          pw.SizedBox(height: 10),
          pw.Text(
            'Sticky Notes',
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 4),
          for (final n in matter.notes)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 4),
              child: pw.Text(
                '• [${n.tag}] ${n.text} (${n.x.round()}, ${n.y.round()})',
                style: const pw.TextStyle(fontSize: 9.5),
              ),
            ),
        ],
        if (matter.links.isNotEmpty) ...[
          pw.SizedBox(height: 10),
          pw.Text(
            'Connections',
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 4),
          for (final l in matter.links)
            pw.Text(
              '• ${l.fromId} → ${l.toId}${l.label.isNotEmpty ? " (${l.label})" : ""}',
              style: const pw.TextStyle(fontSize: 9),
            ),
        ],
      ],
    ),
  );
  return doc.save();
}

Future<void> saveAnnotatedPdfExport(Matter matter) async {
  final bytes = await buildAnnotatedPdfBytes(matter);
  await FileSaver.instance.saveFile(
    name: '${matter.name.replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_')}_annotated',
    bytes: bytes,
    fileExtension: 'pdf',
    mimeType: MimeType.pdf,
  );
}

Future<void> saveWorkspaceMapPdfExport(Matter matter) async {
  final bytes = await buildWorkspaceMapPdfBytes(matter);
  await FileSaver.instance.saveFile(
    name: '${matter.name.replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_')}_workspace_map',
    bytes: bytes,
    fileExtension: 'pdf',
    mimeType: MimeType.pdf,
  );
}
