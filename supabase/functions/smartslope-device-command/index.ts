// ESP32-C6 authenticated actuator test command relay.
// This endpoint DOES NOT drive outputs. Firmware MUST verify the physical
// test-mode interlock and independently enforce the 3°/5° safety thresholds.
// Deploy verify_jwt=false; set SMARTSLOPE_DEVICE_TOKEN (a long random token),
// SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY in Edge Function Secrets.
import { createClient } from 'npm:@supabase/supabase-js@2';
const fail = (message: string, status: number) => Response.json({error:message},{status});
function equal(a:string,b:string):boolean {
  const x = new TextEncoder().encode(a), y = new TextEncoder().encode(b);
  let d=x.length^y.length;
  for(let i=0;i<Math.max(x.length,y.length);i++)d|=(x[i]??0)^(y[i]??0);
  return d===0;
}
Deno.serve(async req => {
  if(req.method!=='POST')return fail('POST only',405);
  const token=Deno.env.get('SMARTSLOPE_DEVICE_TOKEN')??'';
  if(token.length<24||!equal(token,req.headers.get('X-Device-Token')??''))
    return fail('Device not authorized',401);
  const body=await req.json().catch(()=>null);
  if(!body||body.device_id!=='smartslope-01')return fail('Invalid device',400);
  const url=Deno.env.get('SUPABASE_URL'), key=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if(!url||!key)return fail('Backend not configured',503);
  const db=createClient(url,key,{auth:{persistSession:false}});
  const now=new Date().toISOString();
  if(body.action==='poll') {
    // An administrator may have requested a test. The device decides whether
    // its *physical* TEST-mode interlock and current state permit execution.
    const {data,error}=await db.from('smartslope_actuator_test_commands')
      .select('id,target,requested_at,expires_at').eq('device_id','smartslope-01')
      .eq('state','PENDING').gt('expires_at',now).order('requested_at',{ascending:true}).limit(1);
    if(error)return fail('Cannot read test commands',500);
    return Response.json({command:(data??[])[0]??null,required_interlock:'PHYSICAL_TEST_MODE'});
  }
  if(body.action==='ack'){
    const id=body.command_id, state=body.result, delay=body.measured_delay_ms;
    if(!Number.isSafeInteger(id)||id<=0||!['ACKNOWLEDGED','REJECTED'].includes(state))
      return fail('Invalid test acknowledgement',422);
    if(state==='ACKNOWLEDGED'&&(!Number.isSafeInteger(delay)||delay<0||delay>15000))
      return fail('Device must report measured test delay',422);
    const {data,error}=await db.from('smartslope_actuator_test_commands').update({
      state,acknowledged_at:now,measured_delay_ms:state==='ACKNOWLEDGED'?delay:null,
    }).eq('device_id','smartslope-01').eq('id',id).eq('state','PENDING')
      .gt('expires_at',now).select('id').maybeSingle();
    if(error)return fail('Cannot record device acknowledgement',500);
    if(!data)return fail('Command expired, repeated or missing',409);
    return Response.json({recorded:true,command_id:id,result:state});
  }
  return fail('Invalid action',422);
});
