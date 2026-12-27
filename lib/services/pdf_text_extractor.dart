import 'dart:typed_data';

import '../models/app_models.dart';

import 'pdf_text_stub.dart'
    if (dart.library.js_interop) 'pdf_text_web.dart' as impl;

/// Extracted text and normalized line geometry for a PDF.
typedef PdfTextData = ({
  Map<int, String> texts,
  Map<int, List<DocTextLine>> lines,
});

Future<PdfTextData> extractPdfTextData(Uint8List bytes) =>
    impl.extractPdfTextDataImpl(bytes);
