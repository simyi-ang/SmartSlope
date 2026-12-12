/* SmartSlope multi-model forecasting engine (browser + Node). Mirrors lib/advanced_models.dart.
 *
 *  1. Kalman filter (constant-velocity, 2 states) – removes MPU6050 jitter and estimates creep velocity (°/min).
 *  2. Fukuzono inverse-velocity method – fits a line to 1/v over time; where it reaches 0 is the predicted failure time.
 *     Only reported when the slope is ACCELERATING with a good fit (R² ≥ 0.8, ≥ 5 points), otherwise "no acceleration".
 *  3. Gradient-boosted trees (GBDT) – TRAINED in python/train_gbdt.py and exported as JSON; never hand-made weights.
 *  4. Live benchmark – every model is scored against what actually happened 10 min later in the history
 *     (persistence = "tilt stays the same" is the baseline every model must beat).
 *  5. Ensemble – inverse-variance weights from that live benchmark (fallback: validation RMSE), plus model agreement.
 */
(function (root) {
  'use strict';
  const TEN = 10;

  // ---------- 1. Kalman filter ----------
  // state x = [tilt°, velocity °/min]; F = [[1,dt],[0,1]]; process noise for a random acceleration (q, °²/min³); measurement noise r (°²).
  function kalman(points, o) {
    o = Object.assign({ q: 2e-5, r: 0.15 * 0.15 }, o);
    const out = []; let x0 = null, x1 = 0, P = [[1, 0], [0, 0.01]], tPrev = null;
    for (const p of points) {
      if (!Number.isFinite(p.tilt) || !Number.isFinite(p.t)) continue;
      if (x0 === null) { x0 = p.tilt; tPrev = p.t; out.push({ t: p.t, raw: p.tilt, tilt: x0, v: 0 }); continue; }
      const dt = Math.min(30, Math.max(1 / 60, (p.t - tPrev) / 60000)); tPrev = p.t;
      // predict
      x0 += dt * x1;
      const q = o.q, Q00 = q * dt ** 3 / 3, Q01 = q * dt ** 2 / 2, Q11 = q * dt;
      const P00 = P[0][0] + dt * (P[1][0] + P[0][1]) + dt * dt * P[1][1] + Q00, P01 = P[0][1] + dt * P[1][1] + Q01, P10 = P[1][0] + dt * P[1][1] + Q01, P11 = P[1][1] + Q11;
      // update
      const y = p.tilt - x0, S = P00 + o.r, K0 = P00 / S, K1 = P10 / S;
      x0 += K0 * y; x1 += K1 * y;
      P = [[(1 - K0) * P00, (1 - K0) * P01], [P10 - K1 * P00, P11 - K1 * P01]];
      out.push({ t: p.t, raw: p.tilt, tilt: x0, v: x1 });
    }
    return out;
  }

  // ---------- 2. Fukuzono inverse-velocity ----------
  function fukuzono(series, o) {
    o = Object.assign({ windowMin: 60, vMin: 0.005, minPoints: 5, minR2: 0.8, critical: 5 }, o);
    if (!series.length) return { state: 'no-data' };
    const now = series[series.length - 1].t, pts = series.filter(s => now - s.t <= o.windowMin * 60000 && s.v > o.vMin);
    const last = series[series.length - 1];
    if (last.tilt >= o.critical) return { state: 'critical', ttfMin: 0, note: `Filtered tilt ${last.tilt.toFixed(2)}° ≥ ${o.critical}°` };
    if (pts.length < o.minPoints) return { state: 'stable', note: `Creep ${Math.max(0, last.v * 60).toFixed(2)}°/h – no acceleration` };
    const xs = pts.map(p => (p.t - now) / 60000), ys = pts.map(p => 1 / p.v), n = xs.length;
    const mx = xs.reduce((a, b) => a + b) / n, my = ys.reduce((a, b) => a + b) / n;
    let sxy = 0, sxx = 0, syy = 0; for (let i = 0; i < n; i++) { sxy += (xs[i] - mx) * (ys[i] - my); sxx += (xs[i] - mx) ** 2; syy += (ys[i] - my) ** 2; }
    if (sxx === 0) return { state: 'stable' };
    const b = sxy / sxx, a = my - b * mx, r2 = syy === 0 ? 0 : (sxy * sxy) / (sxx * syy);
    if (b >= 0) return { state: 'stable', note: 'Velocity not increasing (1/v not falling)' };
    const ttf = -a / b;   // minutes from now until 1/v → 0
    if (r2 < o.minR2) return { state: 'watch', r2, note: `Velocity rising but fit is weak (R² ${r2.toFixed(2)})` };
    return { state: 'accelerating', ttfMin: Math.max(0, ttf), r2, n, note: `1/v falling, R² ${r2.toFixed(2)} over ${n} points` };
  }

  // ---------- 3. GBDT (trained JSON from python/train_gbdt.py) ----------
  function gbdtPredict(m, x) {
    if (!m || !m.trees) return null;
    const f = m.features.map(k => Number(x[k]));
    if (f.some(v => !Number.isFinite(v))) return null;
    let s = m.init;
    for (const tr of m.trees) {
      let i = 0; while (tr.l[i] !== -1) i = f[tr.f[i]] <= tr.t[i] ? tr.l[i] : tr.r[i];
      s += m.lr * tr.v[i];
    }
    return m.target === 'delta' ? x.tilt_t0_deg + s : s;
  }

  // ---------- 4. live benchmark ----------
  // rows: [{t, tilt, soil, rain, vib}] oldest → newest. predictors: {name: (row, filteredPoint) => tilt10}
  function backtest(rows, predictors, tol = 90000) {
    const ks = kalman(rows), byT = new Map(ks.map(k => [k.t, k]));
    const err = Object.fromEntries(Object.keys(predictors).map(k => [k, []]));
    let j = 0;
    for (let i = 0; i < rows.length; i++) {
      const target = rows[i].t + TEN * 60000;
      while (j < rows.length - 1 && rows[j].t < target - tol) j++;
      while (j < rows.length - 1 && Math.abs(rows[j + 1].t - target) <= Math.abs(rows[j].t - target)) j++;   // the reading CLOSEST to +10 min
      const r = rows[j]; if (!r || Math.abs(r.t - target) > tol || !Number.isFinite(r.tilt)) continue;
      for (const [k, fn] of Object.entries(predictors)) {
        const p = fn(rows[i], byT.get(rows[i].t)); if (Number.isFinite(p)) err[k].push(p - r.tilt);
      }
    }
    const out = {};
    for (const [k, e] of Object.entries(err)) out[k] = e.length ? { n: e.length, mae: e.reduce((a, b) => a + Math.abs(b), 0) / e.length, rmse: Math.sqrt(e.reduce((a, b) => a + b * b, 0) / e.length) } : { n: 0 };
    return out;
  }

  // ---------- 5. ensemble ----------
  function ensemble(preds, rmse) {
    const ks = Object.keys(preds).filter(k => Number.isFinite(preds[k]) && Number.isFinite(rmse[k]) && rmse[k] > 0);
    if (!ks.length) return null;
    const w = Object.fromEntries(ks.map(k => [k, 1 / Math.max(1e-4, rmse[k]) ** 2])), W = ks.reduce((a, k) => a + w[k], 0);
    const value = ks.reduce((a, k) => a + w[k] * preds[k], 0) / W;
    const sigma = Math.sqrt(1 / W);   // combined uncertainty (independent-error assumption)
    const spread = Math.max(...ks.map(k => preds[k])) - Math.min(...ks.map(k => preds[k]));
    const agreement = Math.max(0, Math.min(1, 1 - spread / (4 * Math.max(...ks.map(k => rmse[k])))));
    return { value, sigma, lo: value - 1.96 * sigma, hi: value + 1.96 * sigma, weights: Object.fromEntries(ks.map(k => [k, w[k] / W])), agreement, spread };
  }

  const kalmanProjection = (k) => k ? k.tilt + Math.max(-0.05, Math.min(0.5, k.v)) * TEN : null;   // capped trend (°/min)

  const api = { kalman, fukuzono, gbdtPredict, backtest, ensemble, kalmanProjection };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  root.SmartSlopeModels = api;

  // ================= browser UI (right panel + 3D badge) =================
  if (typeof window === 'undefined') return;
  let gbdt = null;
  fetch('engineering/models/manifest.json', { cache: 'no-store' }).then(r => r.ok ? r.json() : null)
    .then(m => m && m.gbdt ? fetch('engineering/models/' + m.gbdt, { cache: 'no-store' }).then(r => r.ok ? r.json() : null) : null)
    .then(j => { gbdt = j; }).catch(() => {});
  function start(T) {
    const anchor = document.getElementById('opsDrift'); if (!anchor) return setTimeout(() => start(T), 800);
    anchor.insertAdjacentHTML('afterend', `<div class="opsH">🧠 Model ensemble & time-to-failure</div><div id="mdlBox" class="mute">Collecting history…</div>`);
    const st = document.createElement('style'); st.textContent = `#mdlBox table{width:100%;border-collapse:collapse;font-size:11.5px;margin-top:4px}#mdlBox td,#mdlBox th{padding:2px 4px;border-bottom:1px solid #e2e8f0;text-align:right}#mdlBox td:first-child,#mdlBox th:first-child{text-align:left}#mdlBox .best{background:#ecfdf5;font-weight:700}.ttfBadge{background:#7f1d1d;color:#fff;font:800 12px system-ui;padding:5px 9px;border-radius:999px;box-shadow:0 2px 10px #0006}.ttfBadge.watch{background:#92400e}`;
    document.head.append(st);
    const el = document.createElement('div'); el.className = 'ttfBadge'; const badge = new T.CSS2DObject(el); badge.visible = false;
    badge.position.set(-6, T.surfaceY(-6, 0) + 6, 0); T.scene.add(badge);
    const rowsOf = () => {
      const h = (T.live?.history || []).map(r => ({ t: Date.parse(r.created_at), tilt: +r.tilt, soil: +r.soil, rain: +r.rain, vib: +r.vib })).filter(r => Number.isFinite(r.t) && Number.isFinite(r.tilt));
      return h.sort((a, b) => a.t - b.t);
    };
    function tick() {
      const rows = rowsOf(), box = document.getElementById('mdlBox'); if (!box) return;
      if (T.mode() === 'sim' || rows.length < 6) { box.textContent = T.mode() === 'sim' ? 'Live models pause during the simulator (they use real history only).' : 'Needs at least 6 readings of history.'; badge.visible = false; return; }
      const mdl = T.live?.model, mlrFn = r => { const p = T.mlr({ soil: r.soil, rain: r.rain, tilt: r.tilt, vib: r.vib, sensor_status: 'OK', created_at: new Date(r.t).toISOString() }, mdl); return Number.isFinite(p) ? p : null; };
      const feat = r => ({ soil_pct: r.soil, rain_pct: r.rain, tilt_t0_deg: r.tilt, vib_last_60s: r.vib });
      const predictors = { 'No change (baseline)': r => r.tilt, 'MLR': mlrFn, 'Kalman trend': (r, k) => kalmanProjection(k) };
      if (gbdt) predictors['GBDT (trained)'] = r => gbdtPredict(gbdt, feat(r));
      const bt = backtest(rows, predictors), ks = kalman(rows), k = ks[ks.length - 1], last = rows[rows.length - 1];
      const now = { 'No change (baseline)': last.tilt, 'MLR': mlrFn(last), 'Kalman trend': kalmanProjection(k) };
      if (gbdt) now['GBDT (trained)'] = gbdtPredict(gbdt, feat(last));
      const fallback = { 'No change (baseline)': Number(mdl?.baseline_rmse) || .0959, 'MLR': Number(mdl?.rmse) || .0959, 'Kalman trend': .12, 'GBDT (trained)': Number(gbdt?.rmse) || .1 };
      const rm = Object.fromEntries(Object.keys(now).map(n => [n, bt[n]?.n >= 5 ? bt[n].rmse : fallback[n]]));
      const E = ensemble(now, rm), bestName = Object.keys(rm).sort((a, b) => rm[a] - rm[b])[0];
      const F = fukuzono(ks);
      box.innerHTML = `<table><tr><th>Model</th><th>Now → +10 min</th><th>MAE</th><th>RMSE</th><th>Weight</th></tr>${Object.keys(now).map(n => `<tr class="${n === bestName ? 'best' : ''}"><td>${n}</td><td>${Number.isFinite(now[n]) ? now[n].toFixed(2) + '°' : '–'}</td><td>${bt[n]?.n ? bt[n].mae.toFixed(3) : '–'}</td><td>${rm[n].toFixed(3)}${bt[n]?.n >= 5 ? '' : '*'}</td><td>${E?.weights[n] != null ? Math.round(E.weights[n] * 100) + '%' : '–'}</td></tr>`).join('')}</table>
        ${E ? `<div style="margin-top:4px"><b>Ensemble ${E.value.toFixed(2)}°</b> (95%: ${E.lo.toFixed(2)}–${E.hi.toFixed(2)}°) · models agree ${Math.round(E.agreement * 100)}% · Kalman tilt ${k.tilt.toFixed(2)}° (raw ${last.tilt.toFixed(2)}°), creep ${(k.v * 60).toFixed(3)}°/h</div>` : ''}
        <div style="margin-top:3px"><b>Fukuzono time-to-failure:</b> ${F.state === 'accelerating' ? `<b class="warnTxt">≈ ${Math.round(F.ttfMin)} min</b> (${F.note})` : F.state === 'critical' ? '<b class="warnTxt">critical now</b>' : F.note || F.state}</div>
        <small>MAE/RMSE = live back-test on this station’s last ${rows.length} readings (forecast vs the reading 10 min later); * = too few pairs, validation value used.${gbdt ? '' : ' GBDT: no trained model yet – run python/train_gbdt.py.'}</small>`;
      badge.visible = F.state === 'accelerating' || F.state === 'watch' || F.state === 'critical';
      el.className = 'ttfBadge' + (F.state === 'watch' ? ' watch' : '');
      el.textContent = F.state === 'accelerating' ? `⏱ Fukuzono: failure in ≈ ${Math.round(F.ttfMin)} min` : F.state === 'critical' ? '⏱ Critical tilt reached' : '⏱ Creep accelerating – watch';
      root.SmartSlopeModelsLast = { ensemble: E, fukuzono: F, benchmark: bt, kalman: k };
    }
    tick(); setInterval(tick, 5000);
  }
  const boot = () => window.SmartSlopeTwin ? start(window.SmartSlopeTwin) : window.addEventListener('smartslope-twin-api', () => start(window.SmartSlopeTwin), { once: true });
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', boot); else boot();
})(typeof window !== 'undefined' ? window : globalThis);
