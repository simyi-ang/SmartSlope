/* SmartSlope incident decision support (pure functions; mirrored in lib/incident_decision.dart).
 *
 * Given the situation (hazards, weather, night, Factor of Safety, people trapped, time since the event,
 * resources available, which road ends are passable) it:
 *   1. assesses the danger of a SECOND failure during the operation,
 *   2. builds a situation-aware resource need (each hazard adds its own teams / equipment / materials),
 *   3. evaluates every applicable response strategy – lives saved, responder risk, road closure, shortages,
 *   4. ranks them (lowest expected harm first) and recommends one, with reasons,
 *   5. chooses the safest approach side, staging distance and lookout, and writes a step-by-step plan,
 *   6. shows what happens if nobody acts.
 * Expert-system rules with stated assumptions – a planning aid, not an official JBPM / JKR / NADMA procedure.
 */
(function (root) {
  'use strict';
  const R = root.SmartSlopeRescue || (typeof require !== 'undefined' ? require('./rescue.js') : null);
  const clamp = (v, a, b) => Math.min(b, Math.max(a, v));
  const r2 = v => Math.round(v * 100) / 100;

  // Extra needs per hazard – they ADD UP for combined events.
  const HAZARD_NEEDS = {
    slide:         { label: 'Landslide', teams: {}, equipment: {}, materials: {}, steps: ['Excavate from the outer edge towards the slope – never undercut the toe'] },
    debris_flow:   { label: 'Debris flow', teams: {}, equipment: { pumps: 2 }, materials: { sandbags: 200 }, steps: ['Sandbag a channel to lead mud water into the drain before digging'] },
    flood:         { label: 'Flood', teams: { waterRescue: 6 }, equipment: { boats: 1, pumps: 2 }, materials: { lifeJackets: 20 }, steps: ['Water rescue team with boat and life jackets; no wading in moving water above knee height'] },
    earthquake:    { label: 'Earthquake', teams: { usarStructural: 12, inspectors: 2 }, equipment: {}, materials: {}, steps: ['Aftershock watch: everyone out of the zone for 15 min after any felt aftershock', 'Structural check of retaining wall and nearby buildings'] },
    road_collapse: { label: 'Road collapse', teams: { utility: 4 }, equipment: {}, materials: { steelPlates: 6 }, steps: ['Utility crews isolate water / power / telecom lines in the collapsed section', 'Steel road plates only after JKR checks the edge'] },
    rockfall:      { label: 'Rockfall', teams: { scaling: 4 }, equipment: {}, materials: { rockNetM2: 200 }, steps: ['Rock-scaling team removes loose blocks from above BEFORE anyone works below'] },
    fallen_tree:   { label: 'Fallen tree', teams: { chainsaw: 3 }, equipment: { crane: 1 }, materials: {}, steps: ['Check for power lines (TNB) before cutting; cut from the uphill side'] },
    tsunami:       { label: 'Tsunami / surge', teams: { evacuation: 30, waterRescue: 12 }, equipment: { boats: 3 }, materials: { lifeJackets: 100 }, steps: ['Evacuate to high ground immediately; nobody returns until the official all-clear'] },
    wildfire:      { label: 'Fire / smoke', teams: { firebreak: 8 }, equipment: { fireEngines: 2, tankers: 1 }, materials: { masks: 40 }, steps: ['Fire engines first; cut a firebreak; masks for all crews in smoke'] }
  };
  const SIDES = {
    north: { name: 'North end (from Tanjung Bungah town)', downhill: false, km: 2.5 },
    south: { name: 'South end (Lembah Permai side)', downhill: true, km: 4.0 }
  };
  const ASSUME = { survivalHours: 4, travelMin: 15, hitImmediate: .25, hitMonitored: .08, hitLookoutOnly: .15, hitAfterWait: .25, waitRainMin: 180, waitDryMin: 60, waitQuakeMin: 60, daylightMin: 480 };

  function secondaryRisk(c) {   // probability of a further failure during the operation
    let p = clamp((1.3 - c.fos) / .6, 0, 1) * .55;
    if (c.raining) p += .2;
    if (c.hazards.includes('earthquake')) p += .15;
    if (c.hazards.includes('rockfall')) p += .1;
    if (c.night) p += .05;
    return clamp(p, .02, .95);
  }
  const survival = minutes => Math.exp(-minutes / (ASSUME.survivalHours * 60));   // illustrative decay of a trapped person's survival

  function normalise(o) {
    const c = Object.assign({ hazards: ['slide'], weather: 'rain', raining: true, night: false, fos: .95, wetness: .8, trapped: 0, minutesSince: 0,
      runout: 25, width: 11, blocksRoad: true, traffic: 360, detour: true, passable: 'both', smartSlope: true,
      available: { sar: 20, excavators: 2, ambulances: 2 } }, o || {});
    c.hazards = [...new Set((c.hazards || []).filter(h => HAZARD_NEEDS[h]))];
    if (!c.hazards.length) c.hazards = ['slide'];
    c.available = Object.assign({ sar: 20, excavators: 2, ambulances: 2 }, c.available || {});
    return c;
  }

  function needs(c) {
    const flood = c.hazards.some(h => ['flood', 'debris_flow', 'tsunami'].includes(h));
    const base = R.rescue({ level: 'HIGH_RISK', runout: c.runout, width: c.width, wetness: c.wetness, blocksRoad: c.blocksRoad, night: c.night, flood,
      injuries: c.trapped * .9, vehiclesInZone: Math.ceil(c.trapped / 1.5) });
    const extra = { teams: {}, equipment: {}, materials: {} }, steps = [];
    for (const h of c.hazards) { const n = HAZARD_NEEDS[h];
      for (const k of ['teams', 'equipment', 'materials']) for (const [x, v] of Object.entries(n[k])) extra[k][x] = (extra[k][x] || 0) + v;
      steps.push(...n.steps); }
    const people = base.personnel.total + Object.values(extra.teams).reduce((a, b) => a + b, 0);
    const shortages = [];
    if (c.available.sar < base.personnel.sar) shortages.push({ item: 'Bomba SAR', need: base.personnel.sar, have: c.available.sar });
    if (!c.hazards.every(h => h === 'wildfire' || h === 'tsunami') && c.available.excavators < base.fleet.excavators) shortages.push({ item: 'Excavators', need: base.fleet.excavators, have: c.available.excavators });
    if (c.available.ambulances < base.fleet.ambulances) shortages.push({ item: 'Ambulances', need: base.fleet.ambulances, have: c.available.ambulances });
    return { base, extra, people, steps, shortages };
  }

  // Candidate strategies. hit = chance a responder in the zone is hurt IF a second failure happens.
  function strategies(c, P2, N) {
    const trapped = c.trapped > 0, lowVis = c.night || ['fog', 'haze'].includes(c.weather);
    // A lookout sees less in heavy rain, fog, haze or darkness; the SmartSlope tilt alarm does not depend on seeing.
    const monitoredHit = (c.smartSlope ? ASSUME.hitMonitored : ASSUME.hitLookoutOnly * (lowVis ? 1.4 : 1)) * (c.raining ? 1.5 : 1);
    const wxHit = ['storm', 'windstorm', 'hail'].includes(c.weather) ? 1.2 : 1;   // lightning, falling branches, hail on crews working in the open
    const waitMin = (c.raining ? ASSUME.waitRainMin : ASSUME.waitDryMin) + (c.hazards.includes('earthquake') ? ASSUME.waitQuakeMin : 0);
    const short = N.shortages.length > 0, sarShort = N.shortages.some(s => s.item === 'Bomba SAR'), excShort = N.shortages.some(s => s.item === 'Excavators');
    const clearH = N.base.hours * (excShort ? (c.available.excavators > 0 ? 2 : 3) : 1);
    // Same work = same person-hours in the danger zone, whoever is available; a short-handed team is slower and less successful.
    const crew = trapped ? Math.max(6, N.base.personnel.sar) : 4;
    const ambShort = N.shortages.some(s => s.item === 'Ambulances');
    // Casualties waiting for transport lose the golden hour; none at all = wait for a neighbouring station.
    const ambFactor = ambShort ? (c.available.ambulances > 0 ? .9 : .7) : 1;
    const success = .9 * Math.min(1, Math.sqrt(c.available.sar / Math.max(1, N.base.personnel.sar))) * ambFactor;
    // People buried under debris: without enough excavators the crew digs by hand (slower to reach them).
    const buried = trapped && c.hazards.some(h => ['slide', 'debris_flow', 'rockfall', 'road_collapse', 'earthquake'].includes(h));
    const digMin = buried && excShort ? (c.available.excavators > 0 ? 20 : 60) : 0;
    const list = [
      { id: 'immediate', name: 'Enter now – immediate search & rescue', ok: trapped, why: 'Only when people may be trapped',
        accessMin: ASSUME.travelMin + 10 + (sarShort ? 30 : 0) + digMin, hit: ASSUME.hitImmediate * wxHit, p2: P2, closureH: clearH },
      { id: 'monitored', name: trapped ? 'Monitored entry – lookout + SmartSlope tilt alarm, short shifts' : 'Monitored clearance – lookout + SmartSlope tilt alarm',
        ok: true, accessMin: ASSUME.travelMin + 18 + (sarShort ? 30 : 0) + digMin, hit: monitoredHit * wxHit, p2: P2, closureH: clearH + .5 },
      { id: 'wait', name: c.hazards.includes('tsunami') ? `Evacuate uphill, wait for the official all-clear (≥ ${Math.round(waitMin / 60 * 10) / 10} h), then search` : `Wait ${Math.round(waitMin / 60 * 10) / 10} h for the ${c.hazards.some(h => ['slide', 'debris_flow', 'rockfall', 'road_collapse', 'earthquake'].includes(h)) ? 'slope' : 'weather and site'} to stabilise, then enter`, ok: true,
        accessMin: ASSUME.travelMin + waitMin + digMin, hit: ASSUME.hitAfterWait, p2: P2 * .3, closureH: clearH + waitMin / 60 },
      { id: 'clearNow', name: 'Clear the road now with machines (no monitoring)', ok: !trapped, why: 'Not while people may be trapped – search first',
        accessMin: ASSUME.travelMin + 10, hit: ASSUME.hitImmediate * wxHit, p2: P2, closureH: clearH },
      { id: 'daylight', name: 'Keep closed, divert traffic, clear in daylight', ok: !trapped && c.night && c.detour, why: !trapped ? (c.night ? 'Needs a detour route' : 'Only useful at night') : 'Not while people may be trapped',
        accessMin: ASSUME.travelMin + ASSUME.daylightMin, hit: ASSUME.hitImmediate, p2: P2 * .5, closureH: clearH + ASSUME.daylightMin / 60 }
    ];
    if (c.hazards.includes('tsunami')) for (const s of list) if (s.id !== 'wait') { s.ok = false; s.why = 'Tsunami: nobody enters until the official all-clear'; }
    if (c.hazards.includes('wildfire') && !trapped) for (const s of list) if (s.id === 'clearNow') { s.ok = false; s.why = 'Fire must be out before machines work'; }
    const trafficFactor = c.traffic / 360 * (c.detour ? .5 : 1);
    for (const s of list) {
      s.saved = trapped ? r2(c.trapped * survival(c.minutesSince + s.accessMin) * success) : 0;
      s.lost = r2(c.trapped - s.saved);
      s.responderRisk = r2(clamp(s.p2 * s.hit, 0, 1));                 // chance at least one responder is hurt (per crew)
      s.responderHarm = r2(crew * s.p2 * s.hit);                        // expected responders hurt
      s.closureH = Math.round(s.closureH * 10) / 10;
      s.score = r2(100 * s.lost + 100 * s.responderHarm + 2 * s.closureH * trafficFactor + (short ? 10 : 0));
    }
    return list;
  }

  function approach(c, runout) {
    const scored = Object.entries(SIDES).map(([id, s]) => {
      let score = s.km, notes = [];
      if (c.passable !== 'both' && c.passable !== id) { score += 100; notes.push('reported blocked'); }
      if (s.downhill && c.hazards.some(h => ['flood', 'debris_flow'].includes(h))) { score += 3; notes.push('water and mud flow towards this side'); }
      if (c.hazards.includes('tsunami') && s.downhill) { score += 5; notes.push('lower ground – tsunami exposure'); }
      return { id, name: s.name, score, notes };
    }).sort((a, b) => a.score - b.score);
    const staging = Math.max(50, Math.ceil(1.5 * runout + 20));
    return { side: scored[0], other: scored[1], stagingM: staging,
      lane: 'Outer (river-side) lane, away from the slope toe',
      lookout: 'On stable ground across the road with a clear view of the crest and scar',
      escape: `Back along the approach route to the staging area ${staging} m away`,
      stopWork: 'Stop and leave the zone if tilt rises > 0.5° in 10 min, rain plate > 70%, vibration ≥ 80/60 s, or the lookout sees movement' };
  }

  function plan(c, best, A, N, stop) {
    const t = [];
    t.push(['T+0', `Close BOTH ends: barrier + red light ≥ ${Math.ceil(stop + 50)} m from the debris; CAP alert (EN/BM/中文); V2X / navigation detour${c.detour ? '' : ' (no detour – hold traffic)'}`]);
    t.push(['T+5', `Responders approach from the ${A.side.name}; staging area ${A.stagingM} m from the toe; ${A.lane.toLowerCase()}`]);
    t.push([`T+${best.accessMin}`, best.id === 'wait' ? 'Slope check after waiting: SmartSlope readings stable, lookout posted – then enter' : `Lookout posted; ${c.smartSlope ? 'SmartSlope tilt alarm armed' : 'no live tilt alarm – lookout only'}; ${c.trapped > 0 ? 'search with USAR / K9, casualties to ambulances at staging' : 'start clearance'}`]);
    if (['storm', 'windstorm', 'hail'].includes(c.weather)) t.push(['On site', 'Severe weather: suspend work in the open during lightning, gale or hail; resume 30 min after the last thunder']);
    if (c.night || ['fog', 'haze'].includes(c.weather)) t.push(['On site', `Low visibility (${c.night ? 'night' : c.weather}): floodlights, reflective vests, extra lookout${c.smartSlope ? '; rely on the SmartSlope tilt alarm' : ''}`]);
    for (const s of N.steps) t.push(['On site', s]);
    if (c.hazards.some(h => ['slide', 'debris_flow', 'rockfall', 'road_collapse', 'earthquake'].includes(h))) t.push(['On site', `Tarpaulin over the scar (${N.base.materials.tarpaulinM2} m²), sandbags to divert water, then excavate (${N.base.fleet.excavators} × 20 t, ${N.base.fleet.trips} lorry trips)`]);
    t.push([`≈ T+${Math.round(best.closureH * 10) / 10} h`, 'Reopen only after JKR inspection and stable SmartSlope readings (FoS ≥ 1.3 or 24 h without movement)']);
    return t;
  }

  function assess(input) {
    const c = normalise(input), P2 = secondaryRisk(c), N = needs(c);
    const stop = R.stopping(50, c.wetness).metres;
    const list = strategies(c, P2, N), allowed = list.filter(s => s.ok).sort((a, b) => a.score - b.score || a.responderRisk - b.responderRisk);
    const best = allowed[0], A = approach(c, c.runout);
    const noAction = { label: 'If nobody acts', publicInjuries: R.lifeSafety({ trafficPerHour: c.traffic, wetness: c.wetness, width: c.width, smartSlope: false }).without.injuries,
      trappedSurviving6h: r2(c.trapped * survival(c.minutesSince + 360)) };
    const reasons = [];
    if (best) {
      if (c.trapped > 0) reasons.push(`${best.saved} of ${c.trapped} trapped people expected to survive with this plan (survival falls over time – golden hours)`);
      reasons.push(`Second-failure risk ${Math.round(P2 * 100)}% → responder risk ${Math.round(best.responderRisk * 100)}% with this plan`);
      const runnerUp = allowed[1];
      if (runnerUp) reasons.push(`Better than "${runnerUp.name}" (score ${best.score} vs ${runnerUp.score}; lower = less expected harm)`);
      if (best.id === 'monitored' && c.smartSlope) reasons.push('SmartSlope keeps watching the slope during the rescue – crews get warning to leave');
      if (N.shortages.length) reasons.push('Resource shortage: ' + N.shortages.map(s => `${s.item} ${s.have}/${s.need}`).join(', ') + ' – request mutual aid');
    }
    return { conditions: c, secondaryRisk: r2(P2), needs: N, strategies: list, ranked: allowed, best, approach: A, plan: best ? plan(c, best, A, N, stop) : [], noAction, reasons,
      severity: c.trapped > 0 || c.hazards.includes('tsunami') ? 'LIFE-THREATENING' : P2 > .5 ? 'UNSTABLE – keep out' : 'ROAD BLOCKED', assumptions: ASSUME };
  }

  // ---- Detect the ACTUAL incident from live data (no manual choice) ----
  // sensors: tilt °, vibration /60 s, rain plate %, soil %; vision: latest camera AI JSON; visionAgeSec; hour (local 0–23)
  const RAINY = ['drizzle', 'rain', 'heavy_rain', 'storm', 'windstorm', 'hail'];
  function detect(o) {
    o = o || {}; const hz = new Set(), src = [], possible = [];
    const v = o.vision, fresh = v && !v.error && (o.visionAgeSec ?? 0) <= 180;
    if (fresh && v.relevant !== false) {
      const seen = [v.situation, ...(v.also || [])].filter(h => HAZARD_NEEDS[h]);
      if (seen.length) {
        if (v.confidence === 'low') { possible.push(...seen); src.push(`Camera AI (low confidence): possible ${seen.map(h => HAZARD_NEEDS[h].label.toLowerCase()).join(' + ')} – confirm on site`); }
        else { seen.forEach(h => hz.add(h)); src.push(`Camera AI ${Math.round(o.visionAgeSec || 0)} s ago: ${seen.map(h => HAZARD_NEEDS[h].label.toLowerCase()).join(' + ')}`); }
      }
      if (v.surface_crack_or_shift) src.push('Camera AI: crack / ground shift visible');
      if (v.mud_runoff_detected) src.push('Camera AI: muddy runoff visible');
      if (typeof v.ssim_vs_baseline === 'number') {
        src.push(`Change vs dry reference: SSIM ${v.ssim_vs_baseline.toFixed(2)} (1 = unchanged)`);
        if (v.ssim_vs_baseline < .5 && !seen.length) { possible.push('slide'); src.push('Large structural change vs the dry reference – possible slope movement, confirm on site'); }
      }
    } else if (v && !fresh) src.push('Camera photo too old or AI check failed – using sensors only');
    const tilt = o.tilt ?? 0, vib = o.vib ?? 0, rain = o.rain ?? 0, soil = o.soil ?? 0;
    if (tilt >= 5) { hz.add('slide'); src.push(`Tilt ${tilt.toFixed(1)}° ≥ 5° → slope movement`); }
    if (vib >= 80) { hz.add('earthquake'); src.push(`Vibration ${Math.round(vib)}/60 s ≥ 80 → ground shaking`); }
    if (rain >= 70 && soil >= 85 && !hz.has('slide')) { hz.add('slide'); src.push(`Rain ${Math.round(rain)}% + soil ${Math.round(soil)}% → saturated slope`); }
    if (hz.has('slide') && (rain >= 70 || (fresh && v.mud_runoff_detected))) { hz.delete('slide'); hz.add('debris_flow'); src.push('Slope movement + heavy water → debris flow'); }
    let weather = fresh && v.weather && v.weather !== 'uncertain' ? v.weather : rain >= 85 ? 'heavy_rain' : rain >= 55 ? 'rain' : rain >= 20 ? 'drizzle' : 'clear';
    src.push(`Weather: ${weather.replace('_', ' ')} (${fresh && v.weather && v.weather !== 'uncertain' ? 'camera AI' : `rain plate ${Math.round(rain)}%`})`);
    // People / vehicles the camera AI counted on the road while a hazard is present = people at risk (1.5 per vehicle)
    let atRisk = 0;
    if (fresh && (hz.size || possible.length) && !['none', 'empty'].includes(v.road_occupancy)) {
      const p = Math.max(0, v.people_count ?? -1), c = Math.max(0, v.vehicle_count ?? -1);
      atRisk = Math.round(p + c * 1.5);
      if (atRisk > 0) src.push(`Camera AI counted ${p} ${p === 1 ? 'person' : 'people'} + ${c} vehicle${c === 1 ? '' : 's'} on the road → about ${atRisk} people at risk`);
    }
    const hour = o.hour ?? 12, night = hour < 7 || hour >= 19;
    return { atRisk, hazards: [...hz], possible, weather, raining: rain >= 55 || RAINY.includes(weather) && weather !== 'drizzle', night, sources: src, detected: hz.size > 0 };
  }

  const api = { detect, assess, secondaryRisk, survival, HAZARD_NEEDS, SIDES, ASSUME };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  root.SmartSlopeResponse = api;
})(typeof window !== 'undefined' ? window : globalThis);
