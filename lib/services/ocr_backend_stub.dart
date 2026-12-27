import 'ocr_service.dart';

/// No-op registration on non-web targets until a native Vision / ML Kit
/// platform channel backend is attached.
void registerDefaultOcrBackend() {
  // Intentionally left empty; native hosts can call
  // OcrService.instance.registerBackend(...) with a platform-channel adapter.
}

/// Helper used by tests and diagnostics to inspect whether a local OCR backend
/// is registered on this platform.
bool get isDefaultOcrBackendAvailable => OcrService.instance.hasBackend;
