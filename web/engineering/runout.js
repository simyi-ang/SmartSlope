/* SmartSlope runout & impact model – shared by the twin (CAP alerts) and the GIS map.
 * No GPS sensor needed: the station is a FIXED, surveyed site (static georeferencing).
 *
 * Runout length uses the empirical travel-angle (Fahrböschung) relation  L = H / tan(α),
 * with α falling from ~38° (dry, frictional) to ~14° (saturated, fluidised mud) as the soil wets
 * and the slope moves. Teaching model – not a calibrated runout analysis.
 */
(function (root) {
  'use strict';
  // Site profile – Tanjung Bungah, Penang (Lengkok Lembah Permai cut slope, 2017 failure site).
  // Coordinates are approximate: survey the real station and edit here (or pass ?lat=&lng= to gis.html).
  const SITE = {
    id: 'smartslope-01', name: 'Tanjung Bungah, Penang', area: 'Lengkok Lembah Permai cut slope and access road',
    lat: 5.4625, lon: 100.2805, approx: true,
    slopeHeight: 18,        // m, crest to toe (real-world equivalent of the miniature slope)
    downhillAzimuth: 45,    // degrees from north, direction debris would travel
    roadOffset: 8,          // m from slope toe to the road edge
    roadWidth: 7            // m, two lanes
  };

  function runout(input) {
    const o = Object.assign({ saturation: .3, tilt: 0, fos: 1.4 }, input || {});
    const s = Object.assign({}, SITE, o.site || {});
    const alpha = Math.min(38, Math.max(14, 36 - 18 * o.saturation - .4 * Math.abs(o.tilt)));
    const instability = o.fos < 1 ? 1 : Math.min(.85, Math.max(.15, 1.5 - o.fos));
    const length = Math.min(65, Math.max(3, s.slopeHeight / Math.tan(alpha * Math.PI / 180) * instability));
    const width = Math.min(30, Math.max(4, length * .45));
    const assets = [];
    if (length >= s.roadOffset * .5) assets.push({ en: 'Roadside drain (longkang)', ms: 'Longkang tepi jalan', zh: '路边排水沟' });
    if (length >= s.roadOffset) assets.push({ en: `Road lane – ${(length - s.roadOffset).toFixed(1)} m debris on road`, ms: `Lorong jalan – ${(length - s.roadOffset).toFixed(1)} m runtuhan di jalan`, zh: `车道 – ${(length - s.roadOffset).toFixed(1)} 米土石覆盖` });
    if (length >= s.roadOffset + s.roadWidth) assets.push({ en: 'Opposite lane and guardrail', ms: 'Lorong bertentangan dan pagar keselamatan', zh: '对向车道与护栏' });
    if (!assets.length) assets.push({ en: 'Contained on the slope berm', ms: 'Terhad di atas berm cerun', zh: '限于斜坡平台内' });
    return { site: s, alpha, length, width, blocksRoad: length >= s.roadOffset, assets, polygon: fan(s, length, width) };
  }

  // Fan-shaped impact polygon in WGS84 [lat, lon] pairs, closed (first = last), for maps and CAP <polygon>.
  function fan(s, L, W) {
    const az = s.downhillAzimuth * Math.PI / 180, k = 111320, cosLat = Math.cos(s.lat * Math.PI / 180);
    const at = (fwd, right) => { const n = fwd * Math.cos(az) - right * Math.sin(az), e = fwd * Math.sin(az) + right * Math.cos(az); return [s.lat + n / k, s.lon + e / (k * cosLat)]; };
    const pts = [at(0, -2), at(L * .35, -W * .42), at(L * .75, -W * .5), at(L, -W * .2), at(L * 1.03, 0), at(L, W * .2), at(L * .75, W * .5), at(L * .35, W * .42), at(0, 2)];
    pts.push(pts[0]);
    return pts;
  }

  root.SmartSlopeRunout = { SITE, runout, fan };
})(typeof window !== 'undefined' ? window : globalThis);
