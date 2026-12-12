// Secure device gateway. Deploy with verify_jwt=false.
// Set SMARTSLOPE_DEVICE_TOKEN in Edge Function Secrets; use the same private
// token in the ESP32 firmware, never in Flutter or public status pages.
// Rotate token if firmware/source is shared. Existing direct anon inserts must
// be removed separately AFTER switching the physical ESP32 to this gateway.
import { createClient } from 'npm:@supabase/supabase-js@2';

const DEVICE = 'smartslope-01';
const json = (payload: unknown, status = 200) => Response.json(payload, {
  status, headers: { 'Cache-Control': 'no-store' },
});
function safeEqual(a: string, b: string): boolean {
  const aa = new TextEncoder().encode(a), bb = new TextEncoder().encode(b);
  let mismatch = aa.length ^ bb.length;
  for (let i = 0; i < Math.max(aa.length, bb.length); i++)
    mismatch |= (aa[i] ?? 0) ^ (bb[i] ?? 0);
  return mismatch === 0;
}
Deno.serve(async req => {
  if (req.method !== 'POST') return json({ error: 'POST only' }, 405);
  const expected = Deno.env.get('SMARTSLOPE_DEVICE_TOKEN');
  const received = req.headers.get('x-device-token') || '';
  if (!expected || expected.length < 24 || !safeEqual(received, expected))
    return json({ error: 'Device not authorized' }, 401);
  const body = await req.json().catch(() => null);
  if (!body || body.device_id !== DEVICE) return json({ error: 'Wrong device' }, 400);
  const rows: unknown[] = Array.isArray(body.readings) ? body.readings : [body];
  if (rows.length < 1 || rows.length > 25) return json({ error: 'Batch size 1..25' }, 400);
  const allowed = [
    'sample_uid','sampled_at','soil_raw','soil_pct','rain_raw','rain_pct',
    'rain_wet','vib_last_60s','vib_total','temperature','humidity','tilt_deg',
    'accel_x_g','accel_y_g','accel_z_g','sensor_status','risk_level',
    'wifi_rssi_dbm','buffered_count',
  ];
  const records = [] as Record<string, unknown>[];
  for (const input of rows) {
    if (!input || typeof input !== 'object') return json({ error: 'Invalid reading' }, 400);
    const r = input as Record<string, unknown>;
    const uid = r.sample_uid;
    if (typeof uid !== 'string' || !/^[a-zA-Z0-9_-]{8,80}$/.test(uid))
      return json({ error: 'Missing stable sample_uid' }, 422);
    if (typeof r.sampled_at !== 'string' || !Number.isFinite(Date.parse(r.sampled_at)))
      return json({ error: 'sampled_at required' }, 422);
    const captured = Date.parse(r.sampled_at);
    if (captured > Date.now()+60000 || captured < Date.now()-7*86400000)
      return json({ error: 'Reading timestamp outside 7-day replay window' }, 422);
    for (const field of ['soil_pct','rain_pct','humidity']) {
      const n = r[field];
      if (n != null && (typeof n !== 'number' || n < 0 || n > 100))
        return json({ error: `Invalid ${field}` }, 422);
    }
    if (r.tilt_deg != null && (typeof r.tilt_deg !== 'number' || Math.abs(r.tilt_deg) > 90))
      return json({ error: 'Invalid tilt' }, 422);
    for (const field of ['accel_x_g','accel_y_g','accel_z_g']) {
      if (r[field] != null && (typeof r[field] !== 'number' || Math.abs(r[field] as number)>16))
        return json({ error: 'Invalid accelerometer reading' }, 422);
    }
    if (r.vib_last_60s != null && (typeof r.vib_last_60s !== 'number' || r.vib_last_60s < 0))
      return json({ error: 'Invalid vibration reading' }, 422);
    const record: Record<string, unknown> = { device_id: DEVICE };
    for (const key of allowed) if (r[key] !== undefined) record[key] = r[key];
    records.push(record);
  }
  const url = Deno.env.get('SUPABASE_URL');
  const admin = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!url || !admin) return json({ error: 'Backend credentials not configured' }, 503);
  const db = createClient(url, admin, { auth: { persistSession: false } });
  const { error } = await db.from('slope_readings')
    .upsert(records, { onConflict: 'device_id,sample_uid', ignoreDuplicates: true });
  if (error) return json({ error: 'Cannot save samples' }, 500);
  return json({ accepted: records.length, message: 'Idempotent sample batch acknowledged' });
});
