// Administrator-only scheduled worker. NEVER call from Flutter/Web.
// Deploy with verify_jwt=false; withSupabase auth:'secret' validates apikey.
// Supabase secrets: TELEGRAM_BOT_TOKEN, TELEGRAM_OPS_CHAT_ID;
// optional RESEND_API_KEY, ALERT_EMAIL_TO, ALERT_EMAIL_FROM.
// Notification queue is at-least-once: recipients should deduplicate by event ID.
import { withSupabase } from 'npm:@supabase/server@^1';

const handler = withSupabase({ auth: 'secret' }, async (req, ctx) => {
  if (req.method !== 'POST') return Response.json({ error: 'POST required' }, { status: 405 });
  const db = ctx.supabaseAdmin;
  const { error: escalateError } = await db.rpc('smartslope_escalate_overdue');
  if (escalateError) return Response.json({ error: 'Escalation failed' }, { status: 500 });
  const { data: jobs, error: claimError } = await db.rpc('smartslope_claim_notifications', { p_limit: 8 });
  if (claimError) return Response.json({ error: 'Cannot claim notification queue' }, { status: 500 });
  const results: { id: number; status: string }[] = [];
  for (const job of jobs ?? []) {
    const { data: c } = await db.from('smartslope_alert_cases').select('*').eq('id', job.case_id).maybeSingle();
    const label = `${c?.source_kind === 'high_risk' ? 'HIGH RISK' : 'WARNING'} #${c?.source_id ?? '?'}`;
    // Optional evidence is a PRIVATE storage item. Only a time-limited signed
    // URL is shared with the configured operator destination (never residents).
    let photoUrl: string | undefined;
    if (c?.source_kind === 'high_risk') {
      const { data: photo } = await db.from('incident_media').select('storage_path')
        .eq('device_id', 'smartslope-01').eq('event_type', 'high_risk')
        .eq('event_id', c.source_id).eq('media_type','photo')
        .order('captured_at',{ascending:false}).limit(1).maybeSingle();
      if (photo?.storage_path?.startsWith('smartslope-01/')) {
        const { data: signed } = await db.storage.from('smartslope-evidence')
          .createSignedUrl(photo.storage_path, 600);
        photoUrl = signed?.signedUrl;
      }
    }
    let gpsLine = '';
    const { data: gps } = await db.from('gps_logs')
      .select('created_at,fix,latitude,longitude').eq('device_id','smartslope-01')
      .eq('fix',true).order('created_at',{ascending:false}).limit(1).maybeSingle();
    if (gps?.created_at && Date.now()-Date.parse(gps.created_at)<3600000 &&
        Number.isFinite(Number(gps.latitude)) && Number.isFinite(Number(gps.longitude))) {
      const lat=Number(gps.latitude), lon=Number(gps.longitude);
      if(Math.abs(lat)<=90 && Math.abs(lon)<=180)
        gpsLine=`\nLast confirmed GPS: https://www.openstreetmap.org/?mlat=${lat}&mlon=${lon}#map=16/${lat}/${lon}`;
    }
    const text = `SmartSlope prototype: ${job.purpose} — ${label}\nDevice: smartslope-01\nStarted: ${c?.source_started_at ?? 'unknown'}\nStatus: ${c?.state ?? 'unknown'}${gpsLine}\nAcknowledge in the authorized SmartSlope dashboard.\nEducational prototype; not a public emergency alert.`;
    let ok = false, error = '', mediaError = '';
    try {
      if (job.destination === 'telegram_ops') {
        const token = Deno.env.get('TELEGRAM_BOT_TOKEN');
        const chatId = Deno.env.get('TELEGRAM_OPS_CHAT_ID');
        if (!token || !chatId) throw Error('Telegram operator destination not configured');
        const response = await fetch(`https://api.telegram.org/bot${token}/sendMessage`, {
          method: 'POST', headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ chat_id: chatId, text }), signal: AbortSignal.timeout(9000),
        });
        const body = await response.json();
        ok = response.ok && body?.ok === true;
        if (!ok) error = `Telegram HTTP ${response.status}`;
        if (ok && photoUrl) {
          try {
            const photoResponse=await fetch(`https://api.telegram.org/bot${token}/sendPhoto`,{
              method:'POST',headers:{'Content-Type':'application/json'},
              body:JSON.stringify({chat_id:chatId,photo:photoUrl,
                caption:`SmartSlope ${label} · private event evidence (10-minute access)`}),
              signal:AbortSignal.timeout(9000),
            });
            const photoBody=await photoResponse.json();
            if(!photoResponse.ok || photoBody?.ok!==true)
              mediaError=`Photo provider HTTP ${photoResponse.status}`;
          } catch { mediaError='Optional photo not delivered'; }
        }
      } else if (job.destination === 'email_ops') {
        const apiKey = Deno.env.get('RESEND_API_KEY');
        const from = Deno.env.get('ALERT_EMAIL_FROM');
        const to = Deno.env.get('ALERT_EMAIL_TO');
        if (!apiKey || !from || !to) throw Error('Operator email destination not configured');
        const response = await fetch('https://api.resend.com/emails', {
          method: 'POST',
          headers: { Authorization: `Bearer ${apiKey}`, 'Content-Type': 'application/json',
            'Idempotency-Key': `smartslope-${job.id}` },
          body: JSON.stringify({ from, to: [to], subject: `SmartSlope ${label}`,
            text: photoUrl ? `${text}\nPrivate event image (link expires in 10 minutes): ${photoUrl}` : text }),
          signal: AbortSignal.timeout(9000),
        });
        ok = response.ok;
        if (!ok) error = `Email provider HTTP ${response.status}`;
      } else error = 'Unsupported destination';
    } catch (e) { error = e instanceof Error ? e.message : 'Delivery failed'; }
    await db.from('smartslope_notification_queue').update({
      status: ok ? 'SENT' : 'FAILED', sent_at: ok ? new Date().toISOString() : null,
      last_error: ok ? (mediaError || null) : error.slice(0, 300),
    }).eq('id', job.id).eq('status', 'SENDING');
    results.push({ id: job.id, status: ok ? 'SENT' : 'FAILED' });
  }
  return Response.json({ processed: results.length, deliveries: results });
});
Deno.serve(handler);
