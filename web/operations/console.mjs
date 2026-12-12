import morphdom from './vendor/morphdom.mjs';
import {defaultZone,getSnapshot,createConnection,makeDemo,watch,authKey} from './data.mjs';
import {config} from './config.js';
import {colors,freshnessOf,minute,numeric,observedLevel,project,riskNames,sampleTime} from './risk.mjs';
import {badge,btn,date,esc,fmt,icon} from './visuals.mjs';
import {pages,renderPage} from './views.mjs';
import {compareImages,screenImage} from './vision.mjs';

const $=id=>document.getElementById(id);
const cacheKey='smartslope.console.snapshot.v1', connectionKey='smartslope.console.connection.v1';
const priority={UNKNOWN:-1,NORMAL:0,WARNING:1,HIGH_RISK:2};
let data=makeDemo(), client, identity, disconnect, credentials;
let demo=true, connected=false, offline=false, cacheEnabled=false, realtime='Demo', generation=0, refreshBusy=false, refreshQueued=false;
let mode='live', hours=24, selected='D-02', cursor=null, mapView=false, page='dashboard';
let timeSeries=null, simHours=6, rainDelta=25, scenarioType='rain', comparisons=[];
let weather=null, weatherAt=0;
let playing=false, timer, audio, enabled=false, toastTimer, refreshTimer, realtimeRenderTimer, currentFrame;
let knownCases=new Set(), firstSync=true;
const liveHigh=new Map();
const zone=()=>data.zones.find(z=>z.zone_id===selected)??data.zones[0]??defaultZone;
const readTime=sampleTime;
const raw=z=>data.rows[z.device_id]??[];
const sample=(z,time)=>time==null?raw(z)[0]:raw(z).find(r=>readTime(r)<=time);
const displayLevel=(z,r,time)=>!r||((time==null&&mode==='live'&&!demo)&&(!connected||offline||!freshnessOf(r)))||
  (time!=null && time-readTime(r)>(demo?70*minute:2*minute))?'UNKNOWN':observedLevel(r);
const idOf=c=>String(c.id);
const getCase=id=>data.cases.find(c=>idOf(c)===String(id));

function state(){
  const active=zone(), device=active.device_id, rows=raw(active), row=sample(active,cursor);
  const showAt=cursor??readTime(row), displayRows=rows.filter(r=>readTime(r)<=showAt);
  const level=displayLevel(active,row,cursor);
  const model=data.models[device], threshold=data.thresholds[device];
  const projections=project((mode==='live'&&!demo&&(!connected||offline||!freshnessOf(row)))?[]:[row].filter(Boolean),model,threshold);
  const zones=data.zones.map(z=>{
    const point=sample(z,cursor);
    const stale=cursor!==null && cursor-readTime(point)>(demo?70*minute:2*minute);
    const current=timeSeries?timeSeries.find(r=>r.zone.zone_id===z.zone_id):null;
    const simulated=current && (mode==='scenario' ? (stale?null:current.projections.find(p=>p.time===readTime(point))) : current.projections[0]);
    const shownLevel=current?(mode==='scenario'?(simulated?.level??'UNKNOWN'):current.level):displayLevel(z,point,cursor);
    return {...z,level:shownLevel,active:z.zone_id===active.zone_id,value:simulated?fmt(simulated.predicted,2,'°'):stale?'':fmt(point?.tilt_deg,2,'°')};
  });
  const modeLabel=demo?(timeSeries?'Demo scenario':mode==='replay'?'Demo replay':'Demo data'):
    offline?(timeSeries?'Offline scenario':'Offline snapshot'):timeSeries?'Scenario preview':mode==='replay'?'Historical replay':connected?'Live data':'Live disconnected';
  return {data,demo,connected:connected&&!offline,mode,modeLabel,hours,zone:active,device,rows,row,displayRows,
    fresh:mode==='live'&&connected&&!offline&&freshnessOf(row),online:demo?data.zones.length:connected&&!offline?data.zones.filter(z=>freshnessOf(raw(z)[0])&&raw(z)[0]?.sensor_status==='OK').length:0,
    zones,level,overallLevel:zones.reduce((max,z)=>priority[z.level]>priority[max]?z.level:max,'UNKNOWN'),model,threshold,projections,
    zoneFor:device=>data.zones.find(z=>z.device_id===device)?.zone_id??device,realtime,playing,index:Math.max(0,rows.indexOf(row)),mapView,
    scenario:!!timeSeries,simulation:timeSeries,simHours,rainDelta,scenarioType,comparisons,audio:enabled,weather:!demo&&mode==='live'&&connected&&!offline&&device===defaultZone.device_id&&Date.now()-weatherAt<10*minute?weather:null};
}

function refreshView(){
  currentFrame=state();
  const s=currentFrame;
  const selectedAlert=mode==='live'&&!demo&&!offline&&connected&&
    (data.zones.some(z=>displayLevel(z,raw(z)[0],null)==='HIGH_RISK')||data.cases.some(c=>c.state!=='CLOSED'&&c.source_kind==='high_risk'));
  const errorLabel=s.data.errors.includes('Connection lost')?'Supabase connection lost':s.modeLabel;
  const banner=`<div class="ribbon row spread"><div class="row">
    <span>${icon('signal')} <b>${esc(errorLabel)}</b></span>
    <span>${icon('bell')} ${selectedAlert?badge('HIGH_RISK','Active high-risk alert'):esc(s.realtime)}</span>
    <span>${icon('clock')} ${s.row?esc(date(readTime(s.row))):'No sensor timestamp'}</span>
    <span>${icon('map')} ${s.zones.length} monitored ${s.zones.length===1?'zone':'zones'}</span></div>
    <div class="actions">${btn('sound',enabled?'Sound enabled':'Enable sound')}${btn('offline',offline?'Reconnect':'Offline mode',demo?'disabled':'')}${btn('vision','Image Analysis')}${btn('account',demo?'Connect Supabase':'Connection')}</div></div>`;
  const html=`<main id="app">${banner}${renderPage(page,s)}</main>`;
  morphdom($('app'),html,{onBeforeElUpdated(from,to){
    if(from.id==='terrain'&&to.id==='terrain') return false;
    if(from===document.activeElement && from.id!=='replay' && ['INPUT','SELECT'].includes(from.tagName)) return false;
    if(from.form?.id==='scenario-form' && !timeSeries && ['INPUT','SELECT'].includes(from.tagName)) return false;
    return !from.isEqualNode(to);
  }});
  sendFrame();
}

function sendFrame(){
  const frame=$('terrain');
  if(!frame?.contentWindow) return;
  const s=currentFrame??state();
  frame.contentWindow.postMessage({type:'smartslope-console-frame',mode:s.mode,demo:s.demo,row:s.row?{...s.row,created_at:new Date(readTime(s.row)).toISOString()}:null,
    prediction:s.projections[0]?{predicted_tilt_deg:s.projections[0].predicted}:null,
    model:s.model,history:s.displayRows.slice(0,121).map(row=>({...row,created_at:new Date(readTime(row)).toISOString()})),zones:s.zones.map(z=>({id:z.zone_id,x:z.twin_x,z:z.twin_z,level:z.level,active:z.active,value:z.value==='—'?'':z.value}))},location.origin);
}

function route(){
  const requested=location.hash.substring(1);
  page=Object.hasOwn(pages,requested)?requested:'dashboard';
  $('nav').innerHTML=Object.entries(pages).map(([key,[label,ico]])=>`<a href="#${key}" ${key===page?'aria-current="page"':''}>${icon(ico)}${label}</a>`).join('');
  refreshView();
}

function toast(message){
  $('status').textContent=message;
  $('status').hidden=false;
  clearTimeout(toastTimer);
  toastTimer=setTimeout(()=>$('status').hidden=true,6000);
}

function showModal(html){
  $('modal-content').innerHTML=html;
  if(!$('modal').open)$('modal').showModal();
}

function readSession(key){
  try{return JSON.parse(sessionStorage.getItem(key));}catch{return null;}
}
function saveSession(key,value){
  try{sessionStorage.setItem(key,JSON.stringify(value));return true;}catch{return false;}
}
function cacheSnapshot(){
  if(!cacheEnabled||!identity||!credentials)return;
  const {zones,rows,models,thresholds,forecasts}=data;
  if(!saveSession(cacheKey,{owner:identity,origin:credentials.url,at:Date.now(),hours,data:{zones,rows,models,thresholds,forecasts}})){
    cacheEnabled=false;
    sessionStorage.removeItem(cacheKey);
    toast('Offline snapshot is larger than this browser’s tab storage limit.');
  }
}
function restoreSnapshot(){
  const saved=readSession(cacheKey);
  if(saved?.owner!==identity||saved?.origin!==credentials?.url||Date.now()-saved.at>24*60*minute)return false;
  data={...saved.data,cases:[],cameras:{},actuators:{},assessments:{},errors:[]};
  hours=saved.hours;
  return true;
}

function emptyLive(){
  return {zones:[defaultZone],rows:{},models:{},thresholds:{},forecasts:{},cases:[],cameras:{},actuators:{},assessments:{},errors:[]};
}

async function refresh(){
  if(demo){
    data=makeDemo(Date.now(),hours);
    refreshView();
    return;
  }
  if(offline||!client)return;
  if(refreshBusy){refreshQueued=true;return;}
  const requestGeneration=generation, activeClient=client, windowHours=hours;
  refreshBusy=true;
  try{
    const next=await getSnapshot(activeClient,windowHours);
    if(requestGeneration!==generation||offline||activeClient!==client)return;
    if(windowHours!==hours){refreshQueued=true;return;}
    if(next.zones.every(z=>next.errors.includes(`Readings (${z.device_id})`))){
      connected=false;
      data.errors=[...new Set([...next.errors,'Connection lost'])];
    }else{
      data=next;
      connected=true;
      handleAlerts(next.cases);
      cacheSnapshot();
      if(Date.now()-weatherAt>5*minute){
        weatherAt=Date.now();
        void activeClient.functions.invoke('smartslope-weather',{body:{device_id:defaultZone.device_id}}).then(result=>{
          if(client!==activeClient||offline)return;
          weather=result.error?null:result.data;
          refreshView();
        }).catch(()=>{});
      }
    }
  }catch{
    if(requestGeneration===generation){connected=false;data.errors=['Connection lost'];}
  }finally{
    refreshBusy=false;
    refreshView();
    if(refreshQueued){refreshQueued=false;void refresh();}
  }
}

function startWatch(){
  disconnect?.();
  const active=client;
  disconnect=watch(active,row=>{
    if(client!==active||offline)return;
    if(row?.device_id && Object.hasOwn(data.rows,row.device_id)){
      const list=data.rows[row.device_id];
      if(!list.some(r=>r.id===row.id)){
        const previous=list[0];
        data.rows[row.device_id]=[row,...list].sort((a,b)=>readTime(b)-readTime(a)).slice(0,4000);
        if(data.rows[row.device_id][0]===row&&freshnessOf(row)){
          const nextHigh=observedLevel(row)==='HIGH_RISK';
          const wasHigh=liveHigh.get(row.device_id)??(observedLevel(previous)==='HIGH_RISK');
          if(connected&&mode==='live'&&nextHigh&&!wasHigh){
            if(enabled)beep();
            toast('High-risk sensor reading · '+state().zoneFor(row.device_id));
          }
          liveHigh.set(row.device_id,nextHigh);
        }
      }
      if(!realtimeRenderTimer)realtimeRenderTimer=setTimeout(()=>{
        realtimeRenderTimer=null;
        refreshView();
      },450);
    }else if(!row){
      clearTimeout(refreshTimer);
      refreshTimer=setTimeout(refresh,600);
    }
  },status=>{
    if(client!==active||offline)return;
    realtime=status==='SUBSCRIBED'?'Realtime subscribed':status==='CHANNEL_ERROR'||status==='TIMED_OUT'?'Polling fallback':'Connecting';
    refreshView();
    if(status==='SUBSCRIBED')void refresh();
  });
}

function engage(newClient,session,nextCredentials){
  generation++;
  disconnect?.();
  stopReplay();
  client=newClient;credentials=nextCredentials;identity=session.user.id;
  demo=false;offline=false;connected=false;realtime='Connecting';mode='live';cursor=null;
  firstSync=true;knownCases.clear();liveHigh.clear();weather=null;weatherAt=0;timeSeries=null;comparisons=[];selected=defaultZone.zone_id;
  cacheEnabled=credentials.cache===true;
  data=emptyLive();
  if(cacheEnabled) restoreSnapshot();
  else sessionStorage.removeItem(cacheKey);
  saveSession(connectionKey,credentials);
  startWatch();
  refreshView();
  void refresh();
}

async function resume(){
  const saved=readSession(connectionKey);
  if(!saved)return;
  try{
    const next=createConnection(saved.url,saved.key);
    const {data:{session}}=await next.auth.getSession();
    if(session)engage(next,session,saved);
  }catch{
    toast('The saved session could not be restored.');
  }
}

function account(){
  if(!demo){
    showModal(`<h2>Field Operations</h2><p>${esc(connected?'Connected to Supabase':offline?'Offline snapshot':'Disconnected')}</p>
      <p>Offline snapshots retain readings, active models and thresholds in this tab when enabled.</p>
      <div class="actions">${btn('cache',cacheEnabled?'Disable offline snapshot':'Enable offline snapshot')}${btn('signout','Sign Out','class="primary"')}</div>`);
    return;
  }
  showModal(`<h2>Connect Supabase</h2><form id="connect-form" class="form-grid">
    <label>Project URL<input required name="url" type="url" placeholder="https://project.supabase.co" value="${esc(config.url)}"></label>
    <label>Publishable key<input required name="key" placeholder="sb_publishable_…" value="${esc(config.publishableKey)}"></label>
    <label>Email<input required name="email" type="email" autocomplete="username"></label>
    <label>Password<input required name="password" type="password" autocomplete="current-password"></label>
    <label class="row"><input type="checkbox" name="cache"> Save this tab’s offline snapshot</label>
    <button type="submit" class="primary">Sign In</button><p id="form-result" role="status"></p></form>`);
}

async function connect(form){
  const values=new FormData(form), status=$('form-result'), submit=form.querySelector('[type=submit]');
  submit.disabled=true;status.textContent='Signing in…';
  try{
    const nextCredentials={url:String(values.get('url')).trim().replace(/\/$/,''),key:String(values.get('key')).trim(),cache:values.has('cache')};
    const next=createConnection(nextCredentials.url,nextCredentials.key);
    const {data:{session},error}=await next.auth.signInWithPassword({email:values.get('email'),password:values.get('password')});
    if(error||!session)throw Error(error?.message??'No authenticated session.');
    engage(next,session,nextCredentials);
    $('modal').close();
  }catch(error){status.textContent=error.message;}
  finally{submit.disabled=false;}
}

function beep(simulated=false){
  if(!audio||audio.state!=='running')return;
  const start=audio.currentTime;
  for(const [i,freq] of (simulated?[360]:[520,740,520]).entries()){
    const tone=audio.createOscillator(), volume=audio.createGain(), at=start+i*.19;
    tone.frequency.value=freq;volume.gain.setValueAtTime(.001,at);
    volume.gain.exponentialRampToValueAtTime(.13,at+.025);
    volume.gain.exponentialRampToValueAtTime(.001,at+.15);
    tone.connect(volume).connect(audio.destination);tone.start(at);tone.stop(at+.16);
  }
}

async function unlockSound(){
  const Audio=window.AudioContext??window.webkitAudioContext;
  if(!Audio)throw Error('This browser does not support alert audio.');
  audio??=new Audio();
  await audio.resume();
  if(audio.state!=='running')throw Error('The browser blocked sound.');
}

function handleAlerts(cases){
  const freshAlerts=cases.filter(c=>!knownCases.has(idOf(c))&&c.state!=='CLOSED'&&c.source_kind==='high_risk'&&
    Math.abs(Date.now()-Date.parse(c.source_started_at))<5*minute);
  cases.forEach(c=>knownCases.add(idOf(c)));
  if(!firstSync&&freshAlerts.length&&mode==='live'&&!offline){
    if(enabled)beep();
    toast(`High-risk alert · ${freshAlerts.length} new incident${freshAlerts.length===1?'':'s'}`);
  }
  firstSync=false;
}

function stopReplay(){playing=false;clearInterval(timer);}
function goLive(){
  stopReplay();mode='live';cursor=null;timeSeries=null;
  if(offline){mode='replay';cursor=readTime(raw(zone())[0]);}
  refreshView();
}
function moveTimeline(index,nextMode='replay'){
  const row=raw(zone())[index];
  if(!row)return;
  mode=nextMode;cursor=readTime(row);refreshView();
}
function play(scenario=false){
  if(playing){stopReplay();refreshView();return;}
  const rows=raw(zone());
  if(rows.length<2){toast('Replay requires at least two stored samples.');return;}
  const bound=scenario?timeSeries?.find(x=>x.zone.zone_id===selected):null;
  if(scenario&&!bound?.projections.length){toast('Choose a zone with valid simulation results.');return;}
  const newest=scenario?rows.findIndex(r=>readTime(r)===bound.projections[0].time):0;
  const oldest=scenario?rows.findIndex(r=>readTime(r)===bound.projections.at(-1).time):rows.length-1;
  if(newest<0||oldest<0){toast('Run the scenario again against the current data window.');return;}
  const indexed=rows.indexOf(sample(zone(),cursor));
  let index=indexed>newest&&indexed<=oldest?indexed:oldest;
  const nextMode=scenario?'scenario':'replay';
  if(!scenario)timeSeries=null;
  playing=true;
  moveTimeline(index,nextMode);
  timer=setInterval(()=>{
    if(--index<newest){stopReplay();refreshView();return;}
    moveTimeline(index,nextMode);
  },450);
}
function selectZone(value){
  if(!data.zones.some(z=>z.zone_id===value))return;
  stopReplay();selected=value;refreshView();
}

function simulate(form){
  const values=new FormData(form);
  const end=readTime(sample(zone(),cursor));
  if(!Number.isFinite(end)){toast('Select a recorded sensor frame first.');return;}
  scenarioType=values.get('scenario');
  rainDelta=Number(values.get('rain'));simHours=Number(values.get('window'));
  const delta=scenarioType==='baseline'?0:rainDelta;
  const start=end-simHours*60*minute;
  stopReplay();
  timeSeries=data.zones.map(zone=>{
    const device=zone.device_id;
    const records=raw(zone).filter(row=>readTime(row)>=start&&readTime(row)<=end);
    const projections=project(records,data.models[device],data.thresholds[device],delta);
    const peakPoint=projections.reduce((best,p)=>!best||p.predicted>best.predicted?p:best,null);
    const level=peakPoint?.level??'UNKNOWN';
    return {zone,count:projections.length,peak:peakPoint?.predicted??null,level,projections,
      crossings:projections.filter(p=>p.level==='HIGH_RISK'||p.level==='WARNING').length};
  });
  refreshView();
  if(timeSeries.some(x=>x.level==='HIGH_RISK')){
    if(enabled)beep(true);
    toast('Scenario warning · projected high tilt threshold crossed. Review the zones marked red.');
  }
  else if(timeSeries.some(x=>x.level==='WARNING'))toast('Scenario warning · projected warning threshold crossed.');
  else if(!timeSeries.some(x=>x.level==='NORMAL'))toast('No simulation classification is available for this window.');
}

function downloadCsv(filename,headers,records){
  const field=value=>{
    let text=String(value??'');
    if(typeof value==='string'&&/^[\s]*[=+\-@\t\r\n]/.test(text))text="'"+text;
    return '"'+text.replaceAll('"','""')+'"';
  };
  const csv=[headers,...records].map(row=>row.map(field).join(',')).join('\r\n');
  const url=URL.createObjectURL(new Blob([csv],{type:'text/csv;charset=utf-8;'}));
  const a=document.createElement('a');a.href=url;a.download=filename;a.click();
  setTimeout(()=>URL.revokeObjectURL(url),1000);
}

function mediaUrl(value){
  try{
    const url=new URL(value);
    return url.protocol==='https:'&&!url.username&&!url.password?url.href:null;
  }catch{return null;}
}

async function openCamera(kind){
  const {device}=state(), camera=data.cameras[device];
  const url=mediaUrl(kind==='camera'?camera?.stream_url:camera?.capture_url);
  const heading=kind==='camera'?'Live Camera':'Latest Camera Snapshot';
  if(offline||!connected||!camera||!url){
    showModal(`<h2>${heading}</h2><p>Configure a browser-reachable HTTPS camera endpoint for this zone. Recorded evidence is available from its incident record.</p>`);
    return;
  }
  const video=kind==='camera'&&(/\.(mp4|webm)(?:$|\?)/i.test(url)||camera.stream_format==='video');
  const alt=kind==='camera'?'Live slope camera':'Latest slope snapshot';
  showModal(`<h2>${heading}</h2><p>${esc(device)}</p>${video?
    `<video class="media" controls autoplay muted playsinline src="${esc(url)}"></video>`:
    `<img class="media" src="${esc(url)}" alt="${alt}" referrerpolicy="no-referrer">`}<p id="media-result" role="status">Opening configured camera endpoint…</p>`);
  const media=$('modal-content').querySelector('.media');
  const status=$('media-result');
  const loaded=()=>status.textContent='Camera endpoint responded.';
  media.addEventListener('load',loaded,{once:true});
  media.addEventListener('loadeddata',loaded,{once:true});
  media.addEventListener('error',()=>status.textContent='Camera unavailable. Check browser access, TLS and stream format.',{once:true});
  if(media.complete&&media.naturalWidth)loaded();
}

async function incident(record){
  if(!record)return;
  const kind=record.source_kind, caseId=idOf(record);
  const current=()=>document.getElementById('incident-files')?.dataset.case===caseId;
  const editable=!demo&&connected&&!offline&&record.state!=='CLOSED';
  const actions=editable?[
    ...(!record.acknowledged_at?[['ACKNOWLEDGE','Acknowledge']]:[]),
    ...(record.state!=='ESCALATED'?[['ESCALATE','Escalate']]:[]),
    ['CLOSE','Close Case']
  ].map(([operation,label])=>btn('case-action',label,`data-case="${esc(caseId)}" data-operation="${operation}"`)).join(''):'';
  showModal(`<h2>Incident #${esc(record.source_id)}</h2>
  <p>${badge(kind==='high_risk'?'HIGH_RISK':'WARNING',record.state)} ${esc(state().zoneFor(record.device_id))} · ${esc(date(record.source_started_at))}</p>
  ${editable?'<label class="field">Operator note<input id="case-note" maxlength="1000"></label>':''}<div class="actions" style="margin:8px 0">${actions}</div>
  <h3>Recorded Photos &amp; Video</h3><div id="incident-files" data-case="${esc(caseId)}">${demo?'Demo incident · No camera recording linked':offline?'Recorded media needs a connection.':'Loading authorised evidence…'}</div>`);
  if(demo||offline||!client)return;
  const active=client;
  const query=active.from('incident_media').select('storage_path,media_type,caption,captured_at')
    .eq('device_id',record.device_id).eq('event_type',kind).eq('event_id',record.source_id).order('captured_at',{ascending:false}).limit(12);
  const captures=kind==='high_risk'?active.from('high_risk_photos').select('image_url,created_at')
    .eq('device_id',record.device_id).eq('event_id',record.source_id).order('created_at',{ascending:false}).limit(10):Promise.resolve({data:[]});
  try{
    const [stored,legacy]=await Promise.all([query,captures]);
    const media=await Promise.all((stored.data??[]).filter(r=>r.storage_path?.startsWith(record.device_id+'/')).map(async file=>{
      const {data}=await active.storage.from('smartslope-evidence').createSignedUrl(file.storage_path,300);
      return {...file,url:mediaUrl(data?.signedUrl)};
    }));
    media.push(...(legacy.data??[]).map(r=>({url:mediaUrl(r.image_url),media_type:'photo',caption:'Incident photo',captured_at:r.created_at})));
    if(!current()||active!==client)return;
    $('incident-files').innerHTML=media.filter(r=>r.url).map(r=>`<figure>${r.media_type==='video'?
        `<video controls preload="none" class="media" src="${esc(r.url)}"></video>`:
        `<img loading="lazy" class="media" src="${esc(r.url)}" alt="${esc(r.caption||'Incident photo')}" referrerpolicy="no-referrer">`}
      <figcaption>${esc(r.caption||'Recorded evidence')} · ${esc(date(r.captured_at))}</figcaption></figure>`).join('')||
      (stored.error||legacy.error?'Some evidence tables were unavailable for this account.':'No accessible evidence linked to this incident.');
  }catch{
    if(current()&&active===client)$('incident-files').textContent='Evidence could not be loaded.';
  }
}

function vision(){
  showModal(`<h2>Image Change Analysis</h2><p>Screen a new photo for exposure and edge contrast, or add an aligned reference from the same camera to highlight scene changes. Shadows, vegetation and camera movement can create apparent changes.</p>
  <form id="vision-form" class="form-grid"><label>Reference photo (optional)<input name="before" type="file" accept="image/jpeg,image/png,image/webp"></label>
  <label>New photo<input required name="after" type="file" accept="image/jpeg,image/png,image/webp"></label>
  <button class="primary" type="submit">Process Images</button></form><p id="vision-status" role="status"></p><div class="vision-panes" id="vision-results"></div>`);
}

async function visionSubmit(form){
  const values=new FormData(form), status=$('vision-status'), results=$('vision-results');
  const submit=form.querySelector('[type=submit]');
  submit.disabled=true;status.textContent='Processing…';results.replaceChildren();
  try{
    const reference=values.get('before'), photo=values.get('after');
    const s=state(), linked=` Zone ${s.zone.zone_id}: ${riskNames[s.level]} sensor classification.`;
    if(!reference?.size){
      const {canvas,clipped,contrast}=await screenImage(photo);
      results.append(canvas);
      status.textContent=`Exposure clipping: ${clipped.toFixed(1)}%. Edge contrast: ${contrast.toFixed(1)} / 255. Add a reference to compare changes.`+linked;
      return;
    }
    const output=await compareImages(reference,photo);
    [output.a,output.b,output.overlay].forEach((c,i)=>{
      const figure=document.createElement('div'), label=document.createElement('small');
      label.textContent=['Reference','New photo','Change overlay'][i];
      c.setAttribute('role','img');c.setAttribute('aria-label',label.textContent);
      figure.append(c,label);results.append(figure);
    });
    status.textContent=`${output.percent.toFixed(1)}% changed pixels. Review highlighted areas with sensor data and a site inspection.`+linked;
  }catch(error){status.textContent=error.message;}
  finally{submit.disabled=false;}
}

async function signout(){
  const previous=client;
  generation++;
  disconnect?.();disconnect=null;
  client=undefined;identity=undefined;credentials=undefined;
  sessionStorage.removeItem(cacheKey);sessionStorage.removeItem(connectionKey);
  demo=true;connected=false;offline=false;enabled=false;realtime='Demo';selected='D-02';
  stopReplay();cursor=null;mode='live';timeSeries=null;comparisons=[];data=makeDemo(Date.now(),hours);
  $('modal').close();refreshView();
  try{await previous.auth.signOut({scope:'local'});}
  finally{sessionStorage.removeItem(authKey(previous.supabaseUrl));}
}

const handlers={
  account,vision,camera:()=>openCamera('camera'),photo:()=>openCamera('photo'),
  incident:button=>incident(getCase(button.dataset.case)),
  live:goLive,play:()=>play(),animate:()=>play(true),zone:button=>selectZone(button.dataset.zone),
  view:button=>{mapView=button.dataset.view==='map';refreshView();},
  fullscreen:()=>document.fullscreenElement?document.exitFullscreen():$('stage')?.requestFullscreen(),
  terrain:button=>$('terrain')?.contentWindow.postMessage({type:'smartslope-view-command',command:button.dataset.command},location.origin),
  refresh,print:()=>window.print(),signout,
  'clear-sim':()=>{stopReplay();timeSeries=null;if(mode==='scenario')mode='replay';refreshView();},
  compare:()=>{
    if(!timeSeries)return;
    comparisons=[{time:Date.now(),delta:scenarioType==='baseline'?0:rainDelta,result:timeSeries},...comparisons].slice(0,8);
    refreshView();
  },
  csv:()=>{
    const s=state(), headers=['id','device_id','sampled_at','created_at','soil_pct','rain_pct','vib_last_60s','tilt_deg','temperature','humidity','sensor_status','risk_level'];
    downloadCsv('SmartSlope-'+s.zone.zone_id+'.csv',['mode',...headers],s.displayRows.map(row=>[s.modeLabel,...headers.map(key=>row[key])]));
  },
  'scenario-csv':()=>{
    if(!timeSeries)return;
    downloadCsv('SmartSlope-Scenario.csv',['source','zone','sample','due','rain_plate_pct','predicted_tilt_deg','threshold_tier'],
      timeSeries.flatMap(item=>item.projections.map(p=>[demo?'Synthetic scenario':'Historical what-if',item.zone.zone_id,new Date(p.time).toISOString(),new Date(p.due).toISOString(),p.rain,p.predicted,p.level])));
  },
  async sound(){ if(!enabled)await unlockSound(); enabled=!enabled;refreshView();toast(enabled?'Sound enabled for new live high-risk alerts.':'Alert sound muted.'); },
  async 'test-sound'(){await unlockSound();beep();},
  offline(){
    offline=!offline;generation++;
    stopReplay();timeSeries=null;
    if(offline){
      disconnect?.();disconnect=null;realtime='Offline';
      mode='replay';cursor=readTime(raw(zone())[0]);if(!Number.isFinite(cursor))cursor=null;
      cacheSnapshot();
    }else{mode='live';cursor=null;connected=false;realtime='Connecting';startWatch();void refresh();}
    refreshView();
  },
  cache(){
    cacheEnabled=!cacheEnabled;
    credentials.cache=cacheEnabled;saveSession(connectionKey,credentials);
    if(cacheEnabled)cacheSnapshot();else sessionStorage.removeItem(cacheKey);
    account();
  },
  async predict(button){
    const s=state();
    if(s.demo||!s.connected||s.mode!=='live'||!s.fresh){toast('A fresh live reading and an authenticated connection are required.');return;}
    button.disabled=true;
    try{
      const {data,error}=await client.functions.invoke('smartslope-mlr-predict',{body:{device_id:s.device}});
      if(error)throw Error((await error.context?.json?.().catch(()=>null))?.error??'Prediction service unavailable.');
      toast(data?.cached?'Forecast already recorded for this observation.':'Forecast recorded in Supabase.');
      await refresh();
    }finally{button.disabled=false;}
  },
  async 'case-action'(button){
    if(demo||offline||!connected||!client)return;
    const c=getCase(button.dataset.case);
    if(!c)return;
    const operation=button.dataset.operation, note=$('case-note')?.value.trim()||null;
    if(operation==='CLOSE'&&!note){toast('Enter a resolution note before closing the case.');return;}
    button.disabled=true;
    try{
      const {data:updated,error}=await client.rpc('smartslope_case_action',{p_kind:c.source_kind,p_source_id:c.source_id,p_action:operation,p_note:note});
      if(error)throw Error(error.message);
      toast('Incident updated.');
      await refresh();
      if($('modal').open)await incident(updated??getCase(c.id));
    }finally{button.disabled=false;}
  }
};

document.addEventListener('click',event=>{
  const button=event.target.closest('[data-action]');
  if(!button||button.disabled)return;
  event.preventDefault();
  Promise.resolve().then(()=>handlers[button.dataset.action]?.(button)).catch(error=>toast(error.message||'The action failed.'));
});
document.addEventListener('submit',event=>{
  if(!['scenario-form','connect-form','vision-form'].includes(event.target.id))return;
  event.preventDefault();
  if(event.target.id==='connect-form')void connect(event.target);
  if(event.target.id==='vision-form')void visionSubmit(event.target);
  if(event.target.id==='scenario-form')simulate(event.target);
});
document.addEventListener('input',event=>{
  if(event.target.id!=='replay')return;
  stopReplay();timeSeries=null;moveTimeline(Number(event.target.value));
});
document.addEventListener('change',event=>{
  if(event.target.id==='zone-picker')selectZone(event.target.value);
  if(event.target.id==='hours'){
    hours=Number(event.target.value);
    stopReplay();timeSeries=null;cursor=null;mode=offline?'replay':'live';
    if(offline){toast('Offline mode uses the last downloaded window.');refreshView();}
    else void refresh();
  }
});
window.addEventListener('message',event=>{
  if(event.origin!==location.origin||event.source!==$('terrain')?.contentWindow)return;
  if(event.data?.type==='smartslope-twin-ready')sendFrame();
  if(event.data?.type==='smartslope-zone-select')selectZone(event.data.id);
});
window.addEventListener('offline',()=>{
  if(demo)return;
  connected=false;realtime='Network offline';refreshView();
});
window.addEventListener('online',()=>{if(client&&!offline)void refresh();});
window.addEventListener('hashchange',route);
$('modal').addEventListener('close',()=>$('modal-content').replaceChildren());
$('account').addEventListener('click',account);
$('account').insertAdjacentHTML('afterbegin',icon('user')+' ');
$('brand-icon').innerHTML=icon('brand');
setInterval(()=>{if(!demo&&!offline)void refresh();},30000);
setInterval(()=>{if(!demo&&!playing)refreshView();},5000);
route();
void resume();
if('serviceWorker' in navigator)navigator.serviceWorker.register('./sw.js').catch(()=>{});
