// Same reference numbers as web/engineering/response.js (checked with Node). Run: flutter test test/incident_decision_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:smartslope/incident_decision.dart';

void main() {
  IncidentAssessment a(IncidentConditions c) => assessIncident(c);
  test('trapped 3, raining → monitored entry', () {
    final r = a(const IncidentConditions(trapped: 3));
    expect(r.secondaryRisk, .52); expect(r.best!.id, 'monitored'); expect(r.best!.score, 199.5); expect(r.best!.saved, 2.35);
    expect(r.best!.closureH, 9.5); expect(r.approach.sideId, 'north'); expect(r.approach.stagingM, 58);
    expect(r.ranked.map((s) => s.id).toList(), ['monitored', 'wait', 'immediate']);
    expect(r.publicInjuriesNoAction, 2.2); expect(r.trappedSurviving6h, .67);
  });
  test('stable + dry → enter now', () {
    final r = a(const IncidentConditions(trapped: 3, raining: false, fos: 1.35));
    expect(r.best!.id, 'immediate'); expect(r.best!.score, 76.0); expect(r.secondaryRisk, .02);
  });
  test('SmartSlope OFF → wait', () {
    final r = a(const IncidentConditions(trapped: 3, smartSlope: false));
    expect(r.best!.id, 'wait'); expect(r.best!.score, 270.0); expect(r.best!.closureH, 12.0);
  });
  test('nobody trapped + rain → wait', () {
    final r = a(const IncidentConditions(trapped: 0));
    expect(r.best!.id, 'wait'); expect(r.best!.score, 26.0); expect(r.ranked.map((s) => s.id).toList(), ['wait', 'monitored', 'clearNow']);
  });
  test('tsunami → only wait', () {
    final r = a(const IncidentConditions(hazards: ['tsunami', 'earthquake'], trapped: 4));
    expect(r.ranked.map((s) => s.id).toList(), ['wait']); expect(r.best!.score, 430.0); expect(r.shortages.length, 1);
  });
  test('shortages → wait, slower', () {
    final r = a(const IncidentConditions(trapped: 3, sar: 4, excavators: 0, ambulances: 0));
    expect(r.shortages.length, 3); expect(r.best!.id, 'wait'); expect(r.best!.score, 389.0); expect(r.best!.closureH, 30.0); expect(r.best!.saved, .29);
  });
  test('flood + slide', () {
    final r = a(const IncidentConditions(hazards: ['slide', 'flood'], trapped: 2));
    expect(r.best!.id, 'monitored'); expect(r.best!.score, 177.5); expect(r.trappedSurviving6h, .45);
    expect(r.extras['Rescue boats'], 1);
  });
  test('no ambulances / no excavators = fewer saved', () {
    final base = a(const IncidentConditions(trapped: 3)).best!;
    expect(a(const IncidentConditions(trapped: 3, ambulances: 0)).best!.saved < base.saved, isTrue);
    final noExc = a(const IncidentConditions(trapped: 3, excavators: 0)).best!;
    expect(noExc.saved < base.saved, isTrue); expect(noExc.closureH > base.closureH, isTrue);
  });
  test('blocked road end → other end', () {
    expect(a(const IncidentConditions(trapped: 3, passable: 'south')).approach.sideId, 'south');
  });
  test('weather: fog hurts lookout-only, storm adds lightning step', () {
    double m(IncidentConditions c) => a(c).strategies.firstWhere((s) => s.id == 'monitored').responderRisk;
    expect(m(const IncidentConditions(trapped: 3, smartSlope: false, weather: 'fog')) > m(const IncidentConditions(trapped: 3, smartSlope: false)), isTrue);
    expect(m(const IncidentConditions(trapped: 3, weather: 'fog')), m(const IncidentConditions(trapped: 3)));
    expect(a(const IncidentConditions(trapped: 3, weather: 'storm')).plan.any((p) => p[1].contains('lightning')), isTrue);
  });
  test('every hazard gives a recommendation', () {
    for (final h in hazardNeeds.keys) { expect(a(IncidentConditions(hazards: [h], trapped: 2)).best, isNotNull, reason: h); }
  });
  test('detect: earthquake + landslide + heavy rain from live data', () {
    final d = detectIncident(tilt: 6.2, vib: 115, rain: 92, soil: 90, hour: 21, visionAgeSec: 20,
        vision: {'relevant': true, 'situation': 'slide', 'also': ['road_collapse'], 'confidence': 'high', 'weather': 'heavy_rain'});
    expect(d.hazards.toSet(), {'debris_flow', 'earthquake', 'road_collapse'});
    expect(d.weather, 'heavy_rain'); expect(d.raining, isTrue); expect(d.night, isTrue);
  });
  test('detect: quiet = nothing; low-confidence = possible; old photo ignored', () {
    expect(detectIncident(tilt: 1, vib: 3, rain: 0, soil: 40).detected, isFalse);
    final d = detectIncident(tilt: 1, vision: {'relevant': true, 'situation': 'flood', 'confidence': 'low'}, visionAgeSec: 10);
    expect(d.detected, isFalse); expect(d.possible, ['flood']);
    expect(detectIncident(vision: {'relevant': true, 'situation': 'flood', 'confidence': 'high'}, visionAgeSec: 600).detected, isFalse);
  });
  test('detect: people and vehicles in the photo become people at risk', () {
    final d = detectIncident(visionAgeSec: 15, vision: {'relevant': true, 'situation': 'flood', 'confidence': 'high', 'people_count': 4, 'vehicle_count': 2, 'road_occupancy': 'both'});
    expect(d.atRisk, 7);
  });
}
