// Browser CSV download, with native VM test fallback.
export 'csv_download_stub.dart' if (dart.library.html) 'csv_download_web.dart';
