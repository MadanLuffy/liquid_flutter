/// Phase 5 deposition transcript parsing, speaker detection, and pin-cite
/// formatting (`page:lineStart-lineEnd`, e.g. `12:4-9`).
class TranscriptLine {
  final int number;
  final String text;
  final String? speaker; // 'Q', 'A', or named speaker

  const TranscriptLine({
    required this.number,
    required this.text,
    this.speaker,
  });
}

final RegExp _lineNumRe = RegExp(r'^\s*(\d{1,2})\s{1,}(.+)$');
final RegExp _qaRe = RegExp(r'^(Q|A)\.\s*(.*)$');
final RegExp _namedSpeakerRe = RegExp(r'^([A-Z][A-Z.\s]{2,28}):\s*(.*)$');

/// Parses a page of text into numbered transcript lines with inherited speaker
/// labels. Returns an empty list if the page does not look like a numbered
/// deposition transcript.
List<TranscriptLine> parseTranscriptPage(String pageText) {
  final rawLines = pageText.replaceAll('\r\n', '\n').split('\n');
  final parsed = <TranscriptLine>[];
  String? currentSpeaker;
  var numberedHits = 0;

  for (final raw in rawLines) {
    final m = _lineNumRe.firstMatch(raw);
    if (m == null) continue;
    final numVal = int.tryParse(m.group(1)!);
    final body = m.group(2)!.trim();
    if (numVal == null || numVal < 1 || numVal > 30) continue;
    numberedHits++;

    final qa = _qaRe.firstMatch(body);
    if (qa != null) {
      currentSpeaker = qa.group(1);
    } else {
      final named = _namedSpeakerRe.firstMatch(body);
      if (named != null) {
        currentSpeaker = named.group(1)!.trim();
      }
    }
    parsed.add(
      TranscriptLine(number: numVal, text: body, speaker: currentSpeaker),
    );
  }

  return numberedHits >= 3 ? parsed : const [];
}

/// True when [pageText] appears to be a line-numbered deposition transcript.
bool isTranscriptPage(String pageText) =>
    parseTranscriptPage(pageText).length >= 3;

/// Formats a legal deposition pin cite such as `12:4-9` or `12:4`.
String formatPinCite({
  required int page,
  required int lineStart,
  int? lineEnd,
  String? prefix,
}) {
  final range = (lineEnd != null && lineEnd != lineStart)
      ? '$lineStart-$lineEnd'
      : '$lineStart';
  final core = '$page:$range';
  return (prefix != null && prefix.trim().isNotEmpty)
      ? '${prefix.trim()} $core'
      : core;
}

/// Filters transcript lines by speaker label (case-insensitive substring).
List<TranscriptLine> filterTranscriptBySpeaker(
  List<TranscriptLine> lines,
  String speakerQuery,
) {
  final q = speakerQuery.trim().toLowerCase();
  if (q.isEmpty) return lines;
  return lines
      .where((l) => (l.speaker ?? '').toLowerCase().contains(q))
      .toList();
}
