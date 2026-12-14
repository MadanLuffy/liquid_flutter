import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:pdfx/pdfx.dart';

class RenderedPage {
  final Uint8List bytes;
  final int pixelWidth;
  final int pixelHeight;
  final double aspect;

  const RenderedPage({
    required this.bytes,
    required this.pixelWidth,
    required this.pixelHeight,
    required this.aspect,
  });
}

/// Renders PDF pages to PNG images and caches them.
///
/// The cache is keyed by document id + page + render width so zooming or
/// revisiting a page is instant.
class PdfService {
  PdfService._();

  static final PdfService instance = PdfService._();

  final Map<String, PdfDocument> _docs = {};
  final Map<String, RenderedPage> _pageCache = {};
  final Map<String, ui.Image> _imageCache = {};

  Future<PdfDocument> _open(String docId, Uint8List bytes) async {
    final existing = _docs[docId];
    if (existing != null && !existing.isClosed) return existing;
    final doc = await _openData(bytes);
    _docs[docId] = doc;
    return doc;
  }

  /// pdf.js on the web is loaded by an async module script, so the first
  /// render can race its initialisation. Retry briefly instead of failing.
  Future<PdfDocument> _openData(Uint8List bytes) async {
    Object? lastError;
    for (var attempt = 0; attempt < 10; attempt++) {
      try {
        return await PdfDocument.openData(bytes);
      } catch (e) {
        lastError = e;
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }
    throw lastError ?? StateError('Could not open the PDF');
  }

  Future<int> pageCount(Uint8List bytes) async {
    final doc = await _openData(bytes);
    final count = doc.pagesCount;
    await doc.close();
    return count;
  }

  Future<RenderedPage> renderPage(
    String docId,
    Uint8List bytes,
    int pageNumber, {
    double targetWidth = 1500,
  }) async {
    final key = '$docId::$pageNumber::$targetWidth';
    final cached = _pageCache[key];
    if (cached != null) return cached;

    final doc = await _open(docId, bytes);
    final safePage = pageNumber.clamp(1, doc.pagesCount);
    final page = await doc.getPage(safePage);
    try {
      final width = targetWidth;
      final height = (targetWidth * (page.height / page.width)).clamp(200.0, 4000.0);
      final image = await page.render(
        width: width,
        height: height,
        format: PdfPageImageFormat.png,
        backgroundColor: '#FFFFFF',
      );
      if (image == null) {
        throw StateError('Could not render page $safePage');
      }
      final rendered = RenderedPage(
        bytes: image.bytes,
        pixelWidth: image.width ?? width.toInt(),
        pixelHeight: image.height ?? height.toInt(),
        aspect: page.width / page.height,
      );
      _pageCache[key] = rendered;
      return rendered;
    } finally {
      await page.close();
    }
  }

  Future<ui.Image> decodePng(Uint8List png, {String? cacheKey}) async {
    if (cacheKey != null) {
      final cached = _imageCache[cacheKey];
      if (cached != null) return cached;
    }
    final codec = await ui.instantiateImageCodec(png);
    final frame = await codec.getNextFrame();
    if (cacheKey != null) _imageCache[cacheKey] = frame.image;
    return frame.image;
  }

  /// Crops a normalized rect (0..1) out of a rendered page PNG.
  Future<Uint8List> cropPng(Uint8List png, Rect normalized) async {
    final image = await decodePng(png);
    final src = Rect.fromLTWH(
      (normalized.left.clamp(0.0, 1.0)) * image.width,
      (normalized.top.clamp(0.0, 1.0)) * image.height,
      (normalized.width.clamp(0.01, 1.0)) * image.width,
      (normalized.height.clamp(0.01, 1.0)) * image.height,
    );

    final outWidth = src.width.round().clamp(24, image.width);
    final outHeight = src.height.round().clamp(24, image.height);

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawImageRect(
      image,
      src,
      Rect.fromLTWH(0, 0, outWidth.toDouble(), outHeight.toDouble()),
      Paint()..filterQuality = FilterQuality.high,
    );
    final picture = recorder.endRecording();
    final out = await picture.toImage(outWidth, outHeight);
    picture.dispose();
    final data = await out.toByteData(format: ui.ImageByteFormat.png);
    out.dispose();
    if (data == null) throw StateError('Could not encode excerpt');
    return data.buffer.asUint8List();
  }

  void evictDocument(String docId) {
    _docs.remove(docId)?.close();
    _pageCache.removeWhere((key, _) => key.startsWith('$docId::'));
    _imageCache.removeWhere((key, _) => key.startsWith('$docId::'));
  }

  void clear() {
    for (final doc in _docs.values) {
      if (!doc.isClosed) doc.close();
    }
    _docs.clear();
    _pageCache.clear();
    _imageCache.clear();
  }
}
