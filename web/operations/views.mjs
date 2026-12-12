import {anomaly,colors,compareErrors,freshnessOf,numeric,observedLevel,project,riskNames,sampleTime} from './risk.mjs';
import {badge,btn,date,esc,fmt,icon,kpi,map,metric,panel,plot,title} from './visuals.mjs';

export const pages={
  dashboard:['Dashboard','home'],twin:['3D Twin','cube'],monitoring:['Monitoring','pulse'],
  alerts:['Alerts','bell'],ai:['AI Insights','spark'],reports:['Reports','report']
};
const fields={
  soil_pct:['Soil Moisture','drop',' %',1],rain_pct:['Rain Plate','cloud',' %',1],vib_last_60s:['Vibration','pulse',' counts/60 s',0],
  tilt_deg:['Tilt Angle','tilt','°',2],temperature:['Temperature','therm',' °C',1],humidity:['Humidity','drop',' %RH',1]
};
const purple='#7850db',blue='#278edb',red='#da4665',green='#2eaa69';
const table=(headers,body)=>`<div class="table-wrap"><table><thead><tr>${headers.map(h=>`<th>${h}</th>`).join('')}</tr></thead><tbody>${body||`<tr><td colspan="${headers.length}" class="muted">No records available</td></tr>`}</tbody></table></div>`;
const entry=(...cols)=>`<tr>${cols.map(c=>`<td>${c}</td>`).join('')}</tr>`;
const notice=body=>`<p class="notice">${body}</p>`;
const iso=sampleTime;
const timeframe=hours=>`<select id="hours" aria-label="History range">${[[1,'1 h'],[6,'6 h'],[24,'24 h'],[72,'72 h'],[168,'7 d']].map(([value,label])=>`<option value="${value}" ${hours===value?'selected':''}>${label}</option>`).join('')}</select>`;
const audioBtn=s=>btn('sound',s.audio?'Mute alert sound':'Enable alert sound');
const zoneMenu=s=>`<select id="zone-picker" aria-label="Monitored zone">${s.zones.map(z=>`<option value="${esc(z.zone_id)}" ${z.active?'selected':''}>${esc(z.zone_id+' · '+z.label)}</option>`).join('')}</select>`;
const scope=s=>`${timeframe(s.hours)} ${zoneMenu(s)}`;
const actionSet=s=>`${scope(s)} ${btn('refresh','↻ Refresh')} ${btn('csv','↓ Export CSV','class="primary"')}`;

function trend(s,key,options={}){
  const [label,ico,unit]=fields[key];
  const group=[{points:s.displayRows.map(row=>[iso(row),row[key]]),color:options.color||purple}];
  return panel(options.title||label+' Trend',ico,`<small>${esc(unit.trim())} · ${esc(s.zone?.zone_id)}</small>${plot(group,label,options)}`,'chart-card');
}

function metrics(s){
  return Object.entries(fields).map(([key,[label,ico,unit,digits]])=>metric(label,fmt(s.row?.[key],digits,unit),ico)).join('');
}

function weather(s){
  const w=s.weather;
  return panel('Weather / Forecast (Next 6 Hours)','cloud',w?.available?
    metric('Forecast rainfall',fmt(w.six_hour_precipitation_mm,1,' mm'))+
    `<div class="row">${w.hourly.slice(0,6).map(h=>`<span class="badge">${esc(new Date(h.at).toLocaleTimeString([],{hour:'2-digit',minute:'2-digit'}))} · ${fmt(h.mm,1,' mm')}</span>`).join('')}</div><small>${esc(w.source)} · ${esc(date(w.fetched_at))}</small>`:
    `<small>${esc(w?.reason??'A connected GPS weather service is required.')}</small>`);
}

function heat(s){
  return panel('Monitored Areas <small>(Risk Heat Map)</small>','map',map(s.zones)+`<small>${s.scenario?'Scenario overlays':s.mode==='live'?'Recorded classifications':'Selected historical frame'} · Representative zone positions</small>`);
}

function timeline(s){
  return panel('Recent Alerts / Incident Timeline','clock',`<div class="timeline">${s.data.cases.slice(0,5).map(c=>`<button data-action="incident" data-case="${esc(c.id)}"><span class="dot" style="background:${colors[c.source_kind==='high_risk'?'HIGH_RISK':'WARNING']}"></span><span><b>${c.source_kind==='high_risk'?'High-risk event':'Warning event'} #${esc(c.source_id)}</b><small>${esc(s.zoneFor(c.device_id))} · ${esc(date(c.source_started_at))}</small></span>${badge(c.source_kind==='high_risk'?'HIGH_RISK':'WARNING',c.state)}</button>`).join('')||'<small>No visible alert cases in this period.</small>'}</div>`);
}

function viewer(s){
  const zone=s.zone?.zone_id||'—';
  return `<article class="panel">
    <div class="row spread"><h2>${icon('cube')}3D Digital Twin</h2><div class="actions">
    ${btn('view','3D Twin',`data-view="3d" ${!s.mapView?'class="primary"':''}`)}
    ${btn('view','Map View',`data-view="map" ${s.mapView?'class="primary"':''}`)}${btn('fullscreen','⛶','aria-label="Fullscreen"')}</div></div>
    <div class="stage" id="stage">
    ${s.mapView?map(s.zones):`<iframe id="terrain" src="./terrain.html" title="Interactive 3D slope and sensor zones"></iframe>
    <div class="viewer-tools"><b>Tools &amp; Layers</b>${[['fit','◎ Fit'],['top','◈ Plan'],['zoom-in','＋'],['zoom-out','−'],['heat','Heat map'],['pins','Markers']].map(([k,v])=>btn('terrain',v,`data-command="${k}"`)).join('')}</div>
    <aside class="zone-overlay"><b>${icon('signal')} Zone ${esc(zone)} <small>${esc(s.zone?.label)}</small></b>
    <div>${badge(s.level)} <small>${esc(s.modeLabel)}</small></div>
    ${metric('Soil moisture',fmt(s.row?.soil_pct,1,'%'))}${metric('Rain plate',fmt(s.row?.rain_pct,1,'%'))}
    ${metric('Vibration',fmt(s.row?.vib_last_60s,0))}${metric('Tilt angle',fmt(s.row?.tilt_deg,2,'°'))}
    <div class="actions">${btn('camera','▶ Live Feed','class="primary"')} ${btn('photo','Photo / Video')}</div></aside>`}
    <div class="viewer-actions row">${btn('live',s.mode==='live'?'● LIVE':'Go Live',s.mode==='live'?'class="primary"':'')}${btn('play',s.playing?'Pause':'▶','aria-label="Play or pause replay"')}<input type="range" min="0" max="${Math.max(0,s.rows.length-1)}" value="${s.index}" id="replay" aria-label="Historical timeline" ${s.rows.length?'':'disabled'}><small>${esc(s.row?date(iso(s.row)):'No recorded frame')}</small>${timeframe(s.hours)}</div>
    </div></article>`;
}

function simulation(s){
  const result=s.simulation;
  const body=`<form id="scenario-form" class="form-grid">
  <label>Scenario<select name="scenario"><option value="rain" ${s.scenarioType==='rain'?'selected':''}>Rain plate increase</option><option value="baseline" ${s.scenarioType==='baseline'?'selected':''}>Recorded inputs only</option></select></label>
  <label>Rain plate adjustment (percentage points)<input name="rain" type="number" min="0" max="100" value="${s.rainDelta}" required></label>
  <label>Time series window<select name="window">${[1,6,24,72,168].map(h=>`<option value="${h}" ${s.simHours===h?'selected':''}>${h} h ending at selected reading</option>`).join('')}</select></label>
  <div class="row"><button class="primary" type="submit">▶ Run Simulation</button>${btn('clear-sim','Reset')}</div>
  </form>${notice('Replays stored inputs through the active MLR model at a 10-minute horizon. Rain plate values are relative wetness. Zone colours show projected tilt threshold crossings.')}
  ${result?table(['Zone','Samples','Peak forecast','Crossings','Decision support'],result.map(r=>entry(esc(r.zone.zone_id),r.count,fmt(r.peak,2,'°'),r.crossings,badge(r.level,r.level==='HIGH_RISK'?'High threshold crossed':r.level==='WARNING'?'Warning threshold crossed':r.level==='NORMAL'?'Below warning threshold':'Insufficient inputs'))).join('')):''}
  ${result?`<div class="actions">${btn('animate','▶ Replay Scenario')}${btn('compare','Save Comparison')}${btn('scenario-csv','↓ Scenario CSV')}</div>`:''}`;
  return panel('Scenario & Predictive Simulation','cube',body);
}

function condition(s){
  const row=s.row;
  return panel('Data Quality & Device Condition','layers',metric('Mode',esc(s.modeLabel))+metric('Latest sensor timestamp',esc(date(iso(s.rows[0]))))+
      metric('Available samples',s.rows.length)+metric('Required MLR fields',row?`${['soil_pct','rain_pct','tilt_deg','vib_last_60s'].filter(k=>numeric(row[k])!==null).length} / 4`:'—')+
      metric('Realtime subscription',esc(s.realtime))+metric('Loaded span',s.rows.length>1?esc(date(iso(s.rows.at(-1)))):'—')+
      (s.rows.length>=4000?notice('Window reached its 4,000-reading limit per device. Select a shorter range for full-resolution coverage.'):'')+
      (s.data.errors?.length?notice('Unavailable: '+esc([...new Set(s.data.errors)].join(', '))):''));
}

const camera=s=>panel('Camera Evidence','camera',`<div class="evidence-empty">${icon('camera')}<b>${s.data.cameras[s.device]?'Camera configured':'Camera feed unavailable'}</b><small>Live stream, snapshots and recorded incident evidence</small></div><div class="actions" style="margin-top:8px">${btn('camera','▶ View Live Feed','class="primary"')}${btn('photo','Open Latest Photo')}${btn('vision','Compare Images')}</div>`);
const actuators=s=>{
  const r=s.data.actuators?.[s.device];
  const current=s.mode==='live'&&s.connected&&!s.demo&&freshnessOf({created_at:r?.recorded_at});
  return panel('Actuator Status','layers',metric('Traffic light',esc(current?r.traffic_light:'Not reported'))+metric('Barrier',esc(current?r.barrier:'Not reported'))+metric('Buzzer',current?(r.buzzer_on?'On':'Off'):'Not reported')+metric('Voice module',current?(r.voice_on?'On':'Off'):'Not reported'));
};

function forecast(s){
  const prediction=s.projections[0];
  const list=s.data.forecasts[s.device]||[];
  const series=[
    {color:purple,points:s.displayRows.map(r=>[iso(r),r.tilt_deg])},
    {color:blue,points:list.filter(r=>Date.parse(r.issued_at)<=iso(s.row)).map(r=>[Date.parse(r.due_at),r.predicted_tilt_deg])}
  ];
  if(prediction)series[1].points.push([prediction.time,prediction.source.tilt_deg],[prediction.due,prediction.predicted]);
  return panel('10-Minute Tilt Prediction','pulse',
    `<div class="row spread"><span>Current <b>${fmt(s.row?.tilt_deg,2,'°')}</b></span><span>Forecast <b>${fmt(prediction?.predicted,2,'°')}</b></span><span>Due <b>${prediction?esc(date(prediction.due)):'—'}</b></span></div>${plot(series,'Observed tilt and ten-minute projected tilt')}<small><i class="dot" style="background:${purple}"></i>Observed · <i class="dot" style="background:${blue}"></i>Forecast</small>`,'chart-card large-chart');
}

function validation(s){
  const list=s.data.forecasts[s.device]||[];
  const m=compareErrors(list.filter(r=>r.model_id===s.model?.id && Number.isFinite(Date.parse(r.actual_at)) && Date.parse(r.actual_at)<=iso(s.row)));
  return panel('Model Validation & Performance','shield',
    metric('Matched observations',m?.count??0)+metric('MAE',fmt(m?.mae,3,'°'))+metric('RMSE',fmt(m?.rmse,3,'°'))+metric('No-change baseline MAE',fmt(m?.baseline,3,'°'))+metric('R²',fmt(m?.r2,3))+
    notice('A forecast is scored once a stored reading is matched at its due time.'));
}

function contributions(s){
  const p=s.projections[0];
  return panel('Linear Model Contributions','chart',p?['Soil moisture','Rain plate','Current tilt','Vibration'].map((label,i)=>{
    const impact=p.impacts[i], total=p.impacts.reduce((sum,x)=>sum+Math.abs(x),0);
    return `<div class="row spread"><span>${label}</span><b>${fmt(impact,3,'°')}</b></div><div class="bar"><i style="width:${total?100*Math.abs(impact)/total:0}%"></i></div>`;
  }).join('')+'<small>Signed coefficient × input terms, before adding the intercept.</small>':notice('A valid model and complete sensor record are required.'));
}

function explain(s){
  const p=s.projections[0], a=s.data.assessments[s.device];
  const saved=s.mode==='live' && s.connected && s.fresh && a?.latest_reading_id!=null && String(a.latest_reading_id)===String(s.row?.id);
  return panel('Explainable AI Summary','spark',
    p?`<p>For ${esc(s.zone?.zone_id)}, the active model forecasts ${fmt(p.predicted,2,'°')} at ${esc(date(p.due))} from ${fmt(p.source.tilt_deg,2,'°')} measured tilt.</p>${metric('Observed sensor classification',badge(observedLevel(s.row)))}${metric('Projected tilt classification',badge(p.level))}${metric('Site warning / high thresholds',s.threshold?fmt(s.threshold.tilt_warning_deg,1,'°')+' / '+fmt(s.threshold.tilt_high_deg,1,'°'):'Unavailable')}`:
      notice('A trained active model, complete inputs and usable source readings are required.')+
      (saved?notice('Stored AI assessment: '+esc(a.ai_risk_level??a.risk_level??'Available')):''));
}

function anomalies(s){
  const a=anomaly(s.displayRows);
  return panel('Vibration Anomaly Detection','pulse',
    metric('Current vibration',fmt(a?.current,0,' counts/60 s'))+metric('Recent median',fmt(a?.median,0,' counts/60 s'))+
    metric('Robust deviation (MAD)',fmt(a?.score,2))+
    (a?.score>=3.5?notice('Elevated vibration relative to the recent baseline. Review the sensor and camera evidence.'):'<small>Requires at least 11 valid vibration readings and nonzero baseline variability.</small>'));
}

function distribution(s){
  const count=Object.keys(riskNames).map(k=>[k,s.zones.filter(z=>z.level===k).length]);
  return panel('Risk Distribution','shield',count.map(([k,n])=>metric(badge(k),n)).join(''));
}

function overview(s){
  const a=s.data.assessments[s.device], current=s.mode==='live'&&s.fresh&&s.connected&&a?.latest_reading_id!=null&&String(a.latest_reading_id)===String(s.row?.id);
  const open=s.data.cases.filter(c=>c.state!=='CLOSED').length;
  return `<div class="grid kpis">
  ${kpi('Overall Risk Level',badge(s.overallLevel),s.modeLabel,'shield')}${kpi('Active Alerts',open,'Open, acknowledged or escalated','bell')}
  ${kpi('Fresh Sensors',s.online+' / '+s.zones.length,'45-second freshness window','signal')}${kpi('Rain Plate',fmt(s.row?.rain_pct,1,'%'),'Relative wetness','cloud')}
  ${kpi('Rain Forecast (6 h)',fmt(s.weather?.six_hour_precipitation_mm,1,' mm'),'GPS weather service','clock')}${kpi('Latest AI Assessment',current?esc(a.ai_risk_level??a.risk_level??'Available'):'—',esc(s.zone?.zone_id),'spark')}
  ${kpi('Cameras Configured',Object.values(s.data.cameras).filter(Boolean).length,'Camera registry','camera')}</div>
  <div class="grid dashboard-top">${viewer(s)}${panel('Live Monitoring','pulse',metrics(s))}<div class="stack">${heat(s)}${timeline(s)}</div></div>
  <div class="grid charts">${trend(s,'soil_pct')}${trend(s,'rain_pct',{bars:true,minZero:true,color:blue})}${trend(s,'vib_last_60s',{color:red,minZero:true})}${trend(s,'tilt_deg')}</div>
  <div class="grid thirds">${explain(s)}${distribution(s)}${reportSnapshot(s)}</div>`;
}

function twin(s){
  return title('3D Digital Twin','Interactive slope model, sensor-mapped zones and historical replay.','layers',scope(s))+
    `<div class="grid twin-layout">${viewer(s)}<div class="stack">${panel('Site & Device Status','signal',metric('Selected zone',esc(s.zone?.zone_id))+metric('Device',esc(s.device))+metric('Sensor',s.fresh?'Fresh':s.row?'Historical / stale':'Unavailable')+metric('Model',esc(s.model?.version??'Unavailable')))}${timeline(s)}${panel('Live Metrics','pulse',metrics(s))}${weather(s)}</div></div>
    <div class="grid twin-layout">${simulation(s)}<div class="stack">${heat(s)}${actuators(s)}</div></div>
    ${s.comparisons.length?panel('Scenario Comparisons','chart',table(['Saved','Rain Δ','Peak by zone'],s.comparisons.map(c=>entry(esc(date(c.time)),c.delta+' pp',c.result.map(r=>esc(r.zone.zone_id)+' '+fmt(r.peak,2,'°')).join(' · '))).join(''))):''}`;
}

function monitoring(s){
  const stats=Object.entries(fields).map(([key,[label,ico,unit,digits]])=>kpi(label,fmt(s.row?.[key],digits,unit),esc(s.zone?.zone_id),ico)).join('');
  const acc=['x','y','z'].map((axis,i)=>({points:s.displayRows.map(row=>[iso(row),row['accel_'+axis+'_g']]),color:[purple,blue,green][i]}));
  return title('Sensor Monitoring',esc(s.device)+' · '+esc(s.modeLabel),'layers',actionSet(s))+
    `<div class="grid kpis">${stats}${kpi('Device Health',s.fresh?'Fresh':s.row?'Stale / replay':'Unavailable',esc(date(iso(s.row))),'shield')}</div>
    <div class="grid monitor"><div class="grid charts">${trend(s,'soil_pct')}${trend(s,'rain_pct',{bars:true,minZero:true,color:blue})}${trend(s,'vib_last_60s',{color:red,minZero:true})}${trend(s,'tilt_deg')}${panel('Acceleration X / Y / Z','cube','<small>X violet · Y blue · Z green (g)</small>'+plot(acc,'Acceleration by axis'),'chart-card')}${forecast(s)}</div>
    <div class="stack">${condition(s)}${actuators(s)}${camera(s)}</div></div>`;
}

function alerts(s){
  return title('Alerts & Incident Response','Review operational warnings, acknowledge cases and inspect linked evidence.','bell',audioBtn(s)+' '+btn('test-sound','Test Sound')+' '+btn('refresh','↻ Refresh'))+
    `<div class="grid ai-grid">${panel('Incident Timeline','clock',table(['Event','Zone','Detected','State',''],s.data.cases.map(c=>entry(badge(c.source_kind==='high_risk'?'HIGH_RISK':'WARNING',`#${c.source_id} ${c.source_kind==='high_risk'?'High risk':'Warning'}`),esc(s.zoneFor(c.device_id)),esc(date(c.source_started_at)),esc(c.state),btn('incident','Review',`data-case="${esc(c.id)}"`))).join('')))}
    <div class="stack">${panel('Alert Delivery Summary','send',table(['Case','Channel','Status'],(s.data.deliveries||[]).filter(d=>s.data.cases.some(c=>String(c.id)===String(d.case_id))).slice(0,15).map(r=>entry(esc(r.case_id),esc(r.destination),esc(r.status))).join('')))}${panel('Alert Audit','shield',table(['Action','Time'],(s.data.audit||[]).filter(d=>s.data.cases.some(c=>String(c.id)===String(d.case_id))).slice(0,15).map(r=>entry(esc(r.action),esc(date(r.occurred_at)))).join('')))}</div></div>`;
}

function ai(s){
  const storage=s.data.forecasts[s.device]||[];
  return title('AI Insights & Predictive Analytics','Multiple Linear Regression, model validation and sensor anomaly analysis.','spark',scope(s)+' '+btn('predict','Record Live Forecast','class="primary"'))+
    `<div class="grid kpis">${kpi('Current Risk',badge(s.level),esc(s.zone?.zone_id),'shield')}${kpi('Model Type','MLR','Continuous tilt forecast','layers')}${kpi('Prediction Horizon','10 minutes','From observation time','clock')}${kpi('Model Version',esc(s.model?.version??'—'),esc(date(s.model?.trained_at)),'cube')}${kpi('Training Context',s.demo?'Synthetic':'Active model',s.demo?'Demonstration only':'Supabase model registry','chart')}${kpi('Forecast Records',storage.length,'Selected date window','report')}${kpi('Vision Evidence','Image comparison','Manual inspection','camera')}</div>
    <div class="grid ai-grid">${forecast(s)}${validation(s)}</div>
    <div class="grid thirds">${contributions(s)}${explain(s)}${anomalies(s)}</div>
    <div class="grid ai-grid">${panel('10-Minute Forecast Records','report',table(['Issued','Forecast','Actual','Due'],storage.filter(r=>Date.parse(r.issued_at)<=iso(s.row)).slice(0,20).map(r=>entry(esc(date(r.issued_at)),fmt(r.predicted_tilt_deg,3,'°'),fmt(Date.parse(r.actual_at)<=iso(s.row)?r.actual_tilt_deg:null,3,'°'),esc(date(r.due_at)))).join('')))}${camera(s)}</div>`;
}

function reportSnapshot(s){
  return panel('Report Preview','report',`<b>Slope Monitoring Report</b>${metric('Zone',esc(s.zone?.zone_id))}${metric('Recorded samples',s.rows.length)}${metric('Source mode',esc(s.modeLabel))}<a href="#reports">Open reporting centre →</a>`);
}

function reports(s){
  const count=Object.keys(riskNames).map(level=>[level,s.displayRows.filter(row=>observedLevel(row)===level).length]);
  const matching=s.data.cases.filter(c=>c.device_id===s.device&&Date.parse(c.source_started_at)<=iso(s.row));
  return title('Reports & Validation Evidence','Publication-ready monitoring, incident and forecast evidence.','report','<span class="report-ui">'+actionSet(s)+' '+btn('print','Export A4 PDF','class="primary"')+'</span>')+
    `<div class="grid ai-grid reports-layout">${panel('Report Preview','report',`<div class="paper"><div class="brand">${icon('brand')} SmartSlope</div><h2>Slope Monitoring &amp; Validation Report</h2><small>${esc(s.modeLabel)} · Generated ${esc(date(Date.now()))}</small>
    <section><h3>Monitoring scope</h3>${metric('Zone and device',esc(s.zone?.zone_id)+' · '+esc(s.device))}${metric('Latest visible observation',esc(date(iso(s.row))))}${metric('Visible valid/invalid readings',s.displayRows.length)}</section>
    <section><h3>Latest sensor measurements</h3>${metrics(s)}</section>
    <section><h3>Observed risk distribution</h3>${table(['Tier','Readings'],count.map(([level,total])=>entry(badge(level),total)).join(''))}</section>
    <section><h3>Incident cases</h3>${table(['Reference','Type','Detected'],matching.slice(0,15).map(c=>entry(esc(c.source_id),esc(c.source_kind),esc(date(c.source_started_at)))).join(''))}</section>
    <section><h3>Forecast validation</h3>${validation(s)}</section></div>`,'report-preview')}
    <div class="stack report-ui">${validation(s)}${reportSnapshot(s)}${timeline(s)}${camera(s)}</div></div>`;
}

export const renderPage=(page,s)=>({dashboard:overview,twin,monitoring,alerts,ai,reports}[page])(s);
