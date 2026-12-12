const channelName=new URLSearchParams(location.search).get('channel');
let state=null,received=0;
if(channelName && /^[a-f0-9-]{36}$/.test(channelName)){
 const ch=new BroadcastChannel('ss-xr-'+channelName);
 ch.onmessage=e=>{state=e.data;received=Date.now();};
}
const go=document.querySelector('#liveAR'),statusLine=document.querySelector('#xrStatus'),hud=document.querySelector('#arHud');
// Phone on another device: read the live public status from Supabase (anon, read-only) every 5 s.
const SNAP='https://fvtlwwowqkgwfyohaolz.supabase.co/rest/v1/rpc/smartslope_public_snapshot',SNAP_KEY='sb_publishable_3j47NwiZDG1JVzr7wqSEDA_tLKk3fDH';
const LABEL={HIGH_RISK:'HIGH RISK – road closed',WARNING:'WARNING',NORMAL:'NORMAL',OFFLINE:'OFFLINE',FAULT:'SENSOR FAULT',UNKNOWN:'UNKNOWN'};
function showHud(cond,when){if(!hud)return;hud.dataset.c=cond;hud.textContent=`SmartSlope · ${LABEL[cond]||cond}${when?' · '+when:''}`;}
async function poll(){
 if(state&&state.src!=='public'&&Date.now()-received<5000){showHud(state.slide?'HIGH_RISK':'NORMAL','twin');return;}
 try{const r=await fetch(SNAP,{method:'POST',headers:{apikey:SNAP_KEY,'Content-Type':'application/json'},body:'{}',cache:'no-store'});const d=await r.json();
  if(!d.published){statusLine.textContent='Live status is not published – enable it in smartslope_public_settings (SQL 10).';return;}
  const c=d.condition;state={src:'public',slide:c==='HIGH_RISK',wet:c==='HIGH_RISK'?1:c==='WARNING'?.6:.2};received=Date.now();
  const when=d.last_update?new Date(d.last_update).toLocaleTimeString():'';showHud(c,when);statusLine.textContent=`Live status: ${LABEL[c]||c}${when?' · last reading '+when:''}`;
 }catch(_){statusLine.textContent='Live status unavailable (offline?). The model still works.';}
}
setInterval(poll,5000);poll();
(async()=>{
 if(!navigator.xr||!await navigator.xr.isSessionSupported('immersive-ar')){statusLine.textContent='Immersive AR unavailable in this browser. The interactive model is below.';return;}
 go.hidden=false;
 go.onclick=async()=>{
   let session,renderer,hit;
   try{
     session=await navigator.xr.requestSession('immersive-ar',{requiredFeatures:['hit-test'],optionalFeatures:['dom-overlay'],domOverlay:hud?{root:hud.parentElement}:undefined});
     const T=twinRuntime.THREE,scene=new T.Scene(),camera=new T.PerspectiveCamera(),root=new T.Group();
     renderer=new T.WebGLRenderer({alpha:true,antialias:true});renderer.xr.enabled=true;
     renderer.xr.setReferenceSpaceType('local');document.body.append(renderer.domElement);await renderer.xr.setSession(session);
     session.addEventListener('end',()=>{hit?.cancel();renderer.setAnimationLoop(null);renderer.dispose();renderer.domElement.remove();go.disabled=false;});
     go.disabled=true;
     const {GLTFLoader}=await import('./three/loaders/GLTFLoader.js');
     const glb=await new GLTFLoader().loadAsync('hillside.glb');
     scene.add(new T.HemisphereLight(0xffffff,0x778778,2.8),root);root.scale.setScalar(.025);root.add(glb.scene);root.visible=false;
     const chunks=[];root.traverse(o=>{if(o.isMesh&&o.name.startsWith('Sliding_Chunk')){o.material=o.material.clone();chunks.push([o,o.position.clone()]);}});
     const reticle=new T.Mesh(new T.RingGeometry(.05,.065,30).rotateX(-Math.PI/2),new T.MeshBasicMaterial({color:0x46ddab}));scene.add(reticle);reticle.visible=false;
     hit=await session.requestHitTestSource({space:await session.requestReferenceSpace('viewer')});
     session.addEventListener('select',()=>{if(reticle.visible){root.position.copy(reticle.position);root.visible=true;}});
     let slide=0,last=null;
     renderer.setAnimationLoop((t,frame)=>{
       const r=frame?.getHitTestResults(hit)[0],pose=r?.getPose(renderer.xr.getReferenceSpace());
       reticle.visible=!!pose;if(pose)reticle.position.copy(pose.transform.position);
       if(state&&Date.now()-received<5000){
         const dt=last===null?0:Math.min(.1,(t-last)/1000);slide=T.MathUtils.damp(slide,state.slide?1:0,1.7,dt);
         for(const [o,p] of chunks){o.position.x=p.x+(7-p.x)*slide;o.position.y=p.y+(.6-p.y)*slide;
           o.rotation.z=slide*2.6;o.material.roughness=.92-.7*state.wet;}
       }
       last=t;renderer.render(scene,camera);
     });
   }catch(e){statusLine.textContent='Could not start AR: '+e.message;if(session)await session.end().catch(()=>{});go.disabled=false;}
 };
})().catch(()=>{statusLine.textContent='AR capability check unavailable.';});
