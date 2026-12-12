const test = require('node:test'), assert = require('node:assert');
globalThis.SmartSlopeRescue = require('../web/engineering/rescue.js');
const S = require('../web/engineering/response.js');
const best = o => S.assess(o).best.id;

test('stable slope + trapped people → enter now', () => assert.strictEqual(best({ trapped: 3, raining: false, fos: 1.35 }), 'immediate'));
test('unstable + raining + trapped → monitored entry with SmartSlope', () => assert.strictEqual(best({ trapped: 3 }), 'monitored'));
test('same situation WITHOUT SmartSlope → too risky, wait', () => assert.strictEqual(best({ trapped: 3, smartSlope: false }), 'wait'));
test('extremely unstable (quake, FoS 0.7) → wait', () => assert.strictEqual(best({ trapped: 1, fos: .7, hazards: ['slide', 'earthquake'] }), 'wait'));
test('nobody trapped + raining → wait, then clear', () => assert.strictEqual(best({ trapped: 0 }), 'wait'));
test('tsunami: only waiting is allowed', () => {
  const a = S.assess({ hazards: ['tsunami', 'earthquake'], trapped: 4 });
  assert.deepStrictEqual(a.ranked.map(s => s.id), ['wait']);
  assert.strictEqual(a.approach.side.id, 'north');
});
test('never "clear now" while people may be trapped', () => assert.ok(!S.assess({ trapped: 2 }).ranked.some(s => s.id === 'clearNow')));
test('survival falls with time, so later = fewer saved', () => {
  assert.ok(S.assess({ trapped: 3, minutesSince: 180 }).best.saved < S.assess({ trapped: 3 }).best.saved);
});
test('approach avoids the downhill side in a flood, and a blocked side', () => {
  assert.strictEqual(S.assess({ hazards: ['flood'], passable: 'both' }).approach.side.id, 'north');
  assert.strictEqual(S.assess({ hazards: ['slide'], passable: 'south' }).approach.side.id, 'south');
});
test('combined hazards add their needs and steps', () => {
  const a = S.assess({ hazards: ['slide', 'flood', 'fallen_tree', 'earthquake'] });
  assert.strictEqual(a.needs.extra.equipment.boats, 1); assert.strictEqual(a.needs.extra.equipment.crane, 1);
  assert.strictEqual(a.needs.extra.teams.usarStructural, 12);
  assert.ok(a.plan.length >= 7);
});
test('shortages are reported and slow the plan', () => {
  const ok = S.assess({ trapped: 3, available: { sar: 30, excavators: 2, ambulances: 3 } }), short = S.assess({ trapped: 3, available: { sar: 4, excavators: 0, ambulances: 0 } });
  assert.strictEqual(ok.needs.shortages.length, 0); assert.ok(short.needs.shortages.length >= 2);
  assert.ok(short.best.score > ok.best.score);
});
test('second-failure risk rises with rain, quake and low FoS', () => {
  const c = o => S.secondaryRisk(Object.assign({ fos: 1.2, raining: false, night: false, hazards: ['slide'] }, o));
  assert.ok(c({ raining: true }) > c({})); assert.ok(c({ fos: .8 }) > c({})); assert.ok(c({ hazards: ['earthquake'] }) > c({}));
});

test('no ambulances = fewer survive (casualties wait for transport)', () => {
  assert.ok(S.assess({ trapped: 3, available: { ambulances: 0 } }).best.saved < S.assess({ trapped: 3 }).best.saved);
});
test('no excavators = slower to reach buried people, longer closure', () => {
  const a = S.assess({ trapped: 3 }), b = S.assess({ trapped: 3, available: { excavators: 0 } });
  assert.ok(b.best.saved < a.best.saved); assert.ok(b.best.closureH > a.best.closureH);
});
test('blocked road end = approach from the other end', () => {
  assert.equal(S.assess({ trapped: 3, passable: 'south' }).approach.side.id, 'south');
  assert.equal(S.assess({ trapped: 3, passable: 'north' }).approach.side.id, 'north');
});
test('fog without SmartSlope makes the lookout less reliable; with SmartSlope it does not matter', () => {
  const m = o => S.assess(Object.assign({ trapped: 3 }, o)).strategies.find(s => s.id === 'monitored').responderRisk;
  assert.ok(m({ smartSlope: false, weather: 'fog' }) > m({ smartSlope: false, weather: 'rain' }));
  assert.equal(m({ weather: 'fog' }), m({ weather: 'rain' }));
});
test('thunderstorm raises risk for crews in the open and adds a lightning step', () => {
  const a = S.assess({ trapped: 3, weather: 'storm' }), b = S.assess({ trapped: 3, weather: 'rain' });
  assert.ok(a.strategies.find(s => s.id === 'immediate').responderRisk > b.strategies.find(s => s.id === 'immediate').responderRisk);
  assert.ok(a.plan.some(([, x]) => /lightning/.test(x)));
});
test('every hazard gives a recommendation', () => {
  for (const h of Object.keys(S.HAZARD_NEEDS)) { const a = S.assess({ hazards: [h], trapped: 2 }); assert.ok(a.best, h); }
});
test('detect: earthquake + landslide + heavy rain from live data', () => {
  const d = S.detect({ tilt: 6.2, vib: 115, rain: 92, soil: 90, vision: { relevant: true, situation: 'slide', also: ['road_collapse'], confidence: 'high', weather: 'heavy_rain' }, visionAgeSec: 20, hour: 21 });
  assert.deepEqual(d.hazards.sort(), ['debris_flow', 'earthquake', 'road_collapse']);
  assert.equal(d.weather, 'heavy_rain'); assert.equal(d.raining, true); assert.equal(d.night, true); assert.ok(d.detected);
});
test('detect: nothing happening = no incident; low-confidence camera is only "possible"', () => {
  assert.equal(S.detect({ tilt: 1, vib: 3, rain: 0, soil: 40, hour: 10 }).detected, false);
  const d = S.detect({ tilt: 1, vision: { relevant: true, situation: 'flood', confidence: 'low' }, visionAgeSec: 10 });
  assert.equal(d.detected, false); assert.deepEqual(d.possible, ['flood']);
});
test('detect: old camera photo is ignored', () => {
  assert.equal(S.detect({ vision: { relevant: true, situation: 'flood', confidence: 'high' }, visionAgeSec: 600 }).detected, false);
});
test('detect: people and vehicles in the photo become people at risk', () => {
  const d = S.detect({ vision: { relevant: true, situation: 'flood', confidence: 'high', people_count: 4, vehicle_count: 2, road_occupancy: 'both' }, visionAgeSec: 15 });
  assert.equal(d.atRisk, 7);
  assert.equal(S.detect({ vision: { relevant: true, situation: 'clear', confidence: 'high', people_count: 4, vehicle_count: 2 }, visionAgeSec: 15 }).atRisk, 0);
});
