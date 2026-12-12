import 'package:flutter_test/flutter_test.dart';
import 'package:smartslope/telemetry_quality.dart';

void main() {
  final frame = <String, dynamic>{
    'sampled_at': '2026-12-05T10:00:00Z', 'sensor_status': 'OK',
    'soil_pct': 0, 'rain_pct': 0, 'vib_last_60s': 0, 'tilt_deg': 0,
  };
  test('measured zeros qualify and invalid observations block a model frame', () {
    expect(usableModelFrame(frame), isTrue);
    for (final invalid in [
      {'rain_pct': 103}, {'tilt_deg': null}, {'vib_last_60s': -1},
      {'soil_pct': double.nan}, {'sampled_at': 'invalid'}, {'sensor_status': 'FAULT'},
    ]) {
      expect(usableModelFrame({...frame, ...invalid}), isFalse);
    }
  });
  test('review window includes its boundary and uses acquisition time', () {
    final boundary = {...frame, 'sampled_at': '2026-12-05T09:50:00Z'};
    final buffered = {...frame, 'sampled_at': '2026-12-04T08:00:00Z',
      'created_at': frame['sampled_at']};
    expect(reviewWindow([frame, boundary, buffered], const Duration(minutes: 10)),
      equals([frame, boundary]));
  });
}
