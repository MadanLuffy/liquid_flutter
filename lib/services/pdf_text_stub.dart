import 'dart:convert';
import 'dart:typed_data';

Future<Map<int, String>> extractPdfPageTextsImpl(Uint8List bytes) async {
  // Best-effort lightweight extraction for uncompressed PDF text operators on non-web platforms.
  try {
    final latin = latin1.decode(bytes, allowInvalid: true);
    final matches = RegExp(r'\(([^\(\)\\]{3,120})\)\s*Tj').allMatches(latin);
    if (matches.isEmpty) return const {};
    final buf = StringBuffer();
    for (final m in matches.take(250)) {
      final t = m.group(1)?.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (t != null && t.isNotEmpty) buf.write('$t ');
    }
    final text = buf.toString().trim();
    return text.isEmpty ? const {} : {1: text};
  } catch (_) {
    return const {};
  }
}
