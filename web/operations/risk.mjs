export const minute = 60000;
export const freshness = 45000;
export const riskNames = { NORMAL:'Low', WARNING:'Warning', HIGH_RISK:'High risk', UNKNOWN:'Unknown' };
export const colors = { NORMAL:'#32bd69', WARNING:'#efb330', HIGH_RISK:'#e44760', UNKNOWN:'#a9a2be' };
export const numeric = value => typeof value === 'number' && Number.isFinite(value) ? value : null;
export const sampleTime = row => Date.parse(row?.sampled_at ?? row?.created_at);
export const observedLevel = row => row?.sensor_status === 'OK' && Object.hasOwn(riskNames,row.risk_level) ? row.risk_level : 'UNKNOWN';

export function freshnessOf(row, now=Date.now()){
  const age = now-sampleTime(row);
  return Number.isFinite(age) && age >= -5000 && age <= freshness;
}

export function project(rows, model, thresholds, rainDelta=0){
  if(model?.active !== true) return [];
  const features = ['soil_pct','rain_pct','tilt_deg','vib_last_60s'];
  const weights = ['coef_soil','coef_rain','coef_tilt','coef_vibration'].map(key=>numeric(model[key]));
  const intercept = numeric(model.intercept);
  if(intercept === null || weights.includes(null) || !Number.isFinite(rainDelta)) return [];
  const warn = numeric(thresholds?.tilt_warning_deg), high = numeric(thresholds?.tilt_high_deg);
  return rows.flatMap(row=>{
    const time = sampleTime(row);
    const values = features.map(key=>numeric(row[key]));
    if(!Number.isFinite(time) || row.sensor_status !== 'OK' || row.device_id !== model.device_id || values.includes(null)) return [];
    const [soil,rain,tilt,vibration] = values;
    if(soil<0 || soil>100 || rain<0 || rain>100 || Math.abs(tilt)>90 || vibration<0) return [];
    values[1]= Math.max(0,Math.min(100,rain+rainDelta));
    const impacts = values.map((value,index)=>value*weights[index]);
    const predicted = impacts.reduce((sum,value)=>sum+value,intercept);
    if(!Number.isFinite(predicted) || Math.abs(predicted)>90) return [];
    const level = warn>0 && high>warn ? predicted>=high?'HIGH_RISK':predicted>=warn?'WARNING':'NORMAL' : 'UNKNOWN';
    return [{ time, due:time+10*minute, source:row, predicted, level, impacts, rain:values[1] }];
  });
}

export function anomaly(rows){
  const valid=rows.filter(row=>row.sensor_status==='OK' && numeric(row.vib_last_60s)!==null);
  if(valid.length<11) return null;
  const latest=valid[0], sorted=valid.slice(1,61).map(row=>row.vib_last_60s).sort((a,b)=>a-b);
  const median=sorted[Math.floor(sorted.length/2)];
  const deviations=sorted.map(value=>Math.abs(value-median)).sort((a,b)=>a-b);
  const mad=deviations[Math.floor(deviations.length/2)];
  return { current:latest.vib_last_60s, median, score:mad>0?(latest.vib_last_60s-median)*.67448975/mad:null };
}

export function compareErrors(rows){
  const paired=rows.filter(row=>['actual_tilt_deg','predicted_tilt_deg','no_change_baseline_deg'].every(key=>numeric(row[key])!==null));
  if(!paired.length) return null;
  const errors=key=>paired.map(row=>row[key]-row.actual_tilt_deg);
  const mae=errs=>errs.reduce((sum,e)=>sum+Math.abs(e),0)/errs.length;
  const rmse=errs=>Math.sqrt(errs.reduce((sum,e)=>sum+e*e,0)/errs.length);
  const model=errors('predicted_tilt_deg'), baseline=errors('no_change_baseline_deg');
  const average=paired.reduce((sum,row)=>sum+row.actual_tilt_deg,0)/paired.length;
  const variance=paired.reduce((sum,row)=>sum+(row.actual_tilt_deg-average)**2,0);
  return { count:paired.length, mae:mae(model), rmse:rmse(model), baseline:mae(baseline), r2:variance>0?1-model.reduce((sum,e)=>sum+e*e,0)/variance:null };
}
