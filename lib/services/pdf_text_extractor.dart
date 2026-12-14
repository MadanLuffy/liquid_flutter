import 'dart:typed_data';

import 'pdf_text_stub.dart'
    if (dart.library.js_interop) 'pdf_text_web.dart' as impl;

Future<Map<int, String>> extractPdfPageTexts(Uint8List bytes) =>
    impl.extractPdfPageTextsImpl(bytes);
