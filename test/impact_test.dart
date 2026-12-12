import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:smartslope/emergency_response.dart';
import 'package:smartslope/impact.dart';

void main() {
  final ls = lifeSafety(trafficPerHour: 360, speedKmh: 50, pedestrians: 2, wetness: .8, width: 11, smartSlope: true, layers: const SafetyLayers());
  RescueManifest m(Exposure e) => rescueManifest(level: 'HIGH_RISK', runout: 25, width: 11, wetness: .8, blocksRoad: true,
      injuries: e.injuries, vehiclesInZone: (e.vehicles - .05).ceil());
  test('cost-benefit = JS reference', () {
    final cb = costBenefit(without: ls.without, withSystem: ls.withSystem, mWithout: m(ls.without), mWith: m(ls.withSystem), trafficPerHour: 360);
    expect(cb.without.total, 848167);
    expect(cb.withSystem.total, 110961);
    expect(cb.avoidedPerEvent, 737206);
    expect(cb.benefit10y, 1474412);
    expect(cb.vsTraditional, 67);
  });
  test('carbon = JS reference', () {
    expect(carbon(m(ls.without), 360).total, 5533);
    expect(carbon(m(ls.withSystem), 360).total, 4474);
    expect(preventiveCarbonKg(), 51);
  });
  final rows = [for (var i = 0; i < 60; i++) SoilRain(i * 600000, i < 10 ? 95 : 40 + 55 * math.exp(-(i - 10) * 600000 / 3.6e6 / 3), i < 10 ? 80 : 0)];
  test('drainage good / poor', () {
    final d = drainage(rows);
    expect(d.state, 'good');
    expect((d.tauH! - 2).abs() < .2, isTrue);
    expect(d.ticketTitle, isNull);
    final p = drainage([for (final r in rows) SoilRain(r.t, r.rain > 0 ? 95 : 90, r.rain)]);
    expect(p.state, 'poor');
    expect(p.priority, 'HIGH');
  });
}
