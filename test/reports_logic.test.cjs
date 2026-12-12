const test = require('node:test'), assert = require('node:assert');
const L = require('../web/engineering/reports_logic.js');
const now = Date.parse('2026-12-08T05:00:00Z'), ago = m => new Date(now - m * 60000).toISOString();
const S = L.STATION, off = (dm) => ({ lat: S.lat + dm / 111320, lon: S.lon });   // dm metres north of the station
const ok = { relevant: true, consistent: true, severity: 'medium' };
const R = (o) => Object.assign({ id: Math.random().toString(16).slice(2), status: 'new', category: 'mud_on_road', created_at: ago(5), vision: ok }, o);

test('haversine ~111 m per 0.001° latitude', () => { assert.ok(Math.abs(L.haversine(S, off(111)) - 111) < 1); });
test('zones: inner ≤ 35 m, outer ≤ 250 m, elsewhere, unknown without GPS', () => {
  assert.equal(L.zone(off(20)).zone, 'inner'); assert.equal(L.zone(off(100)).zone, 'outer');
  assert.equal(L.zone(off(900)).zone, 'elsewhere'); assert.equal(L.zone({}).zone, 'unknown');
});
test('cluster: < 30 m and < 20 min → one cluster; far or late → separate', () => {
  const a = R({ ...off(10), device_hash: 'a' }), b = R({ ...off(25), device_hash: 'b' }), c = R({ ...off(300) }), d = R({ ...off(12), created_at: ago(60) });
  const cl = L.cluster([a, b, c, d]);
  assert.equal(cl.length, 3); const big = cl.find(x => x.count === 2); assert.equal(big.devices, 2); assert.equal(big.corroboration, 100);
});
test('escalation needs 2 devices + inner zone + MATCHING sensor', () => {
  const two = [R({ ...off(10), device_hash: 'a' }), R({ ...off(20), device_hash: 'b' })];
  assert.equal(L.escalate(two, { rain: 80 }, { now }).warning, true);                 // mud + rain → WARNING
  assert.equal(L.escalate(two, { vib: 90 }, { now }).warning, false);                 // mud + vibration → no (category mismatch)
  assert.equal(L.escalate(two, { rain: 0, soil: 40 }, { now }).warning, false);       // no sensor anomaly → no
  const sameDevice = two.map(r => ({ ...r, device_hash: 'a' }));
  assert.equal(L.escalate(sameDevice, { rain: 80 }, { now }).warning, false);         // one person, two reports → no
  const outer = two.map(r => ({ ...r, ...off(120) }));
  assert.equal(L.escalate(outer, { rain: 80 }, { now }).warning, false);              // outside the danger zone → context only
  const old = two.map(r => ({ ...r, created_at: ago(45) }));
  assert.equal(L.escalate(old, { rain: 80 }, { now }).warning, false);                // older than 30 min → no
  assert.equal(L.escalate(two, { rain: 80 }, { now, trust: { a: { muted: true } } }).warning, false);   // muted device does not count
});
test('one operator-verified report + matching sensor escalates; crack + tilt matches', () => {
  assert.equal(L.escalate([R({ status: 'confirmed', category: 'crack', ...off(15) })], { tilt: 2.5 }, { now }).warning, true);
  assert.equal(L.escalate([R({ status: 'confirmed', category: 'crack', ...off(15) })], { rain: 90 }, { now }).warning, false);
});
test('TTL fades unverified reports; priority puts inner + consistent first', () => {
  assert.ok(L.ttlOpacity(R({ created_at: ago(0) }), now) > .95 && L.ttlOpacity(R({ created_at: ago(40) }), now) <= .26);
  assert.equal(L.ttlOpacity(R({ status: 'confirmed', created_at: ago(40) }), now), 1);
  assert.ok(L.priority(R({ ...off(10) }), now) > L.priority(R({ ...off(500), vision: { consistent: false } }), now));
});
test('poor GPS fix does not count for the danger zone unless the reporter placed the pin', () => {
  const a = R({ ...off(10), device_hash: 'a', gps_accuracy_m: 180 }), b = R({ ...off(20), device_hash: 'b', gps_accuracy_m: 12 });
  assert.equal(L.escalate([a, b], { rain: 80 }, { now }).warning, false);
  assert.equal(L.escalate([{ ...a, location_source: 'pin' }, b], { rain: 80 }, { now }).warning, true);
  assert.equal(L.preciseLoc({ gps_accuracy_m: 50 }), true);
  assert.equal(L.preciseLoc({ gps_accuracy_m: 51 }), false);
});
test('a forwarded (duplicate) photo is not a second witness', () => {
  const a = R({ ...off(10), device_hash: 'a', id: 'first' }), b = R({ ...off(20), device_hash: 'b', duplicate_of: 'first' });
  assert.equal(L.escalate([a, b], { rain: 80 }, { now }).warning, false);
  assert.equal(L.escalate([a, { ...b, duplicate_of: null }], { rain: 80 }, { now }).warning, true);
});
