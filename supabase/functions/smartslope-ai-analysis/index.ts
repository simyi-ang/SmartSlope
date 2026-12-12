// SmartSlope Groq experiment: classify recent multi-sensor prototype conditions.
// Place in teammate's Supabase > Edge Functions > smartslope-ai-analysis.
// Keep Verify JWT OFF for this function because both user-JWT and cron secret
// are independently verified here by @supabase/server. Never use auth:'none'.
import { withSupabase } from 'npm:@supabase/server@^1'
import { createClient } from 'npm:@supabase/supabase-js@2'

type SensorRow = {
  id: number; device_id: string; created_at: string | null;
  soil_pct: number | null; rain_pct: number | null; rain_wet: boolean | null;
  vib_last_60s: number | null; tilt_deg: number | null;
  accel_x_g: number | null; accel_y_g: number | null; accel_z_g: number | null;
  temperature: number | null; humidity: number | null;
  sensor_status: string | null; risk_level: string | null;
}
const allowed = new Set(['NORMAL','WARNING','HIGH_RISK','INSUFFICIENT_DATA'])
const MODEL = 'openai/gpt-oss-20b'
const DEVICE = 'smartslope-01'
const VERSION = 'groq-prototype-v2-accelerometer'
const maxLen = (s: unknown, n: number) => String(s ?? '').slice(0,n)

function checkQuality(row: SensorRow) {
  const signal = [row.soil_pct, row.rain_pct, row.vib_last_60s,
                  row.tilt_deg, row.temperature, row.humidity]
  const complete = signal.every(v => typeof v === 'number' && Number.isFinite(v)) &&
      typeof row.rain_wet === 'boolean' && row.sensor_status === 'OK'
  const valid = (row.soil_pct == null || row.soil_pct >= 0 && row.soil_pct <= 100) &&
      (row.rain_pct == null || row.rain_pct >= 0 && row.rain_pct <= 100) &&
      (row.vib_last_60s == null || row.vib_last_60s >= 0) &&
      (row.tilt_deg == null || Math.abs(row.tilt_deg) <= 90) &&
      (row.humidity == null || row.humidity >= 0 && row.humidity <= 100) &&
      (row.temperature == null || row.temperature >= -40 && row.temperature <= 85)
  const axes = [row.accel_x_g, row.accel_y_g, row.accel_z_g]
  const partialAxes = axes.some(v => v !== null) && axes.some(v => v === null)
  const axesValid = axes.every(v => v == null || (Number.isFinite(v) && Math.abs(v) <= 16))
  const sampled = Date.parse(row.created_at ?? '')
  const fresh = Number.isFinite(sampled) &&
    (Date.now() - sampled) >= -60_000 && (Date.now() - sampled) <= 5*60_000
  const quality = !valid || !axesValid ? 'INVALID' : !fresh ? 'STALE' :
    !complete || partialAxes ? 'INCOMPLETE' : 'COMPLETE'
  return {quality, fresh}
}

const responseSchema = {
  type: 'object',
  properties: {
    risk_level: {type:'string',enum:['NORMAL','WARNING','HIGH_RISK','INSUFFICIENT_DATA']},
    explanation: {type:'string'},
    reasons: {type:'array', items:{type:'string'}},
    recommended_action: {type:'string'},
  },
  required: ['risk_level','explanation','reasons','recommended_action'],
  additionalProperties: false,
}

export default {
  fetch: withSupabase({ auth: ['user', 'secret'] }, async (req, ctx) => {
    if (req.method !== 'POST') return Response.json({error:'POST required'}, {status:405})
    let deviceId: unknown
    try { deviceId = (await req.json())?.device_id }
    catch { return Response.json({error:'Invalid JSON'}, {status:400}) }
    if (deviceId !== DEVICE) return Response.json({error:'Unsupported device'}, {status:400})

    // Authenticated users get only RLS-allowed readings. Scheduled service calls
    // use the secret-key-authenticated context's privileged client instead.
    const reader = ctx.authMode === 'user' ? ctx.supabase : ctx.supabaseAdmin
    const {data, error} = await reader.from('slope_readings')
      .select('id,device_id,created_at,soil_pct,rain_pct,rain_wet,vib_last_60s,tilt_deg,accel_x_g,accel_y_g,accel_z_g,temperature,humidity,sensor_status,risk_level')
      .eq('device_id', DEVICE).order('id',{ascending:false}).limit(20)
    if (error) return Response.json({error:'Cannot access sensor data'}, {status:403})
    const rows = (data ?? []) as SensorRow[]
    if (!rows.length) return Response.json({error:'No accessible sensor readings'}, {status:404})

    const newest = rows[0]
    if (!Number.isInteger(newest.id)) return Response.json({error:'Missing sample ID'}, {status:422})
    const {quality} = checkQuality(newest)
    const url = Deno.env.get('SUPABASE_URL')
    const serviceRole = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
    const groqKey = Deno.env.get('GROQ_API_KEY')?.trim()
    if (!url || !serviceRole || !groqKey) {
      return Response.json({error:'Server configuration missing'}, {status:503})
    }
    const admin = createClient(url,serviceRole,{auth:{autoRefreshToken:false,persistSession:false}})

    // Avoid another billed/rate-limited AI call for the same sensor record.
    const {data:existing} = await admin.from('ai_risk_assessments').select('*')
      .eq('device_id',DEVICE).eq('latest_reading_id',newest.id).maybeSingle()
    if (existing) return Response.json({...existing,cached:true})
    // Shared short cooldown protects free-tier allowance if several dashboard users
    // request new AI evaluations while readings arrive every 10 seconds.
    const {data:lastAssessment} = await admin.from('ai_risk_assessments').select('*')
      .eq('device_id', DEVICE).order('evaluated_at',{ascending:false}).limit(1).maybeSingle()
    if (lastAssessment && Date.now() - Date.parse(lastAssessment.evaluated_at) < 120_000) {
      return Response.json({...lastAssessment,cached:true,
        note:'Latest AI assessment is under two minutes old; newer readings await the next run.'})
    }

    const prompt = [
      'SmartSlope is a miniature educational hillside, not a certified monitoring station.',
      'Using only the latest 20 sensor readings, classify current observed prototype conditions',
      'as NORMAL, WARNING, HIGH_RISK, or INSUFFICIENT_DATA.',
      'Base the explanation on trends and interactions of soil_pct, rain_pct, rain_wet,',
      'vib_last_60s, tilt_deg, optional MPU6050 accel_x_g/accel_y_g/accel_z_g, '+
      'temperature and humidity, plus sensor_status and timestamps.',
      'Do not infer calibrated landslide probability, future displacement, field hazards,',
      'or camera image content. risk_level in sensor rows is a previously stored label, not ground truth.',
      'Treat rain_pct/rain_wet disagreement as needing calibration checks, not proof of a sensor fault.',
      'If recent essential values are missing/stale/invalid, use INSUFFICIENT_DATA.',
      'Give a concise explanation, 1-5 reasons and a safe prototype inspection action.',
      'These categories are educational qualitative judgments, not validated predictions.',
      'Sensor records (newest first):', JSON.stringify(rows),
    ].join('\n')

    let analysis: {risk_level:string; explanation:string; reasons:string[]; recommended_action:string}
    try {
      const api = await fetch('https://api.groq.com/openai/v1/chat/completions',{
        method:'POST',
        headers: {'Content-Type':'application/json',Authorization:`Bearer ${groqKey}`},
        body: JSON.stringify({
          model: MODEL,
          messages:[{role:'system',content:'You are a careful, non-authoritative sensor-data analysis assistant. Return only schema-compliant JSON.'},{role:'user',content:prompt}],
          temperature:0.1,
          reasoning_effort:'low',
          response_format:{type:'json_schema', json_schema:{name:'smartslope_risk_assessment',strict:true,schema:responseSchema}},
          max_completion_tokens:1100,
        }),
        signal:AbortSignal.timeout(15000),
      })
      if (api.status===429) return Response.json({error:'Groq free-tier request limit reached'}, {status:429})
      if (!api.ok) return Response.json({error:`Groq error HTTP ${api.status}`},{status:502})
      const payload = await api.json()
      const raw = payload?.choices?.[0]?.message?.content
      if (typeof raw !== 'string') throw new Error('No AI content')
      analysis = JSON.parse(raw)
      if (!allowed.has(analysis.risk_level) || !Array.isArray(analysis.reasons)) throw new Error('Invalid output')
    } catch {
      return Response.json({error:'Groq output unavailable or invalid'}, {status:502})
    }
    // SERVER SAFETY GATE: the LLM cannot mark incomplete/stale/invalid inputs NORMAL.
    // It must be visibly inconclusive even if the model emits a risk class.
    const level = quality === 'COMPLETE' ? analysis.risk_level : 'INSUFFICIENT_DATA'
    const notes = (Array.isArray(analysis.reasons) ? analysis.reasons : []).slice(0,6).map(x=>maxLen(x,220))
    if (quality!=='COMPLETE') notes.unshift(`Quality gate: ${quality}; latest essential sensor values must be checked.`)
    const resultRow = {
      device_id: DEVICE,
      latest_reading_id: newest.id,
      source_sampled_at: newest.created_at,
      risk_level: level,
      data_quality: quality,
      explanation: maxLen(analysis.explanation,1600),
      reasons: notes,
      recommended_action: maxLen(analysis.recommended_action,500),
      analyzed_rows: rows.length,
      model: MODEL,
      analysis_version: VERSION,
    }
    const {data:saved,error:saveError} = await admin.from('ai_risk_assessments')
      .upsert(resultRow,{onConflict:'device_id,latest_reading_id'})
      .select('*').single()
    if (saveError) return Response.json({error:'AI generated but could not be saved; check ai_risk_assessments schema'}, {status:500})
    return Response.json({...saved,cached:false,note:'Experimental prototype AI classification only; never the sole trigger for physical safety equipment.'})
  }),
}
