/* SmartSlope command-centre add-ons for the 3D twin
 *  • OASIS CAP v1.2 alert export (XML + JSON) with EN / BM / 中文 info blocks and a runout polygon
 *  • Trilingual public alert text + voice announcement (Web Speech API)
 *  • Explainable AI: input attribution, 95% forecast band, live forecast-drift check
 *  • "Command sent" vs "ESP32 confirmed" barrier marker
 *  • Sensor coverage zones, driver / drone / ESP32-CAM views, camera-vs-twin wipe comparison
 */
(function () {
  'use strict';

  const L = {
    en: { name: 'English', lang: 'en-US', voice: 'en',
      HIGH_RISK: ['LANDSLIDE WARNING – ROAD CLOSED', 'Do not enter. Turn back and use another route. Stay away from the slope.'],
      WARNING: ['SLOPE WARNING – DRIVE WITH CARE', 'Slow down, do not stop near the slope and follow officer instructions.'],
      NORMAL: ['Slope normal – road open', 'No action needed.'],
      OTHER: ['Monitoring offline – check on site', 'Sensors are not reporting. Treat the slope with caution until checked.'],
      haz: { slide: 'landslide', debris_flow: 'debris flow', flood: 'flood', rockfall: 'rockfall', earthquake: 'earthquake', road_collapse: 'road collapse', tsunami: 'tsunami', fallen_tree: 'fallen tree', wildfire: 'fire', operator_closure: 'operator closure' },
      at: 'at', sim: 'EXERCISE – simulation, not a real event.' },
    ms: { name: 'Bahasa Melayu', lang: 'ms-MY', voice: 'ms',
      HIGH_RISK: ['AMARAN TANAH RUNTUH – JALAN DITUTUP', 'Jangan masuk. Patah balik dan gunakan jalan lain. Jauhi cerun.'],
      WARNING: ['AMARAN CERUN – PANDU DENGAN BERHATI-HATI', 'Perlahankan kenderaan, jangan berhenti berhampiran cerun dan ikut arahan pegawai.'],
      NORMAL: ['Cerun normal – jalan dibuka', 'Tiada tindakan diperlukan.'],
      OTHER: ['Pemantauan luar talian – periksa di tapak', 'Sensor tidak melapor. Berhati-hati sehingga cerun diperiksa.'],
      haz: { slide: 'tanah runtuh', debris_flow: 'aliran puing', flood: 'banjir', rockfall: 'batu jatuh', earthquake: 'gempa bumi', road_collapse: 'jalan runtuh', tsunami: 'tsunami', fallen_tree: 'pokok tumbang', wildfire: 'kebakaran', operator_closure: 'penutupan oleh operator' },
      at: 'di', sim: 'LATIHAN – simulasi, bukan kejadian sebenar.' },
    zh: { name: '中文', lang: 'zh-CN', voice: 'zh',
      HIGH_RISK: ['山崩警报 – 道路封闭', '请勿进入。请掉头改道，远离斜坡。'],
      WARNING: ['斜坡警告 – 小心驾驶', '请减速，切勿在斜坡附近停车，并听从人员指示。'],
      NORMAL: ['斜坡正常 – 道路开放', '无需采取行动。'],
      OTHER: ['监测离线 – 请现场检查', '传感器没有回报。检查之前请保持警惕。'],
      haz: { slide: '山崩', debris_flow: '泥石流', flood: '洪水', rockfall: '落石', earthquake: '地震', road_collapse: '道路坍塌', tsunami: '海啸', fallen_tree: '树木倒塌', wildfire: '火灾', operator_closure: '人工封路' },
      at: '位于', sim: '演习 – 模拟情景，并非真实事件。' }
  };
  const esc = s => String(s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&apos;' }[c]));

  function init(T) {
    const { THREE, scene } = T, $ = id => document.getElementById(id);
    const R = window.SmartSlopeRunout;
    injectCss();
    let lang = 'en'; try { lang = localStorage.getItem('smartslope.lang') || 'en'; } catch (_) {}

    // ---------- status-card box ----------
    const card = $('sumCard'); if (!card) return;
    card.insertAdjacentHTML('beforeend', `<details id="opsBox" class="opsBox"><summary>🧠 Explainable AI · 📢 Public alert (CAP v1.2)</summary>
      <div class="opsRow"><select id="opsLang" aria-label="Alert language">${Object.entries(L).map(([k, v]) => `<option value="${k}">${v.name}</option>`).join('')}</select>
        <button id="opsSpeak">🔊 Announce</button><label class="opsChk"><input type="checkbox" id="opsAuto"> auto</label>
        <button id="opsCap">⤓ CAP XML</button><button id="opsCapJ">⤓ CAP JSON</button></div>
      <div id="opsMsg" class="opsMsg"></div>
      <div class="opsH">Why is the risk at this level? <span class="mute">(share of risk pressure – how close each input is to its threshold)</span></div><div id="opsAttr"></div>
      <div class="opsH">10-minute tilt forecast</div><div id="opsFc" class="mute"></div>
      <div class="opsH">Forecast drift check</div><div id="opsDrift" class="mute"></div>
      <div class="opsH">Runout &amp; infrastructure at risk</div><div id="opsRun" class="mute"></div></details>`);
    $('opsLang').value = lang;
    $('opsLang').onchange = e => { lang = e.target.value; try { localStorage.setItem('smartslope.lang', lang); } catch (_) {} update(); };
    $('opsSpeak').onclick = () => speak(true);
    $('opsCap').onclick = () => download(capXml(), 'application/cap+xml', 'xml');
    $('opsCapJ').onclick = () => download(JSON.stringify(capObj(), null, 2), 'application/json', 'json');

    // ---------- shared situation ----------
    function situation() {
      const level = T.level(), hz = (T.hazards() || []).filter(h => h !== 'operator_closure' || true), r = T.reading() || {}, fc = T.forecast() || {};
      const sat = Number.isFinite(r.soil) ? Math.min(1, Math.max(0, (r.soil - 20) / 75)) : .3;
      const fos = T.SIMX?.active && /FoS ([\d.]+)/.test(T.SIMX.label) ? +T.SIMX.label.match(/FoS ([\d.]+)/)[1] : (level === 'HIGH_RISK' ? .95 : level === 'WARNING' ? 1.15 : 1.4);
      const run = R ? R.runout({ saturation: sat, tilt: r.tilt ?? 0, fos }) : null;
      const exercise = T.mode() === 'sim' || !!T.SIMX?.active, test = !!T.live?.demo;
      return { level, hz, r, fc, run, exercise, test, fos };
    }
    const lvKey = lv => ['HIGH_RISK', 'WARNING', 'NORMAL'].includes(lv) ? lv : 'OTHER';
    function message(S, lg) {
      const t = L[lg], [head, instr] = t[lvKey(S.level)], hz = S.hz.map(h => t.haz[h] || h).join(' + ');
      const where = R ? R.SITE.name + ': ' : '';
      return { head: head + (hz && S.level === 'HIGH_RISK' ? ` (${hz})` : ''), body: `${where}${instr}${S.exercise ? ' ' + t.sim : ''}` };
    }

    // ---------- CAP v1.2 ----------
    function capObj() {
      const S = situation(), now = new Date(), iso = d => d.toISOString().replace(/\.\d{3}Z$/, '+00:00');
      const high = S.level === 'HIGH_RISK', warn = S.level === 'WARNING';
      const observed = S.hz.length > 0 || (S.r.tilt ?? 0) >= 5;
      const cats = new Set(['Geo']); if (S.hz.some(h => ['flood', 'tsunami', 'debris_flow'].includes(h))) cats.add('Met'); if (S.hz.includes('wildfire')) cats.add('Fire');
      const area = { areaDesc: R ? `${R.SITE.name} – ${R.SITE.area}` : 'SmartSlope monitored slope',
        polygon: S.run ? S.run.polygon.map(([a, b]) => `${a.toFixed(6)},${b.toFixed(6)}`).join(' ') : undefined,
        circle: R ? `${R.SITE.lat.toFixed(6)},${R.SITE.lon.toFixed(6)} ${(Math.max(.1, (S.run?.length || 20) / 1000 * 3)).toFixed(2)}` : undefined };
      const info = Object.keys(L).map(lg => { const m = message(S, lg); return {
        language: L[lg].lang, category: [...cats], event: high ? (S.hz.length ? S.hz.map(h => L.en.haz[h] || h).join(' + ') : 'landslide') : 'slope instability',
        responseType: high ? ['Avoid', 'Evacuate'] : warn ? ['Monitor'] : ['None'],
        urgency: high ? 'Immediate' : warn ? 'Expected' : 'Unknown', severity: high ? (S.hz.length > 1 ? 'Extreme' : 'Severe') : warn ? 'Moderate' : 'Minor',
        certainty: observed ? 'Observed' : high ? 'Likely' : warn ? 'Possible' : 'Unlikely',
        senderName: 'SmartSlope slope monitoring – ' + (R?.SITE.id || 'smartslope-01'), headline: m.head, description: describe(S, lg), instruction: m.body,
        expires: iso(new Date(now.getTime() + (high ? 60 : 30) * 60000)),
        parameter: [{ valueName: 'tilt_deg', value: String(S.r.tilt ?? '') }, { valueName: 'soil_pct', value: String(S.r.soil ?? '') }, { valueName: 'rain_pct', value: String(S.r.rain ?? '') },
          { valueName: 'vibration_per_60s', value: String(S.r.vib ?? '') }, { valueName: 'forecast_tilt_10min_deg', value: S.fc.value != null ? S.fc.value.toFixed(2) : '' },
          { valueName: 'runout_m', value: S.run ? S.run.length.toFixed(1) : '' }],
        area }; });
      return { identifier: `smartslope-01-${now.getTime()}`, sender: 'smartslope-01@smartslope.invalid', sent: iso(now),
        status: S.exercise ? 'Exercise' : S.test ? 'Test' : 'Actual', msgType: 'Alert', scope: 'Public',
        note: S.exercise ? 'Generated from the SmartSlope disaster simulator' : undefined, info };
    }
    function describe(S, lg) {
      const r = S.r, run = S.run;
      if (lg === 'ms') return `Kecondongan ${r.tilt ?? '–'}°, kelembapan tanah ${r.soil ?? '–'}%, plat hujan ${r.rain ?? '–'}%, getaran ${r.vib ?? '–'}/60 s.` + (run ? ` Jangkaan larian runtuhan ${run.length.toFixed(0)} m${run.blocksRoad ? ', menghalang jalan' : ''}.` : '');
      if (lg === 'zh') return `倾斜 ${r.tilt ?? '–'}°，土壤湿度 ${r.soil ?? '–'}%，雨量板 ${r.rain ?? '–'}%，振动 ${r.vib ?? '–'}/60 秒。` + (run ? `预计土石流动距离 ${run.length.toFixed(0)} 米${run.blocksRoad ? '，将阻断道路' : ''}。` : '');
      return `Tilt ${r.tilt ?? '–'}°, soil moisture ${r.soil ?? '–'}%, rain plate ${r.rain ?? '–'}%, vibration ${r.vib ?? '–'}/60 s.` + (run ? ` Estimated debris runout ${run.length.toFixed(0)} m${run.blocksRoad ? ', reaching the road' : ''}.` : '');
    }
    function capXml() {
      const c = capObj(), tag = (n, v) => v == null || v === '' ? '' : `<${n}>${esc(v)}</${n}>`;
      const infos = c.info.map(i => `  <info>
    ${tag('language', i.language)}
    ${i.category.map(x => tag('category', x)).join('')}
    ${tag('event', i.event)}
    ${i.responseType.map(x => tag('responseType', x)).join('')}
    ${tag('urgency', i.urgency)}${tag('severity', i.severity)}${tag('certainty', i.certainty)}
    ${tag('expires', i.expires)}
    ${tag('senderName', i.senderName)}
    ${tag('headline', i.headline)}
    ${tag('description', i.description)}
    ${tag('instruction', i.instruction)}
    ${i.parameter.filter(p => p.value !== '').map(p => `<parameter>${tag('valueName', p.valueName)}${tag('value', p.value)}</parameter>`).join('')}
    <area>${tag('areaDesc', i.area.areaDesc)}${tag('polygon', i.area.polygon)}${tag('circle', i.area.circle)}</area>
  </info>`).join('\n');
      return `<?xml version="1.0" encoding="UTF-8"?>
<alert xmlns="urn:oasis:names:tc:emergency:cap:1.2">
  ${tag('identifier', c.identifier)}
  ${tag('sender', c.sender)}
  ${tag('sent', c.sent)}
  ${tag('status', c.status)}
  ${tag('msgType', c.msgType)}
  ${tag('scope', c.scope)}
  ${tag('note', c.note)}
${infos}
</alert>
`;
    }
    function download(text, type, ext) {
      const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([text], { type }));
      a.download = `smartslope_cap_${new Date().toISOString().slice(0, 19).replace(/[:T]/g, '-')}.${ext}`; a.click(); setTimeout(() => URL.revokeObjectURL(a.href), 4000);
    }

    // ---------- voice ----------
    let lastSpoken = '';
    function speak(force) {
      if (!('speechSynthesis' in window)) { $('opsMsg').insertAdjacentHTML('beforeend', '<div class="mute">This browser has no speech output.</div>'); return; }
      const S = situation(), m = message(S, lang), key = S.level + S.hz.join() + lang;
      if (!force && key === lastSpoken) return; lastSpoken = key;
      speechSynthesis.cancel();
      const u = new SpeechSynthesisUtterance(`${m.head}. ${m.body}`); u.lang = L[lang].lang; u.rate = .95;
      const v = speechSynthesis.getVoices().find(v => v.lang && v.lang.toLowerCase().startsWith(L[lang].voice)); if (v) u.voice = v;
      speechSynthesis.speak(u);
    }

    // ---------- explainable AI ----------
    function attribution(S) {
      const r = S.r, TH = T.TH, items = [];
      const push = (name, v) => { if (v > 0) items.push([name, v]); };
      push('Tilt (MPU6050)', Number.isFinite(r.tilt) ? Math.min(1.5, Math.abs(r.tilt) / TH.tiltHigh) : 0);
      push('Soil moisture', Number.isFinite(r.soil) ? Math.min(1.5, r.soil / TH.soilWarn) * .8 : 0);
      push('Rain plate', Number.isFinite(r.rain) ? Math.min(1.5, r.rain / TH.rainHigh) * .8 : 0);
      push('Vibration (SW-420)', Number.isFinite(r.vib) ? Math.min(1.5, r.vib / TH.vibHigh) : 0);
      if (S.fc.value != null && Number.isFinite(r.tilt)) push('10-min forecast trend', Math.min(1.5, Math.max(0, (S.fc.value - r.tilt) / 2)));
      if (S.hz.length) push(T.SIMX?.active ? 'Simulated hazard' : 'Camera (ESP32-CAM + AI)', 1.5);
      const sum = items.reduce((a, [, v]) => a + v, 0) || 1;
      return items.map(([n, v]) => [n, 100 * v / sum]).sort((a, b) => b[1] - a[1]);
    }
    function driftCheck() {
      const h = (T.live?.history || []).filter(x => Number.isFinite(x.tilt) && Number.isFinite(Date.parse(x.created_at))).sort((a, b) => Date.parse(a.created_at) - Date.parse(b.created_at));
      const errM = [], errP = [];
      for (let i = 0, j = 0; i < h.length; i++) {
        const t0 = Date.parse(h[i].created_at) + 600000;
        while (j < h.length && Date.parse(h[j].created_at) < t0 - 60000) j++;
        if (j < h.length && Math.abs(Date.parse(h[j].created_at) - t0) <= 60000) {
          const p = T.mlr(h[i]); const pred = Number.isFinite(p) ? p : h[i].tilt;
          errM.push(Math.abs(pred - h[j].tilt)); errP.push(Math.abs(h[i].tilt - h[j].tilt));
        }
      }
      const last = a => a.slice(-30), mae = a => a.length ? a.reduce((x, y) => x + y, 0) / a.length : NaN;
      return { n: last(errM).length, model: mae(last(errM)), persist: mae(last(errP)) };
    }

    // ---------- 3D: barrier command marker + sensor coverage ----------
    const cmdEl = document.createElement('div'); cmdEl.className = 'lbl keep opsCmd'; const cmdLbl = new T.CSS2DObject(cmdEl); cmdLbl.position.set(11.15, 4.3, 17.1); scene.add(cmdLbl);
    const ringPts = []; for (let i = 0; i <= 64; i++) { const a = i / 64 * Math.PI * 2; ringPts.push(new THREE.Vector3(Math.cos(a) * 2.2, 0, Math.sin(a) * 2.2)); }
    const ringGeo = new THREE.BufferGeometry().setFromPoints(ringPts);
    const dashed = new THREE.Line(ringGeo, new THREE.LineDashedMaterial({ color: 0xfbbf24, dashSize: .35, gapSize: .25 })); dashed.computeLineDistances();
    const solid = new THREE.Line(ringGeo, new THREE.LineBasicMaterial({ color: 0xff2d40 }));
    for (const o of [dashed, solid]) { o.position.set(11.15, .95, 17.1); o.visible = false; scene.add(o); }
    const cover = new THREE.Group(); cover.visible = false; scene.add(cover);
    const ZONES = { S1: [4, 0x38bdf8, 'Rain plate'], S2: [1.6, 0x8b5a2b, 'Soil probe'], S3: [3, 0xa78bfa, 'Tilt'], S4: [6, 0xf97316, 'Vibration'], S5: [9, 0x22c55e, 'Camera'] };
    for (const [id, [r, c]] of Object.entries(ZONES)) { const p = T.SPOS[id]; if (!p) continue;
      const m = new THREE.Mesh(new THREE.SphereGeometry(r, 28, 16), new THREE.MeshBasicMaterial({ color: c, transparent: true, opacity: .13, depthWrite: false }));
      m.position.set(p.x, p.y ?? T.surfaceY(p.x, p.z), p.z); cover.add(m);
      const w = new THREE.Mesh(new THREE.SphereGeometry(r, 16, 10), new THREE.MeshBasicMaterial({ color: c, wireframe: true, transparent: true, opacity: .25 })); w.position.copy(m.position); cover.add(w); }

    // ---------- views ----------
    const net = document.querySelector('[data-view="network"]');
    if (net) net.parentElement.insertAdjacentHTML('afterend', `<div class="opsViews"><button data-ov="driver">🚗 Driver</button><button data-ov="drone">🛸 Drone</button><button data-ov="cam">📷 ESP32-CAM</button><button data-ov="wipe">⇆ Photo/twin</button><button data-ov="cover">◎ Coverage</button><button data-ov="ar">📱 AR on phone</button></div>`);
    document.querySelectorAll('[data-ov]').forEach(b => b.onclick = () => {
      const v = b.dataset.ov;
      if (v === 'driver') T.flyTo([13.4, 2.2, 44], [13.2, 1.6, 0]);
      if (v === 'drone') T.flyTo([3, 70, .5], [3, 0, 0]);
      if (v === 'cam') T.engView('cam');
      if (v === 'cover') { cover.visible = !cover.visible; b.classList.toggle('on', cover.visible); }
      if (v === 'wipe') openWipe();
      if (v === 'ar') openAR();
    });
    const wipe = document.createElement('div'); wipe.id = 'opsWipe'; wipe.hidden = true;
    wipe.innerHTML = '<img alt="Latest ESP32-CAM photo"><div class="opsWipeBar"><span>📷 Camera photo</span><input type="range" min="0" max="100" value="50" aria-label="Wipe position"><span>3D twin</span><button>✕</button></div><div class="opsWipeLine"></div>';
    document.body.append(wipe);
    const wImg = wipe.querySelector('img'), wRange = wipe.querySelector('input'), wLine = wipe.querySelector('.opsWipeLine');
    const setWipe = () => { const v = +wRange.value; wImg.style.clipPath = `inset(0 ${100 - v}% 0 0)`; wLine.style.left = v + '%'; };
    wRange.oninput = setWipe; wipe.querySelector('button').onclick = () => { wipe.hidden = true; };
    function openWipe() {
      const src = T.cameraImage();
      if (!src) { alert('No camera photo yet. Start the camera, or use Camera demo in the status card.'); return; }
      T.engView('cam'); wImg.src = src; wipe.hidden = false; setWipe();
    }

    // ---------- AR on a phone: QR code to engineering/ar.html (needs HTTPS) ----------
    function openAR() {
      const url = new URL('engineering/ar.html', location.href).href, secure = location.protocol === 'https:';
      let m = $('opsAR');
      if (!m) { document.body.insertAdjacentHTML('beforeend', `<div id="opsAR" class="opsModal"><div><b>📱 SmartSlope in AR</b><div id="opsQR"></div><code></code><p class="mute"></p><button>Close</button></div></div>`); m = $('opsAR'); m.querySelector('button').onclick = () => m.hidden = true; }
      m.hidden = false; m.querySelector('code').textContent = url;
      m.querySelector('p').innerHTML = (secure ? 'Scan with an Android phone (Chrome + Google Play Services for AR). Tap <b>Place connected twin in AR</b>, then tap the table. iPhone: the 3D model opens in Quick Look.' :
        '⚠ AR needs <b>HTTPS</b>. This page is on ' + location.protocol + '//' + location.host + '. Host the web build on Firebase Hosting / Vercel / GitHub Pages, or run a tunnel (e.g. <code>cloudflared tunnel --url http://localhost:PORT</code>) and open the https link.') +
        ' The phone shows the live status from Supabase (public status must be enabled).';
      const qr = $('opsQR'); qr.innerHTML = '';
      const draw = () => new window.QRCode(qr, { text: url, width: 180, height: 180 });
      if (window.QRCode) draw(); else { const sc = document.createElement('script'); sc.src = 'https://cdn.jsdelivr.net/npm/qrcodejs@1.0.0/qrcode.min.js'; sc.onload = draw; sc.onerror = () => qr.textContent = 'QR library offline – type the address below.'; document.head.append(sc); }
    }

    // ---------- periodic update ----------
    let lastLevel = '';
    function update() {
      const S = situation(), m = message(S, lang);
      $('opsMsg').className = 'opsMsg ' + lvKey(S.level);
      $('opsMsg').innerHTML = `<b>${esc(m.head)}</b><span>${esc(m.body)}</span>`;
      // Virtual sensor substitution: soil probe missing → estimate from rain plate (+ camera wetness) so the rules keep running.
      if (!Number.isFinite(S.r.soil) && Number.isFinite(S.r.rain) && !T.SIMX?.active) {
        const est = Math.round(Math.min(95, 25 + .6 * S.r.rain));
        $('opsMsg').insertAdjacentHTML('beforeend', `<span class="opsDeg">⚠ Degraded mode – soil probe not reporting. Virtual moisture ≈ ${est}% from the rain plate. Repair the probe.</span>`);
      }
      $('opsAttr').innerHTML = attribution(S).map(([n, p]) => `<div class="opsBar"><span>${n}</span><i style="width:${p.toFixed(0)}%"></i><b>${p.toFixed(0)}%</b></div>`).join('') || '<span class="mute">No inputs yet.</span>';
      const model = T.live?.model, rmse = Number(model?.rmse) || .0959;
      if (S.fc.value != null) { const lo = S.fc.value - 1.96 * rmse, hi = S.fc.value + 1.96 * rmse;
        $('opsFc').innerHTML = `<b>${S.fc.value.toFixed(2)}°</b> · 95% band ${lo.toFixed(2)}° – ${hi.toFixed(2)}° (± 1.96 × RMSE ${rmse.toFixed(3)}° from validation)` + (model && model.beats_no_change_baseline === false ? '<br>Model ≈ "no change" baseline on validation data – treat as a trend indicator.' : '');
      } else $('opsFc').textContent = 'No forecast available (no model and no recent trend).';
      const d = driftCheck();
      $('opsDrift').innerHTML = d.n ? `Last ${d.n} checks (forecast made 10 min earlier vs measured): model error ${d.model.toFixed(2)}° · "no change" error ${d.persist.toFixed(2)}°. ` +
        (d.model > Math.max(.3, 1.25 * d.persist) ? '<b class="warnTxt">Forecast is worse than "no change" – recalibrate zero tilt or retrain.</b>' : '<b class="okTxt">No drift: forecast is at least as good as "no change".</b>') : 'Needs about 10 minutes of history to compare forecasts with what happened.';
      $('opsRun').innerHTML = S.run ? `Travel angle ${S.run.alpha.toFixed(0)}° → runout ≈ <b>${S.run.length.toFixed(0)} m</b>, width ${S.run.width.toFixed(0)} m. ` + S.run.assets.map(a => a[lang] || a.en).join(' · ') + (R.SITE.approx ? ' <span class="mute">(site coordinates approximate)</span>' : '') : '';
      // barrier: command vs confirmed
      const A = T.act(), closing = S.level === 'HIGH_RISK' || A.barrier === 'CLOSED';
      const confirmed = A.src === 'reported' && A.barrier === 'CLOSED';
      solid.visible = closing && confirmed; dashed.visible = closing && !confirmed; cmdLbl.visible = closing;
      cmdEl.className = 'lbl keep opsCmd ' + (confirmed ? 'ok' : 'wait');
      cmdEl.textContent = confirmed ? `✔ CONFIRMED CLOSED by ESP32${A.servo != null ? ' · servo ' + A.servo + '°' : ''}` : S.exercise || S.test ? 'SIMULATED closure (twin only)' : '⏳ COMMAND SENT – awaiting ESP32 confirmation';
      if ($('opsAuto').checked && S.level !== lastLevel && ['HIGH_RISK', 'WARNING'].includes(S.level)) speak(false);
      // Incident decision support pops up once per HIGH RISK event (live, camera or simulation).
      if (S.level === 'HIGH_RISK' && lastLevel !== 'HIGH_RISK' && window.SmartSlopeOpenResponse) {
        let t = $('opsToast');
        if (!t) { document.body.insertAdjacentHTML('beforeend', '<div id="opsToast" class="opsToast" role="alert"><b>🚑 HIGH RISK – incident decision support ready</b><span>Best response, safest approach, resources and what happens if nobody acts.</span><div><button id="opsToastGo">Open response plan</button><button id="opsToastX">Later</button></div></div>'); t = $('opsToast');
          $('opsToastGo').onclick = () => { t.hidden = true; window.SmartSlopeOpenResponse(); }; $('opsToastX').onclick = () => { t.hidden = true; }; }
        t.hidden = false;
      }
      lastLevel = S.level;
    }
    T.onFrame(() => { if (dashed.visible) dashed.material.dashOffset = (dashed.material.dashOffset || 0) - .02; });
    setInterval(update, 1000); update();
    window.SmartSlopeCAP = { xml: capXml, object: capObj };   // for the operations console and tests
  }

  function injectCss() {
    const s = document.createElement('style');
    s.textContent = `.opsBox{margin-top:10px;border-top:1px solid var(--line);padding-top:8px;font-size:12px}.opsBox summary{cursor:pointer;font-weight:700}
    .opsRow{display:flex;flex-wrap:wrap;gap:5px;align-items:center;margin:7px 0}.opsRow button,.opsRow select{width:auto!important;padding:4px 8px;font-size:11.5px}.opsChk{display:flex!important;gap:3px;align-items:center;font-size:11px}.opsChk input{width:auto!important}
    .opsMsg{border-radius:9px;padding:7px 9px;display:flex;flex-direction:column;gap:2px;border-left:5px solid #94a3b8;background:#f1f5f9;color:#1e293b}.opsMsg.HIGH_RISK{background:#b4233a;color:#fff;border-color:#ff8a9a}.opsMsg.WARNING{background:#fffbeb;color:#78470a;border-color:#f59e0b}.opsMsg.NORMAL{background:#ecfdf5;color:#065f46;border-color:#10b981}
    .opsH{font-weight:700;margin:9px 0 3px;font-size:11.5px}.opsBar{display:grid;grid-template-columns:130px 1fr 38px;align-items:center;gap:6px;font-size:11px;margin:2px 0}.opsBar i{display:block;height:8px;border-radius:4px;background:linear-gradient(90deg,#8b5cf6,#ef4444);min-width:2px}.opsBar b{text-align:right}
    .warnTxt{color:#d97706}.okTxt{color:#059669}.mute{color:var(--mute)}
    .opsViews{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:4px;margin:6px 0}.opsViews button{font-size:10.5px;padding:4px 2px;min-width:0;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.opsViews button.on{background:var(--accent);color:#fff}
    .lbl.opsCmd{font-weight:700}.lbl.opsCmd.wait{background:#78350f;color:#fde68a;border:1px dashed #fbbf24}.lbl.opsCmd.ok{background:#7f1d1d;color:#fff;border:1px solid #fca5a5}
    #opsWipe{position:fixed;inset:0;z-index:30;pointer-events:none}#opsWipe[hidden]{display:none}#opsWipe img{position:absolute;inset:0;width:100%;height:100%;object-fit:cover}
    .opsWipeLine{position:absolute;top:0;bottom:0;width:3px;background:#fff;box-shadow:0 0 8px #000}.opsWipeBar{position:absolute;left:50%;bottom:24px;transform:translateX(-50%);display:flex;gap:10px;align-items:center;background:#0b1622e6;color:#fff;padding:8px 14px;border-radius:999px;pointer-events:auto;font-size:12px}.opsWipeBar input{width:260px}.opsWipeBar button{width:auto!important}
    .opsToast{position:fixed;left:50%;top:86px;transform:translateX(-50%);z-index:35;background:#7f1d1d;color:#fff;border-radius:14px;padding:12px 16px;display:flex;flex-direction:column;gap:6px;box-shadow:0 12px 40px #0006;max-width:440px}.opsToast[hidden]{display:none}.opsToast div{display:flex;gap:8px}.opsToast button{width:auto!important}
        .opsDeg{margin-top:4px;font-size:11px;background:#fffbeb;color:#78470a;border-radius:6px;padding:3px 6px}
    .opsModal{position:fixed;inset:0;background:#0009;z-index:40;display:grid;place-items:center}.opsModal[hidden]{display:none}.opsModal>div{background:#fff;color:#111;border-radius:14px;padding:16px;max-width:360px;display:flex;flex-direction:column;gap:8px;align-items:center;text-align:center}.opsModal code{font-size:11px;word-break:break-all}.opsModal button{width:auto!important}
    body.compact .opsBox,body.compact .opsViews{display:none}`;
    document.head.append(s);
  }

  const start = () => { if (window.SmartSlopeTwin && !window.__opsStarted) { window.__opsStarted = true; init(window.SmartSlopeTwin); } };
  if (window.SmartSlopeTwin) start(); else window.addEventListener('smartslope-twin-api', start, { once: true });
})();
