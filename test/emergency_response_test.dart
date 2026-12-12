// Same reference numbers as web/engineering/rescue.js (checked with Node). Run: flutter test test/emergency_response_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:smartslope/emergency_response.dart';

void main() {
  const all = SafetyLayers();
  test('wet-road stopping distance matches the JS engine', () {
    expect(StoppingDistance.of(50, .8).metres, closeTo(42.207, .01));
    expect(StoppingDistance.of(70, 1).metres, closeTo(77.343, .01));
  });

  test('all layers: 2.2 → 0.2 expected injuries, 92% fewer', () {
    final r = lifeSafety(trafficPerHour: 360, speedKmh: 50, pedestrians: 2, wetness: .8, width: 10, layers: all);
    expect(r.without.injuries, 2.2);
    expect(r.without.atRisk, 3);
    expect(r.withSystem.injuries, 0.2);
    expect(r.withSystem.atRisk, 1);
    expect(r.prevented, 2.0);
    expect(r.reductionPct, 92);
  });

  test('barrier only (no forecast): 4.8 → 2.9, 40% fewer', () {
    final r = lifeSafety(trafficPerHour: 900, speedKmh: 70, pedestrians: 4, wetness: 1, width: 20,
        layers: const SafetyLayers(forecast: false, barrier: true, siren: false, v2x: false));
    expect(r.without.injuries, 4.8);
    expect(r.withSystem.injuries, 2.9);
    expect(r.withSystem.atRisk, 4);
    expect(r.reductionPct, 40);
  });

  test('SmartSlope OFF prevents nothing; the "with" scenario is unchanged', () {
    final r = lifeSafety(trafficPerHour: 360, speedKmh: 50, pedestrians: 2, wetness: .8, width: 10, smartSlope: false, layers: all);
    expect(r.prevented, 0.0);
    expect(r.active.injuries, 2.2);
    expect(r.withSystem.injuries, 0.2);
  });

  test('a forecast without any way to warn people saves nobody', () {
    final none = lifeSafety(layers: const SafetyLayers(forecast: false, barrier: false, siren: false, v2x: false));
    final forecastOnly = lifeSafety(layers: const SafetyLayers(forecast: true, barrier: false, siren: false, v2x: false));
    expect(forecastOnly.active.injuries, none.active.injuries);
  });

  test('rescue manifest with trapped people', () {
    final m = rescueManifest(runout: 20, width: 10, wetness: .8, injuries: 2.2, vehiclesInZone: 1);
    expect(m.volumeM3, 132.0);
    expect(m.hours, 7);
    expect(m.sar, 16);
    expect(m.usarK9, true);
    expect(m.personnel, 34);
    expect(m.excavators, 1);
    expect(m.trucks, 5);
    expect(m.trips, 24);
    expect(m.ambulances, 2);
    expect(m.pumps, 3);
    expect(m.tarpaulinM2, 234);
    expect(m.sandbags, 160);
    expect(m.jerseyBarriers, 8);
    expect(m.rockTons, 46);
  });

  test('large failure at night = Tier 3', () {
    final m = rescueManifest(runout: 60, width: 25, depth: 2, wetness: .3, night: true);
    expect(m.volumeM3, 1650.0);
    expect(m.excavators, 3);
    expect(m.trips, 295);
    expect(m.hours, 17);
    expect(m.floodlights, 3);
    expect(m.tier, startsWith('Tier 3'));
  });

  test('warning = preventive only; normal = no dispatch', () {
    final w = rescueManifest(level: 'WARNING');
    expect(w.excavators, 0);
    expect(w.personnel, 8);
    expect(w.tier, startsWith('Tier 1'));
    expect(rescueManifest(level: 'NORMAL').none, true);
  });

  test('runout matches runout.js', () {
    final r = Runout.of(saturation: .8, tilt: 6, fos: .95);
    expect(r.alphaDeg, closeTo(19.2, 1e-6));
    expect(r.length, closeTo(51.689, .01));
    expect(r.width, closeTo(23.26, .01));
    expect(r.blocksRoad, true);
  });

  test('attribution sums to 100% and the camera dominates when it sees a hazard', () {
    final a = riskAttribution(tilt: 2, soil: 50, rain: 30, vib: 10, cameraHazard: true);
    expect(a.values.fold<double>(0, (x, y) => x + y), closeTo(100, 1e-9));
    expect(a.keys.first, 'Camera (ESP32-CAM + AI)');
  });
}
