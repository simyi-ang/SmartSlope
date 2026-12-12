import test from 'node:test';
import assert from 'node:assert/strict';
import {project,freshnessOf,anomaly,compareErrors,observedLevel} from '../web/operations/risk.mjs';

const at=Date.parse('2026-12-05T08:00:00Z');
const model={active:true,device_id:'sensor-a',intercept:0,coef_soil:0,coef_rain:.02,coef_tilt:1,coef_vibration:0};
const thresholds={tilt_warning_deg:3,tilt_high_deg:5};
const reading={id:1,device_id:'sensor-a',created_at:new Date(at).toISOString(),soil_pct:35,rain_pct:60,tilt_deg:3,
  vib_last_60s:5,sensor_status:'OK',risk_level:'WARNING'};

test('what-if models each historical frame independently and caps rain plate units',()=>{
  const earlier={...reading,id:2,created_at:new Date(at-1000).toISOString(),tilt_deg:1};
  const forecasts=project([reading,earlier],model,thresholds,75);
  assert.deepEqual(forecasts.map(p=>p.predicted),[5,3]);
  assert.deepEqual(forecasts.map(p=>p.level),['HIGH_RISK','WARNING']);
  assert.equal(forecasts[0].rain,100);
  assert.equal(forecasts[0].due,at+600000);
  assert.equal(reading.rain_pct,60);
});
test('missing, faulty, other-device, inactive and non-finite model inputs are excluded',()=>{
  const invalid=[{...reading,rain_pct:null},{...reading,sensor_status:'FAULT'},{...reading,device_id:'sensor-b'}];
  assert.deepEqual(project(invalid,model,thresholds),[]);
  assert.deepEqual(project([reading],{...model,active:false},thresholds),[]);
  assert.deepEqual(project([reading],{...model,coef_rain:null},thresholds),[]);
  assert.equal(project([reading],model,null)[0].level,'UNKNOWN');
  assert.equal(observedLevel({...reading,sensor_status:'FAULT'}),'UNKNOWN');
});
test('uses server observation timestamps for live freshness',()=>{
  assert.equal(freshnessOf(reading,at+45000),true);
  assert.equal(freshnessOf(reading,at+45001),false);
  assert.equal(freshnessOf(reading,at-6000),false);
  const buffered={...reading,created_at:new Date(at+120000).toISOString(),sampled_at:reading.created_at};
  assert.equal(freshnessOf(buffered,at+120000),false);
  assert.equal(project([buffered],model,thresholds)[0].time,at);
});
test('validates only paired actuals and handles zero variation',()=>{
  const pair={actual_tilt_deg:3,predicted_tilt_deg:4,no_change_baseline_deg:5};
  assert.deepEqual(compareErrors([pair,{...pair,actual_tilt_deg:null}]),{count:1,mae:1,rmse:1,baseline:2,r2:null});
  assert.equal(compareErrors([]),null);
});
test('flags a vibration spike using prior valid observations',()=>{
  const prior=Array.from({length:12},(_,i)=>({...reading,vib_last_60s:i%3+4}));
  assert.ok(anomaly([{...reading,vib_last_60s:30},...prior]).score>3.5);
  assert.equal(anomaly([reading,...prior.map(r=>({...r,vib_last_60s:5}))]).score,null);
});
