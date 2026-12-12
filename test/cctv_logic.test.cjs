// node --test test/cctv_logic.test.cjs
const test = require('node:test');
const assert = require('node:assert/strict');
const C = require('../web/engineering/cctv_logic.js');

const W = 640, H = 480;
const box = (cls, x, y, w, h, score = 0.8) => ({ class: cls, score, bbox: [x, y, w, h] });

test('whitelist, confidence and minimum size filter', () => {
  const d = C.classify([box('car', 100, 300, 80, 50), box('bench', 10, 400, 60, 40), box('truck', 300, 320, 90, 60, 0.4), box('person', 5, 5, 3, 6)], W, H);
  assert.deepEqual(d.map(x => x.label), ['car']);
});
test('zone test uses the ground contact point (bottom centre of the box)', () => {
  // car whose box starts above the road edge but whose tyres are on the road → in zone
  const [a] = C.classify([box('car', 200, 250, 100, 120)], W, H);
  assert.equal(a.inZone, true);
  // person standing on the slope (feet inside the slope ROI) → not in the road danger zone
  const [b] = C.classify([box('person', 300, 60, 30, 70)], W, H);
  assert.equal(b.inZone, false);
  const c = C.counts([a, b]);
  assert.deepEqual(c, { vehicles: 1, people: 1, animals: 0, vehiclesInZone: 1, peopleInZone: 0, animalsInZone: 0, byClass: { car: 1, person: 1 } });
});
test('median smoothing ignores one ghost detection', () => {
  const z = { vehicles: 0, people: 0, vehiclesInZone: 0, peopleInZone: 0 };
  assert.equal(C.smooth([z, { ...z, vehiclesInZone: 4 }, z]).vehiclesInZone, 0);
  assert.equal(C.smooth([{ ...z, vehiclesInZone: 2 }, { ...z, vehiclesInZone: 2 }, z]).vehiclesInZone, 2);
});
test('ROI validation', () => {
  assert.equal(C.validRoi(C.DEFAULT_ROI), true);
  assert.equal(C.validRoi({ slope: [[0, 0], [1, 0]], road: C.DEFAULT_ROI.road }), false);
  assert.equal(C.validRoi({ slope: [[0, 0], [2, 0], [1, 1]], road: C.DEFAULT_ROI.road }), false);
});

// synthetic grids: textured slope (top), plain background strip, road (bottom)
function grid({ slopeGain = 1, light = 1, shuffle = false } = {}) {
  const gw = 32, gh = 24, g = [];
  let s = 7; const rnd = () => (s = (s * 1103515245 + 12345) % 2147483648) / 2147483648;
  const tex = Array.from({ length: gw * gh }, () => 60 + 80 * rnd());
  if (shuffle) tex.reverse();
  const roi = C.DEFAULT_ROI, m = C.masks(gw, gh, roi), slope = new Set(m.slope);
  for (let k = 0; k < gw * gh; k++) g.push(light * (slope.has(k) ? tex[k] * slopeGain : 150));
  return { gw, gh, g };
}
test('wetness is lighting-compensated (cloud ≠ wet slope)', () => {
  const base = grid();
  const cloudy = C.slopeMetrics(grid({ light: 0.6 }), base);
  assert.ok(cloudy.wetness < 0.02, `cloud gave wetness ${cloudy.wetness}`);
  assert.ok(Math.abs(cloudy.lighting - 0.6) < 0.01);
  assert.ok(cloudy.change < 0.01, 'same texture under different light is not a change');
  const wet = C.slopeMetrics(grid({ slopeGain: 0.65 }), base);
  assert.ok(Math.abs(wet.wetness - 0.35) < 0.01, `wetness ${wet.wetness}`);
  assert.equal(wet.quality, 'ok');
});
test('texture change (movement / debris) is detected, strong light change is flagged', () => {
  const base = grid();
  assert.ok(C.slopeMetrics(grid({ shuffle: true }), base).change > 0.5);
  assert.equal(C.slopeMetrics(grid({ light: 0.3 }), base).quality, 'lighting');
  assert.equal(C.slopeMetrics(grid({ light: 0.12 }), base).quality, 'dark');
  assert.equal(C.slopeMetrics(grid(), null).quality, 'nobaseline');
});
test('advisory flags need 3 consecutive analyses', () => {
  const m = { quality: 'ok', wetness: 0.4, change: 0.3 }, c = { vehiclesInZone: 1, peopleInZone: 0 };
  let st; let f;
  f = C.flags(m, c, st); st = f.state; assert.deepEqual(f.list, []);
  f = C.flags(m, c, st); st = f.state; assert.deepEqual(f.list, []);
  f = C.flags(m, c, st); assert.deepEqual(f.list, ['SLOPE_CHANGE', 'WET_SLOPE', 'EXPOSED_IN_ZONE']);
  assert.deepEqual(C.flags({ ...m, quality: 'lighting' }, c, f.state).list, [], 'no slope flags when lighting is unreliable');
  assert.deepEqual(C.flags({ ...m, sky: { weather: 'fog' } }, c, f.state).list.filter(x => x !== 'EXPOSED_IN_ZONE'), ['WET_SLOPE'], 'fog: texture alarms paused');
});
test('watchdog: live → reconnect with back-off → offline after 3 tries → live again', () => {
  let s = { lastFrame: 1000 };
  s = C.watchdog(s, 5000); assert.equal(s.state, 'live'); assert.equal(s.action, null);
  s = C.watchdog(s, 10000); assert.equal(s.action, 'reconnect'); assert.equal(s.state, 'reconnecting'); assert.equal(s.retryAt, 12000);
  s = C.watchdog(s, 11000); assert.equal(s.action, null);
  s = C.watchdog(s, 12000); assert.equal(s.fails, 2); assert.equal(s.retryAt, 16000);
  s = C.watchdog(s, 16000); assert.equal(s.state, 'offline'); assert.equal(s.retryAt, 24000);
  s = C.watchdog({ ...s, lastFrame: 30000 }, 31000); assert.equal(s.state, 'live'); assert.equal(s.fails, 0);
  assert.match(C.bust('http://cam/stream'), /\?_t=\d+$/);
  assert.match(C.bust('http://cam/stream?x=1'), /&_t=\d+$/);
});

// colour grids: grey road, green slope, background; helpers to paint the road
function colourGrid({ road = [90, 90, 94], roadTex = true, seed = 5 } = {}) {
  const gw = 32, gh = 24, roi = C.DEFAULT_ROI, roadSet = new Set(C.masks(gw, gh, roi).slope.length ? [] : []);
  let s = seed; const rnd = () => (s = (s * 1103515245 + 12345) % 2147483648) / 2147483648;
  const g = [], r = [], gr = [], b = [];
  for (let y = 0; y < gh; y++) for (let x = 0; x < gw; x++) {
    const onRoad = C.inPoly((x + .5) / gw, (y + .5) / gh, roi.road), onSlope = C.inPoly((x + .5) / gw, (y + .5) / gh, roi.slope);
    const t = roadTex ? 25 * rnd() : 0;
    const [R, G, B] = onRoad ? [road[0] + t, road[1] + t, road[2] + t] : onSlope ? [70 + 40 * rnd(), 110 + 40 * rnd(), 50] : [150, 150, 150];
    r.push(R); gr.push(G); b.push(B); g.push(0.2126 * R + 0.7152 * G + 0.0722 * B);
  }
  void roadSet; return { gw, gh, g, r, gr, b };
}
test('flood: road turns muddy brown → ROAD_FLOOD after 3 analyses', () => {
  const base = colourGrid(), flooded = colourGrid({ road: [150, 112, 70], roadTex: false });
  const rm = C.roadMetrics(flooded, base);
  assert.ok(rm.flood > 0.9, `flood ${rm.flood}`);
  assert.ok(C.roadMetrics(colourGrid({ seed: 9 }), base).flood < 0.05, 'dry road (different noise) is not a flood');
  let st; let f;
  for (let i = 0; i < 3; i++) { f = C.flags({ quality: 'ok', wetness: 0, change: 0, ...rm }, { vehiclesInZone: 0, peopleInZone: 0 }, st); st = f.state; }
  assert.deepEqual(f.list, ['ROAD_FLOOD']);
});
test('road obstruction ignores cells under vehicles', () => {
  const base = colourGrid(), cur = colourGrid({ road: [150, 140, 128] });   // pale rocks / debris over the road
  assert.ok(C.roadMetrics(cur, base).roadChange > 0.9);
  assert.ok(C.roadMetrics(colourGrid({ seed: 9 }), base).roadChange < C.TH.road, 'same dry road, new sensor noise = no debris');
  const allCovered = [{ box: [0, 0.45, 1, 0.55] }];   // a "vehicle" box over the whole road → nothing left to judge
  assert.equal(C.roadMetrics(cur, base, C.DEFAULT_ROI, allCovered).roadChange, null);
});
test('camera shake: motion between frames, needs 3 of the last 5 analyses, suppresses texture flags', () => {
  const a = colourGrid({ seed: 1 });
  const shift = (g, dx) => ({ ...g, g: g.g.map((_, k) => { const x = k % g.gw, y = Math.floor(k / g.gw), sx = Math.min(g.gw - 1, Math.max(0, x - dx)); return g.g[y * g.gw + sx]; }) });
  assert.equal(C.motion(a, a), 0, 'still camera');
  assert.ok(C.motion(shift(a, 1), a) >= C.TH.shake, 'picture moved one cell = shake');
  const flicker = { ...a, g: a.g.map((v, k) => k % 7 === 0 ? v + 60 : v) };   // flames / rain change parts without moving
  assert.equal(C.motion(flicker, a), 0, 'flicker is not a shake');
  const m = { quality: 'ok', wetness: 0, change: 0.6, flood: 0, roadChange: 0.6 };
  let st = { change: 5, road: 5 };
  assert.deepEqual(C.flags({ ...m, shakeHits: 3 }, { vehiclesInZone: 0, peopleInZone: 0 }, st).list, ['CAMERA_SHAKE']);
  assert.deepEqual(C.flags({ ...m, shakeHits: 0 }, { vehiclesInZone: 0, peopleInZone: 0 }, st).list, ['SLOPE_CHANGE', 'ROAD_OBSTRUCTION']);
});

test('animals are counted per class and flagged on the road', () => {
  const d = C.classify([box('dog', 250, 330, 60, 50, .7), box('cat', 20, 60, 30, 30, .8), box('giraffe', 10, 10, 90, 90)], W, H);
  const c = C.counts(d);
  assert.deepEqual(c.byClass, { dog: 1, cat: 1 });
  assert.equal(c.animalsInZone, 1);
  assert.ok(C.flags({ quality: 'ok' }, c).list.includes('ANIMAL_ON_ROAD'));
  const sm = C.smooth([c, c, C.counts([])]);
  assert.equal(sm.byClass.dog, 1);
});
test('weather from the picture: fog, rain, heavy rain, night', () => {
  const base = colourGrid();
  const dim = (g, k) => ({ ...g, g: g.g.map(v => v * k), r: g.r.map(v => v * k), gr: g.gr.map(v => v * k), b: g.b.map(v => v * k) });
  const flat = (g, k, f) => { const mu = g.g.reduce((a, v) => a + v, 0) / g.g.length; const sq = v => mu + (v - mu) * f; return { ...g, g: g.g.map(v => sq(v) * k), r: g.r.map(v => sq(v) * k), gr: g.gr.map(v => sq(v) * k), b: g.b.map(v => sq(v) * k) }; };
  assert.equal(C.weather(base, base).weather, 'clear');
  assert.equal(C.weather(flat(base, .7, .8), base).weather, 'rain');
  assert.equal(C.weather(flat(base, .5, .7), base).weather, 'heavy_rain');
  assert.equal(C.weather(dim(base, .2), base).night, true);
  const fog = { ...base, g: base.g.map(() => 170), r: base.r.map(() => 172), gr: base.gr.map(() => 172), b: base.b.map(() => 168) };
  fog.g[0] = 160; assert.equal(C.weather(fog, base).weather, 'fog');
});
test('fire on the slope and fallen tree vs rocks on the road', () => {
  const g = colourGrid(), m = C.masks(g.gw, g.gh, C.DEFAULT_ROI);
  const burning = { ...g, r: [...g.r], gr: [...g.gr], b: [...g.b] };
  m.slope.slice(0, 20).forEach(k => { burning.r[k] = 250; burning.gr[k] = 140; burning.b[k] = 40; });
  assert.ok(C.fireShare(burning) >= C.TH.fire);
  assert.equal(C.fireShare(g), 0);
  assert.equal(C.roadMetrics(colourGrid({ road: [60, 140, 50] }), g).obstruction, 'tree');
  assert.equal(C.roadMetrics(colourGrid({ road: [150, 140, 128] }), g).obstruction, 'rocks');
});

test('grey / silver flood water (reflecting the sky) also counts as flood', () => {
  const base = colourGrid(), silver = colourGrid({ road: [165, 168, 172], roadTex: false });
  assert.ok(C.roadMetrics(silver, base).flood > 0.9, 'bright grey water over dark asphalt');
  assert.ok(C.roadMetrics(colourGrid({ road: [100, 100, 104] }), base).flood < 0.1, 'slightly lighter dry asphalt is not water');
});
