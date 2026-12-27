import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/app_models.dart';

/// Parsed result of converting TXT, MD, HTML, EML, or image files into a
/// paginated `MatterDoc` with PDF bytes ready for the existing reader.
class ConvertedDocument {
  final String name;
  final Map<int, String> pageTexts;
  final Uint8List pdfBytes;
  final bool needsOcr;

  const ConvertedDocument({
    required this.name,
    required this.pageTexts,
    required this.pdfBytes,
    this.needsOcr = false,
  });

  int get pageCount => math.max(1, pageTexts.length);
}

/// Splits long plain text into readable pages (~2,400 chars per page).
Map<int, String> paginateText(String raw, {int charsPerPage = 2400}) {
  final normalized = raw.replaceAll('\r\n', '\n').trim();
  if (normalized.isEmpty) return {1: ''};
  final paragraphs = normalized.split(RegExp(r'\n{2,}'));
  final pages = <int, String>{};
  final buf = StringBuffer();
  var page = 1;
  for (final p in paragraphs) {
    final trimmed = p.trim();
    if (trimmed.isEmpty) continue;
    if (buf.isNotEmpty && buf.length + trimmed.length + 2 > charsPerPage) {
      pages[page++] = buf.toString().trim();
      buf.clear();
    }
    if (buf.isNotEmpty) buf.write('\n\n');
    buf.write(trimmed);
  }
  if (buf.isNotEmpty) pages[page] = buf.toString().trim();
  return pages.isEmpty ? {1: normalized} : pages;
}

/// Strips HTML tags and common entities into readable plain text.
String htmlToPlainText(String html) {
  var out = html
      .replaceAll(RegExp(r'<script[\s\S]*?</script>', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'<style[\s\S]*?</style>', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</(p|div|h[1-6]|li|tr)>', caseSensitive: false), '\n\n')
      .replaceAll(RegExp(r'<[^>]+>'), ' ')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'");
  out = out.replaceAll(RegExp(r'[ \t]+'), ' ');
  out = out.replaceAll(RegExp(r'\n{3,}'), '\n\n');
  return out.trim();
}

/// Extracts key headers and body text from a simple RFC 822 `.eml` file.
String emlToPlainText(String rawEml) {
  final normalized = rawEml.replaceAll('\r\n', '\n');
  final splitIdx = normalized.indexOf('\n\n');
  final headerBlock = splitIdx >= 0 ? normalized.substring(0, splitIdx) : normalized;
  final bodyBlock = splitIdx >= 0 ? normalized.substring(splitIdx + 2) : '';

  final headers = <String>[];
  for (final line in headerBlock.split('\n')) {
    final lower = line.toLowerCase();
    if (lower.startsWith('from:') ||
        lower.startsWith('to:') ||
        lower.startsWith('cc:') ||
        lower.startsWith('date:') ||
        lower.startsWith('subject:')) {
      headers.add(line.trim());
    }
  }
  final cleanBody = bodyBlock.contains('<html') || bodyBlock.contains('<body')
      ? htmlToPlainText(bodyBlock)
      : bodyBlock.trim();
  return [
    if (headers.isNotEmpty) headers.join('\n'),
    if (cleanBody.isNotEmpty) cleanBody,
  ].join('\n\n');
}

Future<Uint8List> _renderPagesToPdf(String title, Map<int, String> pageTexts) async {
  final doc = pw.Document(title: title, author: 'Briefly');
  final keys = pageTexts.keys.toList()..sort();
  for (final k in keys) {
    final text = pageTexts[k] ?? '';
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.letter,
        margin: const pw.EdgeInsets.all(42),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              '$title · p. $k',
              style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
            ),
            pw.SizedBox(height: 10),
            pw.Text(text, style: const pw.TextStyle(fontSize: 10.5, lineSpacing: 3)),
          ],
        ),
      ),
    );
  }
  return doc.save();
}

/// Converts a TXT, MD, HTML, EML, or PNG/JPG file into a [ConvertedDocument].
Future<ConvertedDocument?> convertFileForImport(
  String filename,
  Uint8List bytes,
) async {
  final lower = filename.toLowerCase();
  if (lower.endsWith('.txt') || lower.endsWith('.md')) {
    final text = utf8.decode(bytes, allowMalformed: true);
    final pages = paginateText(text);
    final pdf = await _renderPagesToPdf(filename, pages);
    return ConvertedDocument(name: filename, pageTexts: pages, pdfBytes: pdf);
  }
  if (lower.endsWith('.html') || lower.endsWith('.htm')) {
    final text = htmlToPlainText(utf8.decode(bytes, allowMalformed: true));
    final pages = paginateText(text);
    final pdf = await _renderPagesToPdf(filename, pages);
    return ConvertedDocument(name: filename, pageTexts: pages, pdfBytes: pdf);
  }
  if (lower.endsWith('.eml')) {
    final text = emlToPlainText(utf8.decode(bytes, allowMalformed: true));
    final pages = paginateText(text);
    final pdf = await _renderPagesToPdf(filename, pages);
    return ConvertedDocument(name: filename, pageTexts: pages, pdfBytes: pdf);
  }
  if (lower.endsWith('.png') || lower.endsWith('.jpg') || lower.endsWith('.jpeg')) {
    final doc = pw.Document(title: filename, author: 'Briefly');
    final img = pw.MemoryImage(bytes);
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.letter,
        margin: const pw.EdgeInsets.all(16),
        build: (_) => pw.Center(child: pw.Image(img, fit: pw.BoxFit.contain)),
      ),
    );
    return ConvertedDocument(
      name: filename,
      pageTexts: {1: ''},
      pdfBytes: await doc.save(),
      needsOcr: true,
    );
  }
  return null;
}

/// Helper to wrap a [ConvertedDocument] into a [MatterDoc] metadata entry.
MatterDoc buildMatterDocFromConverted(ConvertedDocument converted) => MatterDoc(
      id: newId('d_'),
      name: converted.name,
      kind: 'pdf',
      source: 'import',
      pageCount: converted.pageCount,
      size: converted.pdfBytes.length,
      importedAt: nowMs(),
      pageTexts: converted.pageTexts,
    );
