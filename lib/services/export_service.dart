import 'dart:convert';
import 'dart:typed_data';

import 'package:file_saver/file_saver.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/app_models.dart';
import '../theme/app_theme.dart';
import 'library_service.dart';

class ExportService {
  ExportService._();

  static final ExportService instance = ExportService._();

  String _safe(String value) {
    final cleaned = value
        .replaceAll(RegExp(r'[\\/:*?"<>|]+'), '-')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return cleaned.isEmpty ? 'Briefly matter' : cleaned;
  }

  Future<Uint8List> buildMatterPdf(Matter matter) async {
    final doc = pw.Document(
      title: matter.name,
      author: 'Briefly',
      subject: matter.client.isEmpty ? 'Matter brief' : matter.client,
    );

    final excerptImages = <String, Uint8List>{};
    for (final excerpt in matter.excerpts) {
      final bytes = LibraryService.instance.imageFor(excerpt);
      if (bytes != null) excerptImages[excerpt.id] = bytes;
    }

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.letter,
        margin: const pw.EdgeInsets.fromLTRB(52, 52, 52, 52),
        header: (context) => context.pageNumber == 1
            ? pw.SizedBox()
            : pw.Container(
                alignment: pw.Alignment.centerRight,
                margin: const pw.EdgeInsets.only(bottom: 12),
                child: pw.Text(
                  matter.name,
                  style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
                ),
              ),
        footer: (context) => pw.Container(
          alignment: pw.Alignment.centerRight,
          margin: const pw.EdgeInsets.only(top: 8),
          child: pw.Text(
            'Briefly · ${context.pageNumber} / ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey500),
          ),
        ),
        build: (context) => [
          pw.Container(
            padding: const pw.EdgeInsets.only(bottom: 10),
            decoration: const pw.BoxDecoration(
              border: pw.Border(bottom: pw.BorderSide(color: PdfColors.blue700, width: 2)),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'CASE BRIEF',
                  style: pw.TextStyle(
                    fontSize: 9,
                    letterSpacing: 1.6,
                    color: PdfColors.blue700,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 4),
                pw.Text(
                  matter.name,
                  style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold),
                ),
                pw.SizedBox(height: 6),
                pw.Text(
                  [
                    if (matter.client.isNotEmpty) 'Client: ${matter.client}',
                    if (matter.docket.isNotEmpty) 'Docket: ${matter.docket}',
                    'Documents: ${matter.docs.length}',
                    'Excerpts: ${matter.excerpts.length}',
                    'Notes: ${matter.notes.length}',
                  ].join('   ·   '),
                  style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 14),
          pw.Text(
            'DOCUMENT INDEX',
            style: pw.TextStyle(
              fontSize: 10,
              fontWeight: pw.FontWeight.bold,
              letterSpacing: 1.2,
              color: PdfColors.grey700,
            ),
          ),
          pw.SizedBox(height: 6),
          ...matter.docs.map(
            (d) => pw.Bullet(
              text: '${d.exhibit != null ? "[${d.exhibit}] " : ""}${d.name} (${d.visiblePages.length} pages)',
              style: const pw.TextStyle(fontSize: 10),
            ),
          ),
          pw.SizedBox(height: 18),
          pw.Text(
            'EXCERPTS & ANNOTATIONS',
            style: pw.TextStyle(
              fontSize: 10,
              fontWeight: pw.FontWeight.bold,
              letterSpacing: 1.2,
              color: PdfColors.grey700,
            ),
          ),
          pw.SizedBox(height: 8),
          if (matter.excerpts.isEmpty)
            pw.Text(
              'No excerpts were pulled into this matter yet.',
              style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey600),
            ),
          ...matter.excerpts.map(
            (excerpt) => pw.Container(
              margin: const pw.EdgeInsets.only(bottom: 12),
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey300),
                borderRadius: pw.BorderRadius.circular(6),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    '${excerpt.docName}  ·  p. ${excerpt.page}  ·  ${AppTheme.tagSpec(excerpt.tag).label}',
                    style: pw.TextStyle(
                      fontSize: 9,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.blue700,
                    ),
                  ),
                  pw.SizedBox(height: 6),
                  if (excerptImages[excerpt.id] != null)
                    pw.Container(
                      alignment: pw.Alignment.centerLeft,
                      child: pw.Image(
                        pw.MemoryImage(excerptImages[excerpt.id]!),
                        height: 74,
                        fit: pw.BoxFit.contain,
                      ),
                    ),
                  if (excerpt.displayText.trim().isNotEmpty) ...[
                    pw.SizedBox(height: 6),
                    pw.Text(
                      excerpt.displayText.trim(),
                      style: const pw.TextStyle(fontSize: 10, lineSpacing: 2),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (matter.notes.where((n) => !n.isFrame).isNotEmpty) ...[
            pw.SizedBox(height: 8),
            pw.Text(
              'COUNSEL NOTES',
              style: pw.TextStyle(
                fontSize: 10,
                fontWeight: pw.FontWeight.bold,
                letterSpacing: 1.2,
                color: PdfColors.grey700,
              ),
            ),
            pw.SizedBox(height: 6),
            ...matter.notes.where((n) => !n.isFrame).map(
                  (note) => pw.Padding(
                    padding: const pw.EdgeInsets.only(bottom: 6),
                    child: pw.Bullet(
                      text: note.text.trim().isEmpty ? '(empty note)' : note.text.trim(),
                      style: const pw.TextStyle(fontSize: 10, lineSpacing: 2),
                    ),
                  ),
                ),
          ],
        ],
      ),
    );

    return doc.save();
  }

  Future<String> exportMatterPdf(Matter matter) async {
    final bytes = await buildMatterPdf(matter);
    return FileSaver.instance.saveFile(
      name: _safe(matter.name),
      bytes: bytes,
      fileExtension: 'pdf',
      mimeType: MimeType.pdf,
    );
  }

  String _escapeHtml(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  String buildBriefHtmlString(
    Matter matter, {
    List<({String title, String body, String cite})>? passages,
    bool includeConnections = true,
  }) {
    final rows = passages ??
        [
          for (final e in matter.excerpts)
            (
              title: AppTheme.tagSpec(e.tag).label,
              body: e.displayText,
              cite: '${e.docName}, p. ${e.page}',
            ),
          for (final n in matter.notes.where((n) => !n.isFrame))
            (
              title: 'Counsel note · ${AppTheme.tagSpec(n.tag).label}',
              body: n.text,
              cite: '',
            ),
        ];

    final buf = StringBuffer()
      ..writeln('<!doctype html><html><head><meta charset="utf-8"><title>${_escapeHtml(matter.name)}</title>')
      ..writeln('<style>body{font-family:Georgia,serif;max-width:780px;margin:40px auto;color:#0f1b33;line-height:1.6}h1{font-family:sans-serif;margin-bottom:4px}.meta{color:#4b5870;font-family:sans-serif;font-size:13px;margin-bottom:24px}.card{border-left:3px solid #2563eb;padding:10px 14px;margin:14px 0;background:#f8fafc}.tag{font-family:sans-serif;font-size:11px;font-weight:700;text-transform:uppercase;color:#2563eb}.cite{font-family:sans-serif;font-size:12px;color:#4b5870;margin-top:4px}</style>')
      ..writeln('</head><body>')
      ..writeln('<h1>${_escapeHtml(matter.name)}</h1>')
      ..writeln('<div class="meta">${_escapeHtml([if (matter.client.isNotEmpty) matter.client, if (matter.docket.isNotEmpty) matter.docket, "${matter.docs.length} documents"].join(" · "))}</div>');

    for (final r in rows) {
      buf.writeln('<div class="card">');
      buf.writeln('<div class="tag">${_escapeHtml(r.title)}</div>');
      buf.writeln('<p>${_escapeHtml(r.body)}</p>');
      if (r.cite.isNotEmpty) buf.writeln('<div class="cite">— ${_escapeHtml(r.cite)}</div>');
      buf.writeln('</div>');
    }

    if (includeConnections && matter.links.isNotEmpty) {
      buf.writeln('<h2>Connections (${matter.links.length})</h2><ul>');
      for (final l in matter.links) {
        buf.writeln('<li>${_escapeHtml(l.label.isEmpty ? "Linked passage" : l.label)}</li>');
      }
      buf.writeln('</ul>');
    }
    buf.writeln('</body></html>');
    return buf.toString();
  }

  Future<String> exportBriefHtml(
    Matter matter, {
    List<({String title, String body, String cite})>? passages,
    bool includeConnections = true,
  }) async {
    final html = buildBriefHtmlString(matter, passages: passages, includeConnections: includeConnections);
    return FileSaver.instance.saveFile(
      name: '${_safe(matter.name)}-brief',
      bytes: Uint8List.fromList(utf8.encode(html)),
      fileExtension: 'html',
      mimeType: MimeType.text,
    );
  }

  Future<String> exportBriefWord(
    Matter matter, {
    List<({String title, String body, String cite})>? passages,
    bool includeConnections = true,
  }) async {
    final html = buildBriefHtmlString(matter, passages: passages, includeConnections: includeConnections);
    return FileSaver.instance.saveFile(
      name: '${_safe(matter.name)}-brief',
      bytes: Uint8List.fromList(utf8.encode(html)),
      fileExtension: 'doc',
      mimeType: MimeType.microsoftWord,
    );
  }

  Future<String> exportExhibitListWord(Matter matter) async {
    final buf = StringBuffer()
      ..writeln('<html><head><meta charset="utf-8"><style>table{border-collapse:collapse;width:100%;font-family:sans-serif}th,td{border:1px solid #cbd5e1;padding:8px 10px;text-align:left}th{background:#f1f5f9}</style></head><body>')
      ..writeln('<h2>Exhibit List — ${_escapeHtml(matter.name)}</h2>')
      ..writeln('<table><thead><tr><th>Exhibit</th><th>Document</th><th>Pages</th><th>Bates range</th></tr></thead><tbody>');
    for (var i = 0; i < matter.docs.length; i++) {
      final d = matter.docs[i];
      final ex = d.exhibit?.trim().isNotEmpty == true ? d.exhibit! : 'Ex. ${i + 1}';
      final firstBates = d.batesFor(d.visiblePages.isNotEmpty ? d.visiblePages.first : 1);
      final lastBates = d.batesFor(d.visiblePages.isNotEmpty ? d.visiblePages.last : d.pageCount);
      final bates = firstBates != null && lastBates != null ? '$firstBates – $lastBates' : 'Not stamped';
      buf.writeln('<tr><td>${_escapeHtml(ex)}</td><td>${_escapeHtml(d.name)}</td><td>${d.visiblePages.length}</td><td>${_escapeHtml(bates)}</td></tr>');
    }
    buf.writeln('</tbody></table></body></html>');
    return FileSaver.instance.saveFile(
      name: '${_safe(matter.name)}-exhibits',
      bytes: Uint8List.fromList(utf8.encode(buf.toString())),
      fileExtension: 'doc',
      mimeType: MimeType.microsoftWord,
    );
  }

  Future<String> exportBackup(Matter matter) async {
    final json = LibraryService.instance.exportBackupJson(matter);
    return FileSaver.instance.saveFile(
      name: _safe(matter.name),
      bytes: Uint8List.fromList(utf8.encode(json)),
      fileExtension: 'briefly',
      mimeType: MimeType.text,
    );
  }

  Future<String> exportText(Matter matter) async {
    final buffer = StringBuffer()
      ..writeln('BRIEFLY CASE SUMMARY')
      ..writeln(matter.name)
      ..writeln('');
    if (matter.client.isNotEmpty) buffer.writeln('Client: ${matter.client}');
    if (matter.docket.isNotEmpty) buffer.writeln('Docket: ${matter.docket}');
    buffer
      ..writeln('')
      ..writeln('DOCUMENTS');
    for (final doc in matter.docs) {
      buffer.writeln('- ${doc.name} (${doc.pageCount} pages)');
    }
    buffer
      ..writeln('')
      ..writeln('EXCERPTS');
    for (final excerpt in matter.excerpts) {
      buffer.writeln('[${excerpt.docName} p.${excerpt.page}] ${excerpt.displayText.trim()}');
    }
    buffer
      ..writeln('')
      ..writeln('NOTES');
    for (final note in matter.notes) {
      buffer.writeln('- ${note.text.trim()}');
    }
    return FileSaver.instance.saveFile(
      name: _safe(matter.name),
      bytes: Uint8List.fromList(utf8.encode(buffer.toString())),
      fileExtension: 'txt',
      mimeType: MimeType.text,
    );
  }
}
