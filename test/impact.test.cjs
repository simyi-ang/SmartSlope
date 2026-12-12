const test = require('node:test'), assert = require('node:assert');
const R = require('../web/engineering/rescue.js'), I = require('../web/engineering/impact.js');
const P = R.plan({ trafficPerHour: 360, speedKmh: 50, pedestrians: 2, wetness: .8, width: 11, runout: 25, blocksRoad: true, level: 'HIGH_RISK', smartSlope: true, layers: { forecast: true, barrier: true, siren: true, v2x: true } });
test('cost-benefit reference values (same in lib/impact.dart)', () => {
  const cb = I.costBenefit(P, 360);
  assert.equal(cb.without.total, 848167); assert.equal(cb.with.total, 110961);
  assert.equal(cb.avoidedPerEvent, 737206); assert.equal(cb.benefit10y, 1474412); assert.equal(cb.vsTraditional, 67);
});
test('carbon: SmartSlope reactive < unmonitored; preventive is tiny', () => {
  const c = I.carbonCompare(P, 360);
  assert.equal(c.without.total, 5533); assert.equal(c.with.total, 4474); assert.equal(c.preventive.total, 51);
});
const rows = []; for (let i = 0; i < 60; i++) rows.push({ t: i * 600000, rain: i < 10 ? 80 : 0, soil: i < 10 ? 95 : 40 + 55 * Math.exp(-(i - 10) * 600000 / 3.6e6 / 3) });
test('drainage: 3 h decay = good, no ticket', () => {
  const d = I.drainage(rows); assert.equal(d.state, 'good'); assert.ok(Math.abs(d.tauH - 2) < .2); assert.equal(d.ticket, null);
});
test('drainage: stays wet = poor + HIGH maintenance ticket', () => {
  const d = I.drainage(rows.map(r => ({ ...r, soil: r.rain ? 95 : 90 })));
  assert.equal(d.state, 'poor'); assert.equal(d.ticket.priority, 'HIGH');
});
