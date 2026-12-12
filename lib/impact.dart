// SmartSlope impact engine – cost-benefit (RM), carbon (kg CO2e), drainage health. Dart port of web/engineering/impact.js.
// Constants are stated planning assumptions (sources in kCostSource), not official valuations.
import 'dart:math' as math;

import 'emergency_response.dart';

const kCostSource = 'MIROS: RM3.12 million per road death (2023, MIROS DG, MRSP 2022–2030 slides); RM120,000 serious / '
    'RM12,000 slight injury (MIROS estimate reported 2017). Other values are planning assumptions – replace with JKR/MBPP figures.';

class CostAssumptions {
  const CostAssumptions();
  final station = 450.0, install = 300.0, annual = 240.0, traditional = 50000.0;
  final death = 3120000.0, serious = 120000.0, slight = 12000.0;
  final mixDeath = .10, mixSerious = .30, mixSlight = .60;
  final vehicleDamage = 20000.0, detourKm = 8.0, detourMin = 15.0, valueOfTimeRMh = 15.0, occupancy = 1.5, vehicleOpRMkm = .6;
  final excavatorRMh = 250.0, lorryRMh = 120.0, personRMh = 50.0, eventsPerYear = .2, years = 10;
}

const _c = CostAssumptions();

class EventCost {
  const EventCost(this.casualty, this.vehicles, this.closure, this.operations, this.closureH, this.total);
  final int casualty, vehicles, closure, operations, closureH;
  final int total; // rounded ONCE from the unrounded parts (same as impact.js)
}

EventCost costOfEvent(Exposure e, RescueManifest m, double trafficPerHour) {
  final casualty = e.injuries * (_c.mixDeath * _c.death + _c.mixSerious * _c.serious + _c.mixSlight * _c.slight);
  final vehicles = math.max(0.0, e.vehicles) * _c.vehicleDamage;
  final h = m.none ? 0 : m.hours;
  final detour = trafficPerHour * h * (_c.detourMin / 60 * _c.valueOfTimeRMh * _c.occupancy + _c.detourKm * _c.vehicleOpRMkm);
  final ops = h * (m.excavators * _c.excavatorRMh + m.trucks * _c.lorryRMh + m.personnel * _c.personRMh);
  return EventCost(casualty.round(), vehicles.round(), detour.round(), ops.round(), h, (casualty + vehicles + detour + ops).round());
}

class CostBenefit {
  const CostBenefit(this.without, this.withSystem, this.capex, this.lifeCost, this.benefit10y);
  final EventCost without, withSystem;
  final double capex, lifeCost;
  final int benefit10y;
  int get avoidedPerEvent => without.total - withSystem.total;
  double? get bcr => lifeCost == 0 ? null : (benefit10y / lifeCost * 10).round() / 10;
  int get vsTraditional => (_c.traditional / capex).round();
}

CostBenefit costBenefit({required Exposure without, required Exposure withSystem, required RescueManifest mWithout,
  required RescueManifest mWith, required double trafficPerHour}) {
  final w = costOfEvent(without, mWithout, trafficPerHour), s = costOfEvent(withSystem, mWith, trafficPerHour);
  final capex = _c.station + _c.install, life = capex + _c.annual * _c.years;
  return CostBenefit(w, s, capex, life, ((w.total - s.total) * _c.eventsPerYear * _c.years).round());
}

class Carbon {
  const Carbon(this.excavators, this.lorries, this.detour, this.materials, this.total);
  final int excavators, lorries, detour, materials;
  final int total; // rounded ONCE from the unrounded parts (same as impact.js)
}

Carbon carbon(RescueManifest m, double trafficPerHour) {
  final h = m.none ? 0 : m.hours;
  final ex = m.excavators * h * 15 * 2.68, lo = m.trips * 20 * 30 / 100 * 2.68,
      de = trafficPerHour * h * _c.detourKm * .17, ma = m.sandbags * .7 + m.tarpaulinM2 * .45;
  return Carbon(ex.round(), lo.round(), de.round(), ma.round(), (ex + lo + de + ma).round());
}

/// Early warning → 20 sandbags + 60 m² tarpaulin + one 40 km pickup round trip.
int preventiveCarbonKg() => (20 * .7 + 60 * .45 + 40 * .25).round();

class DrainageHealth {
  const DrainageHealth(this.state, this.note, {this.tauH, this.hoursWet = 0, this.score, this.ticketTitle, this.ticketDetail, this.priority});
  final String state, note; // no-data | waiting | good | fair | poor
  final double? tauH;
  final double hoursWet;
  final int? score;
  final String? ticketTitle, ticketDetail, priority;
}

class SoilRain {
  const SoilRain(this.t, this.soil, this.rain);
  final int t;
  final double soil, rain;
}

DrainageHealth drainage(List<SoilRain> rows, {double rainOn = 30, double rainOff = 10, double wet = 85, int minPoints = 8}) {
  if (rows.length < minPoints) return const DrainageHealth('no-data', 'Needs soil and rain history');
  var stop = -1;
  for (var i = rows.length - 1; i > 0; i--) {
    if (rows[i - 1].rain >= rainOn && rows[i].rain < rainOff) { stop = i; break; }
  }
  if (stop < 0) return const DrainageHealth('waiting', 'No finished rain event in the history yet');
  final after = rows.sublist(stop).where((p) => p.rain < rainOff).toList();
  final hours = (after.last.t - after.first.t) / 3.6e6;
  if (after.length < minPoints || hours < 1) {
    return DrainageHealth('waiting', 'Rain stopped ${hours.toStringAsFixed(1)} h ago – needs ≥ 1 h of readings after the rain');
  }
  final dry = math.min(60.0, rows.map((p) => p.soil).reduce(math.min)); // never above 60 % (a slope that never dries is not 'dry')
  final xs = <double>[], ys = <double>[];
  for (final p in after) {
    final d = p.soil - dry;
    if (d > .5) { xs.add((p.t - after.first.t) / 3.6e6); ys.add(math.log(d)); }
  }
  double tauH;
  if (xs.length >= 4) {
    final n = xs.length, mx = xs.reduce((a, b) => a + b) / n, my = ys.reduce((a, b) => a + b) / n;
    double sxy = 0, sxx = 0;
    for (var i = 0; i < n; i++) { sxy += (xs[i] - mx) * (ys[i] - my); sxx += (xs[i] - mx) * (xs[i] - mx); }
    final k = sxx == 0 ? 0.0 : -sxy / sxx;
    tauH = k > 1e-4 ? 1 / k : double.infinity;
  } else {
    tauH = .5;
  }
  final wetRows = after.where((p) => p.soil >= wet).toList();
  final hoursWet = wetRows.isEmpty ? 0.0 : (wetRows.last.t - after.first.t) / 3.6e6;
  final score = (100 - (math.min(tauH, 48) / 48) * 100).round().clamp(0, 100).toInt();
  final state = tauH <= 6 ? 'good' : tauH <= 24 ? 'fair' : 'poor';
  final tauTxt = tauH.isFinite ? '${tauH.toStringAsFixed(1)} h' : '> 48 h';
  final ticket = state == 'poor' || hoursWet >= 6;
  return DrainageHealth(state, 'Moisture time constant $tauTxt after rain (good ≤ 6 h, poor > 24 h)',
      tauH: tauH, hoursWet: hoursWet, score: score,
      ticketTitle: ticket ? 'Clogged subsoil drain / longkang – maintenance required' : null,
      ticketDetail: ticket
          ? 'Soil moisture is draining slowly after rain (time constant $tauTxt${hoursWet > 0 ? ', still ≥ ${wet.round()}% after ${hoursWet.toStringAsFixed(1)} h' : ''}). '
          'Inspect and flush weep holes, horizontal drains, berm and toe drains before the next heavy rain.'
          : null,
      priority: ticket ? (hoursWet >= 12 || tauH > 48 ? 'HIGH' : 'MEDIUM') : null);
}
