// Camera -> twin decision rules (web/live_camera.js). Run: node --test test/camera_decision.test.cjs
const test = require('node:test'), assert = require('node:assert'), fs = require('node:fs'), vm = require('node:vm'), path = require('node:path');
const ctx = {}; vm.createContext(ctx);
vm.runInContext(fs.readFileSync(path.join(__dirname, '../web/live_camera.js'), 'utf8') + ';this.cameraDecision=cameraDecision;this.cameraFresh=cameraFresh;', ctx);
const { cameraDecision, cameraFresh } = ctx, t0 = Date.parse('2026-12-06T10:00:00Z');
const v = o => ({ relevant: true, situation: 'clear', weather: 'clear', surface_crack_or_shift: false, mud_runoff_detected: false, ...o });

test('flood or slide photo closes the road on its own', () => {
  assert.strictEqual(cameraDecision(v({ situation: 'flood' }), null, t0, NaN), 'flood');
  assert.strictEqual(cameraDecision(v({ situation: 'slide' }), null, t0, NaN), 'slide');
});
test('unrelated or unassessed images can never trigger', () => {
  assert.strictEqual(cameraDecision({ relevant: false, situation: 'flood' }, null, t0, NaN), '');
  assert.strictEqual(cameraDecision(undefined, null, t0, NaN), '');
});
test('crack/shift needs tilt >= 5 deg within 15 s', () => {
  const p = v({ surface_crack_or_shift: true });
  assert.strictEqual(cameraDecision(p, { tilt: 5.2 }, t0, t0 + 10000), 'slide');
  assert.strictEqual(cameraDecision(p, { tilt: 4.9 }, t0, t0 + 10000), '');
  assert.strictEqual(cameraDecision(p, { tilt: 6 }, t0, t0 + 20000), '');
});
test('mud runoff needs rain >= 70 % and vibration >= 80 within 15 s', () => {
  const p = v({ mud_runoff_detected: true });
  assert.strictEqual(cameraDecision(p, { rain: 70, vib: 80 }, t0, t0), 'slide');
  assert.strictEqual(cameraDecision(p, { rain: 69, vib: 90 }, t0, t0), '');
});
test('photos older than 45 s are stale', () => {
  assert.strictEqual(cameraFresh(t0, t0 + 45000), true);
  assert.strictEqual(cameraFresh(t0, t0 + 45001), false);
  assert.strictEqual(cameraFresh(t0, t0 - 1), true);   // small clock skew allowed
  assert.strictEqual(cameraFresh(t0, t0 - 30001), false);
});

// ---- v10: full condition set ----
vm.runInContext(';this.cameraAssess=cameraAssess;this.cameraAllClear=cameraAllClear;', ctx);
const { cameraAssess, cameraAllClear } = ctx;
test('every disaster type closes the road when confident', () => {
  for (const s of ['slide', 'debris_flow', 'flood', 'rockfall', 'earthquake', 'road_collapse', 'tsunami', 'fallen_tree', 'wildfire']){
    const a = cameraAssess(v({ situation: s, confidence: 'high' }), null, t0, NaN);
    assert.strictEqual(a.hazard, s); assert.strictEqual(a.level, 'HIGH_RISK'); assert.strictEqual(a.banner.kind, 'hz');
  }
});
test('low confidence only warns, never closes', () => {
  const a = cameraAssess(v({ situation: 'slide', confidence: 'low' }), null, t0, NaN);
  assert.strictEqual(a.hazard, ''); assert.strictEqual(a.level, 'WARNING'); assert.strictEqual(a.possible, 'slide'); assert.strictEqual(a.banner.kind, 'warn');
});
test('low confidence + sensor confirmation closes', () => {
  const a = cameraAssess(v({ situation: 'slide', confidence: 'low', surface_crack_or_shift: true }), { tilt: 5.5 }, t0, t0);
  assert.strictEqual(a.hazard, 'slide'); assert.strictEqual(a.banner.kind, 'hz');
});
test('unrelated, error and unclear photos show a banner and never close', () => {
  assert.strictEqual(cameraAssess({ relevant: false, situation: 'flood' }, null, t0, NaN).banner.kind, 'err');
  assert.strictEqual(cameraAssess({ error: 'Vision unavailable' }, null, t0, NaN).status, 'error');
  const u = cameraAssess(v({ situation: 'uncertain' }), null, t0, NaN);
  assert.strictEqual(u.hazard, ''); assert.strictEqual(u.level, 'WARNING'); assert.strictEqual(u.banner.kind, 'warn');
});
test('weather: only heavy rain, storm and fog warn; rain strength rises', () => {
  const lv = w => cameraAssess(v({ weather: w }), null, t0, NaN);
  for (const w of ['clear', 'cloudy', 'drizzle', 'rain']) assert.strictEqual(lv(w).level, 'NORMAL');
  for (const w of ['heavy_rain', 'storm', 'fog']) assert.strictEqual(lv(w).level, 'WARNING');
  assert.ok(lv('drizzle').rainK < lv('rain').rainK && lv('rain').rainK < lv('heavy_rain').rainK && lv('heavy_rain').rainK <= lv('storm').rainK);
  assert.strictEqual(lv('dry').weather, 'clear'); assert.strictEqual(lv('overcast').weather, 'cloudy');
});
test('crack + strong vibration = earthquake; crack or runoff alone only warns', () => {
  assert.strictEqual(cameraAssess(v({ surface_crack_or_shift: true }), { vib: 85 }, t0, t0).hazard, 'earthquake');
  assert.strictEqual(cameraAssess(v({ surface_crack_or_shift: true }), null, t0, NaN).level, 'WARNING');
  assert.strictEqual(cameraAssess(v({ mud_runoff_detected: true }), null, t0, NaN).level, 'WARNING');
});
test('people and vehicles in a hazard are called out', () => {
  const a = cameraAssess(v({ situation: 'flood', people_count: 3, vehicle_count: 1 }), null, t0, NaN);
  assert.ok(a.reasons.some(r => /3 people and 1 vehicle/.test(r.txt)));
});
test('only a confident, clean, relevant photo reopens the road', () => {
  assert.strictEqual(cameraAllClear(v({})), true);
  assert.strictEqual(cameraAllClear(v({ confidence: 'low' })), false);
  assert.strictEqual(cameraAllClear(v({ surface_crack_or_shift: true })), false);
  assert.strictEqual(cameraAllClear({ relevant: false, situation: 'clear' }), false);
});

vm.runInContext(';this.hazardList=hazardList;', ctx);
test('one photo can show several disasters at once (earthquake + landslide + broken road)', () => {
  const a = cameraAssess(v({ situation: 'earthquake', also: ['slide', 'road_collapse', 'bogus'] }), null, t0, NaN);
  assert.deepStrictEqual([...a.hazards], ['slide', 'earthquake', 'road_collapse']);
  assert.strictEqual(a.hazard, 'slide'); assert.strictEqual(a.level, 'HIGH_RISK');
  assert.match(a.banner.title, /LANDSLIDE \+ EARTHQUAKE DAMAGE \+ ROAD COLLAPSE/);
});
test('debris flow always shows slide and flood; low confidence combo only warns', () => {
  assert.deepStrictEqual([...ctx.hazardList({ situation: 'debris_flow' })], ['debris_flow', 'slide', 'flood']);
  const a = cameraAssess(v({ situation: 'earthquake', also: ['slide'], confidence: 'low' }), null, t0, NaN);
  assert.strictEqual(a.hazard, ''); assert.strictEqual(a.level, 'WARNING');
});
test('crack + vibration + tilt = earthquake-triggered landslide', () => {
  const a = cameraAssess(v({ surface_crack_or_shift: true }), { vib: 90, tilt: 5.5 }, t0, t0);
  assert.deepStrictEqual([...a.hazards], ['earthquake', 'slide']);
});

vm.runInContext(';this.hazardNames=hazardNames;', ctx);
test('combined hazard names never repeat (debris flow + slide + flood)', () => {
  assert.strictEqual(ctx.hazardNames(['debris_flow', 'slide', 'flood', 'earthquake']), 'LANDSLIDE + FLOOD + EARTHQUAKE DAMAGE');
});

vm.runInContext(';this.cameraHazardFresh=cameraHazardFresh;', ctx);
test('a hazard photo stays valid for 3 minutes; clearing still needs 45 s freshness', () => {
  assert.strictEqual(ctx.cameraHazardFresh(t0, t0 + 120000), true);
  assert.strictEqual(ctx.cameraHazardFresh(t0, t0 + 181000), false);
  assert.strictEqual(cameraFresh(t0, t0 + 120000), false);
});
