import {config} from './config.js';
import {minute} from './risk.mjs';

export const demoZones = [
  {zone_id:'A-01',label:'Road toe',device_id:'demo-a',map_x:19,map_y:71,twin_x:8,twin_z:10},
  {zone_id:'B-01',label:'Lower bench',device_id:'demo-b',map_x:40,map_y:56,twin_x:4,twin_z:4},
  {zone_id:'C-03',label:'Mid slope',device_id:'demo-c',map_x:63,map_y:42,twin_x:-2,twin_z:-1},
  {zone_id:'D-02',label:'Upper slope',device_id:'demo-d',map_x:81,map_y:27,twin_x:-6,twin_z:-6}
];
export const defaultZone = {zone_id:'D-02',label:'Slope station',device_id:'smartslope-01',map_x:70,map_y:34,twin_x:-5,twin_z:-5};
export const sections = ['dashboard','twin','monitoring','alerts','ai','reports'];
export const demoThresholds = {tilt_warning_deg:3,tilt_high_deg:5};

export function makeDemo(now=Date.now(), hours=24){
  const rows={}, models={}, thresholds={}, forecasts={};
  demoZones.forEach((zone,z)=>{
    const device_id=zone.device_id;
    const step=Math.ceil(hours*6/144);
    rows[device_id]=Array.from({length:Math.ceil(hours*6/step)+1},(_,i)=>{
      const wave=Math.sin(i*.47+z);
      const trend=Math.exp(-i*step/18);
      const tilt=.48+z*.37+z*1.53*trend+wave*.076;
      return {id:`${z}-${i}`,device_id,created_at:new Date(now-i*10*minute*step).toISOString(),sensor_status:'OK',
        soil_pct:34+z*4+12*trend+wave*.9,rain_pct:16+z*5+34*trend+wave*3,
        vib_last_60s:Math.round(12+z*9+trend*24+wave*5),tilt_deg:tilt,
        temperature:26.4-wave*.12,humidity:76+trend*9,accel_x_g:wave*.012,accel_y_g:wave*.009,accel_z_g:.98+wave*.014,
        risk_level:tilt>=5?'HIGH_RISK':tilt>=3?'WARNING':'NORMAL'};
    });
    models[device_id]={device_id,active:true,version:'Demo MLR', intercept:.05,coef_tilt:.98,coef_soil:.001,coef_rain:.008,coef_vibration:.001};
    thresholds[device_id]=demoThresholds;
    forecasts[device_id]=[];
  });
  const cases=[{id:'demo-1',device_id:'demo-d',source_kind:'high_risk',source_id:22,state:'OPEN',source_started_at:new Date(now-4*minute).toISOString()},
    {id:'demo-2',device_id:'demo-c',source_kind:'warning',source_id:21,state:'ACKNOWLEDGED',source_started_at:new Date(now-63*minute).toISOString()}];
  return {zones:demoZones,rows,models,thresholds,forecasts,cases,cameras:{},actuators:{},assessments:{},deliveries:[],audit:[],errors:[]};
}

export const authKey=url=>'smartslope.auth.'+new URL(url).origin;

export function createConnection(url=config.url,key=config.publishableKey){
  if(!url || !key) throw Error('Enter your Supabase project URL and publishable key.');
  const endpoint=new URL(url);
  if(endpoint.protocol!=='https:' || endpoint.username || endpoint.password || endpoint.search || endpoint.hash || endpoint.pathname!=='/') throw Error('Use an HTTPS project origin.');
  if(!key.startsWith('sb_publishable_')) throw Error('Use a Supabase publishable key (sb_publishable_…).');
  return globalThis.supabase.createClient(endpoint.origin,key,{auth:{storage:sessionStorage,storageKey:authKey(endpoint.origin),persistSession:true,autoRefreshToken:true,detectSessionInUrl:false}});
}

export async function getSnapshot(client,hours){
  const errors=[];
  async function get(name, query, fallback){
    try{
      const {data,error}=await query;
      if(error) throw error;
      return data;
    }catch{
      errors.push(name);
      return fallback;
    }
  }
  const zones=await get('Zone registry',client.from('smartslope_twin_zones').select().order('zone_id').limit(12),[]);
  const mapped=zones.length?zones:[defaultZone];
  const snapshot={zones:mapped,rows:{},models:{},thresholds:{},forecasts:{},cameras:{},actuators:{},assessments:{},cases:[],errors};
  const after=new Date(Date.now()-hours*60*minute).toISOString();
  const devices=[...new Set(mapped.map(zone=>zone.device_id))];
  const bindings=[
    ['models','mlr_models','trained_at',q=>q.eq('active',true)],
    ['thresholds','smartslope_thresholds','changed_at'],
    ['cameras','camera_info','updated_at'],
    ['actuators','actuator_states','recorded_at'],
    ['assessments','ai_risk_assessments','evaluated_at']
  ];
  await Promise.all([
    ...devices.map(async device=>{
      const fetchPage=(column,i)=>client.from('slope_readings').select().eq('device_id',device)
        .gte(column,after).order(column,{ascending:false}).order('id',{ascending:false}).range(i*1000,i*1000+999);
      let first=await fetchPage('console_sample_at',0);
      const column=first.error?.code==='42703'||first.error?.code==='PGRST204'?'created_at':'console_sample_at';
      if(column==='created_at')first=await fetchPage(column,0);
      if(first.error)errors.push(`Readings (${device})`);
      const pages=[first.data??[]];
      if(pages[0].length===1000){
        pages.push(...await Promise.all([1,2,3].map(i=>get(`Additional readings (${device})`,fetchPage(column,i),[]))));
      }
      snapshot.rows[device]=[...new Map(pages.flat().map(row=>[row.id,row])).values()]
        .sort((a,b)=>Date.parse(b.sampled_at??b.created_at)-Date.parse(a.sampled_at??a.created_at));
      await Promise.all([
        ...bindings.map(async ([target,table,sort,filter])=>{
          const base=client.from(table).select().eq('device_id',device).order(sort,{ascending:false});
          snapshot[target][device]=await get(table,(filter?filter(base):base).limit(1).maybeSingle(),null);
        }),
        (async()=>{snapshot.forecasts[device]=await get('Stored forecasts',client.from('tilt_predictions').select()
          .eq('device_id',device).gte('issued_at',after).order('issued_at',{ascending:false}).limit(350),[]);})()
      ]);
    }),
    (async()=>{snapshot.cases=await get('Alert cases',client.from('smartslope_alert_cases').select().in('device_id',devices).gte('source_started_at',after).order('source_started_at',{ascending:false}).limit(100),[]);})(),
    (async()=>{snapshot.deliveries=await get('Notification delivery',client.from('smartslope_notification_queue').select().order('created_at',{ascending:false}).limit(60),[]);})(),
    (async()=>{snapshot.audit=await get('Alert audit',client.from('smartslope_alert_audit').select().order('occurred_at',{ascending:false}).limit(60),[]);})()
  ]);
  return snapshot;
}

export function watch(client,nudge,status){
  const channel=client.channel('smartslope-operations')
    .on('postgres_changes',{event:'INSERT',schema:'public',table:'slope_readings'},payload=>nudge(payload.new))
    .on('postgres_changes',{event:'*',schema:'public',table:'smartslope_alert_cases'},()=>nudge())
    .subscribe(status);
  return ()=>client.removeChannel(channel);
}
