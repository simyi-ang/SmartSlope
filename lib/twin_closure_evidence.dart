import 'dart:convert';

// Keep the last live closure for the active login session, in memory.
class TwinClosureEvidence {
  static String? session;
  static Map<String, dynamic>? last;

  static String? loginId(String? jwt) {
    if (jwt == null) return null;
    try {
      final payload = jsonDecode(utf8
          .decode(base64Url.decode(base64Url.normalize(jwt.split('.')[1]))));
      return payload['session_id'] as String?;
    } catch (_) {
      return null;
    }
  }

  static void store(String? token, Map<dynamic, dynamic> data) {
    if (token == null || data['mode'] != 'live') return;
    session = token;
    last = Map<String, dynamic>.from(data);
  }

  static Map<String, dynamic>? forWindow(
      String? token, DateTime start, DateTime end) {
    final row = last;
    if (token == null || token != session || row == null) return null;
    final ts = DateTime.tryParse(row['captureTime']?.toString() ?? '');
    return ts != null && !ts.isBefore(start) && !ts.isAfter(end) ? row : null;
  }
}
