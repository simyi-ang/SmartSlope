// Platform-specific implementation: browser HTML views on web, safe UI fallback elsewhere.
export 'incident_evidence_dialog_stub.dart' if (dart.library.html) 'incident_evidence_dialog_web.dart';
