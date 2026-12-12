/* SmartSlope Prevention & Rescue engine (pure functions – used by the 3D twin, mirrored in lib/emergency_response.dart).
 *
 *  1. LIFE SAFETY – who is in the debris zone at the moment of failure, WITHOUT vs WITH SmartSlope.
 *     • Vehicles in the zone      = flow × time to cross the zone        (Little's law)
 *     • Late arrivals             = flow × time to cover the stopping distance (cannot stop once debris is visible)
 *     • Wet-road stopping distance  d = v·t_r + v² / (2·μ·g),  μ = 0.70 dry → 0.40 soaked
 *     • SmartSlope layers: 10-min forecast (lead time), barrier + red light (compliance 97%, placed beyond the
 *       stopping distance), voice siren (pedestrian evacuation), V2X / navigation detour (fewer arrivals).
 *  2. RESCUE & RECOVERY – debris volume, personnel, machinery and materials for the remaining situation.
 *
 * All coefficients are stated assumptions for planning and teaching – not an official JBPM / JKR / NADMA standard.
 */
(function (root) {
  'use strict';
  const G = 9.81;
  const A = {   // assumptions (shown in the UI)
    occupancy: 1.5, pInjVehicle: 0.6, pInjPedestrian: 0.9, reactionS: 1.5,
    muDry: 0.70, muWet: 0.40, zoneMarginM: 10,
    leadForecastMin: 10, leadDetectMin: 1,
    complianceBarrier: 0.97, complianceV2X: 0.6, complianceSiren: 0.3,
    v2xDiversion: 0.4, sirenEvacuation: 0.9, noSirenEvacuation: 0.2,
    swell: 1.25, shapeFactor: 0.55, excavatorM3h: 45, truckM3: 7, truckCycleH: 0.67, mobilisationH: 1, searchH: 2,
    roadWidthM: 7, scarLengthM: 18, barrierUnitM: 2
  };
  const clamp = (v, a, b) => Math.min(b, Math.max(a, v));
  const r1 = v => Math.round(v * 10) / 10;

  function stopping(speedKmh, wetness) {
    const v = speedKmh / 3.6, mu = A.muDry - (A.muDry - A.muWet) * clamp(wetness, 0, 1);
    return { mu, metres: v * A.reactionS + v * v / (2 * mu * G) };
  }

  // Expected people at risk / injured at the moment of failure.
  function lifeSafety(o) {
    const p = Object.assign({ trafficPerHour: 360, speedKmh: 50, pedestrians: 2, wetness: .5, width: 10, smartSlope: true,
      layers: { forecast: true, barrier: true, siren: true, v2x: true } }, o);
    const L = p.layers, v = p.speedKmh / 3.6, rate = p.trafficPerHour / 3600;
    const zone = p.width + A.zoneMarginM, tCross = zone / v, stop = stopping(p.speedKmh, p.wetness);
    const inZone0 = rate * tCross, late0 = rate * stop.metres / v;
    const without = { vehicles: inZone0 + late0, pedestrians: p.pedestrians };
    without.injuries = without.vehicles * A.occupancy * A.pInjVehicle + without.pedestrians * A.pInjPedestrian;

    const leadMin = L.forecast ? A.leadForecastMin : A.leadDetectMin, leadS = leadMin * 60;
    const compliance = L.barrier ? A.complianceBarrier : L.v2x ? A.complianceV2X : L.siren ? A.complianceSiren : 0;
    const arrivals = rate * (L.v2x ? 1 - A.v2xDiversion : 1);
    const stillInside = inZone0 * clamp(1 - leadS / (tCross + 5), 0, 1);   // drivers already inside get out if warned early enough
    const runners = arrivals * tCross * (1 - compliance);                                                         // ignore the warning
    const late = L.barrier ? 0 : arrivals * stop.metres / v * (1 - compliance);                                   // barrier sits beyond stopping distance
    const evac = L.siren ? (leadMin >= 2 ? A.sirenEvacuation : .5) : A.noSirenEvacuation;
    const warned = !(L.barrier || L.siren || L.v2x)   // 'with SmartSlope' is always computed; smartSlope picks which one is active
      ? { vehicles: without.vehicles, pedestrians: without.pedestrians }
      : { vehicles: (compliance > 0 ? stillInside : inZone0) + runners + late, pedestrians: p.pedestrians * (1 - evac) };
    warned.injuries = warned.vehicles * A.occupancy * A.pInjVehicle + warned.pedestrians * A.pInjPedestrian;

    const actions = [];
    if (p.smartSlope) {
      if (L.forecast) actions.push(`10-min forecast → ${leadMin} min warning before failure`);
      if (L.barrier) actions.push(`Barrier + red light ≥ ${Math.ceil(stop.metres)} m upstream (wet stopping distance) – ${Math.round(A.complianceBarrier * 100)}% stop`);
      if (L.siren) actions.push(`Voice siren – ${Math.round(evac * 100)}% of pedestrians leave the zone`);
      if (L.v2x) actions.push(`V2X / navigation detour – ${Math.round(A.v2xDiversion * 100)}% of traffic diverted upstream`);
      if (!(L.barrier || L.siren || L.v2x)) actions.push('No way to tell road users – a forecast alone saves nobody');
    } else actions.push('Unmonitored slope – no warning, traffic keeps flowing');
    const active = p.smartSlope ? warned : without;
    return { stop, zoneM: zone, leadMin: p.smartSlope ? leadMin : 0, without: round(without), with: round(warned), active: round(active),
      prevented: r1(Math.max(0, without.injuries - active.injuries)),
      reductionPct: without.injuries > 0 ? Math.round(100 * (1 - active.injuries / without.injuries)) : 0, actions };
  }
  const round = s => ({ vehicles: r1(s.vehicles), pedestrians: r1(s.pedestrians), injuries: r1(s.injuries), atRisk: Math.ceil(s.vehicles * A.occupancy + s.pedestrians - 1e-9) });

  // Rescue & recovery manifest for a level and the remaining casualties.
  function rescue(o) {
    const p = Object.assign({ level: 'HIGH_RISK', runout: 20, width: 10, depth: 1.2, wetness: .5, blocksRoad: true, night: false, flood: false, injuries: 0, vehiclesInZone: 0 }, o);
    if (p.level !== 'HIGH_RISK' && p.level !== 'WARNING') return { tier: 'Routine monitoring – no dispatch', none: true };
    const warning = p.level === 'WARNING', trapped = p.injuries >= .5, casualties = Math.ceil(p.injuries - 1e-9);
    const volume = warning ? 0 : clamp(p.runout * p.width * p.depth * A.shapeFactor, 5, 5000), bulked = volume * A.swell;
    const excavators = warning ? 0 : clamp(Math.ceil(bulked / (A.excavatorM3h * 8)), 1, p.width >= 12 ? 3 : 2);   // a 2-lane road fits 2 machines
    const hours = warning ? 0 : Math.ceil(A.mobilisationH + (trapped ? A.searchH : 0) + bulked / (excavators * A.excavatorM3h));
    const trucks = warning ? 0 : Math.ceil(excavators * A.excavatorM3h * A.truckCycleH / A.truckM3);
    const trips = warning ? 0 : Math.ceil(bulked / A.truckM3);
    const ambulances = trapped ? Math.ceil(casualties / 2) : warning ? 0 : 1;
    const m = {
      personnel: {
        sar: trapped ? 12 + 4 * Math.ceil(p.vehiclesInZone || casualties / A.occupancy) : warning ? 0 : 6,
        usarK9: trapped, paramedics: ambulances * 2,
        apm: warning ? 0 : 4,
        jkr: warning ? 2 : 4,
        marshals: (p.blocksRoad || warning ? 4 : 2) + (p.blocksRoad ? 2 : 0)
      },
      fleet: { excavators, trucks, trips, ambulances, floodlights: (p.night || hours > 6) && !warning ? Math.ceil((p.width + 20) / 15) : 0,
        pumps: p.wetness >= .65 || p.flood ? Math.max(1, Math.ceil(p.wetness * 3)) : 0 },
      materials: {
        tarpaulinM2: Math.round(p.width * A.scarLengthM * 1.3),
        sandbags: Math.round((p.width + 10) * 6 + (p.wetness >= .65 ? p.width * 4 : 0)),
        jerseyBarriers: p.blocksRoad ? 2 * Math.ceil(A.roadWidthM / A.barrierUnitM) : Math.ceil(A.roadWidthM / A.barrierUnitM),
        rockTons: warning ? 0 : Math.round(clamp(volume * .35, 2, 800))
      }
    };
    m.personnel.total = m.personnel.sar + m.personnel.paramedics + m.personnel.apm + m.personnel.jkr + m.personnel.marshals;
    return Object.assign(m, { volumeM3: r1(volume), bulkedM3: r1(bulked), hours,
      tier: warning ? 'Tier 1 – preventive: JKR inspection, slope cover, traffic control'
        : casualties >= 5 || volume > 1000 ? 'Tier 3 – major incident: state-level support, full SAR'
        : trapped ? 'Tier 2 – search & rescue + road clearance (Bomba USAR, KKM, JKR)'
        : 'Tier 2 – road clearance (JKR) with Bomba standby' });
  }

  // One call for the UI: both scenarios, so the cost of having no warning is visible.
  function plan(o) {
    const ls = lifeSafety(o);
    const base = Object.assign({ level: 'HIGH_RISK' }, o);
    const withS = rescue(Object.assign({}, base, { injuries: ls.with.injuries, vehiclesInZone: Math.ceil(ls.with.vehicles - .05) }));
    const without = rescue(Object.assign({}, base, { injuries: ls.without.injuries, vehiclesInZone: Math.ceil(ls.without.vehicles - .05) }));
    return { lifeSafety: ls, rescueWith: withS, rescueWithout: without, active: o.smartSlope === false ? without : withS, assumptions: A };
  }

  const api = { stopping, lifeSafety, rescue, plan, ASSUMPTIONS: A };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  root.SmartSlopeRescue = api;
})(typeof window !== 'undefined' ? window : globalThis);
