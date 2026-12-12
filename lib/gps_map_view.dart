// Platform-specific implementation: browser HTML views on web, safe UI fallback elsewhere.
export 'gps_map_view_stub.dart' if (dart.library.html) 'gps_map_view_web.dart';
