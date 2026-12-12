// SmartSlope incident decision support – Dart port of web/engineering/response.js (keep in step;
// test/incident_decision_test.dart checks the same numbers as test/response_engine.test.cjs).
// Expert-system rules with stated assumptions – a planning aid, not an official JBPM / JKR / NADMA procedure.
import 'dart:math' as math;

import 'emergency_response.dart';

double _c(double v, double a, double b) => math.min(b, math.max(a, v));
double _r2(double v) => (v * 100).round() / 100;
String _h(double v) { final x = (v * 10).round() / 10; return x == x.roundToDouble() ? '${x.round()}' : '$x'; }

class HazardNeed {
  const HazardNeed(this.label, this.teams, this.equipment, this.materials, this.steps);
  final String label;
  final Map<String, int> teams, equipment, materials;
  final List<String> steps;
}

const hazardNeeds = <String, HazardNeed>{
  'slide': HazardNeed('Landslide', {}, {}, {}, ['Excavate from the outer edge towards the slope – never undercut the toe']),
  'debris_flow': HazardNeed('Debris flow', {}, {'Pumps': 2}, {'Sandbags': 200}, ['Sandbag a channel to lead mud water into the drain before digging']),
  'flood': HazardNeed('Flood', {'Water rescue': 6}, {'Rescue boats': 1, 'Pumps': 2}, {'Life jackets': 20},
      ['Water rescue team with boat and life jackets; no wading in moving water above knee height']),
  'earthquake': HazardNeed('Earthquake', {'Structural USAR': 12, 'Building inspectors': 2}, {}, {},
      ['Aftershock watch: everyone out of the zone for 15 min after any felt aftershock', 'Structural check of retaining wall and nearby buildings']),
  'road_collapse': HazardNeed('Road collapse', {'Utility crews': 4}, {}, {'Steel road plates': 6},
      ['Utility crews isolate water / power / telecom lines in the collapsed section', 'Steel road plates only after JKR checks the edge']),
  'rockfall': HazardNeed('Rockfall', {'Rock-scaling team': 4}, {}, {'Rock net (m²)': 200}, ['Rock-scaling team removes loose blocks from above BEFORE anyone works below']),
  'fallen_tree': HazardNeed('Fallen tree', {'Chainsaw crew': 3}, {'Crane': 1}, {}, ['Check for power lines (TNB) before cutting; cut from the uphill side']),
  'tsunami': HazardNeed('Tsunami / surge', {'Evacuation officers': 30, 'Water rescue': 12}, {'Rescue boats': 3}, {'Life jackets': 100},
      ['Evacuate to high ground immediately; nobody returns until the official all-clear']),
  'wildfire': HazardNeed('Fire / smoke', {'Firebreak crew': 8}, {'Fire engines': 2, 'Water tankers': 1}, {'Smoke masks': 40},
      ['Fire engines first; cut a firebreak; masks for all crews in smoke']),
};

class IncidentConditions {
  const IncidentConditions({this.hazards = const ['slide'], this.raining = true, this.night = false, this.fos = .95, this.wetness = .8,
      this.trapped = 0, this.minutesSince = 0, this.runout = 25, this.width = 11, this.blocksRoad = true, this.traffic = 360,
      this.detour = true, this.passable = 'both', this.smartSlope = true, this.sar = 20, this.excavators = 2, this.ambulances = 2, this.weather = 'rain'});
  final List<String> hazards;
  final String weather; // clear | cloudy | drizzle | rain | heavy_rain | storm | windstorm | hail | fog | haze | drought
  final bool raining, night, blocksRoad, detour, smartSlope;
  final double fos, wetness, runout, width, traffic, minutesSince;
  final int trapped, sar, excavators, ambulances;
  final String passable; // both | north | south
}

class Strategy {
  Strategy(this.id, this.name, this.ok, this.why, this.accessMin, this.hit, this.p2, this.closureH);
  final String id, name, why;
  bool ok;
  String? blockedBy;
  final double accessMin, hit, p2;
  double closureH;
  double saved = 0, lost = 0, responderRisk = 0, responderHarm = 0, score = 0;
  String get reason => blockedBy ?? why;
}

class Shortage {
  const Shortage(this.item, this.need, this.have);
  final String item;
  final int need, have;
}

class Approach {
  const Approach(this.sideId, this.sideName, this.otherNotes, this.stagingM);
  final String sideId, sideName;
  final List<String> otherNotes;
  final int stagingM;
  static const lane = 'Outer (river-side) lane, away from the slope toe';
  static const lookout = 'On stable ground across the road with a clear view of the crest and scar';
  static const stopWork = 'Stop and leave the zone if tilt rises > 0.5° in 10 min, rain plate > 70%, vibration ≥ 80/60 s, or the lookout sees movement';
}

class IncidentAssessment {
  IncidentAssessment(this.c, this.secondaryRisk, this.manifest, this.extras, this.shortages, this.strategies, this.ranked, this.approach,
      this.plan, this.publicInjuriesNoAction, this.trappedSurviving6h, this.reasons, this.severity);
  final IncidentConditions c;
  final double secondaryRisk, publicInjuriesNoAction, trappedSurviving6h;
  final RescueManifest manifest;
  final Map<String, int> extras;
  final List<Shortage> shortages;
  final List<Strategy> strategies, ranked;
  final Approach approach;
  final List<List<String>> plan;
  final List<String> reasons;
  final String severity;
  Strategy? get best => ranked.isEmpty ? null : ranked.first;
}

double secondaryRisk(IncidentConditions c) {
  var p = _c((1.3 - c.fos) / .6, 0, 1) * .55;
  if (c.raining) p += .2;
  if (c.hazards.contains('earthquake')) p += .15;
  if (c.hazards.contains('rockfall')) p += .1;
  if (c.night) p += .05;
  return _c(p, .02, .95);
}

double survival(double minutes) => math.exp(-minutes / 240);

IncidentAssessment assessIncident(IncidentConditions input) {
  final hz = input.hazards.where(hazardNeeds.containsKey).toSet().toList();
  final c = IncidentConditions(hazards: hz.isEmpty ? const ['slide'] : hz, raining: input.raining, night: input.night, fos: input.fos,
      wetness: input.wetness, trapped: input.trapped, minutesSince: input.minutesSince, runout: input.runout, width: input.width,
      blocksRoad: input.blocksRoad, traffic: input.traffic, detour: input.detour, passable: input.passable, smartSlope: input.smartSlope,
      sar: input.sar, excavators: input.excavators, ambulances: input.ambulances, weather: input.weather);
  final p2 = secondaryRisk(c);
  final flood = c.hazards.any((h) => const ['flood', 'debris_flow', 'tsunami'].contains(h));
  final base = rescueManifest(level: 'HIGH_RISK', runout: c.runout, width: c.width, wetness: c.wetness, blocksRoad: c.blocksRoad,
      night: c.night, flood: flood, injuries: c.trapped * .9, vehiclesInZone: (c.trapped / 1.5).ceil());
  final extras = <String, int>{};
  final steps = <String>[];
  for (final h in c.hazards) {
    final n = hazardNeeds[h]!;
    for (final m in [n.teams, n.equipment, n.materials]) {
      m.forEach((k, v) => extras[k] = (extras[k] ?? 0) + v);
    }
    steps.addAll(n.steps);
  }
  final shortages = <Shortage>[
    if (c.sar < base.sar) Shortage('Bomba SAR', base.sar, c.sar),
    if (!c.hazards.every((h) => h == 'wildfire' || h == 'tsunami') && c.excavators < base.excavators) Shortage('Excavators', base.excavators, c.excavators),
    if (c.ambulances < base.ambulances) Shortage('Ambulances', base.ambulances, c.ambulances),
  ];

  // ---- strategies ----
  final trapped = c.trapped > 0;
  final lowVis = c.night || const ['fog', 'haze'].contains(c.weather);
  // A lookout sees less in heavy rain, fog, haze or darkness; the SmartSlope tilt alarm does not depend on seeing.
  final monitoredHit = (c.smartSlope ? .08 : .15 * (lowVis ? 1.4 : 1)) * (c.raining ? 1.5 : 1);
  final wxHit = const ['storm', 'windstorm', 'hail'].contains(c.weather) ? 1.2 : 1.0;
  final waitMin = (c.raining ? 180.0 : 60.0) + (c.hazards.contains('earthquake') ? 60 : 0);
  final short = shortages.isNotEmpty, sarShort = shortages.any((s) => s.item == 'Bomba SAR'), excShort = shortages.any((s) => s.item == 'Excavators');
  final clearH = base.hours * (excShort ? (c.excavators > 0 ? 2 : 3) : 1);
  final crew = trapped ? math.max(6, base.sar) : 4;
  final ambShort = shortages.any((s) => s.item == 'Ambulances');
  // Casualties waiting for transport lose the golden hour; none at all = wait for a neighbouring station.
  final ambFactor = ambShort ? (c.ambulances > 0 ? .9 : .7) : 1.0;
  final success = .9 * math.min(1.0, math.sqrt(c.sar / math.max(1, base.sar))) * ambFactor;
  // People buried under debris: without enough excavators the crew digs by hand (slower to reach them).
  final buried = trapped && c.hazards.any((h) => const ['slide', 'debris_flow', 'rockfall', 'road_collapse', 'earthquake'].contains(h));
  final double digMin = buried && excShort ? (c.excavators > 0 ? 20.0 : 60.0) : 0.0;
  final list = <Strategy>[
    Strategy('immediate', 'Enter now – immediate search & rescue', trapped, 'Only when people may be trapped', 15 + 10.0 + (sarShort ? 30 : 0) + digMin, .25 * wxHit, p2, clearH.toDouble()),
    Strategy('monitored', trapped ? 'Monitored entry – lookout + SmartSlope tilt alarm, short shifts' : 'Monitored clearance – lookout + SmartSlope tilt alarm',
        true, '', 15 + 18.0 + (sarShort ? 30 : 0) + digMin, monitoredHit * wxHit, p2, clearH + .5),
    Strategy('wait', c.hazards.contains('tsunami') ? 'Evacuate uphill, wait for the official all-clear (≥ ${_h(waitMin / 60)} h), then search' : 'Wait ${_h(waitMin / 60)} h for the ${c.hazards.any((h) => const ['slide', 'debris_flow', 'rockfall', 'road_collapse', 'earthquake'].contains(h)) ? 'slope' : 'weather and site'} to stabilise, then enter', true, '', 15 + waitMin + digMin, .25, p2 * .3, clearH + waitMin / 60),
    Strategy('clearNow', 'Clear the road now with machines (no monitoring)', !trapped, 'Not while people may be trapped – search first', 25, .25 * wxHit, p2, clearH.toDouble()),
    Strategy('daylight', 'Keep closed, divert traffic, clear in daylight', !trapped && c.night && c.detour,
        !trapped ? (c.night ? 'Needs a detour route' : 'Only useful at night') : 'Not while people may be trapped', 15 + 480.0, .25, p2 * .5, clearH + 8.0),
  ];
  if (c.hazards.contains('tsunami')) {
    for (final s in list) { if (s.id != 'wait') { s.ok = false; s.blockedBy = 'Tsunami: nobody enters until the official all-clear'; } }
  }
  if (c.hazards.contains('wildfire') && !trapped) {
    for (final s in list) { if (s.id == 'clearNow') { s.ok = false; s.blockedBy = 'Fire must be out before machines work'; } }
  }
  final trafficFactor = c.traffic / 360 * (c.detour ? .5 : 1);
  for (final s in list) {
    s.saved = trapped ? _r2(c.trapped * survival(c.minutesSince + s.accessMin) * success) : 0.0;
    s.lost = _r2(c.trapped - s.saved);
    s.responderRisk = _r2(_c(s.p2 * s.hit, 0, 1));
    s.responderHarm = _r2(crew * s.p2 * s.hit);
    s.closureH = (s.closureH * 10).round() / 10;
    s.score = _r2(100 * s.lost + 100 * s.responderHarm + 2 * s.closureH * trafficFactor + (short ? 10 : 0));
  }
  final ranked = list.where((s) => s.ok).toList()
    ..sort((a, b) { final d = a.score.compareTo(b.score); return d != 0 ? d : a.responderRisk.compareTo(b.responderRisk); });

  // ---- approach ----
  final sides = <List<Object>>[];
  for (final e in const [['north', 'North end (from Tanjung Bungah town)', false, 2.5], ['south', 'South end (Lembah Permai side)', true, 4.0]]) {
    final id = e[0] as String, downhill = e[2] as bool;
    var score = e[3] as double;
    final notes = <String>[];
    if (c.passable != 'both' && c.passable != id) { score += 100; notes.add('reported blocked'); }
    if (downhill && c.hazards.any((h) => h == 'flood' || h == 'debris_flow')) { score += 3; notes.add('water and mud flow towards this side'); }
    if (c.hazards.contains('tsunami') && downhill) { score += 5; notes.add('lower ground – tsunami exposure'); }
    sides.add([id, e[1] as String, score, notes]);
  }
  sides.sort((a, b) => (a[2] as double).compareTo(b[2] as double));
  final staging = math.max(50, (1.5 * c.runout + 20).ceil());
  final approach = Approach(sides[0][0] as String, sides[0][1] as String, sides[1][3] as List<String>, staging);

  // ---- plan, no-action, reasons ----
  final best = ranked.isEmpty ? null : ranked.first;
  final stop = StoppingDistance.of(50, c.wetness).metres;
  final plan = <List<String>>[];
  if (best != null) {
    plan.add(['T+0', 'Close BOTH ends: barrier + red light ≥ ${(stop + 50).ceil()} m from the debris; CAP alert (EN/BM/中文); V2X / navigation detour${c.detour ? '' : ' (no detour – hold traffic)'}']);
    plan.add(['T+5', 'Responders approach from the ${approach.sideName}; staging area ${approach.stagingM} m from the toe; outer (river-side) lane']);
    plan.add(['T+${best.accessMin.round()}', best.id == 'wait' ? 'Slope check after waiting: SmartSlope readings stable, lookout posted – then enter'
        : 'Lookout posted; ${c.smartSlope ? 'SmartSlope tilt alarm armed' : 'no live tilt alarm – lookout only'}; ${trapped ? 'search with USAR / K9, casualties to ambulances at staging' : 'start clearance'}']);
    if (const ['storm', 'windstorm', 'hail'].contains(c.weather)) plan.add(['On site', 'Severe weather: suspend work in the open during lightning, gale or hail; resume 30 min after the last thunder']);
    if (lowVis) plan.add(['On site', 'Low visibility (${c.night ? 'night' : c.weather}): floodlights, reflective vests, extra lookout${c.smartSlope ? '; rely on the SmartSlope tilt alarm' : ''}']);
    for (final s in steps) { plan.add(['On site', s]); }
    if (c.hazards.any((h) => const ['slide', 'debris_flow', 'rockfall', 'road_collapse', 'earthquake'].contains(h))) plan.add(['On site', 'Tarpaulin over the scar (${base.tarpaulinM2} m²), sandbags to divert water, then excavate (${base.excavators} × 20 t, ${base.trips} lorry trips)']);
    plan.add(['≈ T+${_h(best.closureH)} h', 'Reopen only after JKR inspection and stable SmartSlope readings (FoS ≥ 1.3 or 24 h without movement)']);
  }
  final publicNoAction = lifeSafety(trafficPerHour: c.traffic, wetness: c.wetness, width: c.width, smartSlope: false).without.injuries;
  final surviving = _r2(c.trapped * survival(c.minutesSince + 360));
  final reasons = <String>[];
  if (best != null) {
    if (trapped) reasons.add('${best.saved} of ${c.trapped} trapped people expected to survive with this plan (survival falls over time – golden hours)');
    reasons.add('Second-failure risk ${(p2 * 100).round()}% → responder risk ${(best.responderRisk * 100).round()}% with this plan');
    if (ranked.length > 1) reasons.add('Better than "${ranked[1].name}" (score ${best.score} vs ${ranked[1].score}; lower = less expected harm)');
    if (best.id == 'monitored' && c.smartSlope) reasons.add('SmartSlope keeps watching the slope during the rescue – crews get warning to leave');
    if (shortages.isNotEmpty) reasons.add('Resource shortage: ${shortages.map((s) => '${s.item} ${s.have}/${s.need}').join(', ')} – request mutual aid');
  }
  final severity = trapped || c.hazards.contains('tsunami') ? 'LIFE-THREATENING' : p2 > .5 ? 'UNSTABLE – keep out' : 'ROAD BLOCKED';
  return IncidentAssessment(c, _r2(p2), base, extras, shortages, list, ranked, approach, plan, publicNoAction, surviving, reasons, severity);
}

// ---------------------------------------------------------------------------
// Detect the ACTUAL incident from live data (same rules as response.js detect()).
// ---------------------------------------------------------------------------
class DetectedIncident {
  const DetectedIncident(this.hazards, this.possible, this.weather, this.raining, this.night, this.sources, [this.atRisk = 0]);
  /// people the camera AI saw on the road while a hazard is present (1.5 per vehicle)
  final int atRisk;
  final List<String> hazards, possible, sources;
  final String weather;
  final bool raining, night;
  bool get detected => hazards.isNotEmpty;
}

const _rainy = ['drizzle', 'rain', 'heavy_rain', 'storm', 'windstorm', 'hail'];

DetectedIncident detectIncident({double? tilt, double? vib, double? rain, double? soil, Map<String, dynamic>? vision, double? visionAgeSec, int hour = 12}) {
  final hz = <String>{}, src = <String>[], possible = <String>[];
  final v = vision;
  final fresh = v != null && v['error'] == null && (visionAgeSec ?? 0) <= 180;
  String lbl(String h) => hazardNeeds[h]!.label.toLowerCase();
  if (v != null && fresh && v['relevant'] != false) {
    final seen = <String>[if (v['situation'] is String) v['situation'] as String, ...((v['also'] as List?) ?? const []).whereType<String>()]
        .where(hazardNeeds.containsKey).toSet().toList();
    if (seen.isNotEmpty) {
      if (v['confidence'] == 'low') {
        possible.addAll(seen);
        src.add('Camera AI (low confidence): possible ${seen.map(lbl).join(' + ')} – confirm on site');
      } else {
        hz.addAll(seen);
        src.add('Camera AI ${(visionAgeSec ?? 0).round()} s ago: ${seen.map(lbl).join(' + ')}');
      }
    }
    if (v['surface_crack_or_shift'] == true) src.add('Camera AI: crack / ground shift visible');
    if (v['mud_runoff_detected'] == true) src.add('Camera AI: muddy runoff visible');
    final ss = v['ssim_vs_baseline'];
    if (ss is num) {
      src.add('Change vs dry reference: SSIM ${ss.toStringAsFixed(2)} (1 = unchanged)');
      if (ss < .5 && seen.isEmpty) { possible.add('slide'); src.add('Large structural change vs the dry reference – possible slope movement, confirm on site'); }
    }
  } else if (v != null && !fresh) {
    src.add('Camera photo too old or AI check failed – using sensors only');
  }
  final t = tilt ?? 0, vb = vib ?? 0, r = rain ?? 0, s = soil ?? 0;
  if (t >= 5) { hz.add('slide'); src.add('Tilt ${t.toStringAsFixed(1)}° ≥ 5° → slope movement'); }
  if (vb >= 80) { hz.add('earthquake'); src.add('Vibration ${vb.round()}/60 s ≥ 80 → ground shaking'); }
  if (r >= 70 && s >= 85 && !hz.contains('slide')) { hz.add('slide'); src.add('Rain ${r.round()}% + soil ${s.round()}% → saturated slope'); }
  if (hz.contains('slide') && (r >= 70 || (fresh && v['mud_runoff_detected'] == true))) {
    hz.remove('slide'); hz.add('debris_flow'); src.add('Slope movement + heavy water → debris flow');
  }
  final Object? vw = fresh ? (v['weather']) : null;
  final camW = vw is String && vw != 'uncertain' ? vw : null;
  final weather = camW ?? (r >= 85 ? 'heavy_rain' : r >= 55 ? 'rain' : r >= 20 ? 'drizzle' : 'clear');
  src.add('Weather: ${weather.replaceAll('_', ' ')} (${camW != null ? 'camera AI' : 'rain plate ${r.round()}%'})');
  var atRisk = 0;
  if (v != null && fresh && (hz.isNotEmpty || possible.isNotEmpty) && !const ['none', 'empty'].contains(v['road_occupancy'])) {
    final pc = (v['people_count'] is num) ? math.max(0, (v['people_count'] as num).toInt()) : 0;
    final vc = (v['vehicle_count'] is num) ? math.max(0, (v['vehicle_count'] as num).toInt()) : 0;
    atRisk = (pc + vc * 1.5).round();
    if (atRisk > 0) src.add('Camera AI counted $pc ${pc == 1 ? 'person' : 'people'} + $vc vehicle${vc == 1 ? '' : 's'} on the road → about $atRisk people at risk');
  }
  return DetectedIncident(hz.toList(), possible, weather, r >= 55 || (_rainy.contains(weather) && weather != 'drizzle'), hour < 7 || hour >= 19, src, atRisk);
}
