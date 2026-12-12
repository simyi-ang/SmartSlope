import 'package:supabase_flutter/supabase_flutter.dart';

/// Centralized operational queries. Never trust a role stored only in the UI:
/// the database re-checks auth.uid() and role before every write.
class SmartSlopeOperations {
  static final client = Supabase.instance.client;
  static const device = 'smartslope-01';

  static Future<String> myRole() async {
    final uid = client.auth.currentUser?.id;
    if (uid == null) return 'viewer';
    try {
      final row = await client
          .from('smartslope_roles')
          .select('role')
          .eq('user_id', uid)
          .maybeSingle();
      return '${row?['role'] ?? 'viewer'}';
    } catch (_) {
      return 'viewer';
    }
  }

  static Future<List<Map<String, dynamic>>> cases() async =>
      List<Map<String, dynamic>>.from(
        await client
            .from('smartslope_alert_cases')
            .select()
            .eq('device_id', device)
            .order('source_started_at', ascending: false)
            .limit(100),
      );

  static Future<List<Map<String, dynamic>>> deliveries(int caseId) async =>
      List<Map<String, dynamic>>.from(
        await client
            .from('smartslope_notification_queue')
            .select()
            .eq('case_id', caseId)
            .order('created_at', ascending: false),
      );

  static Future<List<Map<String, dynamic>>> audit(int caseId) async =>
      List<Map<String, dynamic>>.from(
        await client
            .from('smartslope_alert_audit')
            .select()
            .eq('case_id', caseId)
            .order('occurred_at', ascending: false),
      );

  static Future<void> act({
    required String kind,
    required int eventId,
    required String action,
    String? note,
    String? assignee,
  }) async {
    await client.rpc(
      'smartslope_case_action',
      params: {
        'p_kind': kind,
        'p_source_id': eventId,
        'p_action': action,
        'p_note': note,
        'p_assignee': assignee,
      },
    );
  }

  static Future<Map<String, dynamic>?> latestActuator() async => await client
      .from('actuator_states')
      .select()
      .eq('device_id', device)
      .order('recorded_at', ascending: false)
      .limit(1)
      .maybeSingle();

  static Future<Map<String, dynamic>?> thresholds() async => await client
      .from('smartslope_thresholds')
      .select()
      .eq('device_id', device)
      .maybeSingle();

  static Future<void> setThresholds(double warning, double high) async =>
      await client.rpc(
        'smartslope_set_thresholds',
        params: {'p_warning': warning, 'p_high': high},
      );

  static Future<List<Map<String, dynamic>>> calibrations() async =>
      List<Map<String, dynamic>>.from(
        await client
            .from('smartslope_calibration')
            .select()
            .eq('device_id', device)
            .order('measured_at', ascending: false)
            .limit(40),
      );

  static Future<void> recordCalibration({
    required String sensor,
    required String condition,
    required num measured,
    String? note,
  }) async {
    final userId = client.auth.currentUser?.id;
    if (userId == null) throw StateError('Sign in first');
    await client.from('smartslope_calibration').insert({
      'device_id': device,
      'sensor': sensor,
      'reference_condition': condition,
      'measured_raw': measured,
      'recorded_by': userId,
      'notes': note,
    });
  }

  static Future<int> testOutput(String target) async {
    final value = await client.rpc(
      'smartslope_request_actuator_test',
      params: {'p_target': target},
    );
    return (value as num).toInt();
  }

  static Future<Map<String, dynamic>?> latestOutputTest() async => await client
      .from('smartslope_actuator_test_commands')
      .select()
      .eq('device_id', device)
      .order('requested_at', ascending: false)
      .limit(1)
      .maybeSingle();
}

/// Weather is cached in memory for five minutes to reduce external API calls.
/// No hard-coded coordinate or invented forecast is used.
class SmartSlopeWeather {
  static Map<String, dynamic>? _last;
  static DateTime? _updated;
  static Future<Map<String, dynamic>> load({bool force = false}) async {
    if (!force &&
        _updated != null &&
        _last != null &&
        DateTime.now().difference(_updated!).inMinutes < 5) {
      return _last!;
    }
    final result = await Supabase.instance.client.functions.invoke(
      'smartslope-weather',
      body: {'device_id': 'smartslope-01'},
    );
    final data = result.data;
    if (result.status != 200 || data is! Map) {
      throw StateError('Weather service unavailable (HTTP ${result.status})');
    }
    final normalized = Map<String, dynamic>.from(data);
    _last = normalized;
    _updated = DateTime.now();
    return normalized;
  }
}

DateTime sampleTimestamp(Map<String, dynamic> row) =>
    DateTime.tryParse('${row['sampled_at'] ?? row['created_at']}') ??
    DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

bool smartslopeOffline(Map<String, dynamic> row, {int seconds = 45}) {
  final timestamp = sampleTimestamp(row);
  final difference = DateTime.now().toUtc().difference(timestamp.toUtc());
  return difference.isNegative || difference > Duration(seconds: seconds);
}

String smartslopeCondition(Map<String, dynamic> row) {
  if (smartslopeOffline(row)) return 'OFFLINE';
  if (row['tilt_deg'] == null || row['sensor_status'] != 'OK') return 'FAULT';
  final risk = '${row['risk_level'] ?? 'UNKNOWN'}'.toUpperCase();
  return risk == 'DANGER' ? 'HIGH_RISK' : risk;
}
