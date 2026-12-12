const note=text=>document.getElementById('status').textContent=text;
const demURL='https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png';
const query=new URLSearchParams(location.search),lat=Number(query.get('lat')),lng=Number(query.get('lng'));
const fix=query.has('lat')&&query.has('lng')&&Number.isFinite(lat)&&Number.isFinite(lng)&&Math.abs(lat)<85&&Math.abs(lng)<=180;
const SITE=window.SmartSlopeRunout?.SITE;
const start=fix?[lng,lat]:SITE?[SITE.lon,SITE.lat]:[100.270,5.424];
const map=new maplibregl.Map({container:'map',center:start,zoom:14,pitch:56,bearing:30,style:{version:8,sources:{
 osm:{type:'raster',tiles:['https://tile.openstreetmap.org/{z}/{x}/{y}.png'],tileSize:256,attribution:'© OpenStreetMap contributors'},
 elevation:{type:'raster-dem',tiles:[demURL],tileSize:256,encoding:'terrarium',maxzoom:15,attribution:'Elevation · AWS Terrain Tiles'}
},layers:[{id:'base',source:'osm',type:'raster'}],terrain:{source:'elevation',exaggeration:1}}});
map.addControl(new maplibregl.NavigationControl());
if(fix)new maplibregl.Marker().setLngLat(start).setPopup(new maplibregl.Popup().setText('Reported station GPS')).addTo(map);
map.on('error',()=>note('Map source unavailable. Check network and tile access.'));
map.once('load',()=>note(fix?'Reported station GPS · terrain heights from DEM':SITE?`Station: ${SITE.name} – ${SITE.area} (surveyed site profile${SITE.approx?', coordinates approximate':''}). Press "Runout fan & impact".`:'Example site · drag the map to choose a starting point.'));
if(!fix&&SITE)new maplibregl.Marker({color:'#7c3aed'}).setLngLat([SITE.lon,SITE.lat]).setPopup(new maplibregl.Popup().setText(`SmartSlope station · ${SITE.name}`)).addTo(map);
// Runout fan: travel-angle model from the fixed station (no GPS sensor needed) – illustrative impact zone.
fanBtn.onclick=()=>{
 if(!window.SmartSlopeRunout){note('runout.js missing');return;}
 const c=fix?{lat,lon:lng}:{lat:SITE.lat,lon:SITE.lon};
 const r=SmartSlopeRunout.runout({saturation:Math.min(1,Math.max(0,+fanSat.value/100)),fos:+fanFos.value,site:c});
 const ring=r.polygon.map(([a,b])=>[b,a]);
 show('runoutFan',{type:'FeatureCollection',features:[{type:'Feature',properties:{},geometry:{type:'Polygon',coordinates:[ring]}}]},{type:'fill',paint:{'fill-color':r.blocksRoad?'#dc2626':'#f59e0b','fill-opacity':.42}});
 show('runoutEdge',{type:'FeatureCollection',features:[{type:'Feature',properties:{},geometry:{type:'LineString',coordinates:ring}}]},{type:'line',paint:{'line-color':'#7f1d1d','line-width':2,'line-dasharray':[2,1]}});
 map.flyTo({center:[c.lon,c.lat],zoom:17,pitch:55});
 note(`Runout ≈ ${r.length.toFixed(0)} m (travel angle ${r.alpha.toFixed(0)}°, width ${r.width.toFixed(0)} m, downhill bearing ${r.site.downhillAzimuth}°). At risk: ${r.assets.map(a=>a.en).join(' · ')}.`+(r.blocksRoad?' Road blocked – send traffic on an alternative route and keep the runout zone clear.':'')+' Teaching model – set the real bearing, height and road offset in runout.js.');
};
document.getElementById('offlineDem').onclick=async()=>{
 const r=await fetch('dem/source.json');const d=await r.json();
 const style={version:8,sources:{relief:{type:'raster',tiles:[new URL('dem/relief.png?z={z}&x={x}&y={y}',location.href).href.replaceAll('%7B','{').replaceAll('%7D','}')],tileSize:256,minzoom:13,maxzoom:13,bounds:d.bounds,attribution:'AWS Terrain Tiles · offline Penang extract'},
 elevation:{type:'raster-dem',tiles:[new URL('dem/penang.png',location.href).href+'?z={z}&x={x}&y={y}'],tileSize:256,encoding:'terrarium',minzoom:13,maxzoom:13,bounds:d.bounds}},layers:[{id:'base',type:'raster',source:'relief'}],terrain:{source:'elevation',exaggeration:1}};
 map.setStyle(style);map.jumpTo({center:d.center,zoom:15,pitch:58});note('Bundled Bukit Bendera DEM · acquisition date unknown · 3D relief, no live radar.');
};
const onlineStyle=map.getStyle();site.onchange=()=>{map.setStyle(onlineStyle);map.flyTo({center:site.value.split(',').map(Number),zoom:14});};
function show(id,collection,style){
 if(map.getSource(id))map.getSource(id).setData(collection);
 else{map.addSource(id,{type:'geojson',data:collection});map.addLayer({id,source:id,...style});}
}
trace.onclick=()=>{
 let p=map.getCenter().toArray(),line=[p];const step=30;
 for(let i=0;i<32;i++){
   const h=map.queryTerrainElevation(p);if(!Number.isFinite(h))break;
   let next=null,best=0;
   for(let j=0;j<8;j++){const a=j*Math.PI/4;
     const q=[p[0]+step*Math.cos(a)/(111320*Math.cos(p[1]*Math.PI/180)),p[1]+step*Math.sin(a)/111320];
     const z=map.queryTerrainElevation(q);if(Number.isFinite(z)&&h-z>best+.01){best=h-z;next=q;}}
   if(!next)break;p=next;line.push(p);
 }
 const features=line.length>=2?[{type:'Feature',properties:{},geometry:{type:'LineString',coordinates:line}}]:[];
 if(!map.isStyleLoaded()){note('Wait for terrain tiles.');return;}
 show('path',{type:'FeatureCollection',features},{type:'line',paint:{'line-color':'#bb3049','line-width':5}});
 note(features.length?'Terrain descent illustration · '+((line.length-1)*step)+' m traced · no material runout calibration':'No downhill path resolved at this zoom. Wait for tiles or choose a hillside.');
};
layer.onchange=async()=>{
 try{const d=JSON.parse(await layer.files[0].text());if(d.type!=='FeatureCollection'||!d.features.length||
  !d.features.every(f=>f.geometry?.type==='Point'&&Number.isFinite(f.properties?.velocity_mm_yr)&&Array.isArray(f.geometry.coordinates)))throw Error();
 show('insar',d,{type:'circle',paint:{'circle-radius':5,'circle-color':['interpolate',['linear'],['get','velocity_mm_yr'],-10,'#9b234c',0,'#e8e3c8',10,'#286894']}});
 note('Imported line-of-sight velocity (mm/year). Interpret using the supplier’s reference and sign convention.');
 }catch{note('Supply a point FeatureCollection with numeric velocity_mm_yr and valid geographic coordinates.');}
};
warnings.onclick=async()=>{note('Checking METMalaysia warnings…');try{
 const r=await fetch('https://api.data.gov.my/weather/warning?limit=100',{signal:AbortSignal.timeout(10000)});if(!r.ok)throw Error();
 const rows=await r.json(), today=new Date().toISOString().slice(0,10);
 const records=rows.filter(r=>/penang|pulau pinang/i.test(JSON.stringify(r))&&String(r.valid_to||'').slice(0,10)>=today);
 note(records.length?records.slice(0,3).map(r=>(r.warning_heading_en||r.heading_en||'Regional warning')+' · '+(r.warning_text_en||r.text_en||r.valid_to)).join(' / '):'No matching current Penang warning in returned records.');}catch{note('Regional warning feed unavailable.');}};
const anchor=document.getElementById('anchor'),radar=document.getElementById('radar');
anchor.onclick=()=>{
 if(!map.isStyleLoaded()){note('Wait for map style.');return;}
 const p=map.getCenter().toArray();if(map.getLayer('station-study'))map.removeLayer('station-study');
 map.addLayer(terrainModel(map,p));note('Study model placed at map centre · illustrative scale and orientation.');
};
document.getElementById('v2x').onclick=()=>{
 const bearing=document.getElementById('bearing').valueAsNumber;
 if(!Number.isFinite(bearing)||!map.isStyleLoaded())return;
 const p=map.getCenter(),line=advisoryRoute(p.lat,p.lng,bearing);
 show('advisory',{type:'FeatureCollection',features:[{type:'Feature',properties:{},geometry:{type:'LineString',coordinates:line}}]},
 {type:'line',paint:{'line-color':'#f8a52f','line-width':6,'line-dasharray':[2,2]}});
 note('Simulated V2X advisory · 500 m along the selected upstream bearing. Road alignment requires site calibration.');
};
radar.onclick=()=>{
 try{const tpl=document.getElementById('radarURL').value.trim();
 if(!tpl.startsWith('https://')||!['{x}','{y}','{z}'].every(v=>tpl.includes(v)))throw Error();
 if(map.getLayer('radar-layer'))map.removeLayer('radar-layer');if(map.getSource('radar'))map.removeSource('radar');
 map.addSource('radar',{type:'raster',tiles:[tpl],tileSize:256,attribution:'Configured regional radar provider'});
 map.addLayer({id:'radar-layer',type:'raster',source:'radar',paint:{'raster-opacity':.5}});
 note('Configured radar overlay · consult provider for time, units and coverage.');
 }catch{note('Enter an authorized HTTPS raster tile URL with {z}, {x} and {y}.');}
};
