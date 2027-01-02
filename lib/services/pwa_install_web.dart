import 'dart:js_interop';

@JS('globalThis.brieflyCanInstall')
external JSBoolean? _brieflyCanInstall();

@JS('globalThis.brieflyPromptInstall')
external JSPromise<JSString>? _brieflyPromptInstall();

Future<bool> canPromptPwaInstall() async {
  try {
    return _brieflyCanInstall()?.toDart ?? false;
  } catch (_) {
    return false;
  }
}

Future<String> promptPwaInstall() async {
  try {
    final promise = _brieflyPromptInstall();
    if (promise == null) return 'unavailable';
    return (await promise.toDart).toDart;
  } catch (_) {
    return 'unavailable';
  }
}
