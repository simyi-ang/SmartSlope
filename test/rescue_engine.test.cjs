const test = require('node:test'), assert = require('node:assert');
const R = require('../web/engineering/rescue.js');
const all = { forecast: true, barrier: true, siren: true, v2x: true }, none = { forecast: false, barrier: false, siren: false, v2x: false };
const base = { trafficPerHour: 360, speedKmh: 50, pedestrians: 2, wetness: .8, width: 10, runout: 20, blocksRoad: true };

test('wet road needs a longer stopping distance', () => {
  const dry = R.stopping(50, 0).metres, wet = R.stopping(50, 1).metres;
  assert.ok(wet > dry + 8, `${dry} vs ${wet}`);
  assert.ok(Math.abs(dry - (13.889 * 1.5 + 13.889 ** 2 / (2 * .7 * 9.81))) < .01);
});
test('SmartSlope with all layers prevents most injuries; OFF prevents none', () => {
  const on = R.lifeSafety({ ...base, smartSlope: true, layers: all }), off = R.lifeSafety({ ...base, smartSlope: false, layers: all });
  assert.strictEqual(off.prevented, 0); assert.ok(on.reductionPct >= 90, on.reductionPct);
  assert.ok(on.active.injuries < off.active.injuries);
  assert.deepStrictEqual(on.with, off.with);   // the "with SmartSlope" scenario does not depend on the A/B switch
});
test('each layer helps; a forecast with no way to warn people saves nobody', () => {
  const inj = layers => R.lifeSafety({ ...base, layers }).active.injuries;
  assert.strictEqual(inj({ ...none, forecast: true }), inj(none));
  assert.ok(inj({ ...none, barrier: true }) < inj(none));
  assert.ok(inj({ ...none, forecast: true, barrier: true }) <= inj({ ...none, barrier: true }));
  assert.ok(inj(all) <= inj({ ...all, v2x: false }));
  assert.ok(inj(all) <= inj({ ...all, siren: false }));
});
test('more traffic = more exposure without warning', () => {
  assert.ok(R.lifeSafety({ ...base, trafficPerHour: 1200 }).without.injuries > R.lifeSafety({ ...base, trafficPerHour: 200 }).without.injuries);
});
test('rescue: trapped people bring USAR, ambulances and extra search time', () => {
  const p = R.plan({ ...base, smartSlope: false, layers: all });
  assert.strictEqual(p.rescueWithout.personnel.usarK9, true); assert.ok(p.rescueWithout.fleet.ambulances >= 1);
  assert.strictEqual(p.rescueWith.personnel.usarK9, false);
  assert.ok(p.rescueWithout.hours > p.rescueWith.hours);
  assert.ok(p.rescueWithout.personnel.sar > p.rescueWith.personnel.sar);
});
test('rescue: volume, machines and trucks follow the debris size; warning = preventive only', () => {
  const big = R.rescue({ level: 'HIGH_RISK', runout: 60, width: 25, depth: 2 }), small = R.rescue({ level: 'HIGH_RISK', runout: 8, width: 5 });
  assert.ok(big.volumeM3 > small.volumeM3 && big.fleet.excavators >= small.fleet.excavators && big.fleet.trips > small.fleet.trips);
  const w = R.rescue({ level: 'WARNING', runout: 20, width: 10 });
  assert.strictEqual(w.fleet.excavators, 0); assert.match(w.tier, /Tier 1/);
  assert.strictEqual(R.rescue({ level: 'NORMAL' }).none, true);
});
