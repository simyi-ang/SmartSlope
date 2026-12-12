import 'package:flutter_test/flutter_test.dart';
import 'package:smartslope/report_triage.dart';

// Same cases as test/reports_logic.test.cjs (web/engineering/reports_logic.js).
void main() {
  final now = DateTime.utc(2026, 12, 8, 5);
  String ago(int m) => now.subtract(Duration(minutes: m)).toIso8601String();
  Map<String, dynamic> off(double m) => {'lat': kStationLat + m / 111320, 'lon': kStationLon};
  Map<String, dynamic> r(Map<String, dynamic> o) => {'id': '${o.hashCode}', 'status': 'new', 'category': 'mud_on_road', 'created_at': ago(5),
    'vision': {'relevant': true, 'consistent': true, 'severity': 'medium'}, ...o};
  final two = [r({...off(10), 'device_hash': 'a'}), r({...off(20), 'device_hash': 'b'})];

  test('zones', () {
    expect(reportZone(off(20)), 'inner');
    expect(reportZone(off(100)), 'outer');
    expect(reportZone(off(900)), 'elsewhere');
    expect(reportZone({}), 'unknown');
  });
  test('escalation needs 2 devices + inner zone + matching sensor', () {
    expect(escalateReports(two, rain: 80, now: now).warning, isTrue);
    expect(escalateReports(two, vib: 90, now: now).warning, isFalse);
    expect(escalateReports(two, rain: 0, soil: 40, now: now).warning, isFalse);
    expect(escalateReports([for (final x in two) {...x, 'device_hash': 'a'}], rain: 80, now: now).warning, isFalse);
    expect(escalateReports([for (final x in two) {...x, ...off(120)}], rain: 80, now: now).warning, isFalse);
    expect(escalateReports([for (final x in two) {...x, 'created_at': ago(45)}], rain: 80, now: now).warning, isFalse);
    expect(escalateReports([two[0], {...two[1], 'muted': true}], rain: 80, now: now).warning, isFalse);
  });
  test('one verified report + matching sensor', () {
    expect(escalateReports([r({'status': 'confirmed', 'category': 'crack', ...off(15)})], tilt: 2.5, now: now).warning, isTrue);
    expect(escalateReports([r({'status': 'confirmed', 'category': 'crack', ...off(15)})], rain: 90, now: now).warning, isFalse);
  });
  test('poor GPS fix needs a reporter-placed pin', () {
    final a = r({...off(10), 'device_hash': 'a', 'gps_accuracy_m': 180}), b = r({...off(20), 'device_hash': 'b', 'gps_accuracy_m': 12});
    expect(escalateReports([a, b], rain: 80, now: now).warning, isFalse);
    expect(escalateReports([{...a, 'location_source': 'pin'}, b], rain: 80, now: now).warning, isTrue);
    expect(preciseLocation({'gps_accuracy_m': 50}), isTrue);
    expect(preciseLocation({'gps_accuracy_m': 51}), isFalse);
  });
  test('a forwarded (duplicate) photo is not a second witness', () {
    expect(escalateReports([two[0], {...two[1], 'duplicate_of': two[0]['id']}], rain: 80, now: now).warning, isFalse);
  });
}
