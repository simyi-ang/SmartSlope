// Public-report escalation – Dart port of web/engineering/reports_logic.js (same rule, same thresholds).
// ≥ 2 AI-consistent reports from ≥ 2 different, non-muted devices in the INNER zone (≤ 35 m), < 30 min old,
// whose category MATCHES an unusual sensor → WARNING advisory. One operator-verified report + matching sensor also counts.
import 'dart:math' as math;

const kStationLat = 5.4625, kStationLon = 100.2805, kInnerM = 35.0, kOuterM = 250.0;

double haversineM(double lat1, double lon1, double lat2, double lon2) {
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(lat2 - lat1), dLon = rad(lon2 - lon1);
  final h = math.pow(math.sin(dLat / 2), 2) + math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.pow(math.sin(dLon / 2), 2);
  return 2 * 6371000 * math.asin(math.min(1.0, math.sqrt(h)));
}

/// 'inner' | 'outer' | 'elsewhere' | 'unknown' (no GPS)
String reportZone(Map<String, dynamic> r) {
  final lat = r['lat'], lon = r['lon'];
  if (lat is! num || lon is! num) return 'unknown';
  final d = haversineM(kStationLat, kStationLon, lat.toDouble(), lon.toDouble());
  return d <= kInnerM ? 'inner' : d <= kOuterM ? 'outer' : 'elsewhere';
}

bool _consistent(Map<String, dynamic> r) {
  final v = r['vision'];
  return v is Map && v['relevant'] != false && v['consistent'] == true;
}

const _water = (cats: ['mud_on_road', 'flood'], tags: ['blocked_drain', 'mud_on_asphalt', 'flooding']);
const _ground = (cats: ['crack', 'bulging_wall', 'tilted_tree', 'rockfall'], tags: ['wall_crack', 'slope_crack', 'fallen_tree', 'rockfall']);

String? _kind(Map<String, dynamic> r) {
  if (_water.cats.contains(r['category']) || _water.tags.contains(r['hazard_tag'])) return 'water';
  if (_ground.cats.contains(r['category']) || _ground.tags.contains(r['hazard_tag'])) return 'ground';
  return null;
}

class Escalation {
  const Escalation(this.warning, this.reasons, this.verified, this.unverified);
  final bool warning;
  final List<String> reasons;
  final int verified, unverified;
}

Escalation escalateReports(List<Map<String, dynamic>> reports, {double? rain, double? soil, double? tilt, double? vib, DateTime? now}) {
  final t = now ?? DateTime.now();
  const open = {'new', 'reviewing', 'confirmed', 'patrol'};
  final live = reports.where((r) {
    final c = DateTime.tryParse('${r['created_at']}');
    return open.contains(r['status']) && c != null && t.difference(c).inMinutes <= 30 && r['muted'] != true;
  }).toList();
  final verified = live.where((r) => r['status'] == 'confirmed' || r['status'] == 'patrol').toList();
  final inner = live.where((r) => reportZone(r) == 'inner' && _consistent(r) && preciseLocation(r) && r['duplicate_of'] == null && r['status'] != 'duplicate').toList();   // a forwarded photo is not a second witness
  final waterAnomaly = (rain ?? 0) >= 55 || (soil ?? 0) >= 80, groundAnomaly = (tilt ?? 0).abs() >= 2 || (vib ?? 0) >= 40;
  final reasons = <String>[];
  for (final k in ['water', 'ground']) {
    final why = k == 'water' ? (waterAnomaly ? 'rain plate / soil moisture elevated' : null) : (groundAnomaly ? 'MPU6050 micro-tilt / SW-420 vibration' : null);
    if (why == null) continue;
    final v = verified.where((r) => _kind(r) == k && reportZone(r) != 'elsewhere').length;
    final c = inner.where((r) => _kind(r) == k).toList();
    final devices = c.map((r) => r['device_hash'] ?? r['id']).toSet().length;
    if (v > 0) {
      reasons.add('$v operator-verified ${k == 'water' ? 'water/mud' : 'ground'} report(s) + $why');
    } else if (c.length >= 2 && devices >= 2) {
      reasons.add('${c.length} AI-consistent public reports from $devices devices in the danger zone + $why');
    }
  }
  final nearbyUnverified = live.where((r) => (r['status'] == 'new' || r['status'] == 'reviewing') && reportZone(r) != 'elsewhere').length;
  return Escalation(reasons.isNotEmpty, reasons, verified.length, nearbyUnverified);
}

/// An unverified report counts for the danger zone only with a GPS fix ≤ 50 m,
/// or when the reporter placed the pin by hand (same rule as reports_logic.js).
const double kGpsMaxM = 50;
bool preciseLocation(Map<String, dynamic> r) {
  if (r['location_source'] == 'pin') return true;
  final a = r['gps_accuracy_m'];
  return a == null || (a is num && a <= kGpsMaxM);
}
