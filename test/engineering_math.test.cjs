const test=require('node:test'),assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm');
const context={};vm.createContext(context);
for(const path of ['web/engineering/stability.js','web/live_camera.js','web/engineering/map-extras.js'])vm.runInContext(fs.readFileSync(path,'utf8'),context);
test('effective-stress calculation and missing inputs',()=>{
 const p={cohesion:0,friction:30,unitWeight:18,depth:2,angle:30,pressure:0};
 assert.ok(Math.abs(context.slopeSafety(p)-1)<1e-8);assert.ok(context.slopeSafety({...p,pressure:3})<1);
 assert.equal(context.slopeSafety({...p,pressure:null}),null);assert.equal(context.slopeSafety({...p,pressure:40}),null);
});
test('time-weighted plate exposure has limited coverage after a gap',()=>{
 const at=Date.parse('2026-01-01T11:59:00Z');
 const m=context.plateMemory([{rain:100,created_at:new Date(at).toISOString()},{rain:null,created_at:new Date(at+50000).toISOString()}],at+60000,5);
 assert.equal(m.minutes,.75);assert.equal(m.coverage,.15);
});
test('hazard vision rejects irrelevant evidence and old corroboration',()=>{
 const v={relevant:true,situation:'flood'};assert.equal(context.cameraDecision(v,{},100,100),'flood');
 assert.equal(context.cameraDecision({...v,relevant:false},{},100,100),'');
 assert.equal(context.cameraDecision({relevant:true,surface_crack_or_shift:true},{tilt:5},50000,100),'');
 assert.equal(context.cameraFresh(0,46000),false);
});
test('500 m virtual advisory projected north from the road',()=>{
 const route=context.advisoryRoute(5.4,100.2,0);assert.equal(route.length,11);assert.ok(Math.abs((route[10][1]-5.4)*111320-500)<.001);
});
