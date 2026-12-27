import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/app_models.dart';
import 'api_service.dart';
import 'storage_service.dart';

/// Converts OCR word bounding boxes (`{text, x, y, w, h}` in pixel space) into
/// normalized 0..1 [DocTextLine] entries so search, lasso, and highlights work
/// seamlessly on scanned pages.
List<DocTextLine> ocrWordBoxesToDocTextLines({
  required List<Map<String, dynamic>> boxes,
  required double imageWidth,
  required double imageHeight,
}) {
  if (boxes.isEmpty || imageWidth <= 0 || imageHeight <= 0) return const [];
  return [
    for (final b in boxes)
      if ((b['text'] as String?)?.trim().isNotEmpty ?? false)
        DocTextLine(
          text: (b['text'] as String).trim(),
          left: (((b['x'] as num?)?.toDouble() ?? 0) / imageWidth).clamp(0.0, 1.0),
          top: (((b['y'] as num?)?.toDouble() ?? 0) / imageHeight).clamp(0.0, 1.0),
          width: (((b['w'] as num?)?.toDouble() ?? 0) / imageWidth).clamp(0.0, 1.0),
          height: (((b['h'] as num?)?.toDouble() ?? 0) / imageHeight).clamp(0.0, 1.0),
        ),
  ];
}

/// Optional HTTP server OCR backend calling `${ApiService.baseUrl}/api/ocr`.
class HttpServerOcrBackend implements OcrBackend {
  const HttpServerOcrBackend();

  @override
  String get name => 'server-ocr';

  @override
  bool get isAvailable => ApiService.hasToken;

  @override
  Future<OcrPageResult> recognizePage(
    Uint8List pngBytes, {
    String language = 'eng',
  }) async {
    final resp = await http.post(
      Uri.parse('${ApiService.baseUrl}/api/ocr'),
      headers: {
        'Content-Type': 'application/json',
        if (ApiService.token != null && ApiService.token!.isNotEmpty)
          'Authorization': 'Bearer ${ApiService.token}',
      },
      body: jsonEncode({
        'imageBase64': base64Encode(pngBytes),
        'language': language,
      }),
    );
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw ApiException('Server OCR failed (${resp.statusCode})', status: resp.statusCode);
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final rawBoxes = (data['boxes'] as List?)
            ?.whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList() ??
        const [];
    final w = (data['width'] as num?)?.toDouble() ?? 1.0;
    final h = (data['height'] as num?)?.toDouble() ?? 1.0;
    return OcrPageResult(
      text: data['text'] as String? ?? '',
      lines: ocrWordBoxesToDocTextLines(boxes: rawBoxes, imageWidth: w, imageHeight: h),
      confidence: (data['confidence'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

/// Represents one OCR line result mapped back into normalized 0..1 page space.
class OcrPageResult {
  final String text;
  final List<DocTextLine> lines;
  final double confidence;

  const OcrPageResult({
    required this.text,
    this.lines = const [],
    this.confidence = 0.0,
  });
}

/// Pluggable OCR backend interface (web tesseract.js worker, native Apple
/// Vision / ML Kit channel, or server OCR endpoint).
abstract class OcrBackend {
  String get name;
  bool get isAvailable;

  Future<OcrPageResult> recognizePage(
    Uint8List pngBytes, {
    String language = 'eng',
  });
}

/// Persisted resumable OCR job item stored per matter/document.
class OcrJob {
  final String id;
  final String matterId;
  final String docId;
  final int page;
  final String language;
  String status; // 'queued' | 'running' | 'done' | 'failed' | 'canceled'
  String? error;
  final int createdAt;
  int updatedAt;

  OcrJob({
    required this.id,
    required this.matterId,
    required this.docId,
    required this.page,
    this.language = 'eng',
    this.status = 'queued',
    this.error,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'matterId': matterId,
        'docId': docId,
        'page': page,
        'language': language,
        'status': status,
        if (error != null) 'error': error,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };

  factory OcrJob.fromJson(Map<String, dynamic> json) => OcrJob(
        id: json['id'] as String? ?? newId('ocr_'),
        matterId: json['matterId'] as String? ?? '',
        docId: json['docId'] as String? ?? '',
        page: (json['page'] as num?)?.toInt() ?? 1,
        language: json['language'] as String? ?? 'eng',
        status: json['status'] as String? ?? 'queued',
        error: json['error'] as String?,
        createdAt: (json['createdAt'] as num?)?.toInt() ?? nowMs(),
        updatedAt: (json['updatedAt'] as num?)?.toInt() ?? nowMs(),
      );
}

/// Default no-op adapter used until a local tesseract.js worker (`web/ocr/`)
/// or native Vision / ML Kit platform channel is registered.
class _UnavailableOcrBackend implements OcrBackend {
  @override
  String get name => 'unavailable';

  @override
  bool get isAvailable => false;

  @override
  Future<OcrPageResult> recognizePage(
    Uint8List pngBytes, {
    String language = 'eng',
  }) {
    throw UnsupportedError(
      'No OCR backend is registered. Register a web tesseract.js worker or native Vision/ML Kit backend.',
    );
  }
}

/// Resumable OCR queue manager persisted via [StorageService].
class OcrService extends ChangeNotifier {
  OcrService._();

  static final OcrService instance = OcrService._();

  static const String _jobsKey = 'ocr_jobs_v1';
  static const List<String> supportedLanguages = [
    'eng',
    'hin',
    'spa',
    'fra',
    'deu',
  ];

  OcrBackend _backend = _UnavailableOcrBackend();
  final List<OcrJob> _jobs = [];
  String language = 'eng';
  bool _loaded = false;
  bool _running = false;

  OcrBackend get backend => _backend;
  bool get hasBackend => _backend.isAvailable;
  bool get isRunning => _running;
  List<OcrJob> get jobs => List.unmodifiable(_jobs);

  int get queuedCount => _jobs.where((j) => j.status == 'queued').length;
  int get doneCount => _jobs.where((j) => j.status == 'done').length;

  void registerBackend(OcrBackend backend) {
    _backend = backend;
    notifyListeners();
  }

  void setLanguage(String code) {
    if (!supportedLanguages.contains(code)) return;
    language = code;
    notifyListeners();
  }

  void _persist() {
    unawaited(
      StorageService.instance.setString(
        _jobsKey,
        jsonEncode(_jobs.map((j) => j.toJson()).toList()),
      ),
    );
  }

  void init() {
    if (_loaded) return;
    _loaded = true;
    final raw = StorageService.instance.getString(_jobsKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        for (final item in decoded.whereType<Map>()) {
          _jobs.add(OcrJob.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    } catch (_) {}
  }

  /// Queues pages of [doc] whose extracted text is empty.
  int enqueueEmptyPages(Matter matter, MatterDoc doc) {
    var added = 0;
    for (var p = 1; p <= doc.pageCount; p++) {
      final text = doc.pageTexts[p]?.trim() ?? '';
      if (text.isNotEmpty) continue;
      final already = _jobs.any(
        (j) =>
            j.docId == doc.id &&
            j.page == p &&
            (j.status == 'queued' || j.status == 'running'),
      );
      if (already) continue;
      final now = nowMs();
      _jobs.add(
        OcrJob(
          id: newId('ocr_'),
          matterId: matter.id,
          docId: doc.id,
          page: p,
          language: language,
          createdAt: now,
          updatedAt: now,
        ),
      );
      added++;
    }
    if (added > 0) {
      _persist();
      notifyListeners();
    }
    return added;
  }

  void cancelDocument(String docId) {
    var changed = false;
    final now = nowMs();
    for (final j in _jobs) {
      if (j.docId == docId && (j.status == 'queued' || j.status == 'running')) {
        j.status = 'canceled';
        j.updatedAt = now;
        changed = true;
      }
    }
    if (changed) {
      _persist();
      notifyListeners();
    }
  }

  void clearCompleted() {
    final before = _jobs.length;
    _jobs.removeWhere((j) => j.status == 'done' || j.status == 'canceled');
    if (_jobs.length != before) {
      _persist();
      notifyListeners();
    }
  }

  /// Processes queued OCR jobs sequentially using [renderPagePng] and writes
  /// recognized text/lines into the matching [MatterDoc] via [onPageResult].
  Future<void> processQueue({
    required Future<Uint8List?> Function(String docId, int page) renderPagePng,
    required void Function(String docId, int page, OcrPageResult result)
        onPageResult,
  }) async {
    if (_running || !_backend.isAvailable) return;
    _running = true;
    notifyListeners();
    try {
      while (true) {
        final next = _jobs.where((j) => j.status == 'queued').firstOrNull;
        if (next == null) break;
        next.status = 'running';
        next.updatedAt = nowMs();
        _persist();
        notifyListeners();
        try {
          final png = await renderPagePng(next.docId, next.page);
          if (png == null || png.isEmpty) {
            next.status = 'failed';
            next.error = 'Could not render page image.';
          } else {
            final res = await _backend.recognizePage(
              png,
              language: next.language,
            );
            onPageResult(next.docId, next.page, res);
            next.status = 'done';
          }
        } catch (e) {
          next.status = 'failed';
          next.error = '$e';
        }
        next.updatedAt = nowMs();
        _persist();
        notifyListeners();
      }
    } finally {
      _running = false;
      notifyListeners();
    }
  }
}
