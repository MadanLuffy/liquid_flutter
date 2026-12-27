import '../models/app_models.dart';

/// Phase 3.2 citation formatter supporting `{doc}`, `{page}`, `{label}`,
/// `{bates}`, `{lineStart}`, `{lineEnd}`, and `{exhibit}` placeholders.
String formatCustomCitation({
  required String template,
  required MatterDoc? doc,
  required int page,
  String fallbackDocName = 'Document',
  int? lineStart,
  int? lineEnd,
}) {
  final docName = (doc?.shortName?.trim().isNotEmpty ?? false)
      ? doc!.shortName!.trim()
      : (doc?.name ?? fallbackDocName);
  final label = doc?.pageLabelFor(page) ?? '$page';
  final bates = doc?.batesFor(page) ?? '';
  final exhibit = doc?.exhibit ?? '';
  final ls = lineStart != null ? '$lineStart' : '';
  final le = lineEnd != null ? '$lineEnd' : '';

  var out = template
      .replaceAll('{doc}', docName)
      .replaceAll('{page}', '$page')
      .replaceAll('{label}', label)
      .replaceAll('{bates}', bates)
      .replaceAll('{exhibit}', exhibit)
      .replaceAll('{lineStart}', ls)
      .replaceAll('{lineEnd}', le);

  // Clean up dangling separators when optional placeholders are empty.
  out = out
      .replaceAll(RegExp(r'\s*:\s*-\s*'), ' ')
      .replaceAll(RegExp(r'\s*,\s*(?=[)\],]|$)'), '')
      .replaceAll(RegExp(r'\(\s*\)'), '')
      .replaceAll(RegExp(r'\s{2,}'), ' ')
      .trim();
  return out;
}

/// Computes `(lineStart, lineEnd)` 1-indexed line numbers on a page for a
/// normalized selection rect when `pageTextLines` exists.
({int lineStart, int lineEnd})? lineNumbersForNormRect(
  List<DocTextLine>? pageLines,
  List<double>? rectNorm,
) {
  if (pageLines == null ||
      pageLines.isEmpty ||
      rectNorm == null ||
      rectNorm.length < 4) {
    return null;
  }
  final top = rectNorm[1] - 0.004;
  final bottom = rectNorm[1] + rectNorm[3] + 0.004;
  int? first;
  int? last;
  for (var i = 0; i < pageLines.length; i++) {
    final l = pageLines[i];
    final lBottom = l.top + l.height;
    if (lBottom >= top && l.top <= bottom) {
      first ??= i + 1;
      last = i + 1;
    }
  }
  if (first == null || last == null) return null;
  return (lineStart: first, lineEnd: last);
}
