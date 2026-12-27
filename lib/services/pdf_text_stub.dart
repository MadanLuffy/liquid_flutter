import 'dart:convert';
import 'dart:typed_data';

import '../models/app_models.dart';

Future<({Map<int, String> texts, Map<int, List<DocTextLine>> lines})>
    extractPdfTextDataImpl(Uint8List bytes) async {
  final texts = <int, String>{};
  const lines = <int, List<DocTextLine>>{};
  // Best-effort lightweight extraction for uncompressed PDF text operators on non-web platforms.
  try {
    final latin = latin1.decode(bytes, allowInvalid: true);
    final matches = RegExp(r'\(([^\(\)\\]{3,120})\)\s*Tj').allMatches(latin);
    if (matches.isEmpty) return (texts: texts, lines: lines);
    final buf = StringBuffer();
    for (final m in matches.take(250)) {
      final t = m.group(1)?.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (t != null && t.isNotEmpty) buf.write('$t ');
    }
    final text = buf.toString().trim();
    if (text.isNotEmpty) texts[1] = text;
    return (texts: texts, lines: lines);
  } catch (_) {
    return (texts: texts, lines: lines);
  }
}

Future<Map<int, String>> extractPdfPageTextsImpl(Uint8List bytes) async {
  final data = await extractPdfTextDataImpl(bytes);
  return data.texts;
}
