// View-only status helper. Does not compute an AI risk class.
class SmartSlopeAiStatus {
  static DateTime? parsed(dynamic raw) => DateTime.tryParse('${raw ?? ''}')?.toLocal();
  static bool isRecent(Map<String, dynamic>? assessment) {
    if (assessment == null) return false;
    final time = parsed(assessment['evaluated_at']);
    if (time == null) return false;
    final delta = DateTime.now().difference(time);
    return !delta.isNegative && delta <= const Duration(minutes: 5);
  }
  static String level(Map<String, dynamic>? assessment) {
    if (assessment == null) return 'PENDING';
    if (!isRecent(assessment)) return 'STALE';
    if ('${assessment['data_quality']}'.toUpperCase() != 'COMPLETE') return 'INSUFFICIENT_DATA';
    final level = '${assessment['risk_level'] ?? 'INSUFFICIENT_DATA'}'.toUpperCase();
    return ['NORMAL', 'WARNING', 'HIGH_RISK'].contains(level) ? level : 'INSUFFICIENT_DATA';
  }
  static bool hasNewerReadings(Map<String, dynamic>? assessment, Map<String, dynamic> latest) {
    if (assessment == null) return true;
    return '${assessment['latest_reading_id']}' != '${latest['id']}';
  }
  static String lastEvaluated(Map<String, dynamic>? assessment) {
    final time = parsed(assessment?['evaluated_at']);
    if (time == null) return 'Never';
    return '${time.day.toString().padLeft(2,'0')}/${time.month.toString().padLeft(2,'0')} '
        '${time.hour.toString().padLeft(2,'0')}:${time.minute.toString().padLeft(2,'0')}';
  }
}
