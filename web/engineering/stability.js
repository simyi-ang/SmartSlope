/* Vertical-depth infinite-slope model. All pressures and stresses in kPa. */
function slopeSafety({cohesion, friction, unitWeight, depth, angle, pressure}) {
  if (![cohesion, friction, unitWeight, depth, angle, pressure].every(Number.isFinite) ||
      cohesion < 0 || friction <= 0 || friction >= 90 || unitWeight <= 0 ||
      depth <= 0 || angle <= 0 || angle >= 90 || pressure < 0) return null;
  const slope = angle * Math.PI / 180, load = unitWeight * depth;
  const effective = load * Math.cos(slope) ** 2 - pressure;
  if (effective < 0) return null; // contact assumption no longer applies
  return (cohesion + effective * Math.tan(friction * Math.PI / 180)) /
    (load * Math.sin(slope) * Math.cos(slope));
}

// Accumulate observed intervals only. Stop carrying a reading across telemetry gaps.
function plateMemory(history, end, minutes) {
  const start = end - minutes * 60000;
  const points = history.map(r => ({at: Date.parse(r.created_at), value:r.rain}))
    .filter(r => Number.isFinite(r.at) && r.at <= end).sort((a,b) => a.at-b.at);
  let exposure = 0, covered = 0;
  points.forEach((p,i) => {
    const stop = Math.min(end, points[i+1]?.at ?? end, p.at + 45000);
    const seconds = Math.max(0, stop - Math.max(start,p.at)) / 1000;
    if (Number.isFinite(p.value) && p.value>=0 && p.value<=100) {
      covered += seconds; exposure += seconds * p.value / 100 / 60;
    }
  });
  return {minutes:exposure, coverage:covered/(minutes*60)};
}
function pressureAt(model,time,depth){
  if(model?.kind!=='pressure_diffusion'||model.version!==1||!Number.isFinite(time)||!Number.isFinite(depth))return null;
  let x=[time,depth].map((v,i)=>(v-model.lo[i])/model.span[i]);
  if(x.some(v=>!Number.isFinite(v)||v<0||v>1))return null;
  for(let i=0;i<model.layers.length;i++){
    const layer=model.layers[i];
    x=layer.w.map((row,j)=>{const y=row.reduce((sum,w,k)=>sum+w*x[k],layer.b[j]);return i+1===model.layers.length?y:Math.tanh(y);});
  }
  const p=x[0]*model.scale+model.mean;return Number.isFinite(p)&&p>=0?p:null;
}
