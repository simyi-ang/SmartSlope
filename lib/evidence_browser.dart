// Browser-only file selection and external links, with a native test fallback.
export 'evidence_browser_stub.dart' if (dart.library.html) 'evidence_browser_web.dart';
