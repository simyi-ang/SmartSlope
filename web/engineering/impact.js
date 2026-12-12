/* SmartSlope impact engine – cost-benefit (RM), carbon (kg CO2e) and drainage health. Mirrors lib/impact.dart.
 * All constants are stated, editable PLANNING ASSUMPTIONS (sources in COSTS.src), not official valuations.
 */
(function (root) {
  'use strict';
  const COSTS = {
    station: 450, install: 300, annual: 240,             // SmartSlope AIoT station (RM): ESP32-C6, MPU6050, soil, rain, SW-420, ESP32-CAM, servo, LEDs, solar
    traditional: 50000,                                   // in-place inclinometer / extensometer instrumentation (RM, order of magnitude)
    death: 3120000, serious: 120000, slight: 12000,       // MIROS (RM per casualty)
    injuryMix: { death: .10, serious: .30, slight: .60 }, // share of "expected injuries" (assumption for debris impact on vehicles)
    vehicleDamage: 20000,                                 // RM per vehicle caught in debris
    detourKm: 8, detourMin: 15, valueOfTimeRMh: 15, occupancy: 1.5, vehicleOpRMkm: .6,   // closure / detour cost
    excavatorRMh: 250, lorryRMh: 120, personRMh: 50,      // rescue & clearance operating cost
    eventsPerYear: .2, years: 10,                         // site with a failure every ~5 years; appraisal horizon
    src: 'MIROS: RM3.12 million per road death (2023, MIROS DG, MRSP 2022–2030 slides); RM120,000 serious / RM12,000 slight injury (MIROS estimate reported 2017). Other values are planning assumptions – replace with JKR/MBPP figures.',
  };
  const CARBON = {
    dieselKgL: 2.68, excavatorLh: 15, lorryL100km: 30, lorryTripKm: 20, carKgkm: .17, pickupKgkm: .25,
    sandbagKg: 0.7, tarpKgm2: 0.45,   // embodied: PP sandbag ~0.7 kg CO2e each; HDPE tarpaulin ~0.45 kg CO2e/m²
  };
  const r0 = x => Math.round(x), r1 = x => Math.round(x * 10) / 10;

  // money for ONE event; plan = SmartSlopeRescue.plan(...) result, trafficPerHour from the same inputs
  function costOfEvent(exp, manifest, trafficPerHour, C = COSTS) {
    const inj = exp.injuries, mix = C.injuryMix;
    const casualty = inj * (mix.death * C.death + mix.serious * C.serious + mix.slight * C.slight);
    const vehicles = Math.max(0, exp.vehicles) * C.vehicleDamage;
    const h = manifest.none ? 0 : (manifest.hours || 0);
    const detour = trafficPerHour * h * (C.detourMin / 60 * C.valueOfTimeRMh * C.occupancy + C.detourKm * C.vehicleOpRMkm);
    const f = manifest.fleet || {}, p = manifest.personnel || {};
    const ops = h * ((f.excavators || 0) * C.excavatorRMh + (f.trucks || 0) * C.lorryRMh + (p.total || 0) * C.personRMh);
    return { casualty: r0(casualty), vehicles: r0(vehicles), closure: r0(detour), operations: r0(ops), total: r0(casualty + vehicles + detour + ops), closureH: h };
  }

  function costBenefit(plan, trafficPerHour, C = COSTS) {
    const ls = plan.lifeSafety;
    const without = costOfEvent(ls.without, plan.rescueWithout, trafficPerHour, C), withS = costOfEvent(ls.with, plan.rescueWith, trafficPerHour, C);
    const avoided = without.total - withS.total, capex = C.station + C.install, life = capex + C.annual * C.years;
    const benefit = avoided * C.eventsPerYear * C.years;
    return { without, with: withS, avoidedPerEvent: avoided, capex, lifeCost: life, benefit10y: r0(benefit), bcr: life ? r1(benefit / life) : null,
      paybackEvents: avoided > 0 ? Math.max(0.01, capex / avoided) : null, vsTraditional: r0(C.traditional / capex), assumptions: C };
  }

  // kg CO2e: reactive clean-up (fleet + detour traffic) vs a preventive response (sandbags + tarpaulin + one pickup trip)
  function carbon(manifest, trafficPerHour, K = CARBON, C = COSTS) {
    const h = manifest.none ? 0 : (manifest.hours || 0), f = manifest.fleet || {}, m = manifest.materials || {};
    const excav = (f.excavators || 0) * h * K.excavatorLh * K.dieselKgL;
    const lorries = (f.trips || 0) * K.lorryTripKm * K.lorryL100km / 100 * K.dieselKgL;
    const detour = trafficPerHour * h * C.detourKm * K.carKgkm;
    const materials = (m.sandbags || 0) * K.sandbagKg + (m.tarpaulinM2 || 0) * K.tarpKgm2;
    return { excavators: r0(excav), lorries: r0(lorries), detour: r0(detour), materials: r0(materials), total: r0(excav + lorries + detour + materials) };
  }
  function preventiveCarbon(K = CARBON) {   // early warning → 20 sandbags + 60 m² tarpaulin + 40 km pickup round trip
    const v = 20 * K.sandbagKg + 60 * K.tarpKgm2 + 40 * K.pickupKgkm; return { total: r0(v), note: '20 sandbags + 60 m² tarpaulin + one 40 km pickup trip' };
  }
  function carbonCompare(plan, trafficPerHour) {
    const w = carbon(plan.rescueWithout, trafficPerHour), s = carbon(plan.rescueWith, trafficPerHour), p = preventiveCarbon();
    return { without: w, with: s, preventive: p, savedKg: Math.max(0, w.total - s.total), savedVsPreventiveKg: Math.max(0, w.total - p.total) };
  }

  // ---- drainage health: how fast soil moisture falls after rain stops (exponential decay time constant) ----
  // rows oldest→newest {t, soil, rain}. Returns {state, tauH, hoursWet, score 0-100, ticket?}
  function drainage(rows, o) {
    o = Object.assign({ rainOn: 30, rainOff: 10, wet: 85, dryRef: null, minPoints: 8 }, o);
    const pts = rows.filter(r => Number.isFinite(r.t) && Number.isFinite(r.soil) && Number.isFinite(r.rain));
    if (pts.length < o.minPoints) return { state: 'no-data', note: 'Needs soil and rain history' };
    let stop = -1;
    for (let i = pts.length - 1; i > 0; i--) if (pts[i - 1].rain >= o.rainOn && pts[i].rain < o.rainOff) { stop = i; break; }
    if (stop < 0) return { state: 'waiting', note: 'No finished rain event in the history yet' };
    const after = pts.slice(stop).filter(p => p.rain < o.rainOff);
    const hours = (after[after.length - 1].t - after[0].t) / 3.6e6;
    if (after.length < o.minPoints || hours < 1) return { state: 'waiting', note: `Rain stopped ${hours.toFixed(1)} h ago – needs ≥ 1 h of readings after the rain` };
    const dry = o.dryRef ?? Math.min(60, ...pts.map(p => p.soil));   // dry level, never above 60 % (a slope that never dries is not 'dry')
    const xs = [], ys = [];
    for (const p of after) { const d = p.soil - dry; if (d > 0.5) { xs.push((p.t - after[0].t) / 3.6e6); ys.push(Math.log(d)); } }
    let tauH = null;
    if (xs.length >= 4) {
      const n = xs.length, mx = xs.reduce((a, b) => a + b) / n, my = ys.reduce((a, b) => a + b) / n;
      let sxy = 0, sxx = 0; for (let i = 0; i < n; i++) { sxy += (xs[i] - mx) * (ys[i] - my); sxx += (xs[i] - mx) ** 2; }
      const k = sxx ? -sxy / sxx : 0; tauH = k > 1e-4 ? 1 / k : Infinity;
    } else tauH = 0.5;   // already back to the dry level
    const wetSince = after.filter(p => p.soil >= o.wet), hoursWet = wetSince.length ? (wetSince[wetSince.length - 1].t - after[0].t) / 3.6e6 : 0;
    const score = Math.max(0, Math.min(100, Math.round(100 - (Math.min(tauH, 48) / 48) * 100)));
    const state = tauH <= 6 ? 'good' : tauH <= 24 ? 'fair' : 'poor';
    const ticket = state === 'poor' || hoursWet >= 6 ? { title: 'Clogged subsoil drain / longkang – maintenance required',
      detail: `Soil moisture is draining slowly after rain (time constant ${Number.isFinite(tauH) ? tauH.toFixed(1) + ' h' : '> 48 h'}${hoursWet ? `, still ≥ ${o.wet}% after ${hoursWet.toFixed(1)} h` : ''}). Inspect and flush weep holes, horizontal drains, berm and toe drains before the next heavy rain.`, priority: hoursWet >= 12 || tauH > 48 ? 'HIGH' : 'MEDIUM' } : null;
    return { state, tauH, hoursAfter: hours, hoursWet, score, ticket, note: `Moisture time constant ${Number.isFinite(tauH) ? tauH.toFixed(1) + ' h' : '> 48 h'} after rain (good ≤ 6 h, poor > 24 h)` };
  }

  const api = { COSTS, CARBON, costOfEvent, costBenefit, carbon, preventiveCarbon, carbonCompare, drainage };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  root.SmartSlopeImpact = api;
})(typeof window !== 'undefined' ? window : globalThis);
