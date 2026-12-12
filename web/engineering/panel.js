function mountEngineering(api){
  const $=id=>document.getElementById(id),card=$('engPanel'),info=$('engInfo');
  let xr;
  if(window.BroadcastChannel && crypto.randomUUID){const id=crypto.randomUUID();xr=new BroadcastChannel('ss-xr-'+id);
    $('openAR').href='engineering/ar.html?channel='+id;window.addEventListener('pagehide',()=>xr.close(),{once:true});}
  let approach=650, advisory=false,lastZone='';
  const choices={
    dry:{soil:22,rain:0,tilt:.8,vib:1}, rain:{soil:64,rain:95,tilt:1.8,vib:7},
    creep:{soil:77,rain:55,tilt:3.7,vib:26}, collapse:{soil:93,rain:91,tilt:6.5,vib:85}
  };
  $('engPreset').onchange=e=>{const k=e.target.value;if(k==='live')api.live();else api.preset(choices[k],k==='collapse');};
  $('engView').onchange=e=>api.view(e.target.value);
  $('engXray').onclick=api.section;
  let captured=null,previous='',elapsed=0,physics={physics:'Loading GLB',volume:0};
  let renderDetail;
  attachEngineering(api).then(fn=>renderDetail=fn).catch(e=>{physics.physics='Detail asset unavailable';console.warn(e);});
  let pinn=null;
  $('engPinn').onchange=async()=>{pinn=null;try{const file=$('engPinn').files[0];if(file.size>100000)throw Error();
    const m=JSON.parse(await file.text());if(m.kind!=='pressure_diffusion'||m.layers?.length!==3)throw Error();
    const dims=[[2,12],[12,12],[12,1]];
    for(const [i,l] of m.layers.entries()){const [inputs,outputs]=dims[i];if(l.w.length!==outputs||l.b.length!==outputs||!l.b.every(Number.isFinite)||!l.w.every(r=>r.length===inputs&&r.every(Number.isFinite)))throw Error();}
    if(![m.mean,m.scale,...m.lo,...m.span].every(Number.isFinite)||m.span.length!==2||m.lo.length!==2||m.span.some(v=>v<=0))throw Error();
    pinn=m;$('engPinn').setCustomValidity('');}catch{$('engPinn').setCustomValidity('Invalid trained pressure JSON');$('engPinn').reportValidity();}};
  function sectionProfile(){
    const config=['cohesion','friction','unitWeight','depth','angle','pressure'];
    const values=Object.fromEntries(config.map(k=>[k,$('eng_'+k).valueAsNumber]));
    return values;
  }
  $('engReport').onclick=()=>{
    if(!captured)return;
    const w=window.open('','_blank');if(!w)return;
    const d=w.document,add=(tag,text)=>{const n=d.createElement(tag);n.textContent=text;d.body.append(n);return n;};
    d.title='SmartSlope incident evidence';d.body.style='font:15px system-ui;max-width:800px;margin:30px auto;color:#152738';
    add('h1','SmartSlope incident evidence');add('p',captured.title);add('p',captured.fields);
    for(const [label,src] of [['3D twin at trigger',captured.canvas],['Camera evidence',captured.image]]){
      add('h3',label);if(!src){add('p','No matching camera frame');continue;}
      const im=d.createElement('img');im.src=src;im.style='width:100%;max-height:310px;object-fit:contain';d.body.append(im);
    }
    add('h3','Recorded soil moisture (%)');if(captured.series.length){const c=d.createElement('canvas');c.width=700;c.height=100;d.body.append(c);
      const ctx=c.getContext('2d');ctx.strokeStyle='#704e9e';ctx.beginPath();let gap=true;
      for(const [i,v] of captured.series.entries()){if(!Number.isFinite(v)){gap=true;continue;}
        const x=i*695/Math.max(1,captured.series.length-1),y=98-v*.95;if(gap)ctx.moveTo(x,y);else ctx.lineTo(x,y);gap=false;}ctx.stroke();}
    else add('p','No preceding history for this scenario');
    const print=add('button','Print or save PDF');print.onclick=()=>w.print();
  };
  return function update(dt,s){
    if(renderDetail)physics=renderDetail(dt,s);
    const key=s.stop?s.mode+'|'+s.device:'';
    if(key && key!==previous){
      api.renderer.render(api.scene,api.camera);
      captured={canvas:api.renderer.domElement.toDataURL('image/jpeg',.8),
        image:s.evidenceImage??null,title:s.mode+' · '+s.device+' · '+(s.row.created_at??'unknown time'),
        fields:'Virtual road closure · Soil '+(s.row.soil??'—')+'% · Tilt '+(s.row.tilt??'—')+'° · 10-min forecast '+(s.fc.value??'—')+'° ('+s.fc.source+')',
        series:s.mode==='sim'?[]:s.history.filter(r=>Date.parse(r.created_at)<=Date.parse(s.row.created_at)).slice(0,90).reverse().map(r=>r.soil)};
      if(s.mode==='live' && parent!==window)parent.postMessage(JSON.stringify({type:'smartslope-closure',tw:new URLSearchParams(location.search).get('tw')||'',mode:s.mode,
        captureTime:new Date().toISOString(),...captured}),location.origin);
      $('engReport').disabled=false;
    }
    if(key!==lastZone){advisory=false;approach=650;lastZone=key;}
    if(key){approach=Math.max(0,approach-dt*35);
      if(approach<=500&&!advisory){advisory=true;document.dispatchEvent(new CustomEvent('smartslope-v2x-demo',
        {detail:{type:'virtual-road-closure',radius_m:500,distance_m:approach,mode:s.mode}}));}}
    previous=key;elapsed+=dt;if(elapsed<.6)return;elapsed=0;
    if(s.mode!=='sim')$('engPreset').value='live';
    xr?.postMessage({wet:s.wet,slide:s.slide,mode:s.mode});
    if(!card.open)return;
    const end=Date.parse(s.row.created_at), memories=[5,15].map(n=>plateMemory(s.history,end,n));
    const parameters=sectionProfile(),fos=slopeSafety(parameters),format=n=>Number.isFinite(n)?n.toFixed(2):'—';
    const age=(t)=>{const a=(Date.now()-Date.parse(t))/1000;if(!(Number.isFinite(a)&&a>=0))return 'unavailable';return a<90?Math.round(a)+' s ago':a<5400?Math.round(a/60)+' min ago':a<172800?(a/3600).toFixed(1)+' h ago':Math.round(a/86400)+' days ago';};
    const v=s.frame?.vision,occupancy=v?.road_occupancy;
    const ratio=$('engRatio').valueAsNumber, t0=$('engTime').valueAsNumber;
    const futureP=pressureAt(pinn,t0+600,parameters.depth);
    const futureFoS=futureP!==null && s.fc.source!=='starter' && Number.isFinite(s.fc.value) && Number.isFinite(s.row.tilt) && Number.isFinite(ratio)?
      slopeSafety({...parameters,angle:parameters.angle+ratio*(s.fc.value-s.row.tilt),pressure:futureP}):null;
    info.textContent=[
      physics.physics+' · '+s.mode,
      'Sensor sample '+age(s.row.created_at)+(Number.isFinite(s.row.uploadDelay)?' · sample to ingest '+s.row.uploadDelay+' ms':'')+' · camera '+age(s.frame?.captured),
      'Vision '+(v?.error||v?.situation||'unavailable')+' · road occupancy '+(occupancy||'unknown')+(v?.people_count>=0?' · '+v.people_count+' people':'')+(v?.vehicle_count>=0?' · '+v.vehicle_count+' vehicles':''),
      s.stop?(advisory?'V2X demo · approaching vehicle received STOP inside 500 m':'V2X demo · vehicle approaching the 500 m zone')+(['people','vehicles','both'].includes(occupancy)?' · priority road occupancy review':''):'V2X demo · idle',
      '5 / 15 min plate exposure '+(s.mode==='sim'?'unavailable in preset':memories.map(m=>format(m.minutes)+' wet-min ('+Math.round(m.coverage*100)+'% covered)').join(' / ')),
      'Scenario FoS '+format(fos)+(fos==null?' · enter all six inputs':fos<1?' · below equilibrium':fos<1.5?' · 1.0–1.5 band':' · ≥1.5 band'),
      'Coupled FoS t+10 '+format(futureFoS)+' · experimental',
      'MLR / tilt forecast '+format(s.fc.value)+'° · '+s.fc.source,
      s.slide?(physics.scanned?'Drone grid complete':'Drone survey simulation')+' · deposited mesh volume '+format(physics.volume)+' scene units³':'Drone on standby'
    ].join('\n');
  };
}
