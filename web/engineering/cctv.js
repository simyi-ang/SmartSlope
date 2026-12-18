/* SmartSlope live AI CCTV (web/engineering/cctv.html).
 *  Source  : ESP32-CAM MJPEG stream (http://<ip>:81/stream) – or a synthetic DEMO scene when no camera is reachable.
 *  AI      : TensorFlow.js + COCO-SSD (lite_mobilenet_v2) in the browser – vehicles / people, whitelist + score ≥ 0.55.
 *  Regions : slope ROI (wetness, texture change, lighting vs a locked baseline) and road danger-zone ROI
 *            (red box = inside the zone, yellow = outside).
 *  Output  : postMessage {type:'cctv-telemetry'} to the parent (Flutter) every analysis; {type:'cctv-snapshot'} on request.
 *  The CCTV is ADVISORY – it never sets HIGH RISK by itself.
 *  ESP32-CAM firmware must send  Access-Control-Allow-Origin: *  on /stream, otherwise the video is shown
 *  but the browser forbids reading its pixels (AI disabled, shown as "view only"). */
(() => {
  'use strict';
  const C = window.SmartSlopeCctv, $ = id => document.getElementById(id);
  const qs = new URLSearchParams(location.search), TEST = qs.has('test');
  const view = $('view'), vx = view.getContext('2d'), img = $('src'), vid = $('vid');
  const raw = document.createElement('canvas'); raw.width = 640; raw.height = 480;   // clean frame (no overlay) – analysis, AI and baseline read this
  const rx = raw.getContext('2d', { willReadFrequently: true });
  const work = document.createElement('canvas'); work.width = 320; work.height = 240;
  const wx = work.getContext('2d', { willReadFrequently: true });
  const store = { get(k, d) { try { return JSON.parse(localStorage.getItem(k)) ?? d; } catch (_) { return d; } }, set(k, v) { try { localStorage.setItem(k, JSON.stringify(v)); } catch (_) {} } };

  let url = streamUrl(qs.get('src') || store.get('ss-cctv-url', ''));
  // source: 'stream' (ESP32-CAM) · 'webcam' / 'file' (real AI on real video, for testing without the station camera) · 'demo' (scripted)
  let source = ['stream', 'webcam', 'file', 'demo'].includes(qs.get('source')) ? qs.get('source') : qs.has('demo') || !url ? 'demo' : 'stream';
  let demo = source === 'demo', camStream = null, lastVT = -1, lastDraw = 0, lastTick = 0, roi = store.get('ss-cctv-roi', null); if (!C.validRoi(roi)) roi = C.DEFAULT_ROI;
  let showRoi = true, editing = false, drag = null;
  let base = null, wd = { lastFrame: 0 }, cors = 'try', model = null, modelState = 'loading', busy = false;
  let aiGrid = null, sceneHits = 0, lastCur = null;   // the picture the AI last judged – a new scene invalidates its answer
  let auth = null, aiRes = null, aiBusy = false, aiLast = 0, aiNote = '', aiLiveSince = 0, aiSeenZone = 0, aiSeenFlags = '';
  let prevGrid = null, shakeHist = [], dets = [], hist = [], metrics = null, flagState = undefined, flagList = [], lastAnalysis = 0, inferMs = null;
  let frames = 0, fps = 0, fpsT = performance.now(), lastSig = '', lastGood = null, offlineSince = null;

  // ---------- AI model (CDN; works offline only with the scripted demo) ----------
  function loadScript(src) { return new Promise((ok, no) => { const s = document.createElement('script'); s.src = src; s.onload = ok; s.onerror = () => no(Error('blocked: ' + src)); document.head.append(s); }); }
  async function loadModel() {
    if (TEST && window.__cctvDetector) { model = window.__cctvDetector; modelState = 'test'; return; }
    try {
      await loadScript('https://cdn.jsdelivr.net/npm/@tensorflow/tfjs@4.22.0/dist/tf.min.js');
      await loadScript('https://cdn.jsdelivr.net/npm/@tensorflow-models/coco-ssd@2.2.3/dist/coco-ssd.min.js');
      model = await window.cocoSsd.load({ base: 'lite_mobilenet_v2' }); modelState = 'coco-ssd';
    } catch (e) { model = null; modelState = 'unavailable'; console.warn('COCO-SSD not loaded:', e.message); }
  }

  // ---------- source: MJPEG stream ----------
  function connect() {
    if (source !== 'stream' || !url) return;
    const bust = C.bust(url);
    // A failed load can mean "no CORS header" OR "camera not reachable". Probe once without CORS:
    // if THAT works, the camera really lacks the header (view only); if it fails too, the camera is
    // simply offline – stay in 'try' so the AI works as soon as the camera comes up.
    img.onload = () => { wd.lastFrame = performance.now(); if (cors === 'probe') cors = 'blocked'; };
    img.onerror = () => {
      if (cors === 'try') { cors = 'probe'; img.removeAttribute('crossorigin'); img.src = C.bust(url); return; }
      if (cors === 'probe' || cors === 'blocked') cors = 'try';   // unreachable, not a CORS problem
    };
    if (cors === 'try') img.crossOrigin = 'anonymous'; else img.removeAttribute('crossorigin');
    img.src = bust;
  }
  // ESP32-CAM video lives at http://<ip>:81/stream. Accept what people usually type:
  //   172.20.10.4  ·  http://172.20.10.4  ·  http://172.20.10.4:81  ·  …/capture  →  http://172.20.10.4:81/stream
  function streamUrl(u) {
    u = (u || '').trim(); if (!u) return '';
    if (!/^[a-z]+:\/\//i.test(u)) u = 'http://' + u;
    let x; try { x = new URL(u); } catch (_) { return u; }
    const path = x.pathname.replace(/\/+$/, '');
    if (path === '' || path === '/capture' || path === '/index.html') {
      if (!x.port || x.port === '80') x.port = '81';
      x.pathname = '/stream';
    }
    return x.toString();
  }
  function setUrl(u) {
    url = streamUrl(u); cors = 'try';
    if (url && url !== (u || '').trim()) { $('url').value = url; say('Using the stream address ' + url, 3500); }
    store.set('ss-cctv-url', url);
    if (!url) { say('Enter the camera stream address first.', 2500); return; }
    if (location.protocol === 'https:' && url.startsWith('http:'))
      say('This page is HTTPS, so the browser blocks the http:// camera. Run the app on http://localhost (flutter run) or use the camera relay.', 9000);
    setSource('stream');
  }
  function stopVideo() { if (camStream) { camStream.getTracks().forEach(t => t.stop()); camStream = null; } vid.pause(); vid.srcObject = null; vid.removeAttribute('src'); lastVT = -1; }
  function setSource(k) {
    stopVideo(); if (k !== 'stream') img.removeAttribute('src');
    source = k; demo = k === 'demo'; $('srcSel').value = k; if (demo) { raw.width = 640; raw.height = 480; }
    $('url').hidden = $('go').hidden = k !== 'stream'; $('pick').hidden = k !== 'file';
    wd = { lastFrame: 0 }; hist = []; dets = []; flagState = undefined; lastGood = null; prevGrid = null; shakeHist = []; base = loadBase();
    if (typeof forgetAi === 'function') forgetAi();   // a new source = a new scene
    if (k === 'demo') startDemo();
    else if (k === 'stream') connect();
    else if (k === 'webcam') startWebcam();
    else if (k === 'file' && !vid.src) $('file').click();
  }
  async function startWebcam() {
    if (!navigator.mediaDevices?.getUserMedia) { say(window.isSecureContext ? 'This browser has no camera access.' : 'Webcam needs http://localhost or https – open the app as http://localhost:<port> on this PC.', 5000); return; }
    try { camStream = await navigator.mediaDevices.getUserMedia({ video: { width: { ideal: 640 }, height: { ideal: 480 }, facingMode: 'environment' }, audio: false });
      if (source !== 'webcam') { stopVideo(); return; } vid.srcObject = camStream; await vid.play(); }
    catch (e) { say('Webcam not available: ' + (e.name === 'NotAllowedError' ? 'permission denied – allow the camera in the address bar.' : e.message), 5000); }
  }

  // ---------- source: DEMO = virtual ESP32-CAM inside the 3D twin on the same page (same world, same events) ----------
  let twinApi = null, twinSeen = 0, twinBoxes = [], lastTwin = 0, twinEvery = 400, demoKind = 'synthetic';
  function findTwin() {   // same-origin sibling frame that runs slope_twin.html (not the small dashboard preview)
    if (twinApi && performance.now() - twinSeen < 5000) return twinApi;
    twinApi = null;
    try { for (let i = 0; i < parent.frames.length; i++) { const f = parent.frames[i]; if (f === window) continue;
      try { if (f.SmartSlopeTwin?.cctvView && !f.document.body.classList.contains('compact')) { twinApi = f.SmartSlopeTwin; break; } } catch (_) {} } } catch (_) {}
    twinSeen = performance.now(); return twinApi;
  }
  // ---------- source: DEMO fallback (synthetic scene, scripted detections – when no twin is on the page) ----------
  const D = { t0: 0, cars: [] };
  function startDemo() {
    D.t0 = performance.now(); base = null; flagState = undefined; hist = [];
    D.cars = [{ x: -0.2, lane: 0.70, v: 0.07, c: '#d1d5db', stop: null }, { x: 1.1, lane: 0.84, v: -0.09, c: '#ef4444', stop: null }, { x: -0.6, lane: 0.70, v: 0.06, c: '#3b82f6', stop: 0.55 }];
  }
  function drawDemo(ctx, w, h, now) {
    const t = (now - D.t0) / 1000, wet = Math.min(0.45, Math.max(0, (t - 12) / 40)), scar = t > 26;
    ctx.fillStyle = '#9cc3e6'; ctx.fillRect(0, 0, w, h);
    ctx.fillStyle = '#5a6b3a'; ctx.beginPath(); ctx.moveTo(0, .04 * h); ctx.lineTo(w, .04 * h); ctx.lineTo(w, .48 * h); ctx.lineTo(0, .60 * h); ctx.fill();
    let s = 11; const rnd = () => (s = (s * 16807) % 2147483647) / 2147483647;
    for (let i = 0; i < 420; i++) { const x = rnd() * w, y = (.05 + rnd() * .5) * h, r = 3 + rnd() * 9, k = 1 - wet;
      ctx.fillStyle = `rgb(${(70 + rnd() * 80) * k | 0},${(85 + rnd() * 80) * k | 0},${(40 + rnd() * 40) * k | 0})`; ctx.fillRect(x, y, r, r); }
    if (scar) { ctx.fillStyle = '#7b4a26'; ctx.beginPath(); ctx.moveTo(.30 * w, .10 * h); ctx.lineTo(.52 * w, .12 * h); ctx.lineTo(.60 * w, .52 * h); ctx.lineTo(.22 * w, .56 * h); ctx.fill(); }
    ctx.fillStyle = '#d9d4cc'; ctx.fillRect(0, .58 * h, w, .04 * h);   // wall / kerb (background reference)
    ctx.fillStyle = '#3f4147'; ctx.beginPath(); ctx.moveTo(0, .62 * h); ctx.lineTo(w, .50 * h); ctx.lineTo(w, h); ctx.lineTo(0, h); ctx.fill();
    ctx.strokeStyle = '#f8fafc'; ctx.setLineDash([18, 14]); ctx.lineWidth = 3; ctx.beginPath(); ctx.moveTo(0, .80 * h); ctx.lineTo(w, .74 * h); ctx.stroke(); ctx.setLineDash([]);
    const out = [];
    for (const c of D.cars) {
      if (!(c.stop != null && scar && Math.abs(c.x - c.stop) < 0.02)) c.x += c.v / 30;
      if (c.x > 1.25) c.x = -0.25; if (c.x < -0.25) c.x = 1.25;
      const bw = .16 * w, bh = .10 * h, x = c.x * w - bw / 2, y = c.lane * h - bh;
      ctx.fillStyle = c.c; ctx.fillRect(x, y, bw, bh); ctx.fillStyle = '#111'; ctx.fillRect(x + bw * .12, y + bh * .8, bw * .18, bh * .25); ctx.fillRect(x + bw * .7, y + bh * .8, bw * .18, bh * .25);
      if (x + bw > 0 && x < w) out.push({ class: 'car', score: 0.86, bbox: [Math.max(0, x), y, Math.min(bw, w - Math.max(0, x)), bh * 1.05] });
    }
    const px = (.05 + ((t * .03) % .5)) * w; ctx.fillStyle = '#f59e0b'; ctx.fillRect(px, .60 * h, 10, 26);
    out.push({ class: 'person', score: 0.74, bbox: [px - 3, .60 * h, 16, 30] });
    return out;
  }

  // ---------- baseline (per stream) ----------
  const baseKey = () => 'ss-cctv-base:' + (source === 'stream' ? url : source);
  function loadBase() { const b = store.get(baseKey(), null); return b && Array.isArray(b.g) ? b : null; }
  function lockBase() {
    const g = grab(); if (!g) { say('No readable frame yet – baseline not locked.'); return; }
    base = { ...C.lumaGrid(g.data, g.width, g.height), at: new Date().toISOString() }; if (!demo) store.set(baseKey(), base);
    flagState = undefined; say('Baseline locked ' + new Date().toLocaleTimeString('en-MY') + ' – changes are now measured against this view.', 2500);
  }

  // ---------- frame grab for analysis ----------
  function grab() {
    try { wx.drawImage(raw, 0, 0, work.width, work.height); return wx.getImageData(0, 0, work.width, work.height); }
    catch (_) { return null; }   // tainted canvas (stream without CORS) – view only
  }

  // ---------- render loop ----------
  function frame(now) {
    requestAnimationFrame(frame);
    // the page was blocked (e.g. the 3D twin rendering on a slow PC) – that time is not the camera's fault
    const gap = now - (lastTick || now); lastTick = now; if (gap > 1200 && wd.lastFrame) wd.lastFrame += gap;
    if (now - lastDraw < 66) return; lastDraw = now;   // ≈ 15 fps is enough for CCTV and leaves the GPU to the 3D twin
    let scripted = null;
    if (demo) {
      const tw = parent !== window ? findTwin() : null;
      if (tw) {   // render the twin from the ESP32-CAM position ≈ 2-3×/s (keeps the 3D view fluid)
        if (now - lastTwin > twinEvery) { lastTwin = now; try { const t0 = performance.now(); const v = tw.cctvView(raw.width, raw.height); twinEvery = Math.min(2000, Math.max(400, (performance.now() - t0) * 8));   // slow PC → fewer twin renders, the 3D view stays usable
 if (v) { rx.drawImage(v.canvas, 0, 0); twinBoxes = v.boxes; wd.lastFrame = now; if (demoKind !== 'twin') { demoKind = 'twin'; base = null; D.t0 = now; } } } catch (e) { twinApi = null; } }
        scripted = twinBoxes;
      } else { if (demoKind !== 'synthetic') { demoKind = 'synthetic'; base = null; D.t0 = now; } scripted = drawDemo(rx, raw.width, raw.height, now); wd.lastFrame = now; }
    }
    else if (source === 'webcam' || source === 'file') {
      if (vid.readyState >= 2 && vid.videoWidth) {
        if (raw.width !== vid.videoWidth || raw.height !== vid.videoHeight) { raw.width = vid.videoWidth; raw.height = vid.videoHeight; }
        rx.drawImage(vid, 0, 0, raw.width, raw.height);
        if (vid.currentTime !== lastVT) { lastVT = vid.currentTime; wd.lastFrame = now; }
      }
    }
    else if (img.naturalWidth > 0) {
      if (raw.width !== img.naturalWidth || raw.height !== img.naturalHeight) { raw.width = img.naturalWidth; raw.height = img.naturalHeight; }
      try { rx.drawImage(img, 0, 0, raw.width, raw.height); } catch (_) {}
      if (cors === 'try') { try { const d = rx.getImageData(0, 0, 8, 6).data; let sig = 0; for (let i = 0; i < d.length; i += 4) sig = (sig * 31 + d[i] + d[i + 1] * 7) | 0; const sg = String(sig); if (sg !== lastSig) { lastSig = sg; wd.lastFrame = now; } } catch (_) { cors = 'blocked'; } }
      else wd.lastFrame = now;   // cannot read pixels → trust the element while it renders
    } else if (lastGood) rx.putImageData(lastGood, 0, 0);
    else { rx.fillStyle = '#111'; rx.fillRect(0, 0, raw.width, raw.height); }
    if (view.width !== raw.width || view.height !== raw.height) { view.width = raw.width; view.height = raw.height; }
    vx.drawImage(raw, 0, 0);   // display copy; the overlay is drawn only here

    if (!demo) {
      const s = C.watchdog(wd, now);
      if (s.action === 'reconnect') connect();
      if (s.state === 'live' && wd.state && wd.state !== 'live') forgetAi('🧠 Camera back – AI checking the scene again…');   // may be a different picture now
      wd = s; if (s.state === 'offline' && !offlineSince) offlineSince = new Date(); if (s.state === 'live') offlineSince = null;
    }
    const state = demo ? 'demo' : wd.state || 'connecting';
    $('state').className = 'pill ' + state;
    $('state').textContent = demo ? (demoKind === 'twin' ? 'DEMO · 3D twin camera' : 'DEMO · scripted') : state === 'live' ? (source === 'webcam' ? 'LIVE · webcam (test)' : source === 'file' ? 'LIVE · video file (test)' : cors === 'blocked' ? 'LIVE · view only' : 'LIVE') : state === 'offline' ? 'OFFLINE' : state.toUpperCase();

    if (scripted) dets = C.classify(scripted, view.width, view.height, roi);   // demo: boxes follow the scripted objects every frame
    if (now - lastAnalysis > 700 && !document.hidden && (demo || state === 'live')) { lastAnalysis = now; analyse(scripted); }
    overlay(state);
    frames++; if (now - fpsT > 1000) { fps = Math.round(frames * 1000 / (now - fpsT)); frames = 0; fpsT = now; }
  }

  async function analyse(scripted) {
    const g = grab();
    if (g) {
      lastGood = demo ? null : rx.getImageData(0, 0, raw.width, raw.height);
      const cur = C.lumaGrid(g.data, g.width, g.height);
      lastCur = cur;
      if (aiRes && aiGrid && aiGrid.gw === cur.gw) {   // the picture changed a lot since the AI judged it → that answer is for another scene
        const all = cur.g.map((_, k) => k), diff = 1 - C.ncc(cur.g, aiGrid.g, all);
        sceneHits = diff > 0.35 ? sceneHits + 1 : 0;
        if (sceneHits >= 2) { log('log', '🧠 new scene on camera – previous AI answer dropped, checking again'); forgetAi('🧠 New scene – AI checking again…'); }
      }
      const fine = C.lumaGrid(g.data, g.width, g.height, 64, 48);   // fine grid only for camera shake
      const mv = C.motion(fine, prevGrid, roi); prevGrid = fine;
      shakeHist.push(mv != null && mv >= C.TH.shake);   // whole picture shifted ≥ 1 fine cell (≈ 10 px) if (shakeHist.length > 5) shakeHist.shift();
      metrics = { ...C.slopeMetrics(cur, base, roi), ...C.roadMetrics(cur, base, roi, dets), motion: mv, shakeHits: shakeHist.filter(Boolean).length,
        fire: C.fireShare(cur, roi), sky: C.weather(cur, base) };
      if (demo && !base && performance.now() - D.t0 > 1200) lockBase();
    } else metrics = null;
    if (scripted) { dets = C.classify(scripted, view.width, view.height, roi); inferMs = 0; }
    else if (model && g && !busy) {
      busy = true; const t = performance.now();
      try { dets = C.classify(await model.detect(raw, 20), raw.width, raw.height, roi); } catch (e) { dets = []; console.warn(e); }
      inferMs = Math.round(performance.now() - t); busy = false;
    } else if (!g || !model) dets = [];
    hist.push(C.counts(dets)); if (hist.length > 10) hist.shift();
    const f = C.flags(metrics || { quality: 'none' }, C.smooth(hist), flagState); flagState = f.state; flagList = f.list;
    aiTriggers(demo ? 'demo' : wd.state);
    if (!demo && wd.state === 'live') logEvents(metrics);
    publish();
  }

  // ---------- overlay ----------
  const poly = (p, stroke, fill, dash) => {
    vx.beginPath(); p.forEach(([x, y], i) => (i ? vx.lineTo : vx.moveTo).call(vx, x * view.width, y * view.height)); vx.closePath();
    if (fill) { vx.fillStyle = fill; vx.fill(); } vx.setLineDash(dash || []); vx.strokeStyle = stroke; vx.lineWidth = 2; vx.stroke(); vx.setLineDash([]);
  };
  function overlay(state) {
    const w = view.width, h = view.height, sc = w / 640;
    if (showRoi || editing) {
      poly(roi.slope, '#22d3ee', 'rgba(34,211,238,.07)', [8, 6]);
      poly(roi.road, '#ef4444', 'rgba(239,68,68,.10)');
      vx.font = `700 ${12 * sc}px system-ui`; vx.fillStyle = '#22d3ee'; vx.fillText('SLOPE ROI', roi.slope[0][0] * w + 6, roi.slope[0][1] * h + 16 * sc);
      vx.fillStyle = '#fca5a5'; vx.fillText('ROAD DANGER ZONE', roi.road[0][0] * w + 6, roi.road[0][1] * h + 16 * sc);
      if (editing) for (const k of ['slope', 'road']) for (const [x, y] of roi[k]) { vx.fillStyle = '#fff'; vx.beginPath(); vx.arc(x * w, y * h, 7 * sc, 0, 7); vx.fill(); }
    }
    for (const d of dets) {
      const [x, y, bw, bh] = d.box, col = d.inZone ? '#ef4444' : d.kind === 'animal' ? '#fb923c' : '#facc15';
      vx.strokeStyle = col; vx.lineWidth = 3 * sc; vx.strokeRect(x * w, y * h, bw * w, bh * h);
      const lbl = `${d.label} ${Math.round(d.score * 100)}%${d.inZone ? ' · IN ZONE' : ''}`;
      vx.font = `700 ${12 * sc}px system-ui`; const tw = vx.measureText(lbl).width + 8 * sc;
      vx.fillStyle = col; vx.fillRect(x * w, Math.max(0, y * h - 17 * sc), tw, 17 * sc); vx.fillStyle = '#111'; vx.fillText(lbl, x * w + 4 * sc, Math.max(12 * sc, y * h - 4 * sc));
    }
    vx.font = `700 ${12 * sc}px ui-monospace,monospace`; vx.fillStyle = '#000a'; vx.fillRect(0, h - 20 * sc, w, 20 * sc); vx.fillStyle = '#fff';
    vx.fillText(`SmartSlope CCTV · smartslope-01 · ${new Date().toLocaleString('en-MY')}${demo ? (demoKind === 'twin' ? ' · DEMO: virtual camera in the 3D twin' : ' · DEMO (scripted)') : source === 'webcam' ? ' · TEST: laptop webcam' : source === 'file' ? ' · TEST: video file' : ''}`, 6 * sc, h - 6 * sc);
    const inc = (demo ? [] : flagList).filter(x => INCIDENT_TXT[x]);
    if (inc.length && state === 'live') {
      vx.fillStyle = 'rgba(185,28,28,.88)'; vx.fillRect(0, 0, w, 26 * sc); vx.fillStyle = '#fff'; vx.font = `800 ${14 * sc}px system-ui`;
      vx.fillText('📹 OBSERVED: ' + inc.map(x => x === 'ROAD_OBSTRUCTION' && metrics?.obstruction === 'tree' ? 'FALLEN TREE ON ROAD' : INCIDENT_TXT[x]).join(' · ') + ' – check sensors', 8 * sc, 18 * sc);
    }
    const A = aiFresh();
    if ((A || aiNote) && !demo) {
      const hz = A && A.relevant && !['clear', 'uncertain'].includes(A.situation) ? [A.situation, ...A.also].map(x => x.replace('_', ' ').toUpperCase()).join(' + ') : null;
      const txt = A ? `🧠 AI: ${hz ? hz + ' (' + A.confidence + ')' : A.relevant ? 'no hazard' : 'not a road scene'}${A.people_count >= 0 ? ' · ~' + A.people_count + ' people' : ''}${A.people_in_water ? ' (' + A.people_in_water + ' in water)' : ''}${A.weather !== 'uncertain' ? ' · ' + A.weather.replace('_', ' ') : ''} · ${Math.round((Date.now() - A.at) / 1000)} s ago` : aiNote;
      const y0 = inc.length && state === 'live' ? 26 * sc : 0;
      vx.font = `700 ${12.5 * sc}px system-ui`; const tw = vx.measureText(txt).width + 14 * sc;
      vx.fillStyle = hz ? 'rgba(124,45,18,.9)' : 'rgba(30,27,75,.82)'; vx.fillRect(0, y0, Math.min(w, tw), 22 * sc);
      vx.fillStyle = '#fff'; vx.fillText(txt, 7 * sc, y0 + 15.5 * sc);
    }
    if (state === 'offline' || state === 'reconnecting') { vx.fillStyle = 'rgba(0,0,0,.55)'; vx.fillRect(0, 0, w, h); vx.fillStyle = state === 'offline' ? '#fecaca' : '#fde68a'; vx.font = `800 ${22 * sc}px system-ui`;
      vx.fillText(state === 'offline' ? `CAMERA OFFLINE${offlineSince ? ' since ' + offlineSince.toLocaleTimeString('en-MY') : ''}` : 'RECONNECTING…', 20 * sc, h / 2); }
  }

  // ---------- 🧠 AI scene check (supabase/functions/smartslope-cctv-vision) ----------
  // Understands the frame without a baseline (grey flood water, people wading, collapse…). Runs on demand and on triggers,
  // never more than once per 30 s. Result format = the station camera AI's, so the 3D twin uses it directly.
  async function aiCheck(reason) {
    if (aiBusy || demo) return;
    if (!auth?.url || !auth?.token) { aiNote = '🧠 Sign in to SmartSlope to use the AI check'; return; }
    if (Date.now() - aiLast < 30000 && reason !== 'manual') return;
    const g = grab(); if (!g) { aiNote = '🧠 Frame not readable (camera without CORS?)'; return; }
    let image; try { image = raw.toDataURL('image/jpeg', 0.8); } catch (_) { aiNote = '🧠 Frame not readable'; return; }
    aiBusy = true; aiLast = Date.now(); aiNote = '🧠 AI checking the frame…';
    const judged = lastCur;
    try {
      const r = await fetch(auth.url + '/functions/v1/smartslope-cctv-vision', { method: 'POST',
        headers: { apikey: auth.key, Authorization: 'Bearer ' + auth.token, 'Content-Type': 'application/json' }, body: JSON.stringify({ image }) });
      const j = await r.json().catch(() => ({}));
      if (r.ok && j.available && j.vision) { aiRes = { ...j.vision, model: j.model, at: Date.now(), reason }; aiNote = ''; aiGrid = judged; sceneHits = 0;
        const V = j.vision, hz = V.relevant && !['clear', 'uncertain'].includes(V.situation) ? [V.situation, ...V.also].join(' + ') : '';
        if (hz && V.confidence !== 'low') { evSentAt = 0; pushEvidence(`🧠 AI: ${hz.replaceAll('_', ' ')} (${V.confidence})${V.people_count > 0 ? ` · ~${V.people_count} people` : ''}`, [V.situation, ...V.also]); }
        log(hz && V.confidence !== 'low' ? '3d' : 'log', `🧠 AI (${reason}): ${hz ? hz + ' – ' + V.confidence + ' confidence' : V.relevant ? 'no hazard' : 'not a road scene'}${V.summary ? ' · ' + V.summary : ''}`); }
      else aiNote = '🧠 ' + (j.reason || j.error || ('AI check failed – HTTP ' + r.status + (r.status === 404 ? ' (deploy smartslope-cctv-vision)' : '')));
    } catch (e) { aiNote = '🧠 AI check failed: ' + e.message; }
    aiBusy = false; publish();
  }
  // hand the annotated frame to the 3D twin's rescue panel as evidence (station camera only – not demo / tests)
  let evSentAt = 0;
  function pushEvidence(label, hazards) {
    if (demo || source !== 'stream' || Date.now() - evSentAt < 20000) return;
    const tw = parent !== window ? findTwin() : null; if (!tw?.setCctvEvidence) return;
    let image; try { image = view.toDataURL('image/jpeg', .8); } catch (_) { return; }
    evSentAt = Date.now(); tw.setCctvEvidence({ image, label, hazards, time: Date.now() });
  }
  function forgetAi(note) { aiRes = null; aiGrid = null; sceneHits = 0; aiSeenFlags = ''; aiSeenZone = 0; aiLast = 0; aiLiveSince = Date.now() - 6000; aiNote = note || ''; }
  const aiFresh = () => aiRes && Date.now() - aiRes.at <= 5 * 60000 ? aiRes : null;
  function needAuth() { try { if (parent !== window) parent.postMessage(JSON.stringify({ type: 'cctv-need-auth' }), location.origin); } catch (_) {} }
  let authAskedAt = 0;
  function aiTriggers(state) {   // when to ask the AI automatically
    if (demo || state !== 'live') { aiLiveSince = 0; return; }
    if (!auth?.token) {   // never fail silently: say why, and keep asking the app for the login
      aiNote = parent === window ? '🧠 AI check works inside the SmartSlope app (signed in)' : '🧠 AI check waiting for the SmartSlope login – sign in, then press 🧠 AI';
      if (Date.now() - authAskedAt > 10000) { authAskedAt = Date.now(); needAuth(); }
      aiLiveSince = 0; return;
    }
    if (aiNote.startsWith('🧠 AI check waiting')) aiNote = '';
    if (!aiLiveSince) aiLiveSince = Date.now();
    if (aiBusy || Date.now() - aiLast < 30000) return;   // cooldown – triggers stay pending until it ends
    const c = C.smooth(hist), zone = (c.vehiclesInZone || 0) + (c.peopleInZone || 0), fl = flagList.filter(f => f !== 'EXPOSED_IN_ZONE').join();
    if (!aiRes && Date.now() - aiLiveSince > 8000) return aiCheck(aiNote.includes('New scene') ? 'new scene' : 'first look');
    if (fl && fl !== aiSeenFlags) { aiSeenFlags = fl; return aiCheck('alarm: ' + fl); }
    if (zone > aiSeenZone) { aiSeenZone = zone; return aiCheck('people / vehicles in zone'); }
    if (aiRes && Date.now() - aiRes.at > 5 * 60000) return aiCheck('5-min check');
  }

  // ---------- 📋 event log: 3D (mirrored in the twin) · alert (operator alert) · log only (kept out of the 3D scene) ----------
  const LOG = [], prev = { zone: '', out: '', flags: new Set(), quality: '', ai: '' };
  function log(kind, text) {
    LOG.unshift({ t: new Date(), kind, text }); if (LOG.length > 60) LOG.pop();
    const el = $('log'); if (!el.hidden) paintLog();
  }
  function paintLog() {
    const K = { '3d': ['k3d', '3D'], alert: ['kal', 'ALERT'], log: ['klo', 'LOG'] };
    $('log').innerHTML = '<div style="font-weight:800">📋 CCTV event log</div>' + (LOG.length ? LOG.map(e => `<div><b class="${K[e.kind][0]}">${K[e.kind][1]}</b>${e.t.toLocaleTimeString('en-MY')} · ${e.text}</div>`).join('') : '<div>No events yet.</div>');
  }
  function logEvents(m) {
    const c = C.smooth(hist), bc = c.byClass || {};
    const zone = `${c.vehiclesInZone || 0} vehicle(s), ${c.peopleInZone || 0} person(s), ${c.animalsInZone || 0} animal(s)`;
    if (zone !== prev.zone) { if (prev.zone || c.vehiclesInZone + c.peopleInZone + (c.animalsInZone || 0)) log('3d', `in the danger zone: ${zone}`); prev.zone = zone; }
    const outTxt = `${Math.max(0, c.vehicles - c.vehiclesInZone)} vehicle(s), ${Math.max(0, c.people - c.peopleInZone)} person(s), ${Math.max(0, (c.animals || 0) - (c.animalsInZone || 0))} animal(s) outside the zone`;
    if (outTxt !== prev.out) { if (prev.out) log('log', outTxt + ' – not drawn in 3D'); prev.out = outTxt; }
    const now = new Set(flagList.filter(f => f !== 'EXPOSED_IN_ZONE'));
    const newInc = [...now].filter(f => !prev.flags.has(f) && INCIDENT_TXT[f]);
    if (newInc.length) { evSentAt = 0; pushEvidence('observed: ' + newInc.map(f => INCIDENT_TXT[f].toLowerCase()).join(' · '), newInc); }
    for (const f of now) if (!prev.flags.has(f)) log(f === 'CAMERA_SHAKE' || f === 'ANIMAL_ON_ROAD' ? 'alert' : '3d', (INCIDENT_TXT[f] || f) + ' – ' + (FLAG_TXT[f] || ''));
    for (const f of prev.flags) if (!now.has(f)) log('log', (INCIDENT_TXT[f] || f) + ' cleared');
    prev.flags = now;
    const q = m?.quality || ''; if (q !== prev.quality) { if (prev.quality && q !== 'ok') log('log', q === 'lighting' ? 'strong light change / glare – texture alarms paused' : q === 'dark' ? 'picture too dark – alarms paused' : 'no baseline'); prev.quality = q; }
    let corr = null; try { corr = parent !== window ? findTwin()?.cctvCorroboration?.() : null; } catch (_) {}
    const ct = corr ? corr.reasons.join(' · ') : '';
    if (ct !== (prev.corr || '')) { if (ct) log('alert', '🚨 CCTV confirmed by sensor → HIGH RISK in the twin: ' + ct); else if (prev.corr) log('log', 'sensor confirmation ended'); prev.corr = ct; }
    void bc;
  }

  // ---------- telemetry ----------
  const FLAG_TXT = { SLOPE_CHANGE: 'slope texture changed vs baseline (movement / landslide?)', WET_SLOPE: 'slope much darker than baseline (saturated?)',
    ROAD_FLOOD: 'muddy water covering the road (flood?)', ROAD_OBSTRUCTION: 'debris / rocks / tree on the road', CAMERA_SHAKE: 'whole picture shaking (earthquake or strong wind?)',
    FIRE: 'flames on the hillside (fire?)', ANIMAL_ON_ROAD: 'animal on the road – warn drivers',
    EXPOSED_IN_ZONE: 'people / vehicles inside the danger zone' };
  const INCIDENT_TXT = { FIRE: 'FIRE ON SLOPE', ANIMAL_ON_ROAD: 'ANIMAL ON ROAD', SLOPE_CHANGE: 'LANDSLIDE / SLOPE MOVEMENT', ROAD_FLOOD: 'FLOOD ON ROAD', ROAD_OBSTRUCTION: 'DEBRIS ON ROAD', CAMERA_SHAKE: 'SHAKING (EARTHQUAKE?)', WET_SLOPE: 'WET SLOPE' };
  const pct = v => v == null ? '–' : Math.round(v * 100) + '%';
  function tile(id, v, cls) { const e = $(id); e.querySelector('b').textContent = v; e.className = 't' + (cls ? ' ' + cls : ''); }
  function telemetry() {
    const live = demo || wd.state === 'live', aiOn = live && (demo || (model && cors === 'try'));
    const c = aiOn ? C.smooth(hist) : null;
    return { type: 'cctv-telemetry', at: new Date().toISOString(), state: demo ? 'demo' : wd.state || 'connecting', demo, demoKind: demo ? demoKind : null, source, test: source === 'webcam' || source === 'file', online: live,
      model: demo ? (demoKind === 'twin' ? 'twin ground truth' : 'scripted') : modelState, ai: !!aiOn, viewOnly: cors === 'blocked', fps, inferMs,
      counts: c, metrics: live && metrics ? { wetness: metrics.wetness, change: metrics.change, lighting: metrics.lighting, quality: metrics.quality, refLum: metrics.refLum, slopeLum: metrics.slopeLum, flood: metrics.flood, roadChange: metrics.roadChange, motion: metrics.motion, obstruction: metrics.obstruction, fire: metrics.fire } : null,
      weather: live && metrics?.sky ? metrics.sky : null,
      ai: live ? aiFresh() : null,
      flags: live ? flagList : [], baselineAt: base?.at || null };
  }
  function publish() {
    const t = telemetry(), c = t.counts, m = t.metrics || {};
    tile('tVeh', c ? c.vehiclesInZone : '–', c?.vehiclesInZone ? 'bad' : ''); tile('tPpl', c ? c.peopleInZone : '–', c?.peopleInZone ? 'bad' : '');
    tile('tAll', c ? `${c.vehicles} 🚗 · ${c.people} 🚶` : '–');
    tile('tWet', m.quality === 'ok' ? pct(m.wetness) : m.quality === 'nobaseline' ? 'no baseline' : m.quality || '–', m.wetness >= C.TH.wet ? 'warn' : '');
    tile('tChg', m.quality === 'ok' ? pct(m.change) : '–', m.change >= C.TH.change ? 'bad' : '');
    tile('tLux', m.lighting != null ? '×' + m.lighting.toFixed(2) : '–', m.quality === 'lighting' || m.quality === 'dark' ? 'warn' : '');
    tile('tAi', t.demo ? (demoKind === 'twin' ? '3D twin (truth)' : 'scripted demo') : t.viewOnly ? 'off (no CORS)' : t.model === 'coco-ssd' ? `COCO-SSD · ${t.inferMs ?? '–'} ms` : t.model, !t.ai && !t.demo ? 'warn' : '');
    const fl = $('flags'); fl.style.display = t.flags.length ? 'block' : 'none';
    fl.textContent = '⚠️ Advisory: ' + t.flags.map(x => FLAG_TXT[x] || x).join(' · ') + ' – check the sensors; the CCTV alone never closes the road.';
    $('hint').textContent = hint();
    try { parent !== window && parent.postMessage(JSON.stringify(t), location.origin); } catch (_) {}
  }
  function hint() {
    if (demo && demoKind === 'twin') return 'DEMO: virtual ESP32-CAM inside the 3D twin – same position, same world. Whatever happens in the twin (rain, landslide, traffic stopping) appears here; boxes are the twin\'s true vehicles / people (not AI). Choose “Laptop webcam” to test the real AI.';
    if (demo) return 'DEMO: synthetic scene – boxes are scripted, not AI. Choose “Laptop webcam” or “Video file” to test the real AI, or “ESP32-CAM stream” for the station camera.';
    if (source === 'webcam' || source === 'file') return `REAL AI TEST on ${source === 'webcam' ? 'your laptop webcam' : 'a video file'}: COCO-SSD runs on every frame${modelState === 'coco-ssd' ? '' : ' (model ' + modelState + ')'}. Test frames are never stored as incident evidence. Drag the red zone (✎ Edit ROI) over the road in your video.`;
    if (location.protocol === 'https:' && /^http:/i.test(url)) return '⚠️ This page is HTTPS but the camera is HTTP – the browser blocks it (mixed content). Serve the app over http on the LAN, or put the camera behind an HTTPS proxy.';
    if (source === 'stream' && wd && (wd.state === 'offline' || wd.state === 'reconnecting'))
      return `Cannot reach ${url}. Check: (1) the address ends in :81/stream; (2) close every other tab/app showing this camera – the ESP32-CAM serves ONE viewer at a time; (3) this computer is on the same Wi-Fi/hotspot as the camera; (4) press Connect again.`;
    if (cors === 'blocked') return 'View only: the camera does not send Access-Control-Allow-Origin, so the AI cannot read the pixels. Add httpd_resp_set_hdr(req, "Access-Control-Allow-Origin", "*") to the ESP32-CAM stream handler.';
    if (modelState === 'unavailable') return 'AI model could not be downloaded (no internet?) – slope metrics still run; vehicle / person counts are off.';
    if (!base) return 'No baseline yet – press 🔒 Lock baseline once in normal, dry daylight conditions.';
    const m = metrics || {}, pc = v => v == null ? '–' : Math.round(v * 100) + '%', W = m.sky;
    return `Sky: ${W ? (W.night ? 'night · ' : '') + W.weather.replace('_', ' ') : '–'} · slope wet ${pc(m.wetness)} · slope change ${pc(m.change)} · road flood ${pc(m.flood)} · road change ${pc(m.roadChange)} · ${fps} fps · red = in the danger zone, yellow = outside, orange = animal.`;
  }
  function say(t, ms) { const m = $('msg'); m.textContent = t; m.style.display = 'block'; clearTimeout(say.t); if (ms) say.t = setTimeout(() => m.style.display = 'none', ms); }

  // ---------- snapshot ----------
  function snapshot(type = 'image/jpeg') { try { return view.toDataURL(type, 0.86); } catch (_) { return null; } }   // null if the canvas is tainted
  window.addEventListener('message', e => {
    if (e.origin !== location.origin || e.source !== parent) return;
    let d = e.data; if (typeof d === 'string') { try { d = JSON.parse(d); } catch (_) { return; } }
    if (d?.type === 'cctv-snapshot-request') parent.postMessage(JSON.stringify({ type: 'cctv-snapshot', id: d.id, dataUrl: snapshot(), telemetry: telemetry() }), location.origin);
    if (d?.type === 'cctv-config' && typeof d.url === 'string' && d.url !== url) { $('url').value = d.url; setUrl(d.url); }
    if (d?.type === 'cctv-auth') auth = d.token ? { url: String(d.url || ''), key: String(d.key || ''), token: String(d.token) } : null;
  });

  // ---------- controls ----------
  $('url').value = url;
  $('go').onclick = () => setUrl($('url').value);
  $('url').onkeydown = e => { if (e.key === 'Enter') setUrl($('url').value); };
  $('srcSel').onchange = () => setSource($('srcSel').value);
  $('pick').onclick = () => $('file').click();
  $('file').onchange = () => { const f = $('file').files?.[0]; if (!f) return; stopVideo(); vid.src = URL.createObjectURL(f); vid.play().catch(() => {}); wd = { lastFrame: 0 }; base = null; flagState = undefined; say('Playing ' + f.name + ' – press 🔒 Lock baseline on a calm frame.', 3000); };
  $('base').onclick = lockBase;
  $('logBtn').onclick = () => { const el = $('log'); el.hidden = !el.hidden; $('logBtn').classList.toggle('on', !el.hidden); if (!el.hidden) paintLog(); };
  $('aiBtn').onclick = () => { if (!auth?.token) { needAuth(); aiNote = '🧠 Asking the app for the login…'; setTimeout(() => aiCheck('manual'), 1500); } else aiCheck('manual'); };
  needAuth();   // ask once at start (covers the case where the app's message arrived before this page was ready)
  $('full').onclick = () => { const el = $('app'); if (document.fullscreenElement) document.exitFullscreen?.(); else (el.requestFullscreen || el.webkitRequestFullscreen)?.call(el); };
  if (qs.has('embed')) document.body.classList.add('embed');   // inside the Flutter panel: the cards are shown by Flutter
  $('roi').onclick = () => { showRoi = !showRoi; $('roi').classList.toggle('on', showRoi); };
  $('edit').onclick = () => { editing = !editing; $('edit').classList.toggle('on', editing); view.classList.toggle('edit', editing); if (!editing) { store.set('ss-cctv-roi', roi); flagState = undefined; } };
  $('reset').onclick = () => { roi = JSON.parse(JSON.stringify(C.DEFAULT_ROI)); store.set('ss-cctv-roi', roi); flagState = undefined; };
  $('snap').onclick = () => { const u = snapshot('image/png'); if (!u) { say('Snapshot blocked: the stream has no CORS header (view only).', 3000); return; } const a = document.createElement('a'); a.href = u; a.download = `smartslope-cctv-${new Date().toISOString().replace(/[:.]/g, '-')}.png`; a.click(); };
  const at = e => { const r = view.getBoundingClientRect(); return [(e.clientX - r.left) / r.width, (e.clientY - r.top) / r.height]; };
  view.addEventListener('pointerdown', e => { if (!editing) return; const [x, y] = at(e); let best = null, bd = 0.04;
    for (const k of ['slope', 'road']) roi[k].forEach((p, i) => { const d = Math.hypot(p[0] - x, p[1] - y); if (d < bd) { bd = d; best = [k, i]; } });
    drag = best; if (drag) view.setPointerCapture(e.pointerId); });
  view.addEventListener('pointermove', e => { if (!drag) return; const [x, y] = at(e); roi[drag[0]][drag[1]] = [Math.min(1, Math.max(0, x)), Math.min(1, Math.max(0, y))]; });
  view.addEventListener('pointerup', () => { if (drag) { drag = null; store.set('ss-cctv-roi', roi); } });

  setSource(source);
  loadModel().then(publish);
  requestAnimationFrame(frame);
  window.__cctv = { telemetry, snapshot, lockBase, roi: () => roi, aiCheck, setAuth: a => { auth = a; } };   // diagnostics / automated tests
})();
