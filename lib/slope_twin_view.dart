// Platform-specific implementation: browser HTML views on web, safe UI fallback elsewhere.
export 'slope_twin_view_stub.dart' if (dart.library.html) 'slope_twin_view_web.dart';
