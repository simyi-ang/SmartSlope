import {colors,riskNames,numeric} from './risk.mjs';
export const esc = x => String(x ?? '').replace(/[&<>"']/g, v=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[v]));
export const fmt = (x,d=1,s='')=>numeric(x)===null?'—':x.toFixed(d)+s;
export const date = x=>Number.isFinite(new Date(x ?? '').getTime()) ? new Date(x).toLocaleString() : '—';
const paths={
  brand:'M2 18 9 9l5 6 4-9 7 12H2m12-3 3 3',home:'m3 10 9-7 9 7M5 9v11h5v-6h4v6h5V9',cube:'m12 2 9 5v10l-9 5-9-5V7zM3 7l9 5 9-5m-9 15V12',pulse:'M2 12h5l2-7 4 15 3-9 2 3h4',bell:'M18 8a6 6 0 0 0-12 0c0 6-3 7-3 9h18c0-2-3-3-3-9m-8 12a2 2 0 0 0 4 0',spark:'M12 2l2.5 7.5L22 12l-7.5 2.5L12 22l-2.5-7.5L2 12l7.5-2.5zM20 2v4m-2-2h4',report:'M6 2h8l4 4v16H6zM14 2v5h4M9 11h6m-6 4h6m-6 4h4',shield:'m12 2 8 4v5c0 5-3 8-8 11-5-3-8-6-8-11V6zM8 12l3 3 5-6',camera:'M3 6h12v12H3zM15 10l6-3v10l-6-3',cloud:'M6 15a4 4 0 1 1 1-8 5 5 0 0 1 10 1 3.5 3.5 0 1 1 2 7zm1 3-1 3m6-3-1 3m6-3-1 3',drop:'M12 2s-6 8-6 13a6 6 0 0 0 12 0c0-5-6-13-6-13z',tilt:'M3 20h18M6 17 19 4m-4 16a9 9 0 0 0-3-6',therm:'M10 14V5a2 2 0 0 1 4 0v9a4 4 0 1 1-4 0z',signal:'M7 6a8 8 0 0 0 0 12m10-12a8 8 0 0 1 0 12M9 9a4 4 0 0 0 0 6m6-6a4 4 0 0 1 0 6m-3-3h.01',map:'M3 5l6-2 6 2 6-2v16l-6 2-6-2-6 2zM9 3v16m6-14v16',clock:'M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20zm0-15v6l4 2',layers:'m12 2 10 5-10 5L2 7zM2 12l10 5 10-5M2 17l10 5 10-5',chart:'M3 3v18h18M7 16v-4m4 4V8m4 8v-6m4 6V5',send:'m2 11 20-8-5 18-5-7zM12 14l10-11',user:'M12 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8zm-7 9v-2a7 7 0 0 1 14 0v2'
};
export const icon=name=>`<svg class="icon" viewBox="0 0 ${name==='brand'?27:24} 24" aria-hidden="true"><path d="${paths[name] ?? paths.chart}"/></svg>`;
export const badge=(level,label=riskNames[level])=>`<span class="badge ${Object.hasOwn(riskNames,level)?level:'UNKNOWN'}">${esc(label)}</span>`;
export const btn=(action,label,extra='')=>`<button type="button" data-action="${action}" ${extra}>${label}</button>`;
export const panel=(title,ico,body,cls='')=>`<article class="panel ${cls}"><h2>${icon(ico)}${title}</h2>${body}</article>`;
export const metric=(title,val,ico='')=>`<div class="metric"><span>${ico?icon(ico):''}${title}</span><strong>${val}</strong></div>`;
export const kpi=(title,val,detail,ico)=>`<div class="kpi">${icon(ico)}<div><span>${title}</span><strong>${val}</strong><small>${detail}</small></div></div>`;
export const title=(name,desc,ico,actions='')=>`<div class="page-title row spread"><div class="row"><span class="title-icon">${icon(ico)}</span><div><h1>${name}</h1><p>${desc}</p></div></div><div class="actions">${actions}</div></div>`;

export function plot(series, label, {bars=false,minZero=false}={}){
  const points=series.flatMap(s=>s.points).filter(([x,y])=>Number.isFinite(x)&&numeric(y)!==null);
  if(points.length<2)return '<div class="plot evidence-empty">Waiting for time-series data</div>';
  const xs=points.map(point=>point[0]), ys=points.map(point=>point[1]);
  const loX=Math.min(...xs), hiX=Math.max(...xs), lo=minZero?Math.min(0,...ys):Math.min(...ys), hi=Math.max(...ys);
  const pad=(hi-lo || 1)*.12, yMin=lo-(minZero?0:pad), yMax=hi+pad;
  const x=t=>40+Math.round((t-loX)/(hiX-loX||1)*3420)/10;
  const y=v=>110-Math.round((v-yMin)/(yMax-yMin||1)*970)/10;
  let svg='';
  for(let i=0;i<5;i++){
    const v=yMin+i*(yMax-yMin)/4, py=y(v);
    svg+=`<path d="M39 ${py}H386" stroke="#e1dbee"/><text x="35" y="${py+3}" text-anchor="end">${fmt(v,Math.abs(hi)<1?2:1)}</text>`;
  }
  for(let i=0;i<5;i++){
    const px=40+i*85.5,t=loX+i*(hiX-loX)/4;
    svg+=`<path d="M${px} 12V110" stroke="#ebe5f5"/><text x="${px}" y="125" text-anchor="middle">${esc(new Date(t).toLocaleTimeString([],{hour:'2-digit',minute:'2-digit'}))}</text>`;
  }
  series.forEach(({points,color},index)=>{
    const ordered=[...points].sort((a,b)=>a[0]-b[0]);
    const step=Math.max(1, Math.ceil(ordered.length/(bars?46:350)));
    let wasValid=false,path='';
    ordered.forEach(([t,v],i)=>{
      if(i%step && i!==ordered.length-1)return;
      if(!Number.isFinite(t)||numeric(v)===null){wasValid=false;return;}
      if(bars&&!index){svg+=`<rect x="${x(t)-2}" y="${y(v)}" width="5" height="${Math.max(0,110-y(v))}" rx="1" fill="${color}"><title>${fmt(v,2)} · ${esc(date(t))}</title></rect>`;return;}
      path+=`${wasValid?'L':'M'}${x(t)} ${y(v)}`;
      wasValid=true;
    });
    if(path)svg+=`<path d="${path}" fill="none" stroke="${color}" stroke-width="2" vector-effect="non-scaling-stroke"/>`;
  });
  return `<div class="plot"><svg viewBox="0 0 397 132" preserveAspectRatio="none" role="img" aria-label="${esc(label)}" fill="#575471" font-family="system-ui" font-size="9">${svg}</svg></div>`;
}

export function map(zones){
  const shape='M25 104 Q44 88 72 73 Q110 45 144 44 Q187 23 219 27 Q270 9 326 19 L366 42 Q329 65 279 71 Q229 97 181 89 Q130 117 75 115Z';
  return `<div class="map"><svg viewBox="0 0 400 138" preserveAspectRatio="none" aria-hidden="true">
  <defs><pattern id="topography" width="32" height="16" patternUnits="userSpaceOnUse"><path d="M-8 12Q8 0 24 9T56 4" stroke="#a6bd8b" stroke-opacity=".24" fill="none"/></pattern><clipPath id="slope-shape"><path d="${shape}"/></clipPath></defs>
  <rect width="400" height="138" fill="url(#topography)"/><path d="M-9 138Q166 116 253 90T410 65" fill="none" stroke="#7f837e" stroke-width="14"/><path d="M-9 138Q166 116 253 90T410 65" fill="none" stroke="#d9d6ac" stroke-dasharray="8 8"/>
  <path d="${shape}" fill="#183c2a" stroke="#a3cbaa" stroke-opacity=".6"/><g clip-path="url(#slope-shape)">${zones.map(z=>`<ellipse cx="${z.map_x*4}" cy="${z.map_y*1.38}" rx="42" ry="23" fill="${colors[z.level]}" fill-opacity=".71" stroke="${colors[z.level]}" stroke-opacity=".8"/>`).join('')}<rect width="400" height="138" fill="url(#topography)"/></g></svg>
  ${zones.map(z=>btn('zone',esc(z.zone_id),`data-zone="${esc(z.zone_id)}" aria-pressed="${z.active}" style="left:${z.map_x}%;top:${z.map_y}%;box-shadow:0 0 0 2px ${colors[z.level]}" title="${esc(z.label)}"`)).join('')}</div>
  <div class="legend">${Object.entries(riskNames).map(([k,v])=>`<span><i class="dot" style="background:${colors[k]}"></i>${v}</span>`).join('')}</div>`;
}
