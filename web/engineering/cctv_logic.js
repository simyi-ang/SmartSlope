/* SmartSlope live AI CCTV – pure logic (browser + Node tests: test/cctv_logic.test.cjs).
 * Everything here is deterministic: geometry of the two regions of interest, detection filtering,
 * lighting-compensated slope metrics against a locked baseline, temporal smoothing and the stream watchdog.
 * The CCTV is an ADVISORY sensor: it never sets HIGH RISK on its own – the ESP32 sensors / station camera do. */
(function (root) {
  'use strict';
  // COCO-SSD classes that matter on a road below a slope; everything else (bench, umbrella, …) is ignored.
  const WHITELIST = { car: 'vehicle', truck: 'vehicle', bus: 'vehicle', motorcycle: 'vehicle', bicycle: 'vehicle', person: 'person',
    // animals COCO-SSD knows (no monkey class in COCO – a monkey is usually reported as one of these or not at all)
    dog: 'animal', cat: 'animal', bird: 'animal', cow: 'animal', horse: 'animal', sheep: 'animal', elephant: 'animal', bear: 'animal' };
  const MIN_SCORE = 0.55, MIN_AREA = 0.0008;   // min box area as a fraction of the frame – drops far-away noise

  // Regions in normalised image coordinates (0..1). Slope = what may fail; road = where people and vehicles are at risk.
  const DEFAULT_ROI = {
    slope: [[0.02, 0.04], [0.98, 0.04], [0.98, 0.46], [0.02, 0.58]],
    road:  [[0.00, 0.62], [1.00, 0.50], [1.00, 0.98], [0.00, 0.98]]
  };

  function inPoly(x, y, poly) {   // ray casting
    let inside = false;
    for (let i = 0, j = poly.length - 1; i < poly.length; j = i++) {
      const [xi, yi] = poly[i], [xj, yj] = poly[j];
      if ((yi > y) !== (yj > y) && x < ((xj - xi) * (y - yi)) / (yj - yi) + xi) inside = !inside;
    }
    return inside;
  }
  function validRoi(r) {
    const ok = p => Array.isArray(p) && p.length >= 3 && p.every(q => Array.isArray(q) && q.length === 2 && q.every(v => Number.isFinite(v) && v >= 0 && v <= 1));
    return !!r && ok(r.slope) && ok(r.road);
  }

  /** COCO-SSD predictions ({bbox:[x,y,w,h] px, class, score}) → whitelisted, scored, zone-tagged detections. */
  function classify(preds, w, h, roi = DEFAULT_ROI, o = {}) {
    const minScore = o.minScore ?? MIN_SCORE;
    return (preds || []).filter(p => WHITELIST[p.class] && p.score >= minScore && (p.bbox[2] * p.bbox[3]) / (w * h) >= MIN_AREA)
      .map(p => {
        const [x, y, bw, bh] = p.bbox, fx = (x + bw / 2) / w, fy = Math.min(1, (y + bh) / h);   // ground contact point (feet / tyres)
        return { kind: WHITELIST[p.class], label: p.class, score: p.score, box: [x / w, y / h, bw / w, bh / h], inZone: inPoly(fx, fy, roi.road) };
      });
  }
  function counts(dets) {
    const c = { vehicles: 0, people: 0, animals: 0, vehiclesInZone: 0, peopleInZone: 0, animalsInZone: 0, byClass: {} };
    for (const d of dets) {
      c.byClass[d.label] = (c.byClass[d.label] || 0) + 1;
      if (d.kind === 'vehicle') { c.vehicles++; if (d.inZone) c.vehiclesInZone++; }
      else if (d.kind === 'animal') { c.animals++; if (d.inZone) c.animalsInZone++; }
      else { c.people++; if (d.inZone) c.peopleInZone++; }
    }
    return c;
  }
  /** Median of the last n count objects – one missed or ghost detection does not flicker the numbers. */
  function smooth(history, n = 3) {
    const h = history.slice(-n); if (!h.length) return counts([]);
    const med = get => { const a = h.map(x => get(x) || 0).sort((p, q) => p - q); return a[Math.floor((a.length - 1) / 2)]; };
    const out = {}; for (const k of ['vehicles', 'people', 'animals', 'vehiclesInZone', 'peopleInZone', 'animalsInZone']) out[k] = med(x => x[k]);
    const classes = new Set(h.flatMap(x => Object.keys(x.byClass || {})));
    out.byClass = {}; for (const k of classes) { const v = med(x => x.byClass?.[k]); if (v) out.byClass[k] = v; }
    return out;
  }

  /** Luminance grid (gw × gh) of an RGBA image, plus masks of the slope ROI and of the reference area (outside the slope). */
  function lumaGrid(rgba, w, h, gw = 32, gh = 24) {
    const g = new Float32Array(gw * gh), n = new Uint16Array(gw * gh), R = new Float32Array(gw * gh), Gc = new Float32Array(gw * gh), B = new Float32Array(gw * gh);
    const sx = Math.max(1, Math.floor(w / (gw * 4))), sy = Math.max(1, Math.floor(h / (gh * 4)));   // sub-sample for speed
    for (let y = 0; y < h; y += sy) for (let x = 0; x < w; x += sx) {
      const i = (y * w + x) * 4, k = Math.min(gh - 1, Math.floor(y * gh / h)) * gw + Math.min(gw - 1, Math.floor(x * gw / w));
      g[k] += 0.2126 * rgba[i] + 0.7152 * rgba[i + 1] + 0.0722 * rgba[i + 2]; R[k] += rgba[i]; Gc[k] += rgba[i + 1]; B[k] += rgba[i + 2]; n[k]++;
    }
    const r1 = v => Math.round(v * 10) / 10;
    for (let k = 0; k < g.length; k++) { const q = n[k] || 1; g[k] /= q; R[k] /= q; Gc[k] /= q; B[k] /= q; }
    return { gw, gh, g: Array.from(g, r1), r: Array.from(R, r1), gr: Array.from(Gc, r1), b: Array.from(B, r1) };
  }
  function masks(gw, gh, roi) {
    const slope = [], ref = [];
    for (let y = 0; y < gh; y++) for (let x = 0; x < gw; x++) {
      const k = y * gw + x, cx = (x + .5) / gw, cy = (y + .5) / gh;
      if (inPoly(cx, cy, roi.slope)) slope.push(k); else if (!inPoly(cx, cy, roi.road)) ref.push(k);   // reference = background (not slope, not road traffic)
    }
    if (!ref.length) for (let k = 0; k < gw * gh; k++) if (!slope.includes(k)) ref.push(k);
    return { slope, ref };
  }
  const mean = (g, idx) => idx.length ? idx.reduce((a, k) => a + g[k], 0) / idx.length : 0;
  function ncc(a, b, idx) {   // normalised cross-correlation: 1 = same pattern, immune to brightness gain / offset
    const ma = mean(a, idx), mb = mean(b, idx); let s = 0, va = 0, vb = 0;
    for (const k of idx) { const p = a[k] - ma, q = b[k] - mb; s += p * q; va += p * p; vb += q * q; }
    return va > 1e-6 && vb > 1e-6 ? s / Math.sqrt(va * vb) : (va <= 1e-6 && vb <= 1e-6 ? 1 : 0);
  }

  /**
   * Slope state against the locked baseline.
   *  wetness  – darkening of the slope relative to the background (lighting-compensated), 0..1
   *  change   – 1 − NCC of the slope texture (soil movement, scar, debris, fallen tree), 0..1
   *  lighting – background brightness / baseline background brightness (1 = same light)
   *  quality  – 'ok' | 'dark' | 'lighting' (strong light change → metrics advisory only) | 'nobaseline'
   */
  function slopeMetrics(cur, base, roi = DEFAULT_ROI) {
    const m = masks(cur.gw, cur.gh, roi), sl = mean(cur.g, m.slope), rf = mean(cur.g, m.ref);
    const out = { slopeLum: Math.round(sl), refLum: Math.round(rf), wetness: null, change: null, lighting: null, quality: 'nobaseline' };
    if (Math.max(sl, rf) < 28) out.quality = 'dark';
    if (!base || base.gw !== cur.gw || base.gh !== cur.gh) return out;
    const bsl = mean(base.g, m.slope), brf = mean(base.g, m.ref);
    out.lighting = brf > 1 ? rf / brf : null;
    const ratioNow = rf > 1 ? sl / rf : null, ratioBase = brf > 1 ? bsl / brf : null;
    out.wetness = ratioNow != null && ratioBase > 0.02 ? Math.min(1, Math.max(0, 1 - ratioNow / ratioBase)) : null;
    out.change = Math.min(1, Math.max(0, 1 - ncc(cur.g, base.g, m.slope)));
    if (out.quality !== 'dark') out.quality = out.lighting != null && (out.lighting < 0.5 || out.lighting > 2) ? 'lighting' : 'ok';
    return out;
  }

  /** Muddy water colour: warm brown, not grey asphalt, not green vegetation. */
  const brown = (r, g, b) => r > g * 1.02 && g > b * 1.04 && r - b > 22 && r < 235 && (r + g + b) / 3 > 40;
  function roadCells(gw, gh, roi) { const out = []; for (let y = 0; y < gh; y++) for (let x = 0; x < gw; x++) if (inPoly((x + .5) / gw, (y + .5) / gh, roi.road)) out.push(y * gw + x); return out; }
  /** Grid cells covered by detection boxes (vehicles / people) – excluded so traffic is not read as debris. */
  function boxMask(dets, gw, gh) {
    const m = new Set();
    for (const d of dets || []) { const [x, y, w, h] = d.box;
      for (let gy = Math.floor(y * gh); gy <= Math.min(gh - 1, Math.floor((y + h) * gh)); gy++) for (let gx = Math.floor(x * gw); gx <= Math.min(gw - 1, Math.floor((x + w) * gw)); gx++) m.add(gy * gw + gx); }
    return m;
  }
  /**
   * Road state against the baseline.
   *  flood      – share of road cells that turned muddy-brown (were not brown in the baseline), 0..1
   *  roadChange – share of road cells (outside vehicle / person boxes) that differ clearly from the baseline after
   *               correcting for the overall light: debris, rocks, a fallen tree. A few rocks = a few cells, not diluted.
   */
  function roadMetrics(cur, base, roi = DEFAULT_ROI, dets = []) {
    if (!base || base.gw !== cur.gw || base.gh !== cur.gh) return { flood: null, roadChange: null };
    const mask = boxMask(dets, cur.gw, cur.gh), cells = roadCells(cur.gw, cur.gh, roi).filter(k => !mask.has(k));
    if (cells.length < 8) return { flood: null, roadChange: null };
    let gained = 0;
    const hasColour = Array.isArray(cur.r) && Array.isArray(base.r);
    const m0 = masks(cur.gw, cur.gh, roi), g0 = mean(base.g, m0.ref) > 1 ? mean(cur.g, m0.ref) / mean(base.g, m0.ref) : 1;
    const grey = k => { const mx = Math.max(cur.r[k], cur.gr[k], cur.b[k]), mn = Math.min(cur.r[k], cur.gr[k], cur.b[k]); return mx > 0 && (mx - mn) / mx < 0.16; };
    // water on the road: muddy-brown, OR grey/silver water clearly brighter than the dry asphalt was (reflecting sky)
    const water = k => brown(cur.r[k], cur.gr[k], cur.b[k]) || (grey(k) && cur.g[k] > base.g[k] * g0 + 35);
    if (hasColour) for (const k of cells) if (water(k) && !brown(base.r[k], base.gr[k], base.b[k])) gained++;
    const m = masks(cur.gw, cur.gh, roi), rf = mean(cur.g, m.ref), brf = mean(base.g, m.ref), gain = brf > 1 ? rf / brf : 1;
    let changed = 0, green = 0;
    for (const k of cells) if (Math.abs(cur.g[k] - base.g[k] * gain) > 22) { changed++; if (hasColour) green += cur.gr[k] - (cur.r[k] + cur.b[k]) / 2; }
    return { flood: hasColour ? gained / cells.length : null, roadChange: changed / cells.length,
      obstruction: changed && hasColour ? (green / changed > 10 ? 'tree' : 'rocks') : null };   // green leaves on the asphalt = fallen tree
  }
  /** Whole-picture movement between two consecutive analyses (camera shaking), background + slope only.
   *  Use a fine grid (64 × 48): a shake of 5-15 px must move texture across cells. */
  function motion(cur, prev) {
    // Global shift between frames (block matching on the whole picture): a shaking camera MOVES everything;
    // flames, rain or a passing car change part of the picture but do not shift it. Returns the shift in cells
    // (0 = still) and how much better the shifted match is than no shift.
    if (!prev || prev.gw !== cur.gw || prev.gh !== cur.gh) return null;
    const { gw, gh } = cur, R = 2;
    const sad = (dx, dy) => { let s = 0, n = 0;
      for (let y = R; y < gh - R; y++) for (let x = R; x < gw - R; x++) { s += Math.abs(cur.g[y * gw + x] - prev.g[(y + dy) * gw + x + dx]); n++; }
      return s / n; };
    const d0 = sad(0, 0); let best = { dx: 0, dy: 0, d: d0 };
    for (let dy = -R; dy <= R; dy++) for (let dx = -R; dx <= R; dx++) { if (!dx && !dy) continue; const d = sad(dx, dy); if (d < best.d) best = { dx, dy, d }; }
    const gain = d0 > 0.5 ? (d0 - best.d) / d0 : 0;
    return gain > 0.2 ? Math.hypot(best.dx, best.dy) : 0;
  }

  /** Flames on the hillside: share of slope cells with flame colours (bright orange / yellow-red). */
  const flame = (r, g, b) => r > 200 && g > 70 && g < 200 && b < 110 && r - b > 120;
  function fireShare(cur, roi = DEFAULT_ROI) {
    if (!Array.isArray(cur.r)) return null;
    const m = masks(cur.gw, cur.gh, roi); if (!m.slope.length) return null;
    let n = 0; for (const k of m.slope) if (flame(cur.r[k], cur.gr[k], cur.b[k])) n++;
    return n / m.slope.length;
  }
  /**
   * Weather seen by the camera, in the twin's categories (clear · cloudy · drizzle · rain · heavy_rain · fog) + night.
   *  fog  – low contrast + low colour over the whole picture while not dark
   *  rain – whole scene darker than the dry baseline AND flatter (less contrast); heavier = darker
   * A guide for the 3D scene; the rain plate stays the measurement.
   */
  function weather(cur, base) {
    const all = cur.g.map((_, k) => k), mu = mean(cur.g, all);
    const sd = Math.sqrt(all.reduce((a, k) => a + (cur.g[k] - mu) ** 2, 0) / all.length);
    let sat = 0; if (Array.isArray(cur.r)) { for (const k of all) { const mx = Math.max(cur.r[k], cur.gr[k], cur.b[k]), mn = Math.min(cur.r[k], cur.gr[k], cur.b[k]); sat += mx ? (mx - mn) / mx : 0; } sat /= all.length; }
    const contrast = mu > 1 ? sd / mu : 0, night = mu < 40;
    const out = { weather: 'clear', night, contrast: Math.round(contrast * 100) / 100, saturation: Math.round(sat * 100) / 100 };
    if (!night && contrast < 0.12 && sat < 0.14 && mu > 70) { out.weather = 'fog'; return out; }
    if (base && base.gw === cur.gw && base.gh === cur.gh) {
      const bmu = mean(base.g, all), bsd = Math.sqrt(all.reduce((a, k) => a + (base.g[k] - bmu) ** 2, 0) / all.length);
      const light = bmu > 1 ? mu / bmu : 1, flat = bsd > 1 ? sd / bsd : 1;
      if (!night && light < 0.62 && flat < 0.85) out.weather = 'heavy_rain';
      else if (!night && light < 0.78 && flat < 0.9) out.weather = 'rain';
      else if (!night && light < 0.9) out.weather = 'cloudy';
    }
    return out;
  }

  /** Advisory flags with persistence: a flag needs `need` consecutive analyses (no single-frame false alarm). */
  const TH = { fire: 0.03, wet: 0.30, change: 0.25, flood: 0.30, road: 0.10, shake: 1, shakeHits: 3, need: 3 };
  /** m: slopeMetrics + roadMetrics + shakeHits (high-motion analyses among the last 5). */
  function flags(m, c, state = {}) {
    const blind = m.sky && (m.sky.weather === 'fog' || m.sky.night);   // fog / night: textures unreliable → no texture-based alarms
    const usable = m.quality === 'ok', st = { wet: 0, change: 0, flood: 0, road: 0, ...state };
    const s = {
      fire: m.quality !== 'dark' && m.fire >= TH.fire ? (st.fire || 0) + 1 : 0,
      wet: usable && m.wetness >= TH.wet ? st.wet + 1 : 0,
      change: usable && !blind && !(m.fire >= TH.fire) && m.change >= TH.change ? st.change + 1 : 0,   // flames change the slope's look – that is the fire, not a landslide
      flood: (usable || m.quality === 'lighting') && !blind && m.flood >= TH.flood ? st.flood + 1 : 0,   // heavy rain darkens everything – exactly when floods happen
      road: usable && !blind && m.roadChange >= TH.road && !(m.flood >= TH.flood) ? st.road + 1 : 0
    };
    const shaking = (m.shakeHits || 0) >= TH.shakeHits;
    const list = [];
    if (s.change >= TH.need && !shaking) list.push('SLOPE_CHANGE');   // a shaking camera changes every texture – judged after it settles
    if (s.wet >= TH.need) list.push('WET_SLOPE');
    if (s.flood >= TH.need) list.push('ROAD_FLOOD');
    if (s.road >= TH.need && !shaking) list.push('ROAD_OBSTRUCTION');
    if (shaking) list.push('CAMERA_SHAKE');
    if (s.fire >= TH.need) list.push('FIRE');
    if ((c.animalsInZone || 0) > 0) list.push('ANIMAL_ON_ROAD');
    if (c.vehiclesInZone + c.peopleInZone > 0 && list.some(x => x !== 'ANIMAL_ON_ROAD')) list.push('EXPOSED_IN_ZONE');
    return { state: s, list };
  }

  /** Stream watchdog: stale after `staleMs` without a new frame; exponential back-off; OFFLINE after 3 failed tries. */
  function watchdog(st, now, o = {}) {
    const staleMs = o.staleMs ?? 8000;
    const s = { ...st };
    if (s.lastFrame && now - s.lastFrame <= staleMs) { s.fails = 0; s.state = 'live'; s.retryAt = 0; return { ...s, action: null }; }
    if (!s.retryAt) { s.retryAt = now; }
    if (now < s.retryAt) return { ...s, action: null };
    s.fails = (s.fails || 0) + 1;
    s.state = s.fails >= 3 ? 'offline' : 'reconnecting';
    s.retryAt = now + Math.min(15000, 2000 * 2 ** Math.min(3, s.fails - 1));
    return { ...s, action: 'reconnect' };
  }
  const bust = url => url + (url.includes('?') ? '&' : '?') + '_t=' + Date.now();

  const api = { WHITELIST, MIN_SCORE, DEFAULT_ROI, TH, brown, flame, fireShare, weather, roadMetrics, motion, boxMask, inPoly, validRoi, classify, counts, smooth, lumaGrid, masks, ncc, slopeMetrics, flags, watchdog, bust };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  root.SmartSlopeCctv = api;
})(typeof window !== 'undefined' ? window : globalThis);
