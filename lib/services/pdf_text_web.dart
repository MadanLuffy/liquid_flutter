import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import '../models/app_models.dart';

/// Extracts page text and normalized line boxes via the PDF.js helper exposed
/// on `globalThis.pdfExtractTextData` in `web/index.html`.
Future<({Map<int, String> texts, Map<int, List<DocTextLine>> lines})>
    extractPdfTextDataImpl(Uint8List bytes) async {
  final texts = <int, String>{};
  final lines = <int, List<DocTextLine>>{};
  try {
    final fn = globalContext['pdfExtractTextData'];
    if (fn == null) return (texts: texts, lines: lines);
    final copy = Uint8List.fromList(bytes);
    final res = globalContext.callMethod<JSAny?>(
      'pdfExtractTextData'.toJS,
      copy.toJS,
    );
    final encoded = (await (res as JSPromise<JSString>).toDart).toDart;
    final decoded = jsonDecode(encoded);
    if (decoded is! Map) return (texts: texts, lines: lines);
    final rawTexts = decoded['texts'];
    if (rawTexts is Map) {
      for (final e in rawTexts.entries) {
        final page = int.tryParse('${e.key}');
        final value = e.value;
        if (page != null && value is String && value.trim().isNotEmpty) {
          texts[page] = value;
        }
      }
    }
    final rawLines = decoded['lines'];
    if (rawLines is Map) {
      for (final e in rawLines.entries) {
        final page = int.tryParse('${e.key}');
        final rawList = e.value;
        if (page == null || rawList is! List) continue;
        final out = <DocTextLine>[];
        for (final raw in rawList) {
          final line = DocTextLine.fromJson(raw);
          if (line != null) out.add(line);
        }
        if (out.isNotEmpty) lines[page] = out;
      }
    }
  } catch (_) {}
  // Backward-compatible fallback when only the legacy text-only helper exists.
  if (texts.isEmpty) {
    try {
      final fallback = await extractPdfPageTextsImpl(bytes);
      texts.addAll(fallback);
    } catch (_) {}
  }
  return (texts: texts, lines: lines);
}

Future<Map<int, String>> extractPdfPageTextsImpl(Uint8List bytes) async {
  final out = <int, String>{};
  try {
    final pdfjs = globalContext['pdfjsLib'] as JSObject?;
    if (pdfjs == null) return out;
    final copy = Uint8List.fromList(bytes);
    final opts = JSObject();
    opts['data'] = copy.toJS;
    opts['cMapUrl'] = 'https://cdn.jsdelivr.net/npm/pdfjs-dist@4.6.82/cmaps/'.toJS;
    opts['cMapPacked'] = true.toJS;

    final task = pdfjs.callMethod<JSObject>('getDocument'.toJS, opts);
    final doc = await (task['promise'] as JSPromise<JSObject>).toDart;
    final numPages = (doc['numPages'] as JSNumber).toDartInt;
    final limit = numPages.clamp(1, 60);

    for (var p = 1; p <= limit; p++) {
      try {
        final page = await doc
            .callMethod<JSPromise<JSObject>>('getPage'.toJS, p.toJS)
            .toDart;
        final content = await page
            .callMethod<JSPromise<JSObject>>('getTextContent'.toJS)
            .toDart;
        final items = content['items'] as JSArray<JSObject>?;
        if (items == null) continue;
        final lines = <String>[];
        final curLine = StringBuffer();
        double? lastY;
        for (var i = 0; i < items.length; i++) {
          final item = items[i];
          final str = (item['str'] as JSString?)?.toDart ?? '';
          if (str.isEmpty) continue;
          final tr = item['transform'] as JSArray<JSNumber>?;
          final y = (tr != null && tr.length >= 6) ? tr[5].toDartDouble : null;
          if (lastY != null && y != null && (y - lastY).abs() > 4.5) {
            final built = curLine.toString().trim();
            if (built.isNotEmpty) lines.add(built);
            curLine.clear();
          }
          if (curLine.isNotEmpty && !curLine.toString().endsWith(' ')) {
            curLine.write(' ');
          }
          curLine.write(str);
          if (y != null) lastY = y;
        }
        final tail = curLine.toString().trim();
        if (tail.isNotEmpty) lines.add(tail);
        if (lines.isNotEmpty) {
          out[p] = lines.join('\n');
        }
      } catch (_) {}
    }
    try {
      doc.callMethod<JSAny?>('destroy'.toJS);
    } catch (_) {}
  } catch (_) {}
  return out;
}
