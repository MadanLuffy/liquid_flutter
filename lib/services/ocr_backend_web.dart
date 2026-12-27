import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import '../models/app_models.dart';
import 'ocr_service.dart';

@JS('globalThis.brieflyRunOcr')
external JSPromise<JSString>? _brieflyRunOcr(
  JSString base64Png,
  JSString language,
);

@JS('globalThis.tesseractWorkerAvailable')
external JSBoolean? get _tesseractWorkerAvailable;

/// Web adapter that talks to a locally vendored `tesseract.js` worker loaded
/// from `web/ocr/` (via `globalThis.brieflyRunOcr(base64Png, lang)`).
class WebTesseractOcrBackend implements OcrBackend {
  @override
  String get name => 'tesseract-web';

  @override
  bool get isAvailable {
    try {
      return _tesseractWorkerAvailable?.toDart ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<OcrPageResult> recognizePage(
    Uint8List pngBytes, {
    String language = 'eng',
  }) async {
    final fn = _brieflyRunOcr(
      base64Encode(pngBytes).toJS,
      language.toJS,
    );
    if (fn == null) {
      throw UnsupportedError(
        'Local OCR worker (web/ocr/) is not loaded in index.html.',
      );
    }
    final rawJson = (await fn.toDart).toDart;
    final map = jsonDecode(rawJson) as Map<String, dynamic>;
    final text = map['text'] as String? ?? '';
    final confidence = (map['confidence'] as num?)?.toDouble() ?? 0.0;
    final lines = <DocTextLine>[];
    final rawLines = map['lines'];
    if (rawLines is List) {
      for (final item in rawLines.whereType<Map>()) {
        final parsed = DocTextLine.fromJson(Map<String, dynamic>.from(item));
        if (parsed != null) lines.add(parsed);
      }
    }
    return OcrPageResult(text: text, lines: lines, confidence: confidence);
  }
}

void registerDefaultOcrBackend() {
  final backend = WebTesseractOcrBackend();
  if (backend.isAvailable) {
    OcrService.instance.registerBackend(backend);
  }
}

bool get isDefaultOcrBackendAvailable => OcrService.instance.hasBackend;
