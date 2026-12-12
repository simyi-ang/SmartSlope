// Three.js scenario geometry and the source photograph share the viewer's world coordinates.
function createPhotoScene({THREE, CSS2DObject, scene, surfaceY, camera, controls, traffic, showMarker=true,refocus=true}) {
  const originalTraffic = traffic.visible;
  const group = new THREE.Group();
  scene.add(group);
  const caption = document.createElement('figure');
  caption.style.cssText='margin:0;padding:4px;background:#fff;color:#242238;border-radius:7px;box-shadow:0 1px 7px #0006;text-align:center;font:11px system-ui;pointer-events:none';
  const photo = document.createElement('img');
  photo.alt='Source photo at illustrative model location';
  photo.style.cssText='display:block;width:clamp(68px,9vw,118px);height:80px;object-fit:contain;background:#f4f2f6';
  const label=document.createElement('figcaption');label.textContent='Source photo';
  caption.append(photo,label);
  const marker=new CSS2DObject(caption);
  marker.position.set(-9,surfaceY(-9,-10)+4,-10);
  group.add(marker);
  group.visible=false;

  // Contour-following ribbons use the engineering twin's local terrain coordinates.
  function ribbon(start,end,width,center,shade,offset) {
    const points=[],indices=[];
    for(let i=0;i<=80;i++){
      const f=i/80,x=start+(end-start)*f,z=center(f);
      for(let j=0;j<=8;j++){
        const zz=z+width(f)*(j/4-1);
        points.push(x,Math.max(x > 10.75 && x < 18.5 ? .87 : -Infinity,surfaceY(x,zz))+offset,zz);
        if(i&&j){const a=i*9+j;indices.push(a-10,a-1,a,a-10,a,a-9);}
      }
    }
    const geo=new THREE.BufferGeometry();
    geo.setAttribute('position',new THREE.Float32BufferAttribute(points,3));
    geo.setIndex(indices);geo.computeVertexNormals();
    const mesh=new THREE.Mesh(geo,new THREE.MeshStandardMaterial({color:shade,side:THREE.DoubleSide,roughness:.78}));
    group.add(mesh);return mesh;
  }
  const scar=ribbon(-10,10,f=>.4+3.6*Math.sin(Math.PI*f)+f,f=>1.4*Math.sin(f*4),0x98623e,.25);
  const water=ribbon(-1,29,f=>.55+4.5*f,f=>-2+2.5*Math.sin(f*5),0x936b43,.38);
  const stones=new THREE.InstancedMesh(new THREE.DodecahedronGeometry(1,0),
    new THREE.MeshStandardMaterial({color:0x805b43,flatShading:true}),90);
  const foam=new THREE.InstancedMesh(new THREE.SphereGeometry(1,7,4),
    new THREE.MeshBasicMaterial({color:0xe1c49c}),70);
  stones.frustumCulled=foam.frustumCulled=false;
  group.add(stones,foam);
  const obj=new THREE.Object3D();
  let kind='',elapsed=0;
  function hash(i){const x=Math.sin(i*78.23+12.53)*43251.1;return x-Math.floor(x);}
  function tick(dt){
    if(!group.visible||!kind)return;
    elapsed+=dt;
    const flooding=kind==='flood',mesh=flooding?foam:stones;
    const progress=Math.min(1,elapsed/4.5);
    const ribbonMesh=flooding?water:scar;
    ribbonMesh.geometry.setDrawRange(0,Math.floor(progress*80)*48);
    for(let i=0;i<mesh.count;i++){
      const r=hash(i+1),s=hash(i+501),q=hash(i+201);
      const f=flooding?((elapsed*.19+q)%1)*progress:Math.min(1,Math.max(0,elapsed*.3-q*.55))*(.6+.4*r);
      const x=flooding?-1+30*f:-10+23*f;
      const z=flooding?-2+2.5*Math.sin(f*5)+(s*2-1)*(.55+4.5*f):1.4*Math.sin(f*4)+(s*2-1)*(.4+3*f);
      obj.position.set(x,Math.max(surfaceY(x,z),x > 10.75 && x < 18.5 ? .87 : -Infinity)+(flooding ? .44 : .34),z);
      obj.rotation.set(flooding?0:f*8,r*2,flooding?0:f*5);
      if(flooding)obj.scale.set(.15+.36*r,.035,.055+.06*s);
      else obj.scale.setScalar(.13+.47*s);
      obj.updateMatrix();mesh.setMatrixAt(i,obj.matrix);
    }
    mesh.instanceMatrix.needsUpdate=true;
  }
  return {tick,show(url,scenario){
    group.visible=!!url;marker.visible=!!url && showMarker;
    if(url&&photo.getAttribute('src')!==url)photo.src=url;
    kind=scenario;elapsed=0;
    scar.visible=stones.visible=kind==='slide';
    water.visible=foam.visible=kind==='flood';
    if(scenario)traffic.visible=originalTraffic && kind!=='flood';
    if(group.visible&&scenario&&refocus){
      camera.position.set(36,24,33);controls.target.set(3,5,0);controls.update();tick(0);
    }
  }};
}
