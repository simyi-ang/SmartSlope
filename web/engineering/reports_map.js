/* Tab 2 – public report triage map. Needs the signed-in operator's session, sent by the Flutter app
 * (lib/reports_map_page.dart) with postMessage {type:'reports-auth', url, key, token, focus}. */
(function () {
  'use strict';
  const L = window.SmartSlopeReports, RO = window.SmartSlopeRunout, SITE = RO?.SITE || { lat: 5.4625, lon: 100.2805 };
  const ST = { lat: SITE.lat, lon: SITE.lon };
  // Verified public locations (penang-traveltips.com listings). JKR depot: add its coordinates when known.
  const DEPOTS = [
    { name: 'BBP Bagan Jermal (Bomba – responds to Tanjung Bungah)', lat: 5.44137, lon: 100.30676, kind: '🚒' },
    { name: 'Bomba Sukarela Mount Erskine (volunteer)', lat: 5.44912, lon: 100.30176, kind: '🚒' },
    { name: 'IPD Timur Laut (police HQ)', lat: 5.41162, lon: 100.32222, kind: '🚓' },
  ];
  const TAGS = { blocked_drain: 'Blocked drain / culvert', wall_crack: 'Retaining wall crack', fallen_tree: 'Fallen tree / branch', mud_on_asphalt: 'Mud on asphalt', slope_crack: 'Slope crack', rockfall: 'Rockfall', flooding: 'Flooding', other: 'Other' };
  const CAT = { mud_on_road: 'Mud / muddy water on road', crack: 'Crack (slope / road)', bulging_wall: 'Bulging / leaning wall', tilted_tree: 'Tilted tree or pole', rockfall: 'Fallen rocks', flood: 'Flooding', other: 'Other' };
  const $ = id => document.getElementById(id), esc = s => String(s ?? '').replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
  let A = null, me = null, outFor = null, outHtml = '', reports = [], trust = {}, sensors = {}, sel = null, selTag = null, markers = [], signed = new Map(), focusWanted = null;

  // ---------- auth from the Flutter app ----------
  function showMsg(t) { $('msg').style.display = t ? 'grid' : 'none'; $('msg').innerHTML = t || ''; }
  showMsg('Waiting for the SmartSlope app sign-in…<br><small>Open this map from the app’s “Public reports” tab (operators only).</small>');
  window.addEventListener('message', e => {
    if (e.origin !== location.origin) return;
    let d = e.data; if (typeof d === 'string') { try { d = JSON.parse(d); } catch (_) { return; } }
    if (d?.type !== 'reports-auth' || !d.token) return;
    const first = !A; A = { url: d.url.replace(/\/$/, ''), key: d.key, token: d.token };
    try { me = JSON.parse(atob(d.token.split('.')[1].replace(/-/g, '+').replace(/_/g, '/'))).sub; } catch (_) { me = null; }
    if (d.focus) focusWanted = d.focus;
    if (first) { showMsg(''); load(); setInterval(load, 15000); } else if (focusWanted) applyFocus();
  });
  const H = () => ({ apikey: A.key, Authorization: 'Bearer ' + A.token, 'Content-Type': 'application/json' });
  async function rest(path, opt = {}) {
    const r = await fetch(A.url + path, { ...opt, headers: { ...H(), ...(opt.headers || {}) } });
    if (!r.ok) throw Error(`${r.status} ${(await r.text()).slice(0, 160)}`);
    return r.status === 204 ? null : r.json();
  }
  async function sign(bucket, path) {
    const k = bucket + '/' + path; if (signed.has(k)) return signed.get(k);
    try { const j = await rest(`/storage/v1/object/sign/${bucket}/${path}`, { method: 'POST', body: JSON.stringify({ expiresIn: 3600 }) });
      const u = A.url + '/storage/v1' + j.signedURL; signed.set(k, u); return u; } catch (_) { return null; }
  }

  // ---------- map ----------
  const map = new maplibregl.Map({ container: 'map', center: [ST.lon, ST.lat], zoom: 16.5, pitch: 40, style: { version: 8,
    sources: { osm: { type: 'raster', tiles: ['https://tile.openstreetmap.org/{z}/{x}/{y}.png'], tileSize: 256, maxzoom: 19, attribution: '© OpenStreetMap contributors' },
      sat: { type: 'raster', tiles: ['https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}'], tileSize: 256, maxzoom: 19, attribution: 'Imagery © Esri, Maxar, Earthstar Geographics' },
      dem: { type: 'raster-dem', tiles: ['https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png'], tileSize: 256, encoding: 'terrarium', maxzoom: 15, attribution: 'Elevation · AWS Terrain Tiles' } },
    layers: [{ id: 'osm', type: 'raster', source: 'osm' }, { id: 'sat', type: 'raster', source: 'sat', layout: { visibility: 'none' } },
      { id: 'shade', type: 'hillshade', source: 'dem', layout: { visibility: 'none' }, paint: { 'hillshade-exaggeration': .6 } }] } });
  map.addControl(new maplibregl.NavigationControl());
  const circle = (c, m, n = 64) => { const pts = []; for (let i = 0; i <= n; i++) { const a = i / n * 2 * Math.PI; pts.push([c.lon + m / (111320 * Math.cos(c.lat * Math.PI / 180)) * Math.cos(a), c.lat + m / 111320 * Math.sin(a)]); } return pts; };
  let runoutM = 0;
  map.on('load', () => {
    const fan = RO ? RO.runout({ saturation: .85, fos: .95, site: ST }) : null; runoutM = fan ? Math.round(fan.length) : 0;
    const inner = Math.max(L.INNER_M, runoutM);
    map.addSource('zones', { type: 'geojson', data: { type: 'FeatureCollection', features: [
      { type: 'Feature', properties: { z: 'outer' }, geometry: { type: 'Polygon', coordinates: [circle(ST, L.OUTER_M)] } },
      { type: 'Feature', properties: { z: 'inner' }, geometry: { type: 'Polygon', coordinates: [circle(ST, inner)] } },
      ...(fan ? [{ type: 'Feature', properties: { z: 'fan' }, geometry: { type: 'Polygon', coordinates: [fan.polygon.map(([a, b]) => [b, a])] } }] : []) ] } });
    map.addLayer({ id: 'zfill', type: 'fill', source: 'zones', paint: { 'fill-color': ['match', ['get', 'z'], 'inner', '#dc2626', 'fan', '#f59e0b', '#2563eb'], 'fill-opacity': ['match', ['get', 'z'], 'inner', .16, 'fan', .25, .05] } });
    map.addLayer({ id: 'zline', type: 'line', source: 'zones', paint: { 'line-color': ['match', ['get', 'z'], 'inner', '#dc2626', 'fan', '#b45309', '#2563eb'], 'line-width': 2, 'line-dasharray': [2, 1] } });
    new maplibregl.Marker({ color: '#7c3aed' }).setLngLat([ST.lon, ST.lat]).setPopup(new maplibregl.Popup().setHTML(`<b>SmartSlope station</b><br>${esc(SITE.name || '')}<br>Inner danger zone ${inner} m · corridor ${L.OUTER_M} m`)).addTo(map);
    // illustrative drainage around the toe – replace with the surveyed JKR drainage layout
    const dr = [[-25, 8], [0, 9], [25, 8]].map(([e, n]) => [ST.lon + e / 111000, ST.lat + n / 111320]);
    map.addSource('drain', { type: 'geojson', data: { type: 'FeatureCollection', features: [{ type: 'Feature', properties: {}, geometry: { type: 'LineString', coordinates: dr } }] } });
    map.addLayer({ id: 'drain', type: 'line', source: 'drain', paint: { 'line-color': '#0ea5e9', 'line-width': 4 } });
    drainMk = [new maplibregl.Marker({ element: Object.assign(document.createElement('div'), { textContent: '🕳', title: 'Culvert (illustrative position – survey and replace)', style: 'font-size:20px' }) }).setLngLat(dr[2]).addTo(map)];
    depotMk = DEPOTS.map(d => { const km = L.haversine(ST, d) / 1000 * 1.35, eta = Math.round(km / 35 * 60 + 2);
      return new maplibregl.Marker({ element: Object.assign(document.createElement('div'), { textContent: d.kind, style: 'font-size:22px' }) }).setLngLat([d.lon, d.lat])
        .setPopup(new maplibregl.Popup().setHTML(`<b>${esc(d.name)}</b><br>≈ ${km.toFixed(1)} km by road · ETA ≈ ${eta} min (35 km/h average, estimate)`)).addTo(map); });
    layerSync();
  });
  let drainMk = [], depotMk = [];
  function layerSync() {
    if (!map.isStyleLoaded()) return;
    map.setLayoutProperty('sat', 'visibility', $('lySat').checked ? 'visible' : 'none');
    map.setLayoutProperty('shade', 'visibility', $('lyTer').checked ? 'visible' : 'none');
    for (const id of ['zfill', 'zline']) map.getLayer(id) && map.setLayoutProperty(id, 'visibility', $('lyZone').checked ? 'visible' : 'none');
    map.getLayer('drain') && map.setLayoutProperty('drain', 'visibility', $('lyDrain').checked ? 'visible' : 'none');
    drainMk.forEach(m => m.getElement().style.display = $('lyDrain').checked ? '' : 'none');
    depotMk.forEach(m => m.getElement().style.display = $('lyDepot').checked ? '' : 'none');
  }
  ['lySat', 'lyTer', 'lyDrain', 'lyDepot', 'lyZone'].forEach(id => $(id).onchange = layerSync);
  ['fOpen', 'fNear', 'fHours'].forEach(id => $(id).onchange = () => id === 'fHours' ? load() : render());

  // ---------- data ----------
  async function load() {
    try {
      const since = new Date(Date.now() - (+$('fHours').value) * 3600000).toISOString();
      reports = await rest(`/rest/v1/smartslope_public_reports?select=*&created_at=gte.${since}&order=created_at.desc&limit=400`);
      try { trust = Object.fromEntries((await rest('/rest/v1/smartslope_reporter_trust?select=*')).map(t => [t.device_hash, t])); } catch (_) { trust = {}; }
      try { const s = (await rest('/rest/v1/slope_readings?select=soil_pct,rain_pct,tilt_deg,vib_last_60s,created_at&order=created_at.desc&limit=1'))[0] || {};
        sensors = { soil: s.soil_pct, rain: s.rain_pct, tilt: s.tilt_deg, vib: s.vib_last_60s, at: s.created_at }; } catch (_) {}
      render(); if (focusWanted) applyFocus();
    } catch (e) { $('esc').className = 'warn'; $('esc').textContent = 'Could not load reports: ' + e.message + ' – run sql/22 and sign in as an operator.'; }
  }
  const pos = r => Number.isFinite(r.lat) && Number.isFinite(r.lon) ? r : { lat: ST.lat - 0.00012, lon: ST.lon + 0.00012 };   // no GPS → beside the station, dashed
  const colour = r => r.status === 'confirmed' ? '#16a34a' : r.status === 'patrol' ? '#2563eb' : r.status === 'resolved' ? '#86efac' : ['dismissed', 'duplicate'].includes(r.status) ? '#64748b' : L.consistent(r) ? '#f97316' : '#94a3b8';
  const stLabel = r => ({ new: 'NEW', reviewing: 'AI CHECKED', confirmed: 'VERIFIED', patrol: 'PATROL', dismissed: 'DISMISSED', duplicate: 'DUPLICATE', resolved: 'RESOLVED' }[r.status] || r.status);
  const stCls = r => (r.status === 'new' || r.status === 'reviewing') && !L.consistent(r) ? 'grey' : r.status;

  const clusters = v => L.cluster(v).map(c => c.noGps ? { ...c, ...pos({}) } : c);   // no-GPS reports are never merged into a cluster
  function visible() {
    let v = reports.filter(r => !L.expired(r));
    if ($('fOpen').checked) v = v.filter(r => ['new', 'reviewing', 'confirmed', 'patrol'].includes(r.status));
    if ($('fNear').checked) v = v.filter(r => ['inner', 'outer', 'unknown'].includes(L.zone(r, ST, runoutM).zone));
    return v.sort((a, b) => L.priority(b, Date.now(), ST, trust) - L.priority(a, Date.now(), ST, trust));
  }
  function render() {
    const v = visible(), E = L.escalate(reports, sensors, { trust, station: ST, runoutM });
    $('sum').textContent = `${v.length} shown · ${E.unverified} unverified near the station · ${E.verified} verified`;
    $('esc').className = E.warning ? 'warn' : 'none';
    $('esc').innerHTML = E.warning ? `⚠️ <b>WARNING advisory sent to the 3D twin</b> (never the public siren):<br>• ${E.reasons.map(esc).join('<br>• ')}`
      : `✅ No escalation. Rule: ≥ 2 AI-consistent reports from different devices in the danger zone within 30 min (or 1 verified) <b>and</b> a matching sensor anomaly.<br><small>Sensors now: rain ${sensors.rain ?? '–'}% · soil ${sensors.soil ?? '–'}% · tilt ${sensors.tilt ?? '–'}° · vibration ${sensors.vib ?? '–'}</small>`;
    try { window.parent.postMessage(JSON.stringify({ type: 'reports-escalation', escalation: E }), location.origin); } catch (_) {}
    markers.forEach(m => m.remove()); markers = [];
    for (const c of clusters(v)) {
      const top = c.reports.slice().sort((a, b) => L.priority(b) - L.priority(a))[0];
      const el = document.createElement('div'); el.className = 'pin' + (top.status === 'patrol' ? ' patrol' : '') + (c.noGps ? ' nogps' : '');
      el.style.background = colour(top); el.style.opacity = Math.max(...c.reports.map(r => L.ttlOpacity(r)));
      el.innerHTML = `<span>${c.count > 1 ? c.count : ''}</span>`; el.title = c.count > 1 ? `${c.count} reports · ${c.radiusM} m · ${c.devices} devices · ${c.corroboration}% AI-consistent` : (CAT[top.category] || top.category);
      el.onclick = ev => { ev.stopPropagation(); select(top.id); };
      markers.push(new maplibregl.Marker({ element: el }).setLngLat([c.lon, c.lat]).addTo(map));
    }
    $('list').innerHTML = v.map(r => { const z = L.zone(r, ST, runoutM);
      return `<div class="item ${r.id === sel ? 'sel' : ''}" data-id="${r.id}" style="opacity:${L.ttlOpacity(r)}"><img data-ph="${esc(r.photo_path || '')}" alt=""><div>
        <span class="st ${stCls(r)}">${stLabel(r)}</span> <b>${esc(CAT[r.category] || r.category)}</b><br>
        <small>${Math.round((Date.now() - Date.parse(r.created_at)) / 60000)} min ago · ${z.zone === 'unknown' ? 'no GPS' : z.zone + ' ' + z.distM + ' m'} · AI ${L.consistent(r) ? 'consistent' : r.vision ? 'not confirmed' : 'pending'}${trust[r.device_hash]?.muted ? ' · 🔇 muted' : ''}</small></div></div>`; }).join('') || '<p style="padding:12px;color:#6b7280">No reports in this period.</p>';
    $('list').querySelectorAll('.item').forEach(n => n.onclick = () => select(n.dataset.id));
    $('list').querySelectorAll('img[data-ph]').forEach(async im => { if (im.dataset.ph) { const u = await sign('smartslope-public-reports', im.dataset.ph); if (u) im.src = u; } });
    if (sel) card();
  }
  function applyFocus() {
    const v = visible(); if (!v.length) return;
    const r = focusWanted === 'top' ? v.find(x => x.status === 'new' || x.status === 'reviewing') || v[0] : v.find(x => x.id === focusWanted) || v[0];
    focusWanted = null; select(r.id, true);
  }

  // ---------- detail card ----------
  async function select(id, fly) {
    sel = id; selTag = null; const r = reports.find(x => x.id === id); if (!r) return;
    if (fly || true) map.flyTo({ center: [pos(r).lon, pos(r).lat], zoom: 18, speed: 1.4 });
    $('list').querySelectorAll('.item').forEach(n => n.classList.toggle('sel', n.dataset.id === id));
    card();
  }
  async function card() {
    const r = reports.find(x => x.id === sel); if (!r) { $('card').style.display = 'none'; return; }
    const z = L.zone(r, ST, runoutM), t = trust[r.device_hash], v = r.vision || {};
    const cl = clusters(visible()).find(c => c.reports.some(x => x.id === r.id));
    const dups = r.phash ? reports.filter(x => x.id !== r.id && x.phash && hamming(x.phash, r.phash) <= 6) : [];
    selTag = selTag || r.hazard_tag || L.TAG_OF[r.category] || 'other';
    $('card').style.display = 'block';
    $('card').innerHTML = `<b>${esc(CAT[r.category] || r.category)}</b> <span class="st ${stCls(r)}">${stLabel(r)}</span><br>
      <small>${new Date(r.created_at).toLocaleString('en-MY')} · ${z.zone === 'unknown' ? 'no GPS (assumed at the station – does not count for escalation)' : `${z.zone === 'inner' ? '🔴 inside the danger zone' : z.zone === 'outer' ? '🔵 corridor buffer' : '⚪ outside the corridor'} · ${z.distM} m from the station`}${r.gps_accuracy_m ? ` · ${r.location_source === 'pin' ? `📍 pin placed by the reporter (GPS was ±${Math.round(r.gps_accuracy_m)} m)` : `GPS ±${Math.round(r.gps_accuracy_m)} m`}` : ''}</small>
      ${r.description ? `<p style="margin:6px 0">“${esc(r.description)}”</p>` : ''}
      <div class="ph"><figure><img id="phC" alt=""><figcaption>📸 Citizen photo</figcaption></figure><figure><img id="phE" alt=""><figcaption id="phEc">📷 ESP32-CAM nearest in time</figcaption></figure></div>
      <p style="margin:6px 0"><b>AI:</b> ${v.error ? 'check failed' : v.relevant === false ? 'not a slope/road photo' : `${esc(v.sign || '–')} · ${v.consistent ? '✅ consistent with the report' : '❔ not consistent'} · severity ${esc(v.severity || '–')} · ${esc(v.summary || '')}`} <small>${esc(v.model || '')}</small></p>
      <small>${t ? `Reporter device: ${t.verified} verified / ${t.dismissed} dismissed${t.muted ? ' · 🔇 MUTED (never counts for escalation)' : ''}` : 'First report from this device'}${dups.length ? ` · ⚠️ same photo as ${dups.length} other report(s) (dHash)` : ''}${cl && cl.count > 1 ? ` · in a cluster of ${cl.count} (${cl.devices} devices, ${cl.radiusM} m, ${cl.corroboration}% AI-consistent)` : ''}</small>
      <div class="tags">${Object.entries(TAGS).map(([k, l]) => `<button data-tag="${k}" class="${k === selTag ? 'on' : ''}">${l}</button>`).join('')}</div>
      <label style="display:block;margin-top:6px"><input type="checkbox" id="all" ${cl && cl.count > 1 ? '' : 'disabled'}> Apply to all ${cl?.count || 1} reports in this cluster</label>
      <input id="note" placeholder="Reason / note (saved in the audit log)" style="width:100%;margin-top:6px;padding:6px;border:1px solid #d1d5db;border-radius:8px">
      <div class="btns"><button class="bv" data-a="confirmed">✅ Verify (V)</button><button class="bd" data-a="dismissed">❌ Dismiss (D)</button><button class="bu" data-a="duplicate">⧉ Duplicate (U)</button>
      <button class="bp" data-a="patrol">🚓 Dispatch patrol (P)</button><button class="br" data-a="resolved">✔ Resolved (R)</button></div>
      <div id="out" style="margin-top:6px;font-size:12px">${outFor === sel ? outHtml : ''}</div>`;
    const cp = $('cpy'); if (cp && outFor === sel) cp.onclick = e => { e.preventDefault(); navigator.clipboard?.writeText(cp.dataset.t); e.target.textContent = 'copied ✓'; };
    $('card').querySelectorAll('[data-tag]').forEach(b => b.onclick = () => { selTag = b.dataset.tag; $('card').querySelectorAll('[data-tag]').forEach(x => x.classList.toggle('on', x === b)); });
    $('card').querySelectorAll('[data-a]').forEach(b => b.onclick = () => act(b.dataset.a));
    if (r.photo_path) sign('smartslope-public-reports', r.photo_path).then(u => { if (u && $('phC')) $('phC').src = u; });
    try {   // our own camera, nearest frame up to 10 min after the report
      const until = new Date(Date.parse(r.created_at) + 600000).toISOString();
      const f = (await rest(`/rest/v1/camera_frames?select=storage_path,captured_at,vision&device_id=eq.smartslope-01&captured_at=lte.${until}&order=captured_at.desc&limit=1`))[0];
      if (f && $('phE')) { const u = await sign('smartslope-live-camera', f.storage_path); if (u) $('phE').src = u;
        const dm = Math.round((Date.parse(f.captured_at) - Date.parse(r.created_at)) / 60000);
        $('phEc').textContent = `📷 ESP32-CAM ${dm >= 0 ? dm + ' min after' : -dm + ' min before'} the report${f.vision?.situation ? ' · AI: ' + f.vision.situation : ''}`; }
      else if ($('phEc')) $('phEc').textContent = '📷 No ESP32-CAM photo near that time';
    } catch (_) {}
  }
  function hamming(a, b) { let x = BigInt('0x' + a) ^ BigInt('0x' + b), n = 0; while (x) { n += Number(x & 1n); x >>= 1n; } return n; }

  // ---------- actions (audit log is written by the database trigger) ----------
  async function act(status) {
    const r = reports.find(x => x.id === sel); if (!r || !A) return;
    const cl = clusters(visible()).find(c => c.reports.some(x => x.id === r.id));
    const ids = $('all')?.checked && cl ? cl.reports.map(x => x.id) : [r.id];
    const now = new Date().toISOString(), note = ($('note')?.value || '').slice(0, 300) || null;
    const body = { status, operator_note: note, reviewed_by: me, reviewed_at: now };
    if (status === 'confirmed') body.hazard_tag = selTag;
    if (status === 'patrol') { body.patrol_at = now; body.hazard_tag = r.hazard_tag || selTag; }
    if (status === 'resolved') body.resolved_at = now;
    if (status === 'duplicate') { const primary = (cl?.reports || []).find(x => x.id !== r.id && !['duplicate', 'dismissed'].includes(x.status)); if (!primary) { $('out').textContent = 'No other report in this cluster to mark it a duplicate of.'; return; } body.duplicate_of = primary.id; ids.length = 0; ids.push(r.id); }
    try {
      await rest(`/rest/v1/smartslope_public_reports?id=in.(${ids.join(',')})`, { method: 'PATCH', headers: { Prefer: 'return=minimal' }, body: JSON.stringify(body) });
      $('out').textContent = `✔ ${status.toUpperCase()} saved for ${ids.length} report(s) – recorded in the audit log.`;
      if (status === 'patrol') await patrolTicket(r);
      outFor = sel; outHtml = $('out').innerHTML;
      await load();
      try { window.parent.postMessage(JSON.stringify({ type: 'reports-changed' }), location.origin); } catch (_) {}
    } catch (e) { $('out').textContent = 'Not saved: ' + e.message; }
  }
  async function patrolTicket(r) {
    const p = pos(r), photo = r.photo_path ? await (async () => { try { const j = await rest(`/storage/v1/object/sign/smartslope-public-reports/${r.photo_path}`, { method: 'POST', body: JSON.stringify({ expiresIn: 86400 }) }); return A.url + '/storage/v1' + j.signedURL; } catch (_) { return null; } })() : null;
    const txt = `SmartSlope FIELD INSPECTION – ${CAT[r.category] || r.category}\nReported ${new Date(r.created_at).toLocaleString('en-MY')}: "${r.description}"\nAI: ${r.vision?.summary || '–'}\nLocation: https://www.google.com/maps/dir/?api=1&destination=${p.lat.toFixed(6)},${p.lon.toFixed(6)}${Number.isFinite(r.lat) ? '' : ' (no GPS – station location)'}\n${photo ? 'Photo (24 h link): ' + photo + '\n' : ''}Report ID ${r.id.slice(0, 8)}. Reply CLEARED or NOT FOUND to the control room.`;
    $('out').innerHTML += `<br>🚓 Field ticket ready: <a href="https://wa.me/?text=${encodeURIComponent(txt)}" target="_blank" rel="noopener">send via WhatsApp</a> · <a href="#" id="cpy" data-t="${esc(txt)}">copy</a>`;
    $('cpy').onclick = e => { e.preventDefault(); navigator.clipboard?.writeText(txt); e.target.textContent = 'copied ✓'; };
  }
  document.addEventListener('keydown', e => {
    if (e.target.tagName === 'INPUT' || e.target.tagName === 'SELECT' || !sel) return;
    const k = e.key.toLowerCase(), map2 = { v: 'confirmed', d: 'dismissed', u: 'duplicate', p: 'patrol', r: 'resolved' };
    if (map2[k]) { e.preventDefault(); act(map2[k]); }
    if (k === 'j' || k === 'k') { const v = visible(), i = v.findIndex(x => x.id === sel); const n = v[(i + (k === 'j' ? 1 : -1) + v.length) % v.length]; if (n) select(n.id); }
    if (k === 'escape') { sel = null; $('card').style.display = 'none'; }
  });
})();
