// Validity checks use the units accepted by the SmartSlope ingestion gateway.
const sensorFields = {
  'soil_pct': 'Soil moisture',
  'rain_pct': 'Rain plate',
  'vib_last_60s': 'Vibration',
  'tilt_deg': 'Tilt',
  'temperature': 'Temperature',
  'humidity': 'Humidity',
};
const modelInputs = ['soil_pct', 'rain_pct', 'vib_last_60s', 'tilt_deg'];

double? validMeasurement(String field, dynamic raw) {
  final value = double.tryParse('$raw');
  if (value == null || !value.isFinite) return null;
  if (['soil_pct', 'rain_pct', 'humidity'].contains(field) &&
      (value < 0 || value > 100)) {
    return null;
  }
  if (field == 'tilt_deg' && value.abs() > 90) return null;
  if (field == 'vib_last_60s' && value < 0) return null;
  if (field.startsWith('accel_') && value.abs() > 16) return null;
  return value;
}

DateTime? measurementTime(Map<String, dynamic> row) =>
    DateTime.tryParse('${row['sampled_at'] ?? row['created_at']}');

bool usableModelFrame(Map<String, dynamic> row) =>
    measurementTime(row) != null && row['sensor_status'] == 'OK' &&
    modelInputs.every((k) => validMeasurement(k, row[k]) != null);

List<Map<String, dynamic>> reviewWindow(
    List<Map<String, dynamic>> rows, Duration? span) {
  if (span == null || rows.isEmpty) return rows;
  final latest = measurementTime(rows.first);
  if (latest == null) return [];
  final start = latest.subtract(span);
  return rows.where((row) {
    final time = measurementTime(row);
    return time != null && !time.isBefore(start) && !time.isAfter(latest);
  }).toList();
}
