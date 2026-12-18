/* SmartSlope Disaster & Weather Simulation Lab
 * ------------------------------------------------------------------------------------------
 * Every weather type and natural disaster, alone or combined, driven by a transparent
 * physics model (rain → infiltration → pore pressure → infinite-slope Factor of Safety,
 * plus pseudo-static earthquake loading). Runs the SAME decision rules as live data.
 *
 *   Scenario   – pick weather + any number of hazards + intensity, or a ready-made combination
 *   Mitigation – horizontal drains, soil nails + shotcrete, reforestation, flatter slope (FoS impact)
 *   Tools      – rain brush, seismic pulse, sensor fault (virtual moisture substitution)
 *   Benchmark  – Monte Carlo runs → detection rate, false alarms, warning lead time, CSV
 *   Challenge  – 60-second monsoon "Emergency Commander" game
 *
 * Site profile: Tanjung Bungah, Penang (Lengkok Lembah Permai cut slope, 21 Oct 2017 failure).
 * All results are labelled SIMULATION and never written to the database.
 */
(function () {
  'use strict';

  // ---------- site + model parameters (documented, editable) ----------
  const SITE = Object.assign({ name: 'Tanjung Bungah, Penang', detail: 'Lengkok Lembah Permai cut slope (2017 failure site)' }, window.SmartSlopeRunout?.SITE || {}, { detail: 'Lengkok Lembah Permai cut slope (2017 failure site)' });
  const SOIL = { c: 10, phi: 33, gamma: 19, z: 3, beta: 30, gammaW: 9.81 };   // tropical residual soil (granite, Penang)   // kPa, °, kN/m³, m, °
  const MIT = { drains: { du: .45, label: 'Horizontal drains (−45% pore pressure)' }, nails: { dc: 12, label: 'Soil nails + shotcrete (+12 kPa)' },
    trees: { dc: 5, inf: .85, label: 'Reforestation (+5 kPa roots, −15% infiltration)' }, regrade: { dBeta: -5, label: 'Regrade slope 5° flatter' },
    vetiver: { dc: 3, inf: .9, label: 'Vetiver grass bio-engineering (+3 kPa, roots to ~3 m, −10% infiltration)' } };
  const WEATHER = {
    clear:      { name: 'Clear',          mm: 0,  rain: 0,   cloud: 0,  fx: 'clear' },
    cloudy:     { name: 'Cloudy',         mm: 0,  rain: 0,   cloud: .3, fx: 'cloudy' },
    drizzle:    { name: 'Drizzle',        mm: 2,  rain: .14, cloud: .3, fx: 'drizzle' },
    rain:       { name: 'Rain',           mm: 15, rain: .48, cloud: .5, fx: 'rain' },
    heavy_rain: { name: 'Heavy rain',     mm: 45, rain: .85, cloud: .8, fx: 'heavy_rain' },
    storm:      { name: 'Thunderstorm',   mm: 80, rain: 1,   cloud: 1,  fx: 'storm' },
    windstorm:  { name: 'Windstorm / gale', mm: 20, rain: .4, cloud: .7, fx: 'rain' },
    hail:       { name: 'Hailstorm',      mm: 30, rain: .35, cloud: .85, fx: 'heavy_rain' },
    fog:        { name: 'Fog',            mm: 0,  rain: 0,   cloud: .4, fx: 'fog' },
    haze:       { name: 'Haze (smoke)',   mm: 0,  rain: 0,   cloud: .35, fx: 'fog' },
    drought:    { name: 'Drought / heatwave', mm: 0, rain: 0, cloud: 0, fx: 'clear' }
  };
  const HAZ = ['slide', 'debris_flow', 'flood', 'rockfall', 'earthquake', 'road_collapse', 'tsunami', 'fallen_tree', 'wildfire'];
  const PRESETS = {
    tb2017:   { label: 'Tanjung Bungah 2017-type cut-slope failure', w: 'heavy_rain', h: [], i: 1, physics: true, note: 'Steep cut face, prolonged rain → saturation → FoS < 1 → landslide' },
    monsoon:  { label: 'Monsoon storm → landslide + flood (debris flow)', w: 'storm', h: ['flood'], i: 1.2, physics: true },
    quake:    { label: 'Strong earthquake → landslide + broken road', w: 'clear', h: ['earthquake', 'road_collapse'], i: 1.5, physics: true, note: 'Strong shaking (kh 0.18) – even a fairly dry slope can fail' },
    quakeRain:{ label: 'Earthquake during heavy rain', w: 'heavy_rain', h: ['earthquake'], i: 1, physics: true },
    tsunami:  { label: 'Offshore earthquake → tsunami surge', w: 'storm', h: ['earthquake', 'tsunami'], i: 1, physics: false },
    typhoon:  { label: 'Tropical storm: gale + flood + fallen trees', w: 'windstorm', h: ['flood', 'fallen_tree'], i: 1.3, physics: true },
    rockfall: { label: 'Rockfall after heavy rain', w: 'rain', h: ['rockfall'], i: 1, physics: false },
    haze:     { label: 'Dry season: haze + hillside fire', w: 'haze', h: ['wildfire'], i: 1, physics: false },
    drought:  { label: 'Drought cracks, then first heavy rain', w: 'drought', h: [], i: 1, physics: true, then: 'heavy_rain' },
    hail:     { label: 'Hailstorm + fallen tree', w: 'hail', h: ['fallen_tree'], i: 1, physics: false },
    everything:{ label: 'Worst case: storm + quake + slide + flood + rockfall', w: 'storm', h: ['earthquake', 'slide', 'flood', 'rockfall', 'road_collapse'], i: 1.5, physics: true }
  };

  // ---------- physics ----------
  const rad = d => d * Math.PI / 180;
  function fos(m, o){   // infinite slope with seepage + pseudo-static quake; m = water-table ratio 0–1
    const beta = rad(SOIL.beta + (o.regrade ? MIT.regrade.dBeta : 0)), phi = rad(SOIL.phi);
    const c = SOIL.c + (o.nails ? MIT.nails.dc : 0) + (o.trees ? MIT.trees.dc : 0) + (o.vetiver ? MIT.vetiver.dc : 0);
    const W = SOIL.gamma * SOIL.z, u = SOIL.gammaW * m * SOIL.z * Math.cos(beta) ** 2 * (o.drains ? 1 - MIT.drains.du : 1);
    const kh = o.kh || 0;
    const N = W * Math.cos(beta) ** 2 - kh * W * Math.sin(beta) * Math.cos(beta) - u;
    const D = W * Math.sin(beta) * Math.cos(beta) + kh * W * Math.cos(beta) ** 2;
    return (c + Math.max(0, N) * Math.tan(phi)) / D;
  }
  function stepState(S, dtMin){
    const W = WEATHER[S.weather] || WEATHER.clear, mm = W.mm * S.intensity + S.brushMm;
    const inf = (S.mit.trees ? MIT.trees.inf : 1) * (S.mit.vetiver ? MIT.vetiver.inf : 1) * (S.cracked ? 1.6 : 1);
    S.m += (mm / 45 / 90) * inf * dtMin;                                   // heavy rain saturates in ~90 min
    if (S.hz.includes('flood') || S.hz.includes('tsunami')) S.m += .012 * dtMin;
    S.m -= .004 * (S.mit.drains ? 2.5 : 1) * S.m * dtMin;                   // drainage
    if (S.weather === 'drought'){ S.m -= .01 * dtMin; if (S.m < .12) S.cracked = true; }
    S.m = Math.min(1, Math.max(0, S.m)); S.brushMm = Math.max(0, S.brushMm - 6 * dtMin);
    S.kh = S.hz.includes('earthquake') ? .12 * S.intensity : S.pulse > 0 ? Math.min(.15, S.pulseVib / 800) : 0;
    S.pulse = Math.max(0, S.pulse - dtMin);
    S.fos = fos(S.m, { ...S.mit, kh: S.kh });
    S.t += dtMin; S.mm = mm;
    if (S.physics && !S.failed && S.fos < 1){ S.failed = true; S.failT = S.t; }
    return S;
  }
  function sensorsOf(S){
    const quake = S.hz.includes('earthquake'), creep = S.failed ? 8 : S.fos < 1.25 ? (1.25 - S.fos) * 22 : .3;
    const vib = quake ? Math.round(60 + 55 * Math.min(1.2, S.intensity)) : S.pulse > 0 ? S.pulseVib : S.weather === 'windstorm' ? 22 : S.weather === 'hail' ? 18 : 4;
    const r = { soil: Math.round(22 + 72 * S.m), rain: Math.min(100, Math.round(S.mm * 1.35)), tilt: +creep.toFixed(1), vib };
    for (const k of Object.keys(S.faults)) if (S.faults[k]) r[k] = k === 'soil' ? virtualSoil(S) : null;
    return r;
  }
  // Virtual moisture: rain-plate history + weather (+ camera wetness when available) when the probe has failed.
  const virtualSoil = S => Math.round(Math.min(98, 25 + 60 * Math.min(1, S.rainHist / 120) + (S.cracked ? -5 : 0)));
  const newState = o => ({ t: 0, m: o.m0 ?? (o.weather === 'drought' ? .2 : .25), weather: o.weather, hz: [...o.hz], intensity: o.intensity, mit: { ...o.mit },
    physics: o.physics, failed: false, failT: null, fos: 0, kh: 0, mm: 0, brushMm: 0, pulse: 0, pulseVib: 0, cracked: false, faults: {}, rainHist: 0, people: o.people || 0, vehicles: o.vehicles || 0 });

  function init(T){
    const { THREE, scene, SIMX } = T;
    T.CAMERA_HAZARDS.operator_closure = { name: 'OPERATOR CLOSURE', close: true, text: 'the road closed by the operator' };
    const $ = id => document.getElementById(id), box = $('simlab'), btn = $('simlabBtn');
    if (!box || !btn) return;
    injectCss();
    box.innerHTML = html();
    const ui = sel => box.querySelector(sel), uis = sel => [...box.querySelectorAll(sel)];
    btn.onclick = () => { const o = !box.classList.contains('open'); box.classList.toggle('open', o); btn.classList.toggle('on', o); };
    ui('.slClose').onclick = () => btn.click();
    uis('.slTabs button').forEach(b => b.onclick = () => { uis('.slTabs button').forEach(x => x.classList.toggle('on', x === b)); uis('.slPane').forEach(p => p.hidden = p.dataset.p !== b.dataset.p); });

    // ---- scenario controls ----
    const cfg = { weather: 'clear', hz: [], intensity: 1, physics: true, mit: {}, people: 0, vehicles: 0 };
    const wBox = ui('#slWeather'), hBox = ui('#slHaz');
    for (const [k, w] of Object.entries(WEATHER)) wBox.insertAdjacentHTML('beforeend', `<button data-w="${k}">${w.name}</button>`);
    for (const k of HAZ) hBox.insertAdjacentHTML('beforeend', `<button data-h="${k}">${T.CAMERA_HAZARDS[k].name}</button>`);
    for (const [k, p] of Object.entries(PRESETS)) { ui('#slPreset').add(new Option(p.label, k)); ui('#rsPreset').add(new Option(p.label, k)); }
    for (const [k, w] of Object.entries(WEATHER)) ui('#rsWeather').add(new Option(w.name, k));
    for (const k of HAZ) ui('#rsHaz').insertAdjacentHTML('beforeend', `<button data-rh="${k}">${T.CAMERA_HAZARDS[k].name}</button>`);
    const paintChips = () => { uis('[data-w]').forEach(b => b.classList.toggle('on', b.dataset.w === cfg.weather)); uis('[data-h]').forEach(b => b.classList.toggle('on', cfg.hz.includes(b.dataset.h))); uis('[data-rh]').forEach(b => b.classList.toggle('on', cfg.hz.includes(b.dataset.rh))); const rw = ui('#rsWeather'); if (rw) rw.value = cfg.weather; };
    wBox.onclick = e => { const k = e.target.dataset?.w; if (!k) return; cfg.weather = k; paintChips(); if (run.S) { run.S.weather = k; apply(); } };
    hBox.onclick = e => { const k = e.target.dataset?.h; if (!k) return; cfg.hz = cfg.hz.includes(k) ? cfg.hz.filter(x => x !== k) : [...cfg.hz, k]; paintChips(); if (run.S) { run.S.hz = [...cfg.hz]; apply(); } };
    ui('#slInt').oninput = e => { cfg.intensity = +e.target.value; ui('#slIntO').textContent = intensityName(cfg.intensity); if (run.S){ run.S.intensity = cfg.intensity; apply(); } };
    ui('#slPhys').onchange = e => { cfg.physics = e.target.checked; if (run.S) run.S.physics = cfg.physics; };
    ui('#slPeople').oninput = e => { cfg.people = +e.target.value; if (run.S){ run.S.people = cfg.people; apply(); } };
    ui('#slCars').oninput = e => { cfg.vehicles = +e.target.value; if (run.S){ run.S.vehicles = cfg.vehicles; apply(); } };
    ui('#slPreset').onchange = e => { const p = PRESETS[e.target.value]; if (!p) return; Object.assign(cfg, { weather: p.w, hz: [...p.h], intensity: p.i, physics: p.physics });
      ui('#slInt').value = p.i; ui('#slIntO').textContent = intensityName(p.i); ui('#slPhys').checked = p.physics; paintChips(); ui('#slNote').textContent = p.note || ''; startRun(p.then); };
    ui('#slApply').onclick = () => startRun(null, true);
    ui('#slRun').onclick = () => startRun();
    ui('#slStop').onclick = () => stopRun();
    // Back to the original LIVE twin: stop the replay, restore the inputs that the CCTV replay changed
    ui('#rsLive').onclick = () => {
      const L = run.live; clearTimeout(liveReturnTimer); liveReturnTimer = null;
      if (L?.pedsBefore != null && !rs.pedManual) { rs.peds = L.pedsBefore; const pi = ui('#rsPed'); if (pi) pi.value = rs.peds; }
      cfg.people = 0; cfg.vehicles = 0;
      run.live = null; stopRun(); T.refresh(); paintCctv?.();
    };
    let liveReturnTimer = null;
    const LIVE_REPLAY_S = 90;   // a CCTV / live-incident replay returns to LIVE by itself after 90 s
    // Turn the incident detected in LIVE (sensors + real camera photo) into a 3D rescue simulation with the same conditions.
    ui('#rsFromLive').onclick = () => {
      paintRescue();   // re-read the live incident right now
      const det = lastDetect, note = ui('#rsFromLiveNote');
      if (run.S) { note.innerHTML = '<b style="color:#b91c1c">A simulation is running – press ■ Stop &amp; back to LIVE first.</b>'; return; }
      if (!det?.detected) { note.innerHTML = `<b style="color:#b91c1c">No live incident to simulate yet.</b> Needs a camera photo with a hazard (less than 3 min old) or a sensor trigger (tilt ≥ 5°, vibration ≥ 80/60 s, or HIGH RISK). Now: ${(det?.sources || []).join(' · ') || 'no data'}`; return; }
      const ev0 = T.evidence ? T.evidence() : null, r = T.reading() || {};
      const w = WEATHER[det.weather] ? det.weather : (det.raining ? 'rain' : 'clear');
      setCfg(w, det.hazards.filter(h => HAZ.includes(h)), Math.min(1.5, .9 + (r.rain || 0) / 200), false);
      ui('#rsPreset').value = '';
      const v = T.cameraVision?.()?.vision;
      const lcR = cctvLive();   // the live CCTV is the freshest count of people / vehicles in the danger zone
      const exR = cctvExposure(lcR);
      cfg.people = Math.max(0, exR ? exR.people : v?.people_count ?? 0); cfg.vehicles = Math.max(0, Math.min(6, exR ? exR.vehicles : v?.vehicle_count ?? 0));
      run.live = { at: new Date(), atRisk: det.atRisk || 0, sources: det.sources, ev: ev0 && ev0.kind !== 'sim' ? ev0 : null, cctvPeople: exR ? exR.people : null, fromCctv: !!exR, pedsBefore: rs.peds, ends: Date.now() + LIVE_REPLAY_S * 1000 };
      clearTimeout(liveReturnTimer); liveReturnTimer = setTimeout(() => { if (run.live) ui('#rsLive')?.click(); }, LIVE_REPLAY_S * 1000);
      if (exR && !rs.pedManual) { rs.peds = Math.min(12, exR.people); const pi = ui('#rsPed'); if (pi) pi.value = rs.peds; }
      startRun(null, true);
      run.S.m = Math.max(run.S.m, Math.min(1, ((r.soil ?? 60) - 20) / 75));
      if ((r.tilt ?? 0) >= 5 || det.hazards.some(h => ['slide', 'debris_flow'].includes(h))) { run.S.failed = true; run.S.failT = 0; }
      ds.since = 0; apply();
    };
    window.SmartSlopeStopSim = () => { if (SIMX.active || run.timer) stopRun(); const t = document.getElementById('opsToast'); if (t) t.hidden = true; };
    ui('#rsLive').addEventListener('click', () => { const t = document.getElementById('opsToast'); if (t) t.hidden = true; });
    uis('[data-m]').forEach(c => c.onchange = () => { cfg.mit[c.dataset.m] = c.checked; if (run.S) run.S.mit = { ...cfg.mit }; mitigationFX(); updateMitTable(); });
    paintChips(); ui('#slIntO').textContent = intensityName(1); updateMitTable();
    // ---- Prevention & rescue (A/B) ----
    const R = window.SmartSlopeRescue;
    const rs = { scenario: 'live', smartSlope: true, layers: { forecast: true, barrier: true, siren: true, v2x: true }, flow: 360, speed: 50, peds: 2, pedManual: false, deploy: true };
    uis('[data-sc]').forEach(b => b.onclick = () => { rs.scenario = b.dataset.sc; uis('[data-sc]').forEach(x => x.classList.toggle('on', x === b)); run.S ? apply() : paintRescue(); });
    const setAB = on => { rs.smartSlope = on; ui('#rsOn').classList.toggle('on', on); ui('#rsOff').classList.toggle('on', !on); if (run.S) apply(); else paintRescue(); };
    ui('#rsOn').onclick = () => setAB(true); ui('#rsOff').onclick = () => setAB(false);
    uis('[data-ly]').forEach(c => c.onchange = () => { rs.layers[c.dataset.ly] = c.checked; run.S ? apply() : paintRescue(); });
    ui('#rsFlow').oninput = e => { rs.flow = +e.target.value; ui('#rsFlowO').textContent = rs.flow; run.S ? apply() : paintRescue(); };
    ui('#rsSpeed').oninput = e => { rs.speed = +e.target.value; ui('#rsSpeedO').textContent = rs.speed; run.S ? apply() : paintRescue(); };
    ui('#rsPed').oninput = e => { rs.peds = +e.target.value; rs.pedManual = true; run.S ? apply() : paintRescue(); };
    ui('#rsDeploy').onchange = e => { rs.deploy = e.target.checked; run.S ? apply() : paintRescue(); };
    const setCfg = (w, h, i, phys) => { Object.assign(cfg, { weather: w, hz: [...h], intensity: i, physics: phys }); ui('#slInt').value = i; ui('#slIntO').textContent = intensityName(i); ui('#slPhys').checked = phys; paintChips(); };
    setCfg('storm', ['flood'], 1.2, true); ui('#rsPreset').value = 'monsoon';
    ui('#rsPreset').onchange = e => { const p = PRESETS[e.target.value]; if (p) { setCfg(p.w, p.h, p.i, p.physics); ui('#slPreset').value = e.target.value; ui('#slNote').textContent = p.note || ''; } if (run.S) ui('#rsDemo').click(); };
    ui('#rsWeather').onchange = e => { cfg.weather = e.target.value; ui('#rsPreset').value = ''; paintChips(); if (run.S) { run.S.weather = cfg.weather; apply(); } };
    ui('#rsHaz').onclick = e => { const k = e.target.dataset?.rh; if (!k) return; cfg.hz = cfg.hz.includes(k) ? cfg.hz.filter(x => x !== k) : [...cfg.hz, k]; ui('#rsPreset').value = ''; paintChips(); if (run.S) { run.S.hz = [...cfg.hz]; apply(); } };
    ui('#rsDemo').onclick = () => {
      const p = PRESETS[ui('#rsPreset').value];
      if (!cfg.hz.length && (WEATHER[cfg.weather]?.mm || 0) < 10) { cfg.hz = ['slide']; paintChips(); }   // nothing would happen – assume a landslide
      startRun(p?.then); if (cfg.physics && (WEATHER[cfg.weather]?.mm || 0) >= 10) run.S.m = Math.max(run.S.m, .55);   // start from a wet slope so the demo is quick
    };
    const ds = { trapped: 0, since: 0, sar: 20, exc: 2, amb: 2, pass: 'both', detour: true, rainOverride: null };
    const dsUpd = () => run.S ? apply() : paintRescue();
    ui('#dsTrapped').oninput = e => { ds.trapped = +e.target.value; dsUpd(); };
    ui('#dsSince').oninput = e => { ds.since = +e.target.value; ui('#dsSinceO').textContent = ds.since + ' min'; dsUpd(); };
    ui('#dsSar').oninput = e => { ds.sar = +e.target.value; dsUpd(); }; ui('#dsExc').oninput = e => { ds.exc = +e.target.value; dsUpd(); }; ui('#dsAmb').oninput = e => { ds.amb = +e.target.value; dsUpd(); };
    ui('#dsPass').onchange = e => { ds.pass = e.target.value; dsUpd(); }; ui('#dsDetour').onchange = e => { ds.detour = e.target.checked; dsUpd(); };
    ui('#dsRain').onchange = e => { ds.rainOverride = e.target.checked; dsUpd(); };
    // open the Response tab from outside (auto pop-up on HIGH RISK)
    // keep the live plan up to date while the Response tab is open (the incident can change every few seconds)
    setInterval(() => { if (!run.S && box.classList.contains('open') && !box.querySelector('.slPane[data-p=rs]').hidden) paintRescue(); }, 5000);
    // ---- two-way sync with the Flutter "Prevention & Rescue Lab" (same inputs → same numbers) ----
    const labInputs = () => ({ scenario: rs.scenario, smartSlope: rs.smartSlope, layers: { ...rs.layers }, flow: rs.flow, speed: rs.speed, peds: rs.peds, pedManual: rs.pedManual,
      trapped: ds.trapped, since: ds.since, sar: ds.sar, exc: ds.exc, amb: ds.amb, pass: ds.pass, detour: ds.detour, rainOverride: ds.rainOverride });
    function applyLabInputs(i){
      if (!i || typeof i !== 'object') return;
      for (const k of ['scenario', 'smartSlope', 'flow', 'speed', 'peds', 'pedManual']) if (i[k] !== undefined) rs[k] = i[k];
      if (i.layers) Object.assign(rs.layers, i.layers);
      for (const k of ['trapped', 'since', 'sar', 'exc', 'amb', 'pass', 'detour', 'rainOverride']) if (i[k] !== undefined) ds[k] = i[k];
      // reflect in the controls
      uis('[data-sc]').forEach(x => x.classList.toggle('on', x.dataset.sc === rs.scenario));
      ui('#rsOn').classList.toggle('on', rs.smartSlope); ui('#rsOff').classList.toggle('on', !rs.smartSlope);
      uis('[data-ly]').forEach(c => { c.checked = !!rs.layers[c.dataset.ly]; });
      ui('#rsFlow').value = rs.flow; ui('#rsFlowO').textContent = rs.flow; ui('#rsSpeed').value = rs.speed; ui('#rsSpeedO').textContent = rs.speed; ui('#rsPed').value = rs.peds;
      ui('#dsTrapped').value = ds.trapped; ui('#dsSince').value = ds.since; ui('#dsSinceO').textContent = ds.since + ' min';
      ui('#dsSar').value = ds.sar; ui('#dsExc').value = ds.exc; ui('#dsAmb').value = ds.amb; ui('#dsPass').value = ds.pass; ui('#dsDetour').checked = ds.detour;
      run.S ? apply() : paintRescue();
    }
    let lastSent = '', lastSentAt = 0;
    function syncOut(){
      if (window.parent === window) return;
      // numbers only – no drawing (the twin may run at < 1 fps in performance mode)
      try { const S = run.S, P = rescuePlan(S, S ? new Set(SIMX.hazards) : null); if (P) { lastPlanForSync = P; lastDecision = decide(P); } } catch (_) {}
      const P = lastPlanForSync, a = lastDecision, d = lastDetect;
      const msg = { type: 'lab-sync', tw: T.twinId, inp: labInputs(),
        ctx: lastCtx ? { ...lastCtx, hazards: a?.conditions.hazards || [], weather: a?.conditions.weather || '', raining: !!a?.conditions.raining, decNight: !!a?.conditions.night,
          detected: !!d?.detected, possible: d?.possible || [], sources: d?.sources || [], atRisk: d?.atRisk || 0, simLabel: run.S ? (run.live ? 'real incident replay' : (WEATHER[run.S.weather]?.name || run.S.weather)) : '' } : null,
        out: P ? { without: P.lifeSafety.without.injuries, with: P.lifeSafety.with.injuries, best: a?.best?.name || '' } : null };
      const j = JSON.stringify(msg);
      // send on every change AND as a heartbeat every 3 s, so the Flutter lab never falls back to its own (different) context
      if (j === lastSent && Date.now() - lastSentAt < 3000) return; lastSent = j; lastSentAt = Date.now();
      try { window.parent.postMessage(j, location.origin); } catch (_) {}
    }
    setInterval(syncOut, 800);
    window.addEventListener('message', ev => {
      if (ev.origin !== location.origin || ev.source !== window.parent) return;
      let d = ev.data; if (typeof d === 'string') { try { d = JSON.parse(d); } catch (_) { return; } }
      if (d?.type === 'lab-sync-in') applyLabInputs(d.inp);
      if (d?.type === 'citizen-reports') { citizen = Array.isArray(d.reports) ? d.reports : []; paintCitizen(); }
      if (d?.type === 'cctv-counts') { cctv = { ...d.telemetry, rx: Date.now() }; paintCctv(); T.setCctv?.(d.telemetry); }
    });
    { let seen = ''; setInterval(() => { const r = T.reading() || {}, k = `${r.id}|${r.rain}|${r.soil}|${r.tilt}|${r.vib}|${Math.floor(Date.now() / 60000)}`; if (citizen.length && k !== seen) { seen = k; paintCitizen(); } }, 4000); }   // new sensor reading or report ageing → re-check the escalation rule
    // ---- 📹 live AI CCTV (web/engineering/cctv.html, relayed by Flutter): counts in the road danger zone feed the rescue plan ----
    let cctv = null;
    const CCTV_OBS = { SLOPE_CHANGE: { hz: 'slide', txt: 'slope movement / fresh landslide scar' }, ROAD_FLOOD: { hz: 'flood', txt: 'muddy water covering the road' },
      ROAD_OBSTRUCTION: { hz: 'rockfall', txt: 'debris / rocks on the road' }, CAMERA_SHAKE: { hz: 'earthquake', txt: 'strong shaking of the whole picture' },
      FIRE: { hz: 'wildfire', txt: 'flames / fire on the hillside' } };
    // 🧠 AI scene check from the CCTV (same format as the station camera AI); fresh ≤ 5 min, not low confidence
    const aiOf = lc => { const A = lc?.ai; return A && A.relevant && Date.now() - A.at <= 300000 && HAZ.includes(A.situation) && A.confidence !== 'low' ? A : null; };
    const aiHaz = lc => { const A = aiOf(lc); return A ? [A.situation, ...(A.also || [])].filter(h => HAZ.includes(h)) : []; };
    // people / vehicles exposed: normally those INSIDE the danger zone; during an observed incident (pixel alarm or
    // AI hazard) everyone the camera sees is exposed – COCO count or the AI's scene count, whichever is higher
    function cctvExposure(lc){
      if (!lc) return null;
      const k = lc.counts || {}, A = aiOf(lc), incident = !!A || (lc.flags || []).some(f => CCTV_OBS[f]);
      return incident
        ? { people: Math.max(k.people || 0, A?.people_count > 0 ? A.people_count : 0, A?.people_in_water || 0), vehicles: Math.max(k.vehicles || 0, A?.vehicle_count > 0 ? A.vehicle_count : 0), incident }
        : { people: k.peopleInZone || 0, vehicles: k.vehiclesInZone || 0, incident };
    }
    const obsOf = (f, lc) => f === 'ROAD_OBSTRUCTION' && lc?.metrics?.obstruction === 'tree' ? { hz: 'fallen_tree', txt: 'a fallen tree across the road' } : CCTV_OBS[f];
    const cctvChip = document.createElement('div'); cctvChip.id = 'cctvChip'; cctvChip.hidden = true; document.body.append(cctvChip);
    function cctvLive() {   // fresh (≤ 30 s), camera online, AI counting (not view-only, not the scripted demo unless simulating)
      return cctv && Date.now() - cctv.rx <= 30000 && cctv.online && cctv.ai && cctv.counts && !cctv.demo && !cctv.test ? cctv : null;   // only the station camera counts for decisions
    }
    function paintCctv() {
      const c = cctv && Date.now() - cctv.rx <= 30000 ? cctv : null; cctvChip.hidden = !c && !(run.S && run.live?.fromCctv);
      if (run.S && run.live?.fromCctv) { const left = Math.max(0, Math.round((run.live.ends - Date.now()) / 1000));
        cctvChip.className = 'run'; cctvChip.textContent = `▶ CCTV incident in 3D (${cfg.people} people · ${cfg.vehicles} vehicles from the camera) – back to LIVE in ${left} s · ■ click to return now`; return; }
      if (!c) return;
      const k = c.counts, exposed = k && (k.vehiclesInZone + k.peopleInZone) > 0;
      const vibOk = ((T.reading() || {}).vib ?? 0) >= 40;
      const lcC = cctvLive(), all = (lcC?.flags || []).filter(f => CCTV_OBS[f]), obs = all.filter(f => f !== 'CAMERA_SHAKE' || vibOk);   // same rule as the decision
      cctvChip.className = !c.online ? 'off' : obs.length || exposed ? 'bad' : '';
      const aiH = aiHaz(lcC);
      const corrC = T.cctvCorroboration?.();
      if (corrC) { cctvChip.className = 'bad'; cctvChip.textContent = `🚨 ${corrC.ai ? 'CCTV AI' : 'CCTV + sensor'} → HIGH RISK: ${corrC.reasons.join(' · ')} – ▶ click for the full 3D replay`; return; }
      if (aiH.length) { cctvChip.className = 'bad'; cctvChip.textContent = `🧠 CCTV AI: ${aiH.map(h => h.replace('_', ' ')).join(' + ')}${obs.length ? ' · ' + obs.map(f => obsOf(f, lcC).txt).join(' · ') : ''}${aiOf(lcC).people_in_water ? ' · ' + aiOf(lcC).people_in_water + ' people in water' : ''} – ▶ click to see it in 3D`; return; }
      if (!obs.length && all.includes('CAMERA_SHAKE')) { cctvChip.textContent = '📹 CCTV: picture shaking – vibration sensor normal (wind?), not an earthquake'; return; }
      if (obs.length) { cctvChip.textContent = `📹 CCTV observed: ${obs.map(f => obsOf(f, lcC).txt).join(' · ')} – ▶ click to see it in 3D`; return; }
      cctvChip.textContent = !c.online ? '📹 CCTV offline – no live counts' : !k ? `📹 CCTV ${c.viewOnly ? 'view only (no CORS)' : 'AI loading'}`
        : `📹 ${c.demo ? 'CCTV DEMO' : c.test ? 'CCTV TEST (' + c.source + ')' : 'Live CCTV'}: ${Object.entries(k.byClass || {}).map(([n, v]) => v + ' ' + n).join(', ') || 'nothing on camera'} · in danger zone: ${k.vehiclesInZone} vehicle(s), ${k.peopleInZone} person(s)${k.animalsInZone ? ', ' + k.animalsInZone + ' animal(s)' : ''}${c.weather ? ' · ' + (c.weather.night ? 'night, ' : '') + c.weather.weather.replace('_', ' ') : ''}`;
    }
    setInterval(paintCctv, 1000);   // also drives the replay countdown
    cctvChip.onclick = () => {   // open the rescue tab and replay the observed incident in 3D (same as "Simulate the real incident")
      if (cctvChip.classList.contains('run')) { ui('#rsLive')?.click(); setTimeout(paintCctv, 400); return; }   // stop & back to LIVE
      if (!cctvChip.classList.contains('bad') || !/click/.test(cctvChip.textContent)) return;
      window.SmartSlopeOpenResponse?.(); setTimeout(() => { ui('#rsFromLive')?.click(); paintCctv(); }, 300);
    };
    // ---- 📸 public reports: Tab 1 shows ONLY operator-verified field evidence; unverified reports = a badge that opens Tab 2 ----
    let citizen = [], lastEsc = null;
    const TAG_POS = { blocked_drain: [9.6, 0, 6], wall_crack: [10.4, 2.4, -6], fallen_tree: [13.5, .9, 4], mud_on_asphalt: [13, .9, -4], slope_crack: [-4, 0, -6], rockfall: [12, .9, 9], flooding: [14.5, .9, 0], other: [0, 0, 12] };
    const TAG_TXT = { blocked_drain: 'Blocked drain / culvert', wall_crack: 'Retaining wall crack', fallen_tree: 'Fallen tree / branch', mud_on_asphalt: 'Mud on asphalt', slope_crack: 'Slope crack', rockfall: 'Rockfall', flooding: 'Flooding', other: 'Field evidence' };
    // what each verified tag adds to the response (hazard for the decision engine + extra resources / steps)
    const TAG_PLAN = {
      blocked_drain: { extra: 'High-pressure drain jetter + JKR drainage crew', step: 'Clear the blocked culvert / longkang first – water backing up into the slope raises pore pressure' },
      wall_crack: { extra: 'JKR structural engineer + crack gauges on the toe wall', step: 'Mark and measure the wall crack every 30 min; keep vehicles off the lane next to the wall' },
      fallen_tree: { hazard: 'fallen_tree', extra: 'Chainsaw crew (Bomba / MBPP)', step: 'Cut and remove the fallen tree before machines enter' },
      mud_on_asphalt: { extra: 'Road sweeper + sand / sandbags for skid control', step: 'Sweep the mud and put up “slippery road” signs 100 m before the site' },
      slope_crack: { hazard: 'slide', extra: 'Tarpaulin over the crack + extra tilt check', step: 'Cover the slope crack with tarpaulin to stop rain entering' },
      rockfall: { hazard: 'rockfall', extra: 'Rock-scaling team', step: 'Scale loose rocks above the road before reopening' },
      flooding: { hazard: 'flood', extra: 'Water pumps + water-rescue team on standby', step: 'Pump the ponded water and check the toe drain outlet' },
    };
    const citG = new THREE.Group(); scene.add(citG);
    const badge = document.createElement('button'); badge.id = 'citBadge'; badge.hidden = true; document.body.append(badge);
    badge.onclick = () => { try { window.parent.postMessage(JSON.stringify({ type: 'open-reports', tw: T.twinId, focus: 'top' }), location.origin); } catch (_) {} };
    const verifiedReports = () => citizen.filter(r => r.status === 'confirmed' || r.status === 'patrol');
    function evalEscalation(){
      const L = window.SmartSlopeReports; if (!L) return null;
      const r = T.reading() || {}, trust = Object.fromEntries(citizen.filter(x => x.muted && x.device_hash).map(x => [x.device_hash, { muted: true }]));
      lastEsc = L.escalate(citizen, { rain: r.rain, soil: r.soil, tilt: r.tilt, vib: r.vib }, { trust });
      return lastEsc;
    }
    function paintCitizen(){
      citG.clear();
      const E = evalEscalation(), ver = verifiedReports();
      const n = E ? E.unverified : citizen.filter(r => r.status === 'new' || r.status === 'reviewing').length;
      badge.hidden = !(n || ver.length || E?.warning);
      badge.className = E?.warning ? 'warn' : '';
      badge.innerHTML = `${E?.warning ? '⚠️ WARNING advisory · ' : ''}📸 ${n} unverified public report${n === 1 ? '' : 's'} nearby${ver.length ? ` · ✅ ${ver.length} verified` : ''} – open map ›`;
      badge.title = E?.warning ? E.reasons.join('\n') : 'Unverified public reports are shown only on the Public reports map until an operator verifies them.';
      ver.slice(0, 6).forEach((r, i) => {
        const tag = r.hazard_tag || 'other', p = TAG_POS[tag] || TAG_POS.other, y = p[1] || T.surfaceY(p[0], p[2]);
        const m = new THREE.Mesh(new THREE.OctahedronGeometry(.55), new THREE.MeshStandardMaterial({ color: 0x16a34a, emissive: 0x14532d, emissiveIntensity: .8 }));
        m.position.set(p[0], y + 1.4, p[2] + i * 1.4); citG.add(m);
        if (tag === 'fallen_tree') { const tr = new THREE.Mesh(new THREE.CylinderGeometry(.25, .35, 6, 8), new THREE.MeshStandardMaterial({ color: 0x5b3a1e })); tr.rotation.z = Math.PI / 2; tr.rotation.y = .5; tr.position.set(p[0], .95, p[2]); citG.add(tr); }
        if (tag === 'mud_on_asphalt' || tag === 'blocked_drain' || tag === 'flooding') { const d = new THREE.Mesh(new THREE.CircleGeometry(tag === 'mud_on_asphalt' ? 2.6 : 1.8, 24).rotateX(-Math.PI / 2), new THREE.MeshStandardMaterial({ color: tag === 'mud_on_asphalt' ? 0x6b4a2b : 0x3b82a0, transparent: true, opacity: .8, roughness: .2 })); d.position.set(p[0], (p[1] || .9) + .03, p[2]); citG.add(d); }
        if (tag === 'wall_crack') { const pts = []; for (let k = 0; k < 7; k++) pts.push(new THREE.Vector3(10.66, .4 + k * .28, p[2] - .4 + (k % 2) * .35)); citG.add(new THREE.Line(new THREE.BufferGeometry().setFromPoints(pts), new THREE.LineBasicMaterial({ color: 0xdc2626 }))); }
        const d = document.createElement('div'); d.className = 'lbl keep citL ver';
        d.innerHTML = `${r.photo ? `<img src="${r.photo}" alt="">` : ''}<b>✅ Verified field evidence</b><span class="citT">${TAG_TXT[tag] || tag} · reported ${r.minutes} min ago${r.reviewed_at ? ' · verified ' + new Date(r.reviewed_at).toLocaleTimeString() : ''}</span><i>${r.status === 'patrol' ? '🚓 patrol en route' : 'confirmed by operator'}</i>`;
        const o = new T.CSS2DObject(d); o.position.set(p[0], y + 3.2, p[2] + i * 1.4); citG.add(o);
      });
    }
    function augmentVerified(a){   // verified field evidence → hazards already added in decide(); here: extra resources + steps
      if (!a) return a;
      for (const r of verifiedReports()) { const P = TAG_PLAN[r.hazard_tag]; if (!P) continue;
        if (!a.plan.some(x => x[1] === P.step)) a.plan.splice(Math.min(2, a.plan.length), 0, ['Field evidence', `${P.step} (${P.extra})`]);
        a.needs.extra.equipment = a.needs.extra.equipment || {}; a.needs.extra.equipment['✅ ' + P.extra] = 1; }
      return a;
    }
    const st2 = document.createElement('style'); st2.textContent = '#citBadge{position:fixed;top:58px;left:50%;transform:translateX(-50%);z-index:30;border:0;border-radius:999px;padding:7px 14px;font:700 12.5px system-ui;background:#fff7ed;color:#9a3412;box-shadow:0 2px 12px #0003;cursor:pointer}#cctvChip.bad,#cctvChip.run{cursor:pointer}#cctvChip.run{background:#1e3a8a;color:#fff}#cctvChip{position:fixed;bottom:118px;left:50%;max-width:min(760px,70vw);text-align:center;transform:translateX(-50%);z-index:30;border-radius:999px;padding:5px 12px;font:700 12px system-ui;background:#eef2ff;color:#312e81;box-shadow:0 2px 10px #0002}#cctvChip.bad{background:#fee2e2;color:#991b1b;outline:2px solid #ef4444}#cctvChip.off{background:#f1f5f9;color:#475569}#citBadge.warn{background:#fef3c7;color:#92400e;outline:2px solid #f59e0b}.citL{background:#f0fdf4!important;color:#14532d!important;border:1px solid #86efac;width:170px;white-space:normal!important;font-size:10.5px!important;line-height:1.25}.citL img{display:block;width:100%;height:64px;object-fit:cover;border-radius:5px;margin-bottom:3px;transition:height .2s}.citL:hover{z-index:9}.citL:hover img{height:130px}.citL b,.citL i,.citL .citT{display:block}.citL b{color:#166534!important}'; document.head.append(st2);
    window.SmartSlopeLab = { inputs: labInputs, apply: applyLabInputs, context: () => lastCtx };
    // ---- AI rescue advisor: the rule engine's result goes to Gemini (via the Flutter app → Edge Function, key never in the page) ----
    function aiPayload(){
      const a = lastDecision; if (!a) return null; const ev0 = ev.data;
      return { site: 'SmartSlope station, Jalan Tanjung Bungah, Penang', severity: a.severity, secondary_failure_risk: a.secondaryRisk,
        conditions: { ...a.conditions }, detected_from: lastDetect?.sources || [], evidence: ev0 ? ev0.label : 'no photo',
        strategies: a.strategies.map(x => ({ id: x.id, name: x.name, ok: x.ok, why: x.ok ? '' : x.why, saved: x.saved, responderRisk: x.responderRisk, closureH: x.closureH, accessMin: Math.round(x.accessMin), score: x.score })),
        best_id: a.best?.id || '', approach: { side: a.approach.side.name, notes: a.approach.side.notes, staging_m: a.approach.stagingM, lane: a.approach.lane, lookout: a.approach.lookout, stop_work: a.approach.stopWork },
        shortages: a.needs.shortages, extra_resources: a.needs.extra, rule_plan: a.plan.slice(0, 14), no_action: a.noAction, simulation: !!run.S };
    }
    function paintAi(x){
      const box = ui('#dsAi'); if (!box) return; box.hidden = false;
      if (!x) { box.innerHTML = '⏳ Asking the AI adviser…'; return; }
      if (x.available === false || x.error) { box.innerHTML = `⚠️ ${x.reason || x.error}`; return; }
      const li = a => (a || []).map(t => `<li>${t}</li>`).join('');
      box.innerHTML = `<b>🤖 AI recommends: ${x.recommended_name}</b> ${x.agrees_with_rules ? '<span class="ok">✓ agrees with the safety rules</span>' : '<span class="warn">differs from the rules’ first choice</span>'}${x.overridden ? ' <span class="warn">(AI pick was unsafe – overridden)</span>' : ''}
        <p>${x.why}</p><p><b>Fastest safe access:</b> ${x.fastest_safe_access}</p><ol>${li(x.steps)}</ol>
        ${x.extra_risks?.length ? `<b>Risks to watch</b><ul>${li(x.extra_risks)}</ul>` : ''}${x.resources_to_request?.length ? `<b>Request now</b><ul>${li(x.resources_to_request)}</ul>` : ''}
        <div class="tri">🇬🇧 ${x.summary_en}<br>🇲🇾 ${x.summary_ms}<br>🇨🇳 ${x.summary_zh}</div><small class="mute">${x.model} · ${new Date(x.generated_at).toLocaleTimeString()} · advisory – the rule-based plan and the incident commander decide</small>`;
    }
    ui('#dsAiBtn').onclick = () => {
      paintRescue(); const p = aiPayload();
      if (!p) return;
      if (window.parent === window) { ui('#dsAi').hidden = false; ui('#dsAi').innerHTML = 'ℹ️ The AI adviser runs through the signed-in SmartSlope app (the Gemini key stays on the server). Open the 3D twin inside the app.'; return; }
      paintAi(null);
      window.parent.postMessage(JSON.stringify({ type: 'ai-advice-request', tw: T.twinId, payload: p }), location.origin);
    };
    window.addEventListener('message', e => {
      if (e.origin !== location.origin || e.source !== window.parent) return;
      let d = e.data; if (typeof d === 'string') { try { d = JSON.parse(d); } catch (_) { return; } }
      if (d?.type === 'ai-advice') { lastAi = d.advice || null; paintAi(d.advice || { available: false, reason: 'no answer' }); }
      if (d?.type === 'prepare-report') { try { window.SmartSlopeReport.store(); } catch (_) {} }
    });
    // ---- 📄 JKR / MBPP slope stability & incident assessment report (printable → PDF) ----
    function civilRepairs(a, imp){
      const r = [], hz = new Set(a?.conditions.hazards || []), rd = T.reading() || {}, dr = imp?.dr;
      if (dr?.ticket || (rd.soil ?? 0) >= 85) r.push('Flush and CCTV-inspect weep holes and horizontal drains; install additional 3 m horizontal drains (weep holes) at 1.5 m spacing in the wet zone.');
      if (hz.has('slide') || hz.has('debris_flow') || (rd.tilt ?? 0) >= 5) r.push('Remove loose debris, trim the scar to a stable angle; soil nails (6 m, 1.5 m grid) with 100 mm shotcrete or a geocell facing on the failed face.');
      if (hz.has('debris_flow') || hz.has('flood')) r.push('Desilt and upsize crest, berm and toe longkang drains; add a cascade drain and a sediment trap at the toe.');
      if (hz.has('rockfall')) r.push('Rock scaling and a draped rockfall mesh (≥ 200 m²) with anchors; inspect for further loose blocks.');
      if (hz.has('road_collapse') || hz.has('earthquake')) r.push('Geotechnical investigation (boreholes / JKR GEO) before reconstruction; temporary steel plates and lane control; inspect toe wall for cracks and tilting.');
      if (hz.has('fallen_tree')) r.push('Arborist survey of trees on the crest; remove leaning trees with exposed roots.');
      r.push('Close the scar with tarpaulin until permanent works; re-vegetate with deep-rooted vetiver grass / hydroseeding (root cohesion, less infiltration).');
      r.push('Keep SmartSlope monitoring at 1-minute (STORM) sampling until two weeks after works and no movement > 0.5° / 24 h.');
      return r;
    }
    function reportPayload(){
      paintRescue();
      const a = lastDecision, P = lastPlanForSync, imp = lastImpact, rd = T.reading() || {}, e = ev.data;
      const hist = (T.live?.history || []).slice(0, 360).map(r => ({ t: r.created_at, tilt: r.tilt, soil: r.soil, rain: r.rain, vib: r.vib })).reverse();
      let cap = ''; try { cap = window.SmartSlopeCAP ? window.SmartSlopeCAP.xml() : ''; } catch (_) {}
      return { generated: new Date().toISOString(), site: 'Lengkok Lembah Permai / Jalan Tanjung Bungah, Penang (SmartSlope station smartslope-01, ≈ 5.4625 N, 100.2805 E)',
        mode: run.S ? (run.live ? 'Simulation of the real incident' : 'SIMULATION – not real data') : 'LIVE', level: lastCtx?.level || T.level(),
        reading: { tilt: rd.tilt, soil: rd.soil, rain: rd.rain, vib: rd.vib, time: rd.created_at },
        fosSeries: run.S ? run.hist.map(h => ({ t: h.t, fos: h.fos, m: h.m })) : [], fosNow: lastCtx?.fos, history: hist,
        detected: lastDetect?.sources || [], evidence: e ? { image: e.image, label: e.label } : null,
        decision: a ? { severity: a.severity, best: a.best?.name, reasons: a.reasons, plan: a.plan, approach: a.approach.side.name, staging: a.approach.stagingM, secondary: a.secondaryRisk,
          strategies: a.strategies.map(x => ({ name: x.name, ok: x.ok, why: x.ok ? '' : x.why, saved: x.saved, risk: x.responderRisk, closure: x.closureH, reach: Math.round(x.accessMin), score: x.score })) } : null,
        lifeSafety: P ? { without: P.lifeSafety.without, with: P.lifeSafety.with, prevented: P.lifeSafety.prevented, pct: P.lifeSafety.reductionPct } : null,
        manifest: P ? P.active : null, runout: P ? P.runout : null, impact: imp, ai: lastAi, cap, repairs: civilRepairs(a, imp),
        models: window.SmartSlopeModelsLast || null,
        cctv: cctvLive() ? { counts: cctvLive().counts, flags: cctvLive().flags, at: cctvLive().at } : null,
        fieldEvidence: verifiedReports().map(r => ({ tag: TAG_TXT[r.hazard_tag] || r.category, status: r.status, reported: r.created_at, verified: r.reviewed_at, operator: r.reviewed_by ? String(r.reviewed_by).slice(0, 8) : '', photo: r.photo || null, action: TAG_PLAN[r.hazard_tag] ? TAG_PLAN[r.hazard_tag].step : '' })),
        escalation: lastEsc, twinImage: (() => { try { return T.snapshot ? T.snapshot(.8) : null; } catch (_) { return null; } })() };
    }
    let lastAi = null;
    ui('#dsReport').onclick = () => {
      try { localStorage.setItem('smartslope-report', JSON.stringify(reportPayload())); } catch (e) { const b = ui('#dsAi'); b.hidden = false; b.textContent = 'Could not prepare the report: ' + e.message; return; }
      window.open('engineering/inspection_report.html', '_blank');
    };
    window.SmartSlopeReport = { payload: reportPayload, store: () => localStorage.setItem('smartslope-report', JSON.stringify(reportPayload())) };
    window.SmartSlopeOpenResponse = () => { if (!box.classList.contains('open')) btn.click(); box.querySelector('.slTabs [data-p=rs]').click(); paintRescue(); };
    if (R) ui('#rsAss').innerHTML = Object.entries(R.ASSUMPTIONS).map(([k, v]) => `${k}: ${v}`).join(' · ');

    // ---- run loop (1 real second = 2 simulated minutes) ----
    const run = { S: null, timer: 0, hist: [], then: null, instant: false };
    function startRun(then, instant){
      stopRun(true);
      run.S = newState(cfg); run.hist = []; run.then = then || null; run.instant = !!instant;
      if (instant){ for (let i = 0; i < 90; i++) stepState(run.S, 2); run.S.t = 0; }   // jump to the developed state
      SIMX.active = true; apply();
      run.timer = setInterval(tick, 500);
    }
    function stopRun(keep){
      clearInterval(run.timer); run.timer = 0;
      if (!keep){ run.live = null; run.S = null; SIMX.active = false; SIMX.noWarning = false; rescueFX(null); SIMX.hazards = []; SIMX.assess = null; SIMX.label = ''; hideWeatherFX(); if (T.mode() === 'sim') T.exitSim(); else T.refresh(); paintOut(); }
    }
    function tick(){
      const S = run.S; if (!S) return;
      stepState(S, 1); S.rainHist = Math.max(0, S.rainHist + (S.mm - 4) * (1 / 60) * 10);
      if (run.then && S.t >= 60 && S.weather !== run.then){ S.weather = run.then; cfg.weather = run.then; paintChips(); ui('#slNote').textContent = 'First heavy rain after drought – cracks let water in fast'; }
      run.hist.push({ t: S.t, fos: S.fos, m: S.m, lvl: T.level() });
      if (run.hist.length > 400) run.hist.shift();
      apply();
      chal.tick?.(S);
    }
    function apply(){
      const S = run.S; if (!S) return;
      const hz = new Set(S.hz);
      if (S.failed){ hz.add(S.mm >= 40 || hz.has('flood') ? 'debris_flow' : 'slide'); }
      if (S.fos < 1.1 && S.mm >= 40) S.runoff = true;
      if (chal.closed) hz.add('operator_closure');
      const W = WEATHER[S.weather] || WEATHER.clear, rk = Math.min(1, W.rain * Math.max(.5, S.intensity));
      SIMX.hazards = [...hz]; SIMX.rainK = rk; SIMX.cloudK = W.cloud;
      SIMX.label = `${W.name}${S.hz.length ? ' + ' + S.hz.map(h => T.CAMERA_HAZARDS[h].name.toLowerCase()).join(' + ') : ''} · FoS ${S.fos.toFixed(2)}`;
      SIMX.noWarning = !rs.smartSlope;
      const P = rescuePlan(S, hz), danger = hz.size > 0 && !(hz.size === 1 && hz.has('operator_closure'));
      const crowd = P && danger ? P.lifeSafety.active : null;
      SIMX.assess = { weather: W.fx, rainK: rk, cloudK: W.cloud, crack: S.fos < 1.1 || hz.has('earthquake'), runoff: S.mm >= 40,
        people: crowd ? Math.max(S.people, Math.round(crowd.pedestrians)) : S.people, vehicles: crowd ? Math.max(S.vehicles, Math.ceil(crowd.vehicles - .25)) : S.vehicles };
      if (!rs.smartSlope) SIMX.label += ' · WITHOUT SmartSlope (A/B demo)';
      rescueFX(S, P, danger);
      T.enterSim(sensorsOf(S));
      showWeatherFX(S.weather, S.intensity);
      paintOut(); paintRescue();
    }

    // ONE context for the twin AND the Flutter lab (same formulas as lib/emergency_response_panel.dart), so both show identical numbers.
    let lastCtx = null, lastPlanForSync = null;
    function labContext(S, hz){
      const r = T.reading() || {}, lvl0 = (T.level() || 'NORMAL').toUpperCase();
      let live = S ? (lvl0 === 'DANGER' ? 'HIGH_RISK' : lvl0) : ((lastDetect?.sensorDetected ?? lastDetect?.detected) ? 'HIGH_RISK' : lvl0 === 'DANGER' ? 'HIGH_RISK' : lvl0);
      if (!S && (lastEsc?.warning || verifiedReports().length || lastDetect?.cctvObserved) && !['WARNING', 'HIGH_RISK'].includes(live)) live = 'WARNING';   // public reports / CCTV observation → WARNING advisory only   // public reports + matching sensor → WARNING advisory only
      const level = rs.scenario === 'live' ? live : rs.scenario === 'warning' ? 'WARNING' : 'HIGH_RISK';
      const wet = S ? S.m : (r.soil == null ? .8 : Math.min(1, Math.max(0, (r.soil - 20) / 75)));
      const tilt = S ? (sensorsOf(S).tilt || 0) : (r.tilt || 0);
      const fos = S && rs.scenario === 'live' ? Math.min(S.fos, S.failed ? .95 : S.fos) : level === 'HIGH_RISK' ? .95 : level === 'WARNING' ? 1.15 : 1.4;
      const rain = S ? Math.min(100, (WEATHER[S.weather]?.mm || 0) * 2) : (r.rain || 0);
      const flood = rain >= 70 || !!(hz && (hz.has('flood') || hz.has('debris_flow')));
      const cv = !S && T.cameraVision ? T.cameraVision() : null;
      const lc = !S ? cctvLive() : null, ex = cctvExposure(lc);
      const camPeople = S && run.live?.cctvPeople != null ? run.live.cctvPeople : ex ? ex.people : cv && cv.ageSec <= 180 && typeof cv.vision?.people_count === 'number' ? Math.max(0, cv.vision.people_count) : null;
      const peds = !rs.pedManual && camPeople != null ? camPeople : rs.peds;
      const tod = T.timeOfDay ? T.timeOfDay() : 'day';
      return { sim: !!S, level, wet, tilt, fos, flood, peds, pedFromCamera: !rs.pedManual && camPeople != null, pedFromCctv: !rs.pedManual && (!!ex || (S && run.live?.cctvPeople != null)), night: tod === 'night' || tod === 'dusk' };
    }
    function rescuePlan(S, hz){
      if (!R) return null;
      const RO = window.SmartSlopeRunout, c = labContext(S, hz); lastCtx = c;
      const pn = ui('#rsPedNote'); if (pn) { pn.textContent = c.pedFromCctv ? ' from the live CCTV' : c.pedFromCamera ? ' from the camera photo' : ''; if (!rs.pedManual) ui('#rsPed').value = c.peds; }
      const ro = RO ? RO.runout({ saturation: c.wet, tilt: c.tilt, fos: c.fos }) : { length: 20, width: 10, blocksRoad: true };
      return Object.assign(R.plan({ trafficPerHour: rs.flow, speedKmh: rs.speed, pedestrians: c.peds, wetness: c.wet, width: ro.width, runout: ro.length,
        blocksRoad: ro.blocksRoad, night: c.night, flood: c.flood,
        level: c.level, smartSlope: rs.smartSlope, layers: rs.layers }), { runout: ro });
    }
    function paintRescue(){
      const out = ui('#rsOut'); if (!out) return;
      const S = run.S, P = rescuePlan(S, S ? new Set(SIMX.hazards) : null); if (!P) { out.textContent = 'rescue.js not loaded'; return; }
      lastPlanForSync = P; const ls = P.lifeSafety, a = P.active, other = rs.smartSlope ? P.rescueWithout : P.rescueWith;
      const card = (t, x, cls) => `<div class="rsCard ${cls}"><b>${t}</b><span class="big">${x.injuries}</span><small>expected injuries</small><small>${x.atRisk} ${x.atRisk === 1 ? 'person' : 'people'} at risk · ${x.vehicles} vehicles · ${x.pedestrians} pedestrians in zone</small></div>`;
      const row = (k, v, o) => `<tr><td>${k}</td><td><b>${v}</b></td><td class="mute">${o !== undefined && o !== v ? (o > v ? '−' + (o - v) : '+' + (v - o)) + ' vs other' : ''}</td></tr>`;
      out.innerHTML = `<div class="rsAB">${card('⛔ Without SmartSlope', ls.without, rs.smartSlope ? 'dim' : 'bad')}${card('✅ With SmartSlope', ls.with, rs.smartSlope ? 'good' : 'dim')}</div>
        <div class="rsSaved">${ls.prevented > 0 ? `🛟 <b>${ls.prevented}</b> expected injuries prevented (${ls.reductionPct}% fewer)` : 'No injuries prevented in this configuration'} · lead time ${ls.leadMin} min · wet-road stopping distance <b>${ls.stop.metres.toFixed(0)} m</b> (μ ${ls.stop.mu.toFixed(2)})</div>
        <ul class="rsAct">${ls.actions.map(x => `<li>${x}</li>`).join('')}</ul>
        <div class="slLbl">Rescue &amp; recovery manifest – ${rs.smartSlope ? 'with' : 'without'} SmartSlope</div>
        <div class="rsTier">${a.tier}${a.volumeM3 ? ` · debris ≈ ${a.volumeM3} m³ (${a.bulkedM3} m³ loose) · road reopens in ≈ <b>${a.hours} h</b>` : ''}</div>
        ${a.none ? '' : `<div class="rsGrid">
          <table class="slT"><tr><th colspan="3">👷 Personnel (${a.personnel.total})</th></tr>${row('Bomba SAR', a.personnel.sar, other.personnel?.sar)}${row('USAR / K9 unit', a.personnel.usarK9 ? 'Yes' : 'No')}${row('Paramedics (KKM)', a.personnel.paramedics, other.personnel?.paramedics)}${row('APM perimeter', a.personnel.apm)}${row('JKR engineers', a.personnel.jkr)}${row('Traffic marshals (PDRM/JKR)', a.personnel.marshals)}</table>
          <table class="slT"><tr><th colspan="3">🚜 Fleet</th></tr>${row('Excavators 20 t', a.fleet.excavators, other.fleet?.excavators)}${row('Tipper lorries', a.fleet.trucks)}${row('Lorry trips', a.fleet.trips)}${row('Ambulances', a.fleet.ambulances, other.fleet?.ambulances)}${row('Floodlights', a.fleet.floodlights)}${row('Water pumps', a.fleet.pumps)}</table>
          <table class="slT"><tr><th colspan="3">🧱 Materials</th></tr>${row('Tarpaulin (m²)', a.materials.tarpaulinM2)}${row('Sandbags', a.materials.sandbags)}${row('Jersey barriers', a.materials.jerseyBarriers)}${row('Toe rock / gabion (t)', a.materials.rockTons)}</table></div>`}
        <p class="mute">Runout ≈ ${P.runout.length.toFixed(0)} m × ${P.runout.width.toFixed(0)} m from the current simulation. Planning model with stated assumptions – not an official JBPM / JKR / NADMA standard.</p>` + impactHTML(P);
      paintDecision(P);
    }
    let lastDetect = null;
    function decide(P){
      const D = window.SmartSlopeResponse; if (!D || !P) return null;
      const S = run.S, r = T.reading() || {}, tod = T.timeOfDay ? T.timeOfDay() : 'day';
      let hz, weather, raining, night, det;
      if (S) {   // the simulated incident IS the incident
        const W = WEATHER[S.weather];
        hz = [...new Set(SIMX.hazards)].filter(h => D.HAZARD_NEEDS[h]); weather = S.weather; raining = (W?.mm || 0) >= 10; night = tod === 'night' || tod === 'dusk';
        det = run.live ? { detected: true, possible: [], atRisk: run.live.atRisk, sources: [`Rescue simulation of the REAL incident detected at ${run.live.at.toLocaleTimeString()}:`, ...run.live.sources] } : { detected: hz.length > 0, possible: [], sources: [`Simulated incident: ${W?.name || S.weather}${hz.length ? ' + ' + hz.map(D_label).join(' + ') : ''} · FoS ${S.fos.toFixed(2)}${S.failed ? ' (slope failed)' : ''}`] };
      } else {   // LIVE: read the incident from the sensors and the camera AI – nothing chosen by hand
        const cv = T.cameraVision ? T.cameraVision() : null;
        det = D.detect({ tilt: r.tilt, vib: r.vib, rain: r.rain, soil: r.soil, vision: cv?.vision, visionAgeSec: cv?.ageSec, hour: new Date().getHours() });
        const held = (T.hazards ? T.hazards() : []).filter(h => D.HAZARD_NEEDS[h] && !det.hazards.includes(h));
        if (held.length) { det.hazards.push(...held); det.detected = true; det.sources.unshift(`Camera alert still active: ${held.map(D_label).join(' + ').toLowerCase()}`); }
        if (!det.detected && T.level() === 'HIGH_RISK') { det.hazards.push('slide'); det.detected = true; det.sources.unshift('Twin is at HIGH RISK (sensor rules) – treated as a landslide incident'); }
        // ✅ operator-verified public evidence counts as detected; unverified reports only via the escalation rule
        det.sensorDetected = det.detected;   // only sensors / station camera may set HIGH RISK
        for (const v of verifiedReports()) {
          const P = TAG_PLAN[v.hazard_tag];
          det.sources.push(`✅ Verified field evidence: ${TAG_TXT[v.hazard_tag] || v.category} (reported ${v.minutes} min ago${v.status === 'patrol' ? ', patrol en route' : ''})`);
          if (P?.hazard && !det.hazards.includes(P.hazard)) { det.hazards.push(P.hazard); det.detected = true; }
        }
        // 📹 live CCTV observations (station camera only) → incident hazards for the plan and the 3D replay; WARNING at most
        det.cctvObserved = false;
        const lcObs = cctvLive();
        for (const f of lcObs?.flags || []) {
          if (f === 'ANIMAL_ON_ROAD') { const bc = lcObs.counts?.byClass || {}; det.sources.push(`📹 Live CCTV: animal on the road (${Object.keys(bc).filter(k => !['car', 'truck', 'bus', 'motorcycle', 'bicycle', 'person'].includes(k)).join(', ') || 'animal'}) – warn drivers, the barrier is not closed for animals`); continue; }
          const o = obsOf(f, lcObs); if (!o) continue;
          if (f === 'CAMERA_SHAKE' && !((r.vib ?? 0) >= 40)) { det.sources.push('📹 Live CCTV: picture shaking, but the vibration sensor is normal – wind or a passing lorry, not treated as an earthquake'); continue; }
          det.sources.push(`📹 Live CCTV observed: ${o.txt}${f === 'CAMERA_SHAKE' ? ` (vibration sensor ${r.vib}/60 s agrees)` : ''}`);
          if (!det.hazards.includes(o.hz)) det.hazards.push(o.hz);
          det.detected = true; det.cctvObserved = true;
        }
        const A = aiOf(lcObs);
        if (A) {
          for (const h of aiHaz(lcObs)) if (!det.hazards.includes(h)) det.hazards.push(h);
          det.sources.push(`🧠 CCTV AI check (${A.confidence} confidence): ${aiHaz(lcObs).map(h => h.replace('_', ' ')).join(' + ')}${A.people_in_water ? ` · ${A.people_in_water} people in water` : A.people_count > 0 ? ` · ~${A.people_count} people` : ''}${A.summary ? ' – ' + A.summary : ''}`);
          det.detected = true; det.cctvObserved = true;
          if (A.weather && !['uncertain', 'clear'].includes(A.weather) && WEATHER[A.weather] && (!det.weather || det.weather === 'clear')) { det.weather = A.weather; if (['drizzle', 'rain', 'heavy_rain', 'storm'].includes(A.weather)) det.raining = true; }
        }
        const corr = T.cctvCorroboration?.();
        if (corr && det.cctvObserved) {   // CCTV + matching sensor → full incident (HIGH RISK), not just an alert
          det.sensorDetected = true;
          det.sources.unshift(corr.ai ? `✅ CCTV AI confirmed a natural disaster → HIGH RISK: ${corr.reasons.join(' · ')}` : `✅ CCTV confirmed by sensor → HIGH RISK: ${corr.reasons.join(' · ')}`);
        } else if (det.cctvObserved) det.sources.push('ℹ️ CCTV picture change only → WARNING alert + 3D highlight; HIGH RISK when the 🧠 AI check confirms a disaster (medium/high confidence) or a matching sensor agrees (rain ≥ 55, soil ≥ 80, tilt ≥ 2°, vibration ≥ 40)');
        // weather the CCTV sees, when the station photo gave none (the rain plate stays the measurement)
        const cw = lcObs?.weather?.weather;
        if (cw && (!det.weather || det.weather === 'clear') && cw !== 'clear' && WEATHER[cw]) { det.weather = cw; if (['drizzle', 'rain', 'heavy_rain', 'storm'].includes(cw)) det.raining = true; det.sources.push(`📹 Live CCTV weather: ${WEATHER[cw].name.toLowerCase()}`); }
        if (lcObs?.weather?.night) det.night = true;
        const E = evalEscalation();
        if (E?.warning) E.reasons.forEach(x => det.sources.unshift('⚠️ WARNING advisory (public reports + sensor): ' + x));
        else if (E?.unverified) det.sources.push(`📸 ${E.unverified} unverified public report(s) nearby – triage them on the Public reports map (they do not change this plan)`);
        hz = det.hazards; weather = det.weather; raining = det.raining; night = det.night || tod === 'night';
      }
      lastDetect = det;
      const fb = ui('#rsFromLive'); if (fb) { fb.classList.toggle('off', !!S || !det.detected); ui('#rsFromLiveNote').textContent = S ? (run.live ? 'Simulating the real incident – press Stop & back to LIVE to return.' : 'Stop the simulation first.') : det.detected ? 'Incident detected – press to see the rescue play out in 3D with these exact conditions.' : 'Becomes available when the sensors or the camera AI detect an incident in LIVE.'; }
      if (ds.rainOverride != null) raining = ds.rainOverride;
      const lcc = !S ? cctvLive() : null;
      if (!S && lcc && det.detected) {   // people / vehicles the CCTV sees inside the runout zone at the moment of the incident
        const k = lcc.counts; det.sources.push(`📹 Live CCTV (AI, ${Math.round((Date.now() - lcc.rx) / 1000)} s ago): ${k.vehiclesInZone} vehicle(s) and ${k.peopleInZone} person(s) inside the road danger zone`);
      }
      const exC = cctvExposure(lcc);
      const autoTrapped = exC && det.detected ? Math.round(exC.vehicles * 1.5 + exC.people) : Math.round(P.lifeSafety.active.vehicles * 1.5 + P.lifeSafety.active.pedestrians);
      return (S ? (x => x) : augmentVerified)(D.assess({ hazards: hz.length ? hz : (det.possible?.length ? det.possible : ['slide']), weather, raining, night,
        fos: lastCtx ? lastCtx.fos : S ? S.fos : (T.level() === 'HIGH_RISK' ? .95 : 1.15),
        wetness: lastCtx ? lastCtx.wet : S ? S.m : Math.min(1, Math.max(0, ((r.soil ?? 60) - 20) / 75)), trapped: ds.trapped || (!S && det.atRisk) || (S && run.live?.atRisk) || autoTrapped, minutesSince: ds.since,
        runout: P.runout.length, width: P.runout.width, blocksRoad: P.runout.blocksRoad, traffic: rs.flow, detour: ds.detour, passable: ds.pass,
        smartSlope: rs.smartSlope, available: { sar: ds.sar, excavators: ds.exc, ambulances: ds.amb } }));
    }
    let lastDecision = null;
    // ---- 💰 cost-benefit · 🌱 carbon · 💧 drainage health (web/engineering/impact.js ≡ lib/impact.dart) ----
    const rm = n => 'RM ' + Math.round(n).toLocaleString('en-MY');
    function impactHTML(P){
      const I = window.SmartSlopeImpact; if (!I) return '';
      const cb = I.costBenefit(P, rs.flow), co = I.carbonCompare(P, rs.flow);
      const rows = (T.live?.history || []).map(r => ({ t: Date.parse(r.created_at), soil: +r.soil, rain: +r.rain })).filter(r => Number.isFinite(r.t)).sort((a, b) => a.t - b.t);
      const dr = I.drainage(rows); lastImpact = { cb, co, dr };
      const tr = (k, a, b) => `<tr><td>${k}</td><td>${a}</td><td>${b}</td></tr>`;
      return `<div class="slLbl">💰 Cost-benefit for this event (RM)</div>
        <table class="slT ipT"><tr><th></th><th>⛔ Without</th><th>✅ With SmartSlope</th></tr>
          ${tr('Casualties (MIROS values)', rm(cb.without.casualty), rm(cb.with.casualty))}${tr('Vehicle damage', rm(cb.without.vehicles), rm(cb.with.vehicles))}
          ${tr(`Road closure & detour (${cb.without.closureH} h / ${cb.with.closureH} h)`, rm(cb.without.closure), rm(cb.with.closure))}${tr('Rescue & clearance operations', rm(cb.without.operations), rm(cb.with.operations))}
          <tr class="tot"><td>Total</td><td>${rm(cb.without.total)}</td><td>${rm(cb.with.total)}</td></tr></table>
        <div class="rsSaved">💰 SmartSlope avoids <b>${rm(cb.avoidedPerEvent)}</b> per event · station ${rm(cb.capex)} (≈ ${cb.vsTraditional}× cheaper than ${rm(I.COSTS.traditional)} conventional instrumentation) · 10-year benefit ${rm(cb.benefit10y)} vs cost ${rm(cb.lifeCost)} → benefit-cost ratio <b>${cb.bcr}</b></div>
        <div class="slLbl">🌱 Carbon (kg CO₂e) – SDG 11 & 13</div>
        <table class="slT ipT"><tr><th></th><th>⛔ Without</th><th>✅ With</th></tr>
          ${tr('Excavators (diesel)', co.without.excavators, co.with.excavators)}${tr('Tipper lorry trips', co.without.lorries, co.with.lorries)}${tr('Detour traffic', co.without.detour, co.with.detour)}${tr('Sandbags + tarpaulin', co.without.materials, co.with.materials)}
          <tr class="tot"><td>Total</td><td>${co.without.total}</td><td>${co.with.total}</td></tr></table>
        <div class="rsSaved">🌱 ${co.savedKg} kg CO₂e saved by the early warning · a purely <b>preventive</b> response (${co.preventive.note}) is only <b>${co.preventive.total} kg</b> – ${Math.round(co.without.total / Math.max(1, co.preventive.total))}× less than a full collapse clean-up</div>
        <div class="slLbl">💧 Drainage health (after the last rain)</div>
        <div class="dr ${dr.state}"><b>${{ good: '✅ Draining well', fair: '🟠 Draining slowly', poor: '🔴 Poor drainage', waiting: '⏳ Waiting for a rain event', 'no-data': '– No history' }[dr.state] || dr.state}</b>${dr.score != null ? ` · score ${dr.score}/100` : ''} · ${dr.note}
          ${dr.ticket ? `<div class="ticket">🛠 <b>${dr.ticket.priority} – ${dr.ticket.title}</b><br>${dr.ticket.detail}</div>` : ''}</div>
        <p class="mute">${I.COSTS.src} Events per year ${I.COSTS.eventsPerYear}, horizon ${I.COSTS.years} years.</p>`;
    }
    let lastImpact = null;
    function paintDecision(P){
      const out = ui('#dsOut'); if (!out) return;
      const a = decide(P); lastDecision = a;
      if (!a){ out.textContent = 'response.js not loaded'; return; }
      ui('#dsRain').checked = a.conditions.raining;
      const st = a.strategies.slice().sort((x, y) => (y.ok - x.ok) || x.score - y.score);
      const names = { teams: { waterRescue: 'Water rescue', usarStructural: 'Structural USAR', inspectors: 'Building inspectors', utility: 'Utility crews', scaling: 'Rock-scaling team', chainsaw: 'Chainsaw crew', evacuation: 'Evacuation officers', firebreak: 'Firebreak crew' },
        equipment: { pumps: 'Pumps', boats: 'Rescue boats', crane: 'Crane', fireEngines: 'Fire engines', tankers: 'Water tankers' },
        materials: { sandbags: 'Sandbags', lifeJackets: 'Life jackets', steelPlates: 'Steel road plates', rockNetM2: 'Rock net (m²)', masks: 'Smoke masks' } };
      const extra = Object.entries(a.needs.extra).flatMap(([k, o]) => Object.entries(o).map(([x, v]) => `${names[k]?.[x] || x} ${v}`));
      const det = lastDetect || { sources: [], detected: true };
      const detHTML = `<div class="dsDet ${det.detected ? '' : 'none'}"><b>${run.S ? (run.live ? '🎬 Rescue simulation – conditions taken from the REAL incident' : '🎮 Incident (simulation)') : det.detected ? '🔴 Incident detected automatically' : '🟢 No incident detected right now'}</b>${det.detected ? '' : ` – plan below is for ${det.possible?.length ? 'a POSSIBLE ' + det.possible.map(D_label).join(' + ').toLowerCase() + ' (unconfirmed – low-confidence camera or citizen report)' : 'a possible landslide (preparedness)'}`}<ul>${det.sources.map(x => `<li>${x}</li>`).join('')}</ul></div>`;
      out.innerHTML = evidenceHTML(a) + detHTML + `<div class="dsHead ${a.severity.startsWith('LIFE') ? 'bad' : a.secondaryRisk > .5 ? 'mid' : ''}"><b>${a.severity}</b> · hazards: ${a.conditions.hazards.map(h => D_label(h)).join(' + ')} · second-failure risk <b>${Math.round(a.secondaryRisk * 100)}%</b> · ${a.conditions.trapped} people may be trapped</div>
        <table class="slT dsT"><tr><th></th><th>Strategy</th><th>Reach victims</th><th>Saved</th><th>Responder risk</th><th>Road closed</th><th>Score</th></tr>
        ${st.map(x => `<tr class="${x === a.best ? 'best' : x.ok ? '' : 'no'}"><td>${x === a.best ? '✅' : x.ok ? '' : '⛔'}</td><td>${x.name}${x.ok ? '' : `<br><small>${x.why}</small>`}</td><td>${x.accessMin < 90 ? Math.round(x.accessMin) + ' min' : (x.accessMin / 60).toFixed(1) + ' h'}</td><td>${a.conditions.trapped ? x.saved + ' / ' + a.conditions.trapped : '–'}</td><td>${Math.round(x.responderRisk * 100)}%</td><td>${x.closureH} h</td><td>${x.ok ? x.score : '–'}</td></tr>`).join('')}</table>
        <div class="dsBest">✅ Recommended: <b>${a.best.name}</b><ul>${a.reasons.map(r => `<li>${r}</li>`).join('')}</ul></div>
        <div class="slLbl">Safest approach</div>
        <div class="dsAp">🧭 From the <b>${a.approach.side.name}</b>${a.approach.other.notes.length ? ` (not the other end: ${a.approach.other.notes.join(', ')})` : ''} · ${a.approach.lane} · staging <b>${a.approach.stagingM} m</b> from the toe · lookout: ${a.approach.lookout} · escape: ${a.approach.escape}<br><b>Stop work if:</b> ${a.approach.stopWork}</div>
        <div class="slLbl">Step-by-step plan</div><table class="slT">${a.plan.map(([t, x]) => `<tr><td style="white-space:nowrap"><b>${t}</b></td><td>${x}</td></tr>`).join('')}</table>
        ${extra.length ? `<div class="mute">Hazard-specific extras: ${extra.join(' · ')}</div>` : ''}
        ${a.needs.shortages.length ? `<div class="slDeg bad">⚠ Shortage: ${a.needs.shortages.map(x => `${x.item} ${x.have} of ${x.need}`).join(' · ')} – request mutual aid (neighbouring Bomba stations / JKR depots)</div>` : ''}
        <div class="slDeg">If nobody acts: ≈ ${a.noAction.publicInjuries} expected injuries among road users${a.conditions.trapped ? `, and only ≈ ${a.noAction.trappedSurviving6h} of ${a.conditions.trapped} trapped people still alive after 6 h` : ''}.</div>
        <p class="mute">Expert-system decision aid: score = 100 × (people not saved + responders hurt) + 2 × road-closure hours × traffic + shortage penalty. Lower is better. Change any condition above to see the best plan change.</p>`;
    }
    // ---- photo evidence: real ESP32-CAM photo when there is one, otherwise a clearly-labelled simulated camera view ----
    const ev = { key: '', at: 0, data: null };
    function evidenceHTML(a){
      if (!T.evidence) return '';
      const S = run.S, wmap = { windstorm: 'rain', hail: 'heavy_rain', haze: 'fog' }, key = S ? S.weather + '|' + a.conditions.hazards.join('+') + '|' + S.failed : 'live';
      if (key !== ev.key || performance.now() - ev.at > (S ? 10000 : 3000)) {   // re-render the simulated view at most every 10 s
        try { ev.data = T.evidence(S ? (wmap[S.weather] || S.weather) : null); } catch (e) { ev.data = null; }
        ev.key = key; ev.at = performance.now();
      }
      const e = run.live?.ev ? { ...run.live.ev, label: run.live.ev.kind === 'live' ? 'Real ESP32-CAM photo that started this rescue simulation' : 'Camera demo photo that started this rescue simulation' } : ev.data;
      const cit = citizen.filter(r => r.photo && r.consistent).slice(0, 3).map(r => `<figure class="dsEv sim"><img src="${r.photo}" alt=""><figcaption><b>📸 CITIZEN PHOTO</b> ${String(r.category).replace(/_/g, ' ')} · ${r.minutes} min ago · AI: consistent</figcaption></figure>`).join('');
      if (!e && cit) return cit;
      if (e && cit) return evidenceMain(e) + cit;
      if (!e) return '<div class="dsEv none">📷 No camera photo for this event – decision based on sensors only. Check the scene in person or by drone before entry.</div>';
      return evidenceMain(e);
    }
    function evidenceMain(e){
      const age = Math.max(0, Math.round((Date.now() - e.time) / 1000)), cls = e.kind === 'live' ? 'live' : 'sim';
      return `<figure class="dsEv ${cls}"><img src="${e.image}" alt="${e.label}"><figcaption><b>${e.kind === 'live' ? '📷 EVIDENCE' : e.kind === 'demo' ? '📷 DEMO PHOTO' : '🎮 SIMULATED VIEW'}</b> ${e.label} · ${age < 90 ? age + ' s' : Math.round(age / 60) + ' min'} ago${e.hazards?.length ? ' · AI: ' + e.hazards.map(D_label).join(' + ') : ''}</figcaption></figure>`;
    }
    const D_label = h => window.SmartSlopeResponse?.HAZARD_NEEDS[h]?.label || h;

    // ---- 3D rescue deployment (appears a few seconds after a failure) ----
    const rgrp = new THREE.Group(); rgrp.visible = false; scene.add(rgrp);
    const zoneMat = new THREE.MeshBasicMaterial({ color: 0xff2d40, transparent: true, opacity: .25, depthWrite: false, polygonOffset: true, polygonOffsetFactor: -3 });
    const zone = new THREE.Mesh(new THREE.PlaneGeometry(6.5, 1).rotateX(-Math.PI / 2), zoneMat); zone.position.set(14.15, .9, 0); rgrp.add(zone);
    const jb = new THREE.Group(); rgrp.add(jb);
    const jbGeo = new THREE.BoxGeometry(1.45, .8, .45), jbA = new THREE.MeshStandardMaterial({ color: 0xf97316, roughness: .6 }), jbB = new THREE.MeshStandardMaterial({ color: 0xf8fafc, roughness: .6 });
    const tarp = new THREE.Mesh(new THREE.PlaneGeometry(14, 12, 14, 12), new THREE.MeshStandardMaterial({ color: 0x1d6fd8, roughness: .45, side: THREE.DoubleSide, transparent: true, opacity: .92 }));
    { const pa = tarp.geometry.attributes.position; for (let i = 0; i < pa.count; i++){ const x = pa.getX(i) - 1, z = -pa.getY(i); pa.setXYZ(i, x, T.surfaceY(x, z) + .18 + Math.sin(x * 2 + z) * .05, z); } tarp.geometry.computeVertexNormals(); }
    rgrp.add(tarp);
    const yellow = new THREE.MeshStandardMaterial({ color: 0xf2b705, roughness: .5 }), dark = new THREE.MeshStandardMaterial({ color: 0x222 }), beaconMat = new THREE.MeshStandardMaterial({ color: 0xffa000, emissive: 0xff8000, emissiveIntensity: 0 });
    function excavator(){ const g = new THREE.Group();
      const tracks = new THREE.Mesh(new THREE.BoxGeometry(2.4, .5, 2.8), dark); tracks.position.y = .25;
      const body = new THREE.Mesh(new THREE.BoxGeometry(1.9, .9, 1.9), yellow); body.position.y = .95;
      const cab = new THREE.Mesh(new THREE.BoxGeometry(.8, .8, .9), new THREE.MeshStandardMaterial({ color: 0x9fc6e0, metalness: .3, roughness: .2 })); cab.position.set(-.45, 1.75, .35);
      const boomPivot = new THREE.Group(); boomPivot.position.set(.4, 1.2, -.8); const boom = new THREE.Mesh(new THREE.BoxGeometry(.3, .3, 2.8), yellow); boom.position.z = -1.3; boomPivot.add(boom);
      const arm = new THREE.Group(); arm.position.z = -2.7; boomPivot.add(arm); const stick = new THREE.Mesh(new THREE.BoxGeometry(.25, 1.8, .25), yellow); stick.position.y = -.8; arm.add(stick);
      const bucket = new THREE.Mesh(new THREE.BoxGeometry(.8, .5, .6), dark); bucket.position.y = -1.75; arm.add(bucket);
      const beacon = new THREE.Mesh(new THREE.SphereGeometry(.14, 10, 8), beaconMat); beacon.position.set(-.45, 2.25, .35);
      g.add(tracks, body, cab, boomPivot, beacon); g.userData = { boomPivot, arm }; g.traverse(o => { if (o.isMesh) o.castShadow = true; }); return g; }
    function lorry(){ const g = new THREE.Group();
      const cab = new THREE.Mesh(new THREE.BoxGeometry(2.2, 1.6, 1.6), new THREE.MeshStandardMaterial({ color: 0xdc2626, roughness: .5 })); cab.position.set(0, 1.25, -1.9);
      const bed = new THREE.Mesh(new THREE.BoxGeometry(2.3, 1.1, 3.6), new THREE.MeshStandardMaterial({ color: 0x64748b, roughness: .7 })); bed.position.set(0, 1.25, .8);
      const chassis = new THREE.Mesh(new THREE.BoxGeometry(2, .4, 5.6), dark); chassis.position.y = .55;
      const beacon = new THREE.Mesh(new THREE.SphereGeometry(.13, 10, 8), beaconMat); beacon.position.set(0, 2.15, -1.9);
      g.add(cab, bed, chassis, beacon); g.traverse(o => { if (o.isMesh) o.castShadow = true; }); return g; }
    const exc = [excavator(), excavator()], lorries = [lorry(), lorry(), lorry()];
    rgrp.add(...exc, ...lorries);
    // ambulance (KKM): white van with a red stripe and a flashing red/blue light bar
    const lbR = new THREE.MeshStandardMaterial({ color: 0xff2020, emissive: 0xff0000, emissiveIntensity: 0 }), lbB = new THREE.MeshStandardMaterial({ color: 0x2050ff, emissive: 0x0030ff, emissiveIntensity: 0 });
    function ambulance(){ const g = new THREE.Group(), white = new THREE.MeshStandardMaterial({ color: 0xf8fafc, roughness: .35 });
      const body = new THREE.Mesh(new THREE.BoxGeometry(2.1, 2, 4.6), white); body.position.y = 1.35;
      const stripe = new THREE.Mesh(new THREE.BoxGeometry(2.14, .3, 4.62), new THREE.MeshStandardMaterial({ color: 0xdc2626 })); stripe.position.y = 1.2;
      const glass = new THREE.Mesh(new THREE.BoxGeometry(1.9, .7, .08), new THREE.MeshStandardMaterial({ color: 0x0f172a, roughness: .1 })); glass.position.set(0, 1.85, -2.31);
      const r = new THREE.Mesh(new THREE.BoxGeometry(.8, .18, .3), lbR); r.position.set(-.45, 2.45, -1.9); const b = new THREE.Mesh(new THREE.BoxGeometry(.8, .18, .3), lbB); b.position.set(.45, 2.45, -1.9);
      g.add(body, stripe, glass, r, b);
      for (const x of [-.95, .95]) for (const z of [-1.5, 1.5]) { const w = new THREE.Mesh(new THREE.CylinderGeometry(.38, .38, .28, 14).rotateZ(Math.PI / 2), dark); w.position.set(x, .38, z); g.add(w); }
      g.traverse(o => { if (o.isMesh) o.castShadow = true; }); return g; }
    const ambs = [ambulance(), ambulance(), ambulance()]; rgrp.add(...ambs);
    const anim = { side: 1, half: 6, stageZ: 50, waiting: false, nAmb: 0, nLo: 0 };
    const arrowMat = new THREE.MeshBasicMaterial({ color: 0x22c55e, transparent: true, opacity: .85, depthWrite: false, side: THREE.DoubleSide });
    const chevron = new THREE.Shape(); chevron.moveTo(-1.1, 0); chevron.lineTo(0, -1.1); chevron.lineTo(1.1, 0); chevron.lineTo(1.1, .55); chevron.lineTo(0, -.55); chevron.lineTo(-1.1, .55); chevron.closePath();
    const arrows = []; for (let i = 0; i < 6; i++){ const a = new THREE.Mesh(new THREE.ShapeGeometry(chevron).rotateX(-Math.PI / 2), arrowMat); rgrp.add(a); arrows.push(a); }
    const lbl = (txt, cls) => { const d = document.createElement('div'); d.className = 'lbl keep ' + (cls || ''); d.textContent = txt; const o = new T.CSS2DObject(d); rgrp.add(o); return { o, d }; };
    const L1 = lbl('', 'rsL'), L2 = lbl('', 'rsL'), L3 = lbl('Safe approach – Bomba / ambulance', 'rsL ok'), L4 = lbl('', 'rsL bad'), L5 = lbl('Tarpaulin over the scar', 'rsL');
    const stage = new THREE.Mesh(new THREE.RingGeometry(3, 3.5, 40).rotateX(-Math.PI / 2), new THREE.MeshBasicMaterial({ color: 0x22c55e, transparent: true, opacity: .8, depthWrite: false })); rgrp.add(stage);
    const look = new THREE.Group(); { const b = new THREE.Mesh(new THREE.CapsuleGeometry(.22, .72, 4, 10), new THREE.MeshStandardMaterial({ color: 0xf97316 })); b.position.y = .6; const h = new THREE.Mesh(new THREE.SphereGeometry(.16, 12, 8), new THREE.MeshStandardMaterial({ color: 0xfacc15 })); h.position.y = 1.35; look.add(b, h); } rgrp.add(look);
    const L6 = lbl('', 'rsL ok'), L7 = lbl('Lookout – watches the crest', 'rsL'), L8 = lbl('', 'rsL ok');
    // ---- hazard-specific response kits (boats, fire engines, crane, chainsaw crew, rock scaling, tsunami evacuation, USAR) ----
    const mat = c => new THREE.MeshStandardMaterial({ color: c, roughness: .55 });
    const kbox = (w, h, d, m, x, y, z) => { const b = new THREE.Mesh(new THREE.BoxGeometry(w, h, d), m); b.position.set(x, y, z); b.castShadow = true; return b; };
    const person = (c) => { const g = new THREE.Group(); g.userData.cctvClass = 'person'; const b = new THREE.Mesh(new THREE.CapsuleGeometry(.2, .65, 4, 8), mat(c)); b.position.y = .55; const h = new THREE.Mesh(new THREE.SphereGeometry(.14, 10, 8), mat(0xfacc15)); h.position.y = 1.25; g.add(b, h); return g; };
    function boat(){ const g = new THREE.Group(); g.add(kbox(3.2, .5, 1.3, mat(0xf97316), 0, .25, 0), kbox(.9, .5, .9, mat(0xf8fafc), -.6, .7, 0), person(0x1d4ed8), person(0x1d4ed8)); g.children[2].position.set(.6, .4, .3); g.children[3].position.set(1.1, .4, -.3); return g; }
    function fireEngine(){ const g = new THREE.Group(); g.add(kbox(4.6, 1.5, 1.9, mat(0xdc2626), 0, 1.05, 0), kbox(1.3, 1.2, 1.9, mat(0xb91c1c), 2.9, .95, 0), kbox(4, .12, .4, mat(0xd1d5db), -.2, 1.95, 0)); for (const x of [-1.6, 1.4, 2.9]) for (const z of [-.95, .95]) { const w = new THREE.Mesh(new THREE.CylinderGeometry(.42, .42, .3, 14).rotateX(Math.PI / 2), mat(0x111111)); w.position.set(x, .42, z); g.add(w); } return g; }
    function crane(){ const g = new THREE.Group(); g.add(kbox(5, 1.2, 2.2, mat(0xf2b705), 0, .9, 0), kbox(1.4, 1.3, 2.2, mat(0xeab308), 2.6, 1.05, 0)); const boom = kbox(.35, .35, 9, mat(0xf59e0b), 0, 0, 4.5); const piv = new THREE.Group(); piv.position.set(-1, 1.6, 0); piv.rotation.x = -.75; piv.add(boom); g.add(piv); return g; }
    const kits = {
      boats: (() => { const g = new THREE.Group(); g.add(boat(), boat()); g.children[1].position.set(0, 0, 4.5); return g; })(),
      fire: (() => { const g = new THREE.Group(); g.add(fireEngine(), fireEngine()); g.children[1].position.set(0, 0, 7); return g; })(),
      crane: crane(),
      chainsaw: (() => { const g = new THREE.Group(); for (let i = 0; i < 3; i++) { const p = person(0xf97316); p.position.set(i * .9, 0, i % 2 * .8); g.add(p); } return g; })(),
      scaling: (() => { const g = new THREE.Group(); const net = new THREE.Mesh(new THREE.PlaneGeometry(10, 6, 10, 6), new THREE.MeshBasicMaterial({ color: 0x94a3b8, wireframe: true, transparent: true, opacity: .8 })); net.rotation.set(0, Math.PI / 2, 0); net.rotation.z = .55; g.add(net); for (let i = 0; i < 2; i++) { const p = person(0xef4444); p.position.set(.3, 0, i * 2.2 - 1.1); g.add(p); } return g; })(),
      evac: (() => { const g = new THREE.Group(); for (let i = 0; i < 5; i++) { const a = new THREE.Mesh(new THREE.ShapeGeometry(chevron).rotateX(-Math.PI / 2), new THREE.MeshBasicMaterial({ color: 0x38bdf8, transparent: true, opacity: .9, depthWrite: false, side: THREE.DoubleSide })); a.rotation.y = -Math.PI / 2; a.position.set(-i * 2.2, 0, 0); g.add(a); } const ring = new THREE.Mesh(new THREE.RingGeometry(2.4, 2.9, 32).rotateX(-Math.PI / 2), new THREE.MeshBasicMaterial({ color: 0x38bdf8, transparent: true, opacity: .85, depthWrite: false })); ring.position.set(-13, 0, 0); g.add(ring); return g; })(),
      usar: (() => { const g = new THREE.Group(); for (let i = 0; i < 4; i++) { const p = person(0x1e3a8a); p.position.set((i % 2) * 1.1, 0, Math.floor(i / 2) * 1.1); g.add(p); } const dog = kbox(.7, .35, .25, mat(0x92400e), 2, .45, .4); g.add(dog); return g; })()
    };
    for (const g of Object.values(kits)) { g.visible = false; rgrp.add(g); }
    const kitL = {}; for (const k of Object.keys(kits)) kitL[k] = lbl('', 'rsL kit');
    const KIT_OF = { flood: ['boats'], debris_flow: ['boats'], tsunami: ['evac', 'boats'], wildfire: ['fire'], road_collapse: ['crane'], earthquake: ['usar'], fallen_tree: ['chainsaw'], rockfall: ['scaling'] };
    function hazardKits(dec, deployed, side = 1, half = 6, waiting = false){
      const want = new Set(); if (dec && deployed) for (const h of dec.conditions.hazards) for (const k of KIT_OF[h] || []) want.add(k);
      const ex = dec?.needs.extra || { teams: {}, equipment: {}, materials: {} };
      const text = { boats: `🚤 ${ex.equipment.boats || 1} rescue boat(s) + water-rescue team${waiting ? ' – on standby' : ''}`, fire: `🚒 ${ex.equipment.fireEngines || 1} fire engines + firebreak crew`, crane: `🏗 Crane + ${ex.materials.steelPlates || 6} steel road plates – broken road`,
        chainsaw: '🪚 Chainsaw crew clears the fallen tree first', scaling: `🪨 Rock-scaling team + rock net ${ex.materials.rockNetM2 || 0} m²`, evac: '🌊 Tsunami: evacuate UPHILL to the assembly point – nobody on the road', usar: '🐕 Structural USAR + K9 + building inspectors (aftershocks)' };
      const pos = { boats: [14.4, .95, side * (half + 3)], fire: [-3, T.surfaceY(-3, side * 6) + .1, side * 6], crane: [14.15, .9, -side * (half + 6)], chainsaw: [12.5, .9, -side * 3], scaling: [-1, T.surfaceY(-1, 0) + .3, side * 9], evac: [10, T.surfaceY(10, 0) + .4, 0], usar: [17.6, .9, side * (half + 1)] };
      for (const [k, g] of Object.entries(kits)) {
        const on = want.has(k); g.visible = on; kitL[k].o.visible = on;
        if (!on) continue;
        const [x, y, z] = pos[k]; g.position.set(x, y, z); if (k === 'fire' || k === 'crane') g.rotation.y = Math.PI / 2;
        kitL[k].d.textContent = text[k]; kitL[k].o.position.set(x, y + (k === 'crane' ? 7 : 3.2), z);
      }
    }
    let failSeen = 0, rtime = 0;
    function rescueFX(S, P, danger){
      if (!S || !P || !danger || !rs.deploy){ rgrp.visible = false; failSeen = 0; hazardKits(null, false); return; }
      if (!failSeen) failSeen = performance.now();
      rgrp.visible = true;
      const W = Math.min(18, Math.max(6, P.runout.width)), half = W / 2, a = P.active, occurred = S.failed || S.hz.length > 0, deployed = occurred && performance.now() - failSeen > 2500;
      zone.scale.set(1, 1, W + 8); zone.position.z = 0;
      L4.o.position.set(14.15, 3.2, 0); L4.d.textContent = rs.smartSlope ? `Exclusion zone ${Math.round(W + 8)} m – cleared before failure` : 'Danger zone – traffic still flowing (no warning)';
      jb.clear();
      if (deployed) for (const zz of [-(half + 8), half + 8]) for (let k = 0; k < 4; k++){ const b = new THREE.Mesh(jbGeo, k % 2 ? jbB : jbA); b.position.set(11.9 + k * 1.5, 1.27, zz); b.castShadow = true; jb.add(b); }
      const debris = S.failed || S.hz.some(h => ['slide', 'debris_flow', 'rockfall', 'road_collapse', 'earthquake'].includes(h));
      tarp.visible = deployed && debris && a.materials?.tarpaulinM2 > 0; L5.o.visible = tarp.visible; L5.o.position.set(-2, T.surfaceY(-2, 0) + 2.5, 0);
      const haveExc = lastDecision ? lastDecision.conditions.available.excavators : 2, nEx = deployed && debris ? Math.min(2, a.fleet?.excavators || 0, haveExc) : 0, nLo = deployed && debris ? Math.min(3, a.fleet?.trucks || 0) : 0;
      exc.forEach((e, i) => { e.visible = i < nEx; e.position.set(i ? 15.6 : 12.8, .88, half + 4.5 + i * .5); e.rotation.y = 0; });
      lorries.forEach((l, i) => { l.visible = i < nLo; l.position.set(i % 2 ? 15.6 : 12.8, .88, half + 12 + i * 6.5); });
      L1.o.visible = nEx > 0; L1.o.position.set(14.2, 4.6, half + 4.5); L1.d.textContent = haveExc < (a.fleet?.excavators || 0) ? `Only ${haveExc} of ${a.fleet?.excavators} excavators – ${lastDecision?.best?.closureH ?? '?'} h to reopen` : `${a.fleet?.excavators || 0} × excavator 20 t · ${lastDecision?.best?.closureH ?? a.hours ?? 0} h to reopen`;
      L2.o.visible = nLo > 0; L2.o.position.set(14.2, 3.8, half + 15); L2.d.textContent = `${a.fleet?.trucks || 0} tipper lorries · ${a.fleet?.trips || 0} trips`;
      const dec = lastDecision, side = dec?.approach.side.id === 'south' ? -1 : 1, waiting = dec?.best?.id === 'wait' || dec?.best?.id === 'daylight';
      exc.forEach((e, i) => { e.position.z = side * (half + 4.5 + i * .5); e.userData.yaw = side > 0 ? 0 : Math.PI; e.rotation.y = e.userData.yaw; if (waiting) e.visible = false; });
      lorries.forEach((l, i) => { l.position.z = side * (half + 12 + i * 6.5); l.rotation.y = side > 0 ? 0 : Math.PI; });
      L1.o.position.z = side * (half + 4.5); L2.o.position.z = side * (half + 15); if (waiting) L1.o.visible = false;
      arrows.forEach((ar, i) => { ar.visible = deployed; ar.position.set(15.6, .92, side * (half + 22 + i * 3)); ar.rotation.y = side > 0 ? 0 : Math.PI; });
      L3.o.visible = deployed; L3.o.position.set(15.6, 2.6, side * (half + 30)); L3.d.textContent = dec ? `Approach: ${dec.approach.side.name} · outer lane` : 'Safe approach';
      stage.visible = deployed; stage.position.set(14.15, .95, side * Math.min(55, half + Math.min(dec?.approach.stagingM || 50, 45)));
      L6.o.visible = deployed; L6.o.position.copy(stage.position).y += 2.4; L6.d.textContent = `Staging area · ${dec?.approach.stagingM || 50} m from the toe`;
      look.visible = deployed; look.position.set(18.2, .9, 0); L7.o.visible = deployed; L7.o.position.set(18.2, 3.6, 0);
      L8.o.visible = deployed && !!dec; L8.o.position.set(14.15, 5.4, 0);
      hazardKits(dec, deployed, side, half, waiting);
      const nAmb = deployed ? Math.min(3, a.fleet?.ambulances || 0) : 0;
      Object.assign(anim, { side, half, stageZ: Math.min(55, half + Math.min(dec?.approach.stagingM || 50, 45)), waiting, nAmb, nLo });
      ambs.forEach((m, i) => { m.visible = i < nAmb; m.position.x = 16.9; m.rotation.y = side > 0 ? 0 : Math.PI; });
      if (dec) { L8.d.textContent = waiting ? (dec.conditions.hazards.includes('tsunami') ? '⏸ EVACUATED – waiting for the official tsunami all-clear' : '⏸ WAITING – no entry until the site is stable') : '✅ ' + dec.best.name; L8.d.className = 'lbl keep rsL ' + (waiting ? 'bad' : 'ok'); }
    }
    T.onFrame(dt => {
      if (!rgrp.visible) return; rtime += dt;
      zoneMat.opacity = .18 + .12 * Math.sin(rtime * 4);
      beaconMat.emissiveIntensity = Math.sin(rtime * 10) > 0 ? 6 : 0;
      exc.forEach((e, i) => { if (!e.visible) return; const ph = rtime * .9 + i; e.userData.boomPivot.rotation.x = -.25 + .25 * Math.sin(ph); e.userData.arm.rotation.x = .6 + .5 * Math.sin(ph + 1); e.rotation.y = (e.userData.yaw || 0) + .35 * Math.sin(ph * .5); });
      // lorries shuttle debris between the excavators and the staging area; ambulances drive in, load, drive out (waiting = parked)
      const sd = anim.side, near = anim.half + 10, far = anim.stageZ + 6;
      lorries.forEach((l, i) => { if (!l.visible) return; const u = (Math.sin(rtime * .25 + i * 2.1) + 1) / 2; l.position.z = sd * (near + u * (far - near) + i * 3); });
      lbR.emissiveIntensity = Math.sin(rtime * 12) > 0 ? 5 : 0; lbB.emissiveIntensity = Math.sin(rtime * 12) > 0 ? 0 : 5;
      ambs.forEach((m, i) => { if (!m.visible) return;
        if (anim.waiting) { m.position.z = sd * (anim.stageZ + 4 + i * 5.5); return; }
        const cyc = (rtime * .06 + i / 3) % 1, edge = anim.half + 7, park = anim.stageZ + 4 + i * 5.5;
        const u = cyc < .35 ? cyc / .35 : cyc < .55 ? 1 : cyc < .9 ? 1 - (cyc - .55) / .35 : 0;   // in → load → out → staging
        m.position.z = sd * (park + (edge - park) * (u * u * (3 - 2 * u))); });
      arrows.forEach((ar, i) => { ar.material.opacity = .35 + .5 * Math.max(0, Math.sin(rtime * 4 - i * .7)); });
    });

    // ---- read-out ----
    const spark = ui('#slSpark'), sg = spark.getContext('2d');
    function paintOut(){
      const S = run.S, o = ui('#slOut');
      if (!S){ o.innerHTML = '<span class="mute">Choose weather and hazards (any combination), then <b>Apply now</b> or <b>▶ Run storm</b>. Everything shown is a simulation.</span>'; sg.clearRect(0, 0, spark.width, spark.height); return; }
      const r = sensorsOf(S), lvl = T.level(), faults = Object.keys(S.faults).filter(k => S.faults[k]);
      o.innerHTML = `<div class="slKpis">
        <div><small>Sim time</small><b>${fmtMin(S.t)}</b></div>
        <div><small>Rainfall</small><b>${Math.round(S.mm)} mm/h</b></div>
        <div><small>Saturation</small><b>${Math.round(S.m * 100)}%</b></div>
        <div class="${S.fos < 1 ? 'bad' : S.fos < 1.3 ? 'mid' : 'good'}"><small>Factor of Safety</small><b>${S.fos.toFixed(2)}</b></div>
        <div class="lv ${lvl}"><small>System level</small><b>${String(lvl).replace('_', ' ')}</b></div></div>
        <div class="slSens">Sensors (simulated): soil ${r.soil ?? 'FAULT'}% · rain plate ${r.rain}% · tilt ${r.tilt ?? 'FAULT'}° · vibration ${r.vib ?? 'FAULT'}/60 s${S.kh ? ` · quake kh ${S.kh.toFixed(2)}` : ''}</div>
        ${faults.includes('soil') ? `<div class="slDeg">⚠ Degraded mode – soil probe FAULT. Virtual moisture ${virtualSoil(S)}% (rain-plate history + weather) keeps the warning rules running.</div>` : ''}
        ${faults.filter(f => f !== 'soil').length ? `<div class="slDeg bad">⚠ ${faults.filter(f => f !== 'soil').join(', ')} sensor FAULT – no substitute; level falls back to UNKNOWN for that rule.</div>` : ''}
        ${S.failed ? `<div class="slFail">🚨 Slope failed at ${fmtMin(S.failT)} (FoS &lt; 1.0)${anyMit() ? ' despite mitigation' : ''}.</div>` : S.physics && S.fos < 1.15 ? '<div class="slDeg">Creep accelerating – failure close.</div>' : ''}`;
      // FoS + saturation chart
      const W = spark.width = spark.clientWidth * devicePixelRatio, H = spark.height = 70 * devicePixelRatio; sg.clearRect(0, 0, W, H);
      if (run.hist.length < 2) return;
      const x = i => i / (run.hist.length - 1) * W, yF = f => H - Math.min(1, Math.max(0, (f - .6) / 1.2)) * H, yM = m => H - m * H;
      sg.strokeStyle = 'rgba(244,63,94,.55)'; sg.setLineDash([4, 4]); sg.beginPath(); sg.moveTo(0, yF(1)); sg.lineTo(W, yF(1)); sg.stroke(); sg.setLineDash([]);
      sg.lineWidth = 2 * devicePixelRatio;
      sg.strokeStyle = '#38bdf8'; sg.beginPath(); run.hist.forEach((h, i) => i ? sg.lineTo(x(i), yM(h.m)) : sg.moveTo(0, yM(h.m))); sg.stroke();
      sg.strokeStyle = '#fbbf24'; sg.beginPath(); run.hist.forEach((h, i) => i ? sg.lineTo(x(i), yF(h.fos)) : sg.moveTo(0, yF(h.fos))); sg.stroke();
    }
    const anyMit = () => Object.values(cfg.mit).some(Boolean);
    function updateMitTable(){
      const rows = [['Dry (m = 0.2)', .2], ['Wet (m = 0.6)', .6], ['Saturated (m = 1)', 1], ['Saturated + quake', 1, .12]];
      ui('#slMitT').innerHTML = '<tr><th>Condition</th><th>No mitigation</th><th>Your design</th></tr>' + rows.map(([n, m, kh]) => {
        const a = fos(m, { kh }), b = fos(m, { ...cfg.mit, kh }), c = v => `<td class="${v < 1 ? 'bad' : v < 1.3 ? 'mid' : 'good'}">${v.toFixed(2)}</td>`;
        return `<tr><td>${n}</td>${c(a)}${c(b)}</tr>`; }).join('');
    }

    // ---- 3D: mitigation measures ----
    const mitG = new THREE.Group(); scene.add(mitG);
    const nailGeo = new THREE.CylinderGeometry(.09, .09, .5, 6), nailMat = new THREE.MeshStandardMaterial({ color: 0x9aa3ad, metalness: .6, roughness: .4 });
    const nailPts = []; for (let x = -9; x <= 7; x += 1.6) for (let z = -12; z <= 12; z += 1.6) nailPts.push([x, z]);
    const nails = new THREE.InstancedMesh(nailGeo, nailMat, nailPts.length); const O = new THREE.Object3D();
    nailPts.forEach(([x, z], i) => { O.position.set(x, T.surfaceY(x, z) + .12, z); O.rotation.set(0, 0, Math.PI / 2 - .55); O.updateMatrix(); nails.setMatrixAt(i, O.matrix); });
    const shot = new THREE.Mesh(new THREE.PlaneGeometry(18, 26, 18, 26), new THREE.MeshStandardMaterial({ color: 0xb8b2a6, roughness: .95, transparent: true, opacity: .45, depthWrite: false, polygonOffset: true, polygonOffsetFactor: -2 }));
    { const p = shot.geometry.attributes.position; for (let i = 0; i < p.count; i++){ const x = p.getX(i) - 1, z = -p.getY(i); p.setXYZ(i, x, T.surfaceY(x, z) + .06, z); } shot.geometry.computeVertexNormals(); }
    const drains = new THREE.Group();
    for (let i = 0; i < 10; i++){ const z = -11 + i * 2.4, x = -2 + (i % 2) * 4, d = new THREE.Mesh(new THREE.CylinderGeometry(.1, .1, 1.6, 8), new THREE.MeshStandardMaterial({ color: 0x0ea5e9, emissive: 0x05324a }));
      d.position.set(x, T.surfaceY(x, z) + .05, z); d.rotation.z = Math.PI / 2 - .55; drains.add(d); }
    const trees = new THREE.Group(), trunkM = new THREE.MeshStandardMaterial({ color: 0x5b3b22 }), crownM = new THREE.MeshStandardMaterial({ color: 0x2f7d32, flatShading: true });
    for (let i = 0; i < 46; i++){ const x = -9 + ((i * 37) % 16), z = -12 + ((i * 53) % 24) + (i % 3) * .4, g = new THREE.Group();
      const tr = new THREE.Mesh(new THREE.CylinderGeometry(.07, .1, 1.4, 6), trunkM); tr.position.y = .7; const cr = new THREE.Mesh(new THREE.ConeGeometry(.55, 1.5, 7), crownM); cr.position.y = 1.9;
      g.add(tr, cr); g.position.set(x, T.surfaceY(x, z), z); g.scale.setScalar(.8 + (i % 4) * .15); trees.add(g); }
    // vetiver: dense clumps of tall, narrow grass on the face (nature-based slope stabilisation)
    const VET_N = 900, vet = new THREE.InstancedMesh(new THREE.ConeGeometry(.16, .9, 5), new THREE.MeshStandardMaterial({ color: 0x8fae3a, roughness: .8, flatShading: true }), VET_N);
    for (let i = 0; i < VET_N; i++){ const x = -10 + ((i * 7919) % 1700) / 100, z = -13 + ((i * 104729) % 2600) / 100;
      O.position.set(x, T.surfaceY(x, z) + .38, z); O.rotation.set((i % 5 - 2) * .06, i, (i % 3 - 1) * .06); O.scale.set(1, .7 + (i % 4) * .15, 1); O.updateMatrix(); vet.setMatrixAt(i, O.matrix); }
    mitG.add(nails, shot, drains, trees, vet);
    function mitigationFX(){ nails.visible = shot.visible = !!cfg.mit.nails; drains.visible = !!cfg.mit.drains; trees.visible = !!cfg.mit.trees; vet.visible = !!cfg.mit.vetiver; }
    mitigationFX();

    // ---- 3D: weep holes discharge muddy water when the slope behind the toe wall is saturated ----
    const WEEP_Z = [], JET_P = 14; for (let z = -27; z <= 27; z += 3) WEEP_Z.push(z);
    const jetPos = new Float32Array(WEEP_Z.length * JET_P * 3), jetGeo = new THREE.BufferGeometry(); jetGeo.setAttribute('position', new THREE.BufferAttribute(jetPos, 3));
    const jets = new THREE.Points(jetGeo, new THREE.PointsMaterial({ color: 0x8a6a45, size: .13, transparent: true, opacity: .85, depthWrite: false })); jets.frustumCulled = false; jets.visible = false; scene.add(jets);
    const holes = new THREE.InstancedMesh(new THREE.CylinderGeometry(.07, .07, .1, 8).rotateZ(Math.PI / 2), new THREE.MeshBasicMaterial({ color: 0x111111 }), WEEP_Z.length);
    WEEP_Z.forEach((z, i) => { O.position.set(10.64, .55, z); O.rotation.set(0, 0, 0); O.scale.set(1, 1, 1); O.updateMatrix(); holes.setMatrixAt(i, O.matrix); }); scene.add(holes);
    const jetL = (() => { const d = document.createElement('div'); d.className = 'lbl keep rsL'; d.textContent = '💧 Weep holes discharging – pore pressure high behind the wall'; const o = new T.CSS2DObject(d); o.position.set(11.4, 2.6, -18); o.visible = false; scene.add(o); return o; })();
    // ---- guardrail damage where a long runout crosses the road ----
    const dent = new THREE.Group(); { const m = new THREE.MeshStandardMaterial({ color: 0xc5ccd3, metalness: .85, roughness: .4 });
      for (let i = 0; i < 4; i++) { const b = new THREE.Mesh(new THREE.BoxGeometry(.06, .32, 2.1), m); b.position.set(17.78 + .35 * Math.sin(i * .9 + .4), 1.25 - i * .08, -3 + i * 2); b.rotation.set(.25 * (i % 2 ? 1 : -1), .3 * (i - 1.5), .5); dent.add(b); }
      const tape = new THREE.Mesh(new THREE.BoxGeometry(.04, .12, 9), new THREE.MeshStandardMaterial({ color: 0xff7a00, emissive: 0x552200 })); tape.position.set(17.5, 1.05, 0); dent.add(tape); }
    dent.visible = false; scene.add(dent);
    const dentL = (() => { const d = document.createElement('div'); d.className = 'lbl keep rsL bad'; d.textContent = 'Guardrail damaged by debris – JKR to replace'; const o = new T.CSS2DObject(d); o.position.set(17.8, 3, 0); o.visible = false; scene.add(o); return o; })();
    T.onFrame((dt, t) => {
      const S = run.S, r = T.reading() || {};
      const wet = S ? S.m : Math.min(1, Math.max(0, ((r.soil ?? 0) - 20) / 75));
      const on = wet >= .8; jets.visible = on; jetL.visible = on;
      if (on) { const k = Math.min(1, (wet - .8) / .2), v0 = .9 + 1.2 * k, tt = (t || performance.now() / 1000);
        let n = 0; for (const z of WEEP_Z) for (let j = 0; j < JET_P; j++) { const age = ((tt * 1.6 + j / JET_P + z * .13) % 1), dx = v0 * age, dy = -.5 * 9.81 * (age * .45) ** 2;
          jetPos[n++] = 10.68 + dx; jetPos[n++] = .55 + dy * 1.2 + .05; jetPos[n++] = z + (j % 3 - 1) * .03; }
        jetGeo.attributes.position.needsUpdate = true; }
      const ro = lastPlanForSync?.runout, broke = !!(S && S.failed && ro && ro.length >= 22);
      dent.visible = broke; dentL.visible = broke;
    });

    // ---- X-ray (Section view): phreatic surface above the slip surface + shear-stress xrArrows along it ----
    const xr = new THREE.Group(); xr.visible = false; xr.renderOrder = 20; scene.add(xr);
    const XS = 40, XZ = 8, wGeo = new THREE.PlaneGeometry(1, 1, XS, XZ), wPos = wGeo.attributes.position;
    const water = new THREE.Mesh(wGeo, new THREE.MeshBasicMaterial({ color: 0x0ea5e9, transparent: true, opacity: .45, side: THREE.DoubleSide, depthTest: false })); water.renderOrder = 21; xr.add(water);
    const xrArrows = []; for (let i = 0; i < 7; i++) { const a = new THREE.Mesh(new THREE.ConeGeometry(.28, 1.2, 10), new THREE.MeshBasicMaterial({ color: 0xef4444, transparent: true, opacity: .9, depthTest: false })); a.renderOrder = 22; xr.add(a); xrArrows.push(a); }
    const xrL = (() => { const d = document.createElement('div'); d.className = 'lbl keep rsL'; const o = new T.CSS2DObject(d); xr.add(o); return { d, o }; })();
    T.onFrame((dt, t) => {
      const on = !!(T.sectionOn && T.sectionOn() && T.slip); xr.visible = on; xrL.o.visible = on; if (!on) return;
      const S = run.S, r = T.reading() || {}, m = S ? S.m : Math.min(1, Math.max(0, ((r.soil ?? 40) - 20) / 75));
      const fos = lastCtx?.fos ?? (S ? S.fos : 1.3), SL = T.slip, x0 = SL.A.x, x1 = SL.B.x;
      for (let j = 0; j <= XZ; j++) for (let i = 0; i <= XS; i++) {
        const x = x0 + (x1 - x0) * i / XS, z = -9 + 18 * j / XZ, g = T.profileY(x), sl = SL.arcY(x);
        wPos.setXYZ(j * (XS + 1) + i, x, sl + Math.max(0, m) * Math.max(0, g - sl) * .92, z);   // phreatic height = m · depth to slip (infinite-slope model)
      }
      wPos.needsUpdate = true; wGeo.computeBoundingSphere();
      const k = Math.min(2.2, 1 / Math.max(.4, fos)), pulse = .85 + .15 * Math.sin((t || 0) * 5);
      xrArrows.forEach((a, i) => { const x = x0 + (x1 - x0) * (i + .5) / xrArrows.length, y = SL.arcY(x), dx = .25, dy = SL.arcY(x + dx) - y;
        a.position.set(x, y, 9.6); const ang = Math.atan2(dy, dx); a.rotation.set(0, 0, ang - Math.PI / 2); a.scale.setScalar(.6 + .7 * k * pulse);
        a.material.color.setHex(fos < 1 ? 0xdc2626 : fos < 1.3 ? 0xf59e0b : 0x22c55e); });
      xrL.o.position.set((x0 + x1) / 2, T.profileY((x0 + x1) / 2) + 3, 9.6);
      xrL.d.innerHTML = `💧 Water table: ${Math.round(m * 100)}% of the slip depth · ➜ shear demand τ/τf = 1/FoS = <b>${(1 / Math.max(.01, fos)).toFixed(2)}</b> (FoS ${fos.toFixed(2)})`;
    });

    // ---- 3D: extra weather (hail, gale, haze, drought) ----
    const HAIL_N = 500, hail = new THREE.InstancedMesh(new THREE.SphereGeometry(.07, 6, 4), new THREE.MeshStandardMaterial({ color: 0xf4f8ff, roughness: .3 }), HAIL_N);
    const LEAF_N = 220, leaves = new THREE.InstancedMesh(new THREE.PlaneGeometry(.18, .1), new THREE.MeshStandardMaterial({ color: 0x4d7c2a, side: THREE.DoubleSide }), LEAF_N);
    hail.frustumCulled = leaves.frustumCulled = false; hail.visible = leaves.visible = false; scene.add(hail, leaves);
    const rnd = (i, k = 0) => { const v = Math.sin(i * 127.1 + k * 311.7) * 43758.5453; return v - Math.floor(v); };
    const wx = { kind: 'clear', k: 1, fog0: null, col0: null };
    function showWeatherFX(kind, k){ wx.kind = kind; wx.k = k; hail.visible = kind === 'hail'; leaves.visible = kind === 'windstorm' || kind === 'storm';
      const mat = T.terrain.material;
      if (kind === 'drought'){ if (!wx.col0 && mat.color){ wx.col0 = mat.color.clone(); mat.color.multiply(new THREE.Color(0xf0dc9a)); } } else restoreGround(); }
    function restoreGround(){ if (wx.col0){ T.terrain.material.color.copy(wx.col0); wx.col0 = null; } }
    function hideWeatherFX(){ hail.visible = leaves.visible = false; wx.kind = 'clear'; restoreGround(); if (wx.fog0 && scene.fog){ scene.fog.color.copy(wx.fog0.c); scene.fog.density = wx.fog0.d; wx.fog0 = null; } }
    let tt = 0;
    T.onFrame((dt, t) => {
      tt += dt;
      if (!SIMX.active) return;
      if (wx.kind === 'windstorm' || wx.kind === 'storm') T.windUniform.value = t * (3 + 2 * wx.k);
      if (hail.visible){ for (let i = 0; i < HAIL_N; i++){ const x = -20 + rnd(i) * 45, z = -25 + rnd(i, 1) * 50, ground = T.surfaceY(x, z), ph = (rnd(i, 2) + tt * .9) % 1;
          O.position.set(x, ground + 28 * (1 - ph) + .07, z); O.scale.setScalar(.7 + rnd(i, 3) * .9); O.updateMatrix(); hail.setMatrixAt(i, O.matrix); } hail.instanceMatrix.needsUpdate = true; }
      if (leaves.visible){ for (let i = 0; i < LEAF_N; i++){ const ph = (rnd(i) + tt * (.25 + .2 * wx.k)) % 1, z = -30 + ph * 60, x = -16 + rnd(i, 1) * 34;
          O.position.set(x + Math.sin(tt * 3 + i) * 1.2, T.surfaceY(x, z) + 1 + rnd(i, 2) * 7 + Math.sin(tt * 5 + i) * .6, z); O.rotation.set(tt * 6 + i, tt * 4 + i, tt * 5); O.scale.setScalar(1); O.updateMatrix(); leaves.setMatrixAt(i, O.matrix); }
        leaves.instanceMatrix.needsUpdate = true; }
      if (scene.fog && (wx.kind === 'haze' || wx.kind === 'fog')){
        if (!wx.fog0) wx.fog0 = { c: scene.fog.color.clone(), d: scene.fog.density ?? 0 };
        scene.fog.color.setHex(wx.kind === 'haze' ? 0xb8a27c : 0xcfd6dc); if ('density' in scene.fog) scene.fog.density = (wx.kind === 'haze' ? .018 : .03) * Math.min(1.4, wx.k);
        if (wx.kind === 'haze') scene.background?.isColor && scene.background.setHex(0xc2ad86);
      } else if (wx.fog0 && scene.fog){ scene.fog.color.copy(wx.fog0.c); if ('density' in scene.fog) scene.fog.density = wx.fog0.d; wx.fog0 = null; }
      pulseRings(dt);
    });

    // ---- tools: rain brush, seismic pulse, sensor fault ----
    const ray = new THREE.Raycaster(), ndc = new THREE.Vector2(), el = T.renderer.domElement;
    let tool = '', painting = false;
    uis('[data-tool]').forEach(b => b.onclick = () => { tool = tool === b.dataset.tool ? '' : b.dataset.tool; uis('[data-tool]').forEach(x => x.classList.toggle('on', x.dataset.tool === tool));
      T.controls.enabled = !tool; el.style.cursor = tool ? 'crosshair' : ''; ui('#slToolNote').textContent = toolNote(tool); });
    const hit = e => { const r = el.getBoundingClientRect(); ndc.set((e.clientX - r.left) / r.width * 2 - 1, -(e.clientY - r.top) / r.height * 2 + 1); ray.setFromCamera(ndc, T.camera); return ray.intersectObject(T.terrain, false)[0]?.point; };
    const ensureRun = () => { if (!run.S) startRun(); return run.S; };
    const drops = [];
    el.addEventListener('pointerdown', e => { if (!tool || !box.classList.contains('open')) return; const p = hit(e); if (!p) return; e.stopPropagation();
      if (tool === 'brush'){ painting = true; brushAt(p); }
      if (tool === 'quake') seismic(p);
      if (tool === 'fault') faultAt(p);
    }, true);
    el.addEventListener('pointermove', e => { if (tool === 'brush' && painting){ const p = hit(e); if (p) brushAt(p); } });
    addEventListener('pointerup', () => painting = false);
    const dropGeo = new THREE.CircleGeometry(1.1, 20).rotateX(-Math.PI / 2), dropMat = new THREE.MeshBasicMaterial({ color: 0x2563eb, transparent: true, opacity: .32, depthWrite: false });
    function brushAt(p){ const S = ensureRun(); const onSlope = p.x > -13 && p.x < 9.5; S.brushMm = Math.min(160, S.brushMm + (onSlope ? 14 : 4)); S.m = Math.min(1, S.m + (onSlope ? .006 : .001));
      const d = new THREE.Mesh(dropGeo, dropMat); d.position.set(p.x, p.y + .05, p.z); scene.add(d); drops.push(d); if (drops.length > 80) scene.remove(drops.shift()); apply(); }
    const rings = [];
    function seismic(p){ const S = ensureRun(), mag = +ui('#slMag').value; S.pulse = 6; S.pulseVib = mag;
      const ring = new THREE.Mesh(new THREE.RingGeometry(.8, 1.1, 48).rotateX(-Math.PI / 2), new THREE.MeshBasicMaterial({ color: mag >= 80 ? 0xf43f5e : mag >= 40 ? 0xf59e0b : 0x22c55e, transparent: true, opacity: .9, depthWrite: false }));
      ring.position.set(p.x, p.y + .15, p.z); scene.add(ring); rings.push({ ring, t: 0 });
      ui('#slToolNote').textContent = mag < 40 ? `Pulse ${mag}/60 s – classified as traffic / footsteps → filtered (no alarm).` : mag < 80 ? `Pulse ${mag}/60 s – tremor → WARNING.` : `Pulse ${mag}/60 s – strong shaking → HIGH RISK if rain ≥ 70%; pseudo-static load lowers FoS.`;
      apply(); }
    function pulseRings(dt){ for (let i = rings.length - 1; i >= 0; i--){ const r = rings[i]; r.t += dt; r.ring.scale.setScalar(1 + r.t * 14); r.ring.material.opacity = Math.max(0, .9 - r.t / 2.2); if (r.t > 2.2){ scene.remove(r.ring); rings.splice(i, 1); } } }
    const SENS = { S1: 'rain', S2: 'soil', S3: 'tilt', S4: 'vib' };
    function faultAt(p){ const S = ensureRun(); let best = null, bd = 6;
      for (const [id, ch] of Object.entries(SENS)){ const q = T.SPOS[id]; if (!q) continue; const d = Math.hypot(q.x - p.x, q.z - p.z); if (d < bd){ bd = d; best = ch; } }
      if (!best){ ui('#slToolNote').textContent = 'Click closer to a sensor (S1 rain plate, S2 soil probe, S3 tilt, S4 vibration).'; return; }
      S.faults[best] = !S.faults[best]; ui('#slToolNote').textContent = `${best} sensor ${S.faults[best] ? 'FAULT injected' : 'restored'}.`; apply(); }
    ui('#slClearFx').onclick = () => { drops.splice(0).forEach(d => scene.remove(d)); if (run.S){ run.S.faults = {}; run.S.brushMm = 0; apply(); } };

    // ---- Monte Carlo benchmark (same rules as live) ----
    ui('#slBench').onclick = () => {
      const N = +ui('#slBenchN').value, rows = [], weathers = ['drizzle', 'rain', 'heavy_rain', 'storm', 'windstorm', 'cloudy', 'clear'];
      let tp = 0, fn = 0, fp = 0, tn = 0, leadW = [], leadH = [];
      for (let i = 0; i < N; i++){
        const w = weathers[Math.floor(Math.random() * weathers.length)], quake = Math.random() < .18, inten = .4 + Math.random() * 1.1;
        const S = newState({ weather: w, hz: quake ? ['earthquake'] : [], intensity: inten, physics: true, mit: cfg.mit, m0: .1 + Math.random() * .35 });
        const aiMiss = Math.random() < .12, aiLow = Math.random() < .2, aiFalse = Math.random() < .03;
        let tW = null, tH = null;
        for (let k = 0; k < 120; k++){
          stepState(S, 2); S.rainHist += (S.mm - 4) / 3;
          const r = sensorsOf(S); let lvl = T.ruleLevel(r);
          if (S.failed && !aiMiss && S.t - S.failT >= 2){ const a = T.cameraAssess({ relevant: true, situation: 'slide', weather: 'rain', confidence: aiLow ? 'low' : 'high' }, null, 0, NaN); if (a.hazard) lvl = 'HIGH_RISK'; else if (lvl === 'NORMAL') lvl = 'WARNING'; }
          if (aiFalse && k === 30 && lvl === 'NORMAL') lvl = 'WARNING';
          if (tW == null && (lvl === 'WARNING' || lvl === 'HIGH_RISK')) tW = S.t;
          if (tH == null && lvl === 'HIGH_RISK') tH = S.t;
        }
        const truth = S.failed;
        if (truth && tH != null) tp++; else if (truth) fn++; else if (tH != null) fp++; else tn++;
        if (truth && tW != null) leadW.push(S.failT - tW); if (truth && tH != null) leadH.push(S.failT - tH);
        rows.push([i + 1, w, inten.toFixed(2), quake ? 1 : 0, truth ? 1 : 0, S.failT ?? '', tW ?? '', tH ?? '', S.fos.toFixed(3), aiMiss ? 1 : 0, aiLow ? 1 : 0]);
      }
      const avg = a => a.length ? (a.reduce((x, y) => x + y, 0) / a.length).toFixed(1) : '–', pct = (a, b) => b ? (100 * a / b).toFixed(1) + '%' : '–';
      ui('#slBenchOut').innerHTML = `<table class="slT"><tr><th>Runs</th><td>${N}</td><th>Slope failures</th><td>${tp + fn}</td></tr>
        <tr><th>Detected (HIGH RISK)</th><td>${pct(tp, tp + fn)}</td><th>Missed</th><td>${fn}</td></tr>
        <tr><th>False alarms</th><td>${pct(fp, fp + tn)} (${fp})</td><th>Correct quiet</th><td>${tn}</td></tr>
        <tr><th>WARNING lead time</th><td>${avg(leadW)} min</td><th>HIGH RISK lead time</th><td>${avg(leadH)} min</td></tr></table>
        <p class="mute">Lead time = minutes between the alert and the simulated failure (negative = alert came after). Mitigation used: ${anyMit() ? Object.keys(cfg.mit).filter(k => cfg.mit[k]).join(', ') : 'none'}. AI misses 12% and is unsure 20% of the time in these runs.</p>`;
      const csv = [['run', 'weather', 'intensity', 'earthquake', 'failed', 'fail_min', 'warning_min', 'high_min', 'final_fos', 'ai_missed', 'ai_low_conf'], ...rows].map(r => r.join(',')).join('\n');
      const a = ui('#slBenchCsv'); a.hidden = false; a.href = URL.createObjectURL(new Blob([csv], { type: 'text/csv' })); a.download = `smartslope_benchmark_${new Date().toISOString().slice(0, 19).replace(/[:T]/g, '-')}.csv`;
    };

    // ---- 60-second monsoon challenge ----
    const chal = { on: false, closed: false, closeT: null, tick: null };
    ui('#slChal').onclick = () => {
      Object.assign(cfg, { weather: 'storm', hz: [], intensity: 1.1 + Math.random() * .4, physics: true }); paintChips();
      chal.on = true; chal.closed = false; chal.closeT = null; ui('#slClose').disabled = false; ui('#slChalOut').textContent = 'Storm building… watch the Factor of Safety and the sensors. Close the road BEFORE the slope fails – but not too early.';
      startRun(); run.S.m = .3;
      chal.tick = S => {
        if (!chal.on) return;
        ui('#slTimer').textContent = `${Math.max(0, 60 - Math.round(S.t / 2))} s`;
        if (S.failed || S.t >= 120) endChallenge(S);
      };
    };
    ui('#slClose').onclick = () => { if (!chal.on || !run.S) return; chal.closed = true; chal.closeT = run.S.t; ui('#slClose').disabled = true; ui('#slChalOut').textContent = `Road closed at ${fmtMin(run.S.t)} (FoS ${run.S.fos.toFixed(2)}). Waiting…`; apply(); };
    function endChallenge(S){
      chal.on = false; chal.tick = null; ui('#slClose').disabled = true;
      const cars = 2 + Math.floor(Math.random() * 3);
      let score = 0, msg;
      if (S.failed && chal.closed){ const lead = S.failT - chal.closeT; score = 1000 + Math.round(lead * 12); msg = `✅ Zero casualties. Lead time ${Math.round(lead)} min.`; }
      else if (S.failed){ score = -500 * cars; msg = `❌ Road was open when the slope failed – ${cars} vehicles in the runout zone.`; }
      else if (chal.closed){ const early = S.fos > 1.3; score = early ? 200 : 600; msg = early ? '⚠ No failure – closure was a false alarm (closed while FoS > 1.3).' : 'No failure this time – precautionary closure was reasonable.'; }
      else { score = 800; msg = 'No failure and road stayed open – correct call.'; }
      ui('#slChalOut').innerHTML = `<b>Score ${score}</b> · ${msg}`;
    }

    paintOut(); paintRescue();
    // ---- helpers ----
    function intensityName(v){ return v < .5 ? 'Light' : v < .9 ? 'Moderate' : v < 1.2 ? 'Severe' : 'Extreme'; }
    function fmtMin(m){ return m < 60 ? Math.round(m) + ' min' : Math.floor(m / 60) + ' h ' + Math.round(m % 60) + ' min'; }
    function toolNote(t){ return t === 'brush' ? 'Drag over the hillside to spray rain on it – saturation rises and the FoS falls.' : t === 'quake' ? 'Click the terrain to send a vibration pulse. Set its strength first.' : t === 'fault' ? 'Click near a sensor to break it (click again to repair).' : 'Pick a tool, then use the 3D view. Orbiting is paused while a tool is active.'; }
  }

  function html(){
    return `<div class="slHead"><b>🌪 Disaster &amp; weather simulator</b><span class="slSite">📍 ${SITE.name} · ${SITE.detail}</span><button class="slClose" aria-label="Close">✕</button></div>
    <div class="slTabs"><button data-p="sc" class="on">Scenario</button><button data-p="mi">Mitigation</button><button data-p="to">Tools</button><button data-p="be">Benchmark</button><button data-p="ch">Challenge</button><button data-p="rs">🚑 Response</button></div>
    <div class="slPane" data-p="sc">
      <label class="slRow">Ready-made combination <select id="slPreset"><option value="">Choose…</option></select></label><p id="slNote" class="mute"></p>
      <div class="slLbl">Weather</div><div id="slWeather" class="slChips"></div>
      <div class="slLbl">Hazards – pick any number (combinations allowed)</div><div id="slHaz" class="slChips"></div>
      <div class="slRow"><span>Intensity</span><input id="slInt" type="range" min=".3" max="1.5" step=".05" value="1"><output id="slIntO"></output></div>
      <div class="slRow"><span>People / vehicles on road</span><input id="slPeople" type="number" min="0" max="12" value="0"><input id="slCars" type="number" min="0" max="6" value="0"></div>
      <label class="slChk"><input id="slPhys" type="checkbox" checked> Let physics decide: rain → saturation → Factor of Safety → landslide when FoS &lt; 1</label>
      <div class="slBtns"><button id="slApply">Apply now</button><button id="slRun" class="go">▶ Run storm (1 s = 2 min)</button><button id="slStop">■ Stop &amp; reset</button></div>
    </div>
    <div class="slPane" data-p="mi" hidden>
      <p class="mute">Engineering what-if: toggle measures and see the Factor of Safety change (infinite slope, c′ ${SOIL.c} kPa, φ′ ${SOIL.phi}°, depth ${SOIL.z} m, slope ${SOIL.beta}°).</p>
      ${Object.entries(MIT).map(([k, m]) => `<label class="slChk"><input type="checkbox" data-m="${k}"> ${m.label}</label>`).join('')}
      <table id="slMitT" class="slT"></table><p class="mute">FoS ≥ 1.3 stable (green) · 1.0–1.3 marginal (amber) · &lt; 1.0 fails (red). Values are for teaching and comparison, not design.</p>
    </div>
    <div class="slPane" data-p="to" hidden>
      <div class="slBtns"><button data-tool="brush">💧 Rain brush</button><button data-tool="quake">〰 Seismic pulse</button><button data-tool="fault">⚡ Sensor fault</button><button id="slClearFx">Clear</button></div>
      <div class="slRow"><span>Pulse strength (/60 s)</span><input id="slMag" type="range" min="10" max="120" value="60"></div>
      <p id="slToolNote" class="mute">Pick a tool, then use the 3D view. Orbiting is paused while a tool is active.</p>
    </div>
    <div class="slPane" data-p="be" hidden>
      <p class="mute">Runs many random storms and earthquakes through the physics model and the SAME warning rules + camera logic used live, then scores the system.</p>
      <div class="slBtns"><select id="slBenchN"><option>50</option><option selected>100</option><option>200</option></select><button id="slBench" class="go">Run Monte Carlo test</button><a id="slBenchCsv" hidden>⤓ CSV</a></div>
      <div id="slBenchOut"></div>
    </div>
    <div class="slPane" data-p="ch" hidden>
      <p class="mute">Emergency Commander: a monsoon storm escalates for 60 seconds. Close the road before the slope fails (zero casualties) but avoid false alarms.</p>
      <div class="slBtns"><button id="slChal" class="go">▶ Start challenge</button><button id="slClose" class="danger" disabled>⛔ CLOSE ROAD NOW</button><b id="slTimer"></b></div>
      <p id="slChalOut"></p>
    </div>
    <div class="slPane" data-p="rs" hidden>
      <div class="slSync" id="rsSync">🔗 Same settings and numbers as the Flutter “Prevention &amp; Rescue Lab” – change either one.</div>
      <div class="slAB slAB3"><button data-sc="live" class="on">Live incident</button><button data-sc="warning">Assume WARNING</button><button data-sc="failure">Assume slope failure</button></div>
      <div class="slAB"><button id="rsOn" class="on">✅ With SmartSlope</button><button id="rsOff">⛔ Without (unmonitored)</button></div>
      <div class="slLbl">SmartSlope safety layers</div>
      <label class="slChk"><input type="checkbox" data-ly="forecast" checked> 10-min forecast (gives the lead time)</label>
      <label class="slChk"><input type="checkbox" data-ly="barrier" checked> Barrier + red light</label>
      <label class="slChk"><input type="checkbox" data-ly="siren" checked> Voice siren (pedestrians)</label>
      <label class="slChk"><input type="checkbox" data-ly="v2x" checked> V2X / navigation detour</label>
      <div class="slRow"><span>Traffic (vehicles/h)</span><input id="rsFlow" type="range" min="60" max="1200" step="20" value="360"><output id="rsFlowO">360</output></div>
      <div class="slRow"><span>Speed (km/h)</span><input id="rsSpeed" type="range" min="30" max="90" step="5" value="50"><output id="rsSpeedO">50</output></div>
      <div class="slRow"><span>Pedestrians nearby</span><input id="rsPed" type="number" min="0" max="12" value="2"><small id="rsPedNote" class="mute"></small></div>
      <label class="slChk"><input type="checkbox" id="rsDeploy" checked> Show rescue deployment in 3D after a failure</label>
      <div class="slLbl">Incident to simulate – any weather, any hazard combination</div>
      <label class="slRow">Ready-made <select id="rsPreset"><option value="">Custom (use the chips below)</option></select></label>
      <div class="slRow"><span>Weather</span><select id="rsWeather"></select></div>
      <div id="rsHaz" class="slChips"></div>
      <div class="slBtns"><button id="rsDemo" class="go">▶ Run this incident (A/B)</button><button id="rsLive">■ Stop &amp; back to LIVE</button></div>
      <div class="slBtns"><button id="rsFromLive" class="go off">🎬 Simulate the rescue for the REAL incident now</button></div><p id="rsFromLiveNote" class="mute">Becomes available when the sensors or the camera AI detect an incident in LIVE.</p>
      <div id="rsOut"></div>
      <div class="slLbl" style="margin-top:12px">🧭 Incident decision support – hazards and weather come from the incident itself; enter what responders report</div>
      <div class="slRow"><span>People trapped</span><input id="dsTrapped" type="number" min="0" max="30" value="0"><small class="mute">auto from the camera / A/B estimate when left at 0</small></div>
      <div class="slRow"><span>Minutes since the event</span><input id="dsSince" type="range" min="0" max="360" step="10" value="0"><output id="dsSinceO">0</output></div>
      <div class="slRow"><span>Available: SAR / excavators / ambulances</span><input id="dsSar" type="number" min="0" max="200" value="20"><input id="dsExc" type="number" min="0" max="10" value="2"><input id="dsAmb" type="number" min="0" max="20" value="2"></div>
      <div class="slRow"><span>Passable road ends</span><select id="dsPass"><option value="both">Both ends</option><option value="north">North only</option><option value="south">South only</option></select></div>
      <label class="slChk"><input type="checkbox" id="dsDetour" checked> A detour route exists</label>
      <label class="slChk"><input type="checkbox" id="dsRain"> Still raining (auto – tick/untick only to override)</label>
      <div class="slBtns"><button id="dsAiBtn" class="go">🤖 Ask AI for the best rescue plan</button><button id="dsReport">📄 JKR / MBPP inspection report</button></div>
      <div id="dsAi" class="dsAi" hidden></div>
      <div id="dsOut"></div>
      <details class="mute"><summary>Model assumptions</summary><div id="rsAss"></div></details>
    </div>
    <div id="slOut" class="slOut" aria-live="polite"></div><canvas id="slSpark" height="70" aria-label="Factor of Safety (amber) and saturation (blue) over time"></canvas>
    <div class="slLegend"><span style="color:#fbbf24">━ Factor of Safety</span> <span style="color:#38bdf8">━ Saturation</span> <span style="color:#f43f5e">┅ FoS = 1</span></div>`;
  }

  function injectCss(){
    const css = `#simlab{position:absolute;left:214px;top:calc(var(--topH,44px) + 20px);width:min(470px,calc(100% - var(--rail,300px) - 250px));min-width:300px;max-height:calc(100% - var(--topH,44px) - 100px);overflow:auto;padding:12px;display:none;z-index:7;font-size:12.5px}
    #simlab.open{display:block}.primeBtn{background:linear-gradient(90deg,#6d28d9,#2563eb)!important;color:#fff!important;font-weight:700}
    .slHead{display:flex;flex-wrap:wrap;align-items:center;gap:4px 8px;margin-bottom:8px}.slHead b{font-size:14px}.slSite{font-size:11px;color:var(--mute);flex:1 1 100%}.slClose{position:absolute;right:10px;top:8px;width:auto!important}
    .slTabs{display:flex;gap:4px;margin-bottom:8px;flex-wrap:wrap}.slTabs button{width:auto!important;padding:4px 9px;font-size:11.5px}.slTabs button.on{background:var(--accent);color:#fff}
    .slChips{display:flex;flex-wrap:wrap;gap:4px;margin:4px 0 8px}.slChips button{width:auto!important;padding:3px 8px;font-size:11px;border-radius:999px}.slChips button.on{background:#2563eb;color:#fff;border-color:#2563eb}
    #slHaz button.on{background:#b4233a;border-color:#b4233a}.slLbl{font-weight:700;font-size:11px;margin-top:4px;color:var(--mute);text-transform:uppercase;letter-spacing:.04em}
    .slRow{display:flex;align-items:center;gap:8px;margin:5px 0}.slRow>span{flex:0 0 150px}.slRow input[type=range]{flex:1}.slRow input[type=number]{width:60px}.slRow select{flex:1}
    .slChk{display:flex!important;gap:6px;align-items:flex-start;margin:4px 0}.slChk input{width:auto!important;margin-top:2px}
    .slBtns{display:flex;flex-wrap:wrap;gap:5px;margin:6px 0}.slBtns button,.slBtns select,.slBtns a{width:auto!important;padding:5px 10px}.slBtns .on{background:var(--accent);color:#fff}
    .go{background:#16a34a!important;color:#fff!important}.go.off{background:#94a3b8!important}.danger{background:#dc2626!important;color:#fff!important;font-weight:800}
    .slOut{margin-top:8px}.slKpis{display:grid;grid-template-columns:repeat(5,1fr);gap:4px}.slKpis div{background:#0000000f;border-radius:8px;padding:5px;text-align:center}.slKpis small{display:block;font-size:9.5px;color:var(--mute)}
    .slKpis b{font-size:13px}.good b,td.good{color:#16a34a}.mid b,td.mid{color:#d97706}.bad b,td.bad{color:#dc2626}.lv.HIGH_RISK b{color:#dc2626}.lv.WARNING b{color:#d97706}
    .slSens{font-size:11px;color:var(--mute);margin:6px 0}.slDeg{background:#fffbeb;color:#78470a;border-radius:8px;padding:5px 8px;margin:4px 0;font-size:11.5px}.slDeg.bad{background:#fff1f2;color:#7f1d2d}
    .slFail{background:#b4233a;color:#fff;border-radius:8px;padding:6px 8px;font-weight:700;margin:4px 0}#slSpark{width:100%;height:70px;display:block;margin-top:6px}
    .slLegend{font-size:10.5px;display:flex;gap:10px}.slT{width:100%;border-collapse:collapse;font-size:11.5px;margin:6px 0}.slT td,.slT th{border-bottom:1px solid var(--line);padding:3px 5px;text-align:left}
    .mute{color:var(--mute);font-size:11.5px}#slTimer{font-size:18px;margin-left:auto}
    .slSync{font-size:11.5px;background:#eef2ff;border:1px solid #c7d2fe;border-radius:8px;padding:5px 8px;margin-bottom:6px}.slAB.slAB3{grid-template-columns:1fr 1fr 1fr}.slAB3 button{font-size:11.5px!important}
    .slAB,.rsAB{display:grid;grid-template-columns:1fr 1fr;gap:6px;margin:6px 0}.slAB button{width:100%!important;font-weight:700}.slAB button.on{background:var(--accent);color:#fff}
    .rsCard{border-radius:10px;padding:8px;display:flex;flex-direction:column;gap:1px;border:2px solid var(--line)}.rsCard .big{font-size:24px;font-weight:800}.rsCard small{font-size:10.5px;color:var(--mute)}
    .rsCard.bad{border-color:#dc2626;background:#fff1f2}.rsCard.good{border-color:#16a34a;background:#f0fdf4}.rsCard.dim{opacity:.7}.rsCard.bad .big{color:#dc2626}.rsCard.good .big{color:#16a34a}
    .rsSaved{background:#ecfdf5;color:#065f46;border-radius:8px;padding:6px 8px;font-size:11.5px}.rsAct{margin:6px 0 6px 16px;padding:0;font-size:11.5px}.rsTier{font-weight:700;font-size:12px;margin:4px 0}
    .rsGrid{display:grid;grid-template-columns:repeat(auto-fit,minmax(150px,1fr));gap:6px}.rsGrid .slT{margin:0}
    .dsEv{margin:6px 0;border-radius:10px;overflow:hidden;border:2px solid #cbd5e1;background:#0f172a}.dsEv img{display:block;width:100%;aspect-ratio:4/3;object-fit:cover}.dsEv figcaption{font-size:11px;padding:5px 8px;color:#e2e8f0}.dsEv.live{border-color:#dc2626}.dsEv.sim{border-color:#f59e0b}.dsEv.sim figcaption{background:#78350f}.dsEv.live figcaption{background:#7f1d1d}.dsEv.none{font-size:11.5px;padding:6px 8px;color:#475569;background:#f1f5f9;border-style:dashed}
    .dsAi{font-size:12px;background:#f5f3ff;border:1px solid #ddd6fe;border-radius:10px;padding:8px 10px;margin:6px 0}.dsAi ol,.dsAi ul{margin:4px 0 4px 18px;padding:0}.dsAi .ok{color:#15803d}.dsAi .warn{color:#b45309}.dsAi .tri{background:#fff;border-radius:6px;padding:5px 7px;margin:5px 0}
    .ipT td:not(:first-child),.ipT th:not(:first-child){text-align:right}.ipT tr.tot td{font-weight:800;border-top:2px solid #cbd5e1}.dr{font-size:12px;border-radius:8px;padding:6px 8px;background:#f8fafc;border:1px solid #e2e8f0}.dr.good{background:#f0fdf4}.dr.fair{background:#fffbeb}.dr.poor{background:#fef2f2}.dr .ticket{margin-top:5px;background:#fff;border:1px dashed #f59e0b;border-radius:6px;padding:5px 7px}
    .dsDet{font-size:11.5px;border-radius:8px;padding:6px 8px;margin:6px 0;background:#fef2f2;border:1px solid #fecaca}.dsDet.none{background:#f0fdf4;border-color:#bbf7d0}.dsDet ul{margin:3px 0 0 16px;padding:0}
    .dsHead{border-radius:8px;padding:6px 8px;background:#f1f5f9;margin:6px 0;font-size:11.5px}.dsHead.bad{background:#fff1f2;color:#7f1d2d}.dsHead.mid{background:#fffbeb;color:#78470a}
    .dsT td,.dsT th{font-size:11px;vertical-align:top}.dsT tr.best{background:#ecfdf5;font-weight:700}.dsT tr.no{color:var(--mute)}.dsT small{font-weight:400}
    .dsBest{background:#ecfdf5;color:#065f46;border-radius:8px;padding:6px 8px;margin:6px 0;font-size:12px}.dsBest ul{margin:4px 0 0 16px;padding:0}.dsAp{font-size:11.5px;line-height:1.45}
    .lbl.rsL{background:#0f172a;color:#fff}.lbl.rsL.ok{background:#14532d}.lbl.rsL.bad{background:#7f1d1d}
    body.compact #simlab{display:none!important}`;
    const s = document.createElement('style'); s.textContent = css; document.head.append(s);
  }

  const start = () => { if (window.SmartSlopeTwin && !window.__simlabStarted) { window.__simlabStarted = true; init(window.SmartSlopeTwin); } };
  if (window.SmartSlopeTwin) start(); else window.addEventListener('smartslope-twin-api', start, { once: true });
})();
