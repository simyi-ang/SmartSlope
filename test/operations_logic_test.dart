import 'package:flutter_test/flutter_test.dart';
import 'package:smartslope/smartslope_operations.dart';

void main() {
  test('missing records cannot be reported as Normal', () {
    expect(smartslopeCondition(<String, dynamic>{}), 'OFFLINE');
  });
  test('missing MPU6050 tilt makes a fresh sample faulty', () {
    final fresh = DateTime.now().toUtc().toIso8601String();
    expect(smartslopeCondition({
      'created_at': fresh, 'sensor_status': 'OK',
      'tilt_deg': null, 'risk_level': 'NORMAL',
    }), 'FAULT');
  });
  test('a fresh reported risk is preserved', () {
    final fresh = DateTime.now().toUtc().toIso8601String();
    expect(smartslopeCondition({
      'created_at': fresh, 'sensor_status': 'OK',
      'tilt_deg': 5.3, 'risk_level': 'HIGH_RISK',
    }), 'HIGH_RISK');
  });
}
