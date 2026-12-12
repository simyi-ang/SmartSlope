/* SmartSlope public-report triage logic (browser + Node). Used by the reports map (Tab 2) and the 3D twin (Tab 1).
 *  zones        inner danger zone (≤ 35 m from the station / inside the runout) · outer corridor (35–250 m) · elsewhere
 *  ttl          unverified reports fade over 30 min; hidden from the live view after 24 h
 *  cluster      reports < 30 m and < 20 min apart (single-linkage) → one cluster with a count and corroboration %
 *  priority     zone, AI verdict, severity, trust, age → triage order for the operator
 *  escalate     ≥ 2 AI-consistent reports from ≥ 2 different, non-muted devices, in the INNER zone, < 30 min old,
 *               whose category MATCHES an unusual sensor → WARNING advisory (never HIGH RISK, never the public siren).
 *               An operator-verified report counts on its own (it is no longer "unverified crowd data").
 */
(function (root) {
  'use strict';
  const STATION = { lat: 5.4625, lon: 100.2805 };
  const INNER_M = 35, OUTER_M = 250, CLUSTER_M = 30, CLUSTER_MIN = 20, TTL_MIN = 30, WINDOW_MIN = 30;
  const OPEN = new Set(['new', 'reviewing', 'confirmed', 'patrol']);
  const TAG_OF = { mud_on_road: 'mud_on_asphalt', crack: 'slope_crack', bulging_wall: 'wall_crack', tilted_tree: 'fallen_tree', rockfall: 'rockfall', flood: 'flooding', other: 'other' };
  // which sensor anomaly corroborates which kind of report
  const MATCH = {
    water: { cats: ['mud_on_road', 'flood'], tags: ['blocked_drain', 'mud_on_asphalt', 'flooding'], test: s => (s.rain ?? 0) >= 55 || (s.soil ?? 0) >= 80, why: 'rain plate / soil moisture elevated' },
    ground: { cats: ['crack', 'bulging_wall', 'tilted_tree', 'rockfall'], tags: ['wall_crack', 'slope_crack', 'fallen_tree', 'rockfall'], test: s => Math.abs(s.tilt ?? 0) >= 2 || (s.vib ?? 0) >= 40, why: 'MPU6050 micro-tilt / SW-420 vibration' },
  };

  const rad = d => d * Math.PI / 180;
  function haversine(a, b) {
    const R = 6371000, dLat = rad(b.lat - a.lat), dLon = rad(b.lon - a.lon);
    const h = Math.sin(dLat / 2) ** 2 + Math.cos(rad(a.lat)) * Math.cos(rad(b.lat)) * Math.sin(dLon / 2) ** 2;
    return 2 * R * Math.asin(Math.min(1, Math.sqrt(h)));
  }
  const hasGps = r => Number.isFinite(r.lat) && Number.isFinite(r.lon);
  const GPS_MAX_M = 50;   // an unverified report counts for the danger zone only with a fix ≤ 50 m, or a pin the reporter placed
  const preciseLoc = r => r.location_source === 'pin' || r.gps_accuracy_m == null || r.gps_accuracy_m <= GPS_MAX_M;
  const ageMin = (r, now) => (now - Date.parse(r.created_at)) / 60000;
  const consistent = r => !!(r.vision && r.vision.relevant !== false && r.vision.consistent === true);

  function zone(r, station = STATION, runoutM = 0) {
    if (!hasGps(r)) return { zone: 'unknown', distM: null };
    const d = haversine(station, r), inner = Math.max(INNER_M, runoutM || 0);
    return { zone: d <= inner ? 'inner' : d <= OUTER_M ? 'outer' : 'elsewhere', distM: Math.round(d) };
  }
  // opacity 1 → 0.25 over 30 min for unverified, open reports; verified/patrol stay solid until resolved
  function ttlOpacity(r, now = Date.now()) {
    if (r.status === 'confirmed' || r.status === 'patrol') return 1;
    if (!OPEN.has(r.status)) return .35;
    return Math.max(.25, 1 - ageMin(r, now) / TTL_MIN * .75);
  }
  function expired(r, now = Date.now()) { return ageMin(r, now) > 24 * 60 && r.status !== 'confirmed' && r.status !== 'patrol'; }

  function cluster(reports) {
    const pts = reports.filter(hasGps), parent = pts.map((_, i) => i);
    const find = i => parent[i] === i ? i : (parent[i] = find(parent[i]));
    for (let i = 0; i < pts.length; i++) for (let j = i + 1; j < pts.length; j++) {
      if (haversine(pts[i], pts[j]) <= CLUSTER_M && Math.abs(Date.parse(pts[i].created_at) - Date.parse(pts[j].created_at)) <= CLUSTER_MIN * 60000) parent[find(i)] = find(j);
    }
    const groups = new Map();
    pts.forEach((p, i) => { const k = find(i); (groups.get(k) || groups.set(k, []).get(k)).push(p); });
    const out = [...groups.values()].map(g => {
      const lat = g.reduce((a, r) => a + r.lat, 0) / g.length, lon = g.reduce((a, r) => a + r.lon, 0) / g.length;
      const radius = Math.max(0, ...g.map(r => haversine({ lat, lon }, r)));
      const devices = new Set(g.map(r => r.device_hash || r.id)).size;
      return { lat, lon, reports: g, count: g.length, devices, radiusM: Math.round(radius), corroboration: Math.round(100 * g.filter(consistent).length / g.length) };
    });
    reports.filter(r => !hasGps(r)).forEach(r => out.push({ lat: null, lon: null, reports: [r], count: 1, devices: 1, radiusM: 0, corroboration: consistent(r) ? 100 : 0, noGps: true }));
    return out;
  }

  function priority(r, now = Date.now(), station = STATION, trust = {}) {
    const z = zone(r, station).zone, sev = { high: 3, medium: 2, low: 1 }[r.vision?.severity] || 0;
    let p = { inner: 40, outer: 20, unknown: 12, elsewhere: 5 }[z] + (consistent(r) ? 25 : 0) + sev * 8 - Math.min(30, ageMin(r, now) / 4);
    if (r.status === 'confirmed' || r.status === 'patrol') p += 15;
    if (!OPEN.has(r.status)) p -= 100;
    if (trust[r.device_hash]?.muted) p -= 40;
    return Math.round(p);
  }

  function sensorMatch(kind, s) { const m = MATCH[kind]; return m && m.test(s || {}) ? m.why : null; }
  function kindOf(r) {
    for (const [k, m] of Object.entries(MATCH)) if (m.cats.includes(r.category) || m.tags.includes(r.hazard_tag)) return k;
    return null;
  }

  // reports: rows from smartslope_public_reports · sensors: {rain, soil, tilt, vib} · trust: {device_hash: {muted}}
  function escalate(reports, sensors, o = {}) {
    const now = o.now ?? Date.now(), station = o.station || STATION, trust = o.trust || {};
    const live = reports.filter(r => OPEN.has(r.status) && ageMin(r, now) <= WINDOW_MIN && !trust[r.device_hash]?.muted);
    const verified = live.filter(r => r.status === 'confirmed' || r.status === 'patrol');
    const inner = live.filter(r => zone(r, station, o.runoutM).zone === 'inner' && consistent(r) && preciseLoc(r) && !r.duplicate_of && r.status !== 'duplicate');   // a forwarded photo is not a second witness
    const reasons = [];
    for (const kind of Object.keys(MATCH)) {
      const v = verified.filter(r => kindOf(r) === kind && (zone(r, station, o.runoutM).zone !== 'elsewhere'));
      const c = inner.filter(r => kindOf(r) === kind), devices = new Set(c.map(r => r.device_hash || r.id)).size;
      const why = sensorMatch(kind, sensors);
      if (!why) continue;
      if (v.length) reasons.push(`${v.length} operator-verified ${kind === 'water' ? 'water/mud' : 'ground'} report(s) + ${why}`);
      else if (c.length >= 2 && devices >= 2) reasons.push(`${c.length} AI-consistent public reports from ${devices} devices in the danger zone + ${why}`);
    }
    const nearby = live.filter(r => ['inner', 'outer', 'unknown'].includes(zone(r, station, o.runoutM).zone));
    return { warning: reasons.length > 0, reasons, verified: verified.length, unverified: nearby.filter(r => r.status === 'new' || r.status === 'reviewing').length, nearby: nearby.length };
  }

  const api = { STATION, INNER_M, OUTER_M, TAG_OF, haversine, zone, preciseLoc, GPS_MAX_M, ttlOpacity, expired, cluster, priority, escalate, consistent, kindOf };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  root.SmartSlopeReports = api;
})(typeof window !== 'undefined' ? window : globalThis);
