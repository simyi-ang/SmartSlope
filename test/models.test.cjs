const test = require('node:test'), assert = require('node:assert');
const M = require('../web/engineering/models.js');
const gb = require('./fixtures_gbdt_synthetic.json');

test('GBDT JSON evaluator matches scikit-learn (python/train_gbdt.py)', () => {
  const ref = [0.034417901915593505, 0.04060044741559351, 0.050790529415593505];
  const X = [[85, 70, 1.2, 3], [40, 10, 0.5, 1], [90, 95, 2.0, 8]];
  X.forEach((x, i) => {
    const p = M.gbdtPredict(gb, { soil_pct: x[0], rain_pct: x[1], tilt_t0_deg: x[2], vib_last_60s: x[3] });
    assert.ok(Math.abs(p - (x[2] + ref[i])) < 1e-6, `row ${i}: ${p}`);
  });
});
test('Kalman removes jitter and finds the creep velocity', () => {
  let seed = 3; const rnd = () => ((seed = (seed * 16807) % 2147483647) / 2147483647 - .5);
  const pts = Array.from({ length: 120 }, (_, i) => ({ t: i * 60000, tilt: 1 + 0.01 * i + rnd() * 0.4 }));   // 0.01°/min + ±0.2° noise
  const k = M.kalman(pts), last = k[k.length - 1];
  assert.ok(Math.abs(last.v - 0.01) < 0.004, 'velocity ' + last.v);
  const rawErr = pts.slice(60).reduce((a, p, i) => a + Math.abs(p.tilt - (1 + 0.01 * (i + 60))), 0);
  const kfErr = k.slice(60).reduce((a, p, i) => a + Math.abs(p.tilt - (1 + 0.01 * (i + 60))), 0);
  assert.ok(kfErr < rawErr * 0.5, `filtered error ${kfErr} vs raw ${rawErr}`);
});
test('Fukuzono: accelerating creep gives a time-to-failure near the true one', () => {
  // v = A/(tf - t): 1/v falls linearly to 0 at tf = 60 min
  const tf = 60, A = 0.3, s = [];
  for (let t = 0; t <= 40; t += 2) s.push({ t: t * 60000, tilt: 1, v: A / (tf - t) });
  const F = M.fukuzono(s);
  assert.equal(F.state, 'accelerating');
  assert.ok(Math.abs(F.ttfMin - 20) < 1, 'ttf ' + F.ttfMin);
});
test('Fukuzono: steady or no creep = no failure time', () => {
  const s = Array.from({ length: 20 }, (_, i) => ({ t: i * 60000, tilt: 1, v: 0.001 }));
  assert.notEqual(M.fukuzono(s).state, 'accelerating');
  const c = Array.from({ length: 20 }, (_, i) => ({ t: i * 60000, tilt: 1, v: 0.02 }));
  assert.notEqual(M.fukuzono(c).state, 'accelerating');
});
test('Backtest scores models against the reading 10 min later; ensemble weights the better model more', () => {
  const rows = Array.from({ length: 60 }, (_, i) => ({ t: i * 60000, tilt: 0.02 * i, soil: 50, rain: 0, vib: 0 }));
  const bt = M.backtest(rows, { persist: r => r.tilt, perfect: r => r.tilt + 0.2 });
  assert.ok(bt.perfect.mae < 0.005 && bt.persist.mae > 0.19);   // ±90 s pairing tolerance
  const E = M.ensemble({ a: 1.0, b: 2.0 }, { a: 0.1, b: 0.3 });
  assert.ok(E.weights.a > 0.85 && E.value < 1.2 && E.agreement >= 0 && E.agreement <= 1);
});
