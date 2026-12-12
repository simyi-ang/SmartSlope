// SmartSlope actual controlled-lab MLR 10-minute tilt predictions.
// Deploy as smartslope-mlr-predict. Verify JWT OFF only if using @supabase/server auth wrapper.
// Auth user required; server writes via ctx.supabaseAdmin. No secret in Flutter.
import { withSupabase } from 'npm:@supabase/server@^1'
const DEVICE = 'smartslope-01'
const cors = {
  'Access-Control-Allow-Origin':'*',
  'Access-Control-Allow-Headers':'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods':'POST, OPTIONS',
}
const json = (value:unknown, options:ResponseInit = {}) =>
  Response.json(value,{...options,headers:{...cors,'Cache-Control':'no-store'}})
function val(x:unknown):number|null { return typeof x==='number' && Number.isFinite(x) ? x : null }
const handler = withSupabase({auth:'user'}, async(req,ctx)=>{
    if(req.method!=='POST')return json({error:'POST required'},{status:405})
    let device:string|undefined
    try{device=(await req.json())?.device_id}catch{return json({error:'Invalid JSON'},{status:400})}
    if(device!==DEVICE)return json({error:'Unknown device'},{status:400})
    const db=ctx.supabaseAdmin
    const {data:models,error:modelError}=await db.from('mlr_models').select('*')
      .eq('device_id',DEVICE).eq('active',true).order('trained_at',{ascending:false}).limit(1)
    if(modelError||!models?.length)return json({error:'No active trained/validated MLR model'},{status:422})
    const model=models[0]
    const now = new Date()
    const {data:actualsMatched,error:matchError}=await db.rpc('smartslope_match_due_forecasts',{p_device_id:DEVICE})
    if(matchError)return json({error:'Could not reconcile stored forecasts. Verify SQL 14.'},{status:503})
    const {data:samples,error:sampleError}=await db.from('slope_readings').select('*')
      .eq('device_id',DEVICE).order('console_sample_at',{ascending:false}).order('id',{ascending:false}).limit(1)
    if(sampleError||!samples?.length)return json({error:'No sensor reading available',actuals_matched:actualsMatched},{status:404})
    const r=samples[0], age=now.getTime()-Date.parse(r.console_sample_at??'')
    if(!Number.isFinite(age)||age>45_000||age < -5_000)return json({error:'Sensor OFFLINE: latest sample older than 45 seconds',actuals_matched:actualsMatched},{status:422})
    const soil=val(r.soil_pct),rain=val(r.rain_pct),tilt=val(r.tilt_deg),vib=val(r.vib_last_60s)
    if([soil,rain,tilt,vib].some(x=>x===null)||r.sensor_status!=='OK')
      return json({error:'Sensor FAULT or required MLR fields missing',actuals_matched:actualsMatched},{status:422})
    if(soil!<0||soil!>100||rain!<0||rain!>100||vib!<0||Math.abs(tilt!)>90)
      return json({error:'Invalid numerical sensor ranges'},{status:422})
    const predicted=model.intercept+model.coef_soil*soil!+model.coef_rain*rain!
      +model.coef_tilt*tilt!+model.coef_vibration*vib!
    if(!Number.isFinite(predicted)||Math.abs(predicted)>90)return json({error:'Numerical prediction invalid'},{status:422})
    const {data:existing}=await db.from('tilt_predictions').select('*')
      .eq('device_id',DEVICE).eq('model_id',model.id).eq('source_reading_id',r.id).maybeSingle()
    if(existing)return json({forecast:existing,cached:true,actuals_matched:actualsMatched})
    const dueAt=new Date(Date.parse(r.console_sample_at)+10*60_000)
    const {data:saved,error}=await db.from('tilt_predictions').upsert({
      device_id:DEVICE,model_id:model.id,source_reading_id:r.id,
      issued_at:r.console_sample_at,due_at:dueAt.toISOString(),
      current_tilt_deg:tilt,predicted_tilt_deg:predicted,no_change_baseline_deg:tilt,
    },{onConflict:'source_reading_id,model_id',ignoreDuplicates:true}).select('*').maybeSingle()
    if(error)return json({error:'Could not save forecast'},{status:500})
    if(!saved){
      const {data:concurrent,error:retryError}=await db.from('tilt_predictions').select('*')
        .eq('source_reading_id',r.id).eq('model_id',model.id).maybeSingle()
      if(retryError||!concurrent)return json({error:'Forecast could not be retrieved after a concurrent write'},{status:503})
      return json({forecast:concurrent,cached:true,actuals_matched:actualsMatched})
    }
    return json({forecast:saved,model_version:model.version,
      actuals_matched:actualsMatched,note:'Educational 10-minute miniature-tilt forecast, not certified risk prediction.'})
})
Deno.serve(req => {
  if(req.method==='OPTIONS')return new Response(null,{status:204,headers:cors})
  return handler(req)
})
