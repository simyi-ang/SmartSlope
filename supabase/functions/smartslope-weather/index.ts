// Deploy with verify_jwt=false and withSupabase auth:'user'.
// Weather forecast is weather-model output, not a landslide probability.
import { withSupabase } from 'npm:@supabase/server@^1';

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (value: unknown, status = 200) =>
  Response.json(value, { status, headers: { ...cors, 'Cache-Control': 'private, max-age=180' } });
const handler = withSupabase({ auth: 'user' }, async (req, ctx) => {
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors });
  if (req.method !== 'POST') return json({ error: 'POST required' }, 405);
  const body = await req.json().catch(() => null);
  if (body?.device_id !== 'smartslope-01') return json({ error: 'Invalid device ID' }, 400);
  const { data: gps, error } = await ctx.supabase
    .from('gps_logs').select('created_at,latitude,longitude,fix,hdop')
    .eq('device_id', 'smartslope-01').eq('fix', true)
    .not('latitude', 'is', null).not('longitude', 'is', null)
    .order('created_at', { ascending: false }).limit(1).maybeSingle();
  if (error) return json({ error: 'GPS not readable by signed-in user' }, 403);
  const age = gps?.created_at ? Date.now() - Date.parse(gps.created_at) : Infinity;
  const gpsFresh = !!gps && Number.isFinite(age) && age >= 0 && age <= 24 * 3600 * 1000;
  // No GPS module? Use the fixed, surveyed station location (static georeferencing).
  // Set STATION_LAT / STATION_LON as function secrets; default = Tanjung Bungah, Penang (approximate).
  const siteLat = Number(Deno.env.get('STATION_LAT') ?? '5.4625'), siteLon = Number(Deno.env.get('STATION_LON') ?? '100.2805');
  const lat = gpsFresh ? Number(gps!.latitude) : siteLat, lon = gpsFresh ? Number(gps!.longitude) : siteLon;
  const locationSource = gpsFresh ? 'GPS fix' : 'Fixed station location (no GPS fix)';
  if (!Number.isFinite(lat) || !Number.isFinite(lon) || Math.abs(lat) > 90 || Math.abs(lon) > 180)
    return json({ available: false, reason: 'Invalid GPS coordinates' });
  const params = new URLSearchParams({
    latitude: String(lat), longitude: String(lon),
    hourly: 'precipitation,precipitation_probability',
    timezone: 'UTC', forecast_days: '2',
  });
  try {
    const res = await fetch(`https://api.open-meteo.com/v1/forecast?${params}`, {
      signal: AbortSignal.timeout(9000),
    });
    if (!res.ok) return json({ available: false, reason: `Weather provider HTTP ${res.status}` }, 502);
    const f = await res.json();
    const hourList = f?.hourly?.time ?? [];
    const rainList = f?.hourly?.precipitation ?? [];
    const probabilityList = f?.hourly?.precipitation_probability ?? [];
    const now = Date.now();
    const upcoming = hourList.map((t: string, i: number) => ({
      at: `${t}Z`, mm: rainList[i], precipitation_probability: probabilityList[i],
    })).filter((r: { at: string }) => {
      const dt = Date.parse(r.at);
      return dt >= now - 3600000 && dt < now + 6 * 3600000;
    }).slice(0, 6);
    const total = upcoming.reduce((sum: number, r: { mm: number }) => sum + Math.max(0, Number(r.mm) || 0), 0);
    return json({ available: upcoming.length > 0, source: 'Open-Meteo',
      fetched_at: new Date().toISOString(), gps_time: gpsFresh ? gps!.created_at : null,
      gps_fix: gpsFresh, location_source: locationSource, latitude: lat, longitude: lon,
      six_hour_precipitation_mm: Math.round(total * 10) / 10,
      hourly: upcoming, note: `Weather forecast for the station (${locationSource}), not a landslide-risk probability.` });
  } catch {
    return json({ available: false, reason: 'Weather forecast unavailable' }, 502);
  }
});
Deno.serve(async req => {
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors });
  return handler(req);
});
