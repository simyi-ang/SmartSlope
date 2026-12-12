async function loadFragments(T) {
  const {GLTFLoader}=await import('./three/loaders/GLTFLoader.js');
  const asset=await new GLTFLoader().loadAsync('engineering/hillside.glb');
  const chunks=[];
  asset.scene.traverse(o=>{if(o.isMesh && o.name.startsWith('Sliding_Chunk')){
    const g=o.geometry.clone();g.scale(o.scale.x,o.scale.y,o.scale.z);chunks.push(g);
  }});
  if(!chunks.length)throw Error('Missing sliding chunks');
  return chunks;
}
async function attachEngineering(opt){
  const {T,scene,surfaceY,renderer,road,pmrem}=opt;
  const group=new T.Group();group.visible=false;scene.add(group);   // debris fragments appear only once a slide starts
  const loader=new T.TextureLoader(), color=loader.load('engineering/laterite.jpg');
  color.colorSpace=T.SRGBColorSpace;
  const dirt=new T.MeshPhysicalMaterial({map:color,normalMap:loader.load('engineering/normal.jpg'),roughness:.92});
  const chunks=(await loadFragments(T)).map((g,i)=>{
    const o=new T.Mesh(g,dirt),x=1+(i%4)*1.7,z=-4+Math.floor(i/4)*1.7;
    o.position.set(x,surfaceY(x,z)+.35,z);o.userData.home=o.position.clone();
    const pos=g.attributes.position,idx=g.index.array,a=new T.Vector3(),b=new T.Vector3(),c=new T.Vector3();
    let volume=0;for(let j=0;j<idx.length;j+=3){a.fromBufferAttribute(pos,idx[j]);b.fromBufferAttribute(pos,idx[j+1]);c.fromBufferAttribute(pos,idx[j+2]);volume+=a.dot(b.cross(c))/6;}
    o.userData.volume=Math.abs(volume);o.castShadow=o.receiveShadow=true;group.add(o);return o;
  });
  const C=await Promise.race([import('./vendor/cannon-es.js').catch(()=>null),new Promise(r=>setTimeout(()=>r(null),2000))]);
  let world,bodies=[],started=false,elapsed=0;
  const roadMat=new T.MeshPhysicalMaterial();roadMat.map=road.material.map;roadMat.normalMap=road.material.normalMap;if(road.material.normalScale)roadMat.normalScale.copy(road.material.normalScale);roadMat.roughness=.9;road.material=roadMat;
  const wetUniform={value:0},wind=addFerns(T,scene,surfaceY);
  applySurfaceDetail(T,roadMat,wetUniform);
  for(const [i,o] of chunks.entries())if(i%5===0){
    const stem=new T.Mesh(new T.CylinderGeometry(.06,.1,.9,6),stainWood());
    stem.position.y=.65;o.add(stem);
    const leaf=new T.Mesh(new T.IcosahedronGeometry(.6,1),new T.MeshStandardMaterial({color:0x547d3a}));
    leaf.scale.set(1.2,.7,.8);leaf.position.y=1.23;o.add(leaf);
  }
  function stainWood(){return new T.MeshStandardMaterial({color:0x584436});}
  const beacon=new T.PointLight(0xff2c1a,0,16);beacon.position.set(13,2.2,-19);scene.add(beacon);
  const stains=new T.Group();scene.add(stains);
  const stainMat=new T.MeshStandardMaterial({color:0x543522,roughness:.45});
  const splashes=[];
  function impact(o){
    if(o.userData.hit || o.position.x<11.4 || o.position.x>17.1 || o.position.y>2.3)return;
    o.userData.hit=true;
    const stain=new T.Mesh(new T.CircleGeometry(.9,15),stainMat);stain.rotation.x=-Math.PI/2;
    stain.position.set(o.position.x,.885,o.position.z);stain.scale.x=1.4;stains.add(stain);
    for(let j=0;j<5;j++){
      const p=new T.Mesh(new T.IcosahedronGeometry(.08,0),stainMat);p.position.copy(o.position);
      splashes.push({mesh:p,v:new T.Vector3(Math.cos(j)*2,1+j*.6,Math.sin(j)*2)});stains.add(p);
    }
  }
  function reset(){
    world=null;bodies=[];elapsed=0;
    for(const o of chunks){o.position.copy(o.userData.home);o.rotation.set(0,0,0);o.userData.hit=false;}
    for(const m of stains.children)m.geometry.dispose();stains.clear();splashes.length=0;
  }
  function launch(wet){
    reset();
    if(!C)return;
    world=new C.World({gravity:new C.Vec3(0,-9.81,0),allowSleep:true});
    world.defaultContactMaterial.friction=.85-.73*wet;world.defaultContactMaterial.restitution=.08;
    const size=1, grid=[];
    for(let x=-12;x<=25;x++){const row=[];for(let z=16;z>=-16;z--)row.push(surfaceY(x,z));grid.push(row);}
    const bed=new C.Body({mass:0,shape:new C.Heightfield(grid,{elementSize:size})});bed.position.set(-12,0,16);
    bed.quaternion.setFromEuler(-Math.PI/2,0,0);world.addBody(bed);
    const rail=new C.Body({mass:0,shape:new C.Box(new C.Vec3(.15,.38,16))});
    rail.position.set(17.25,1.45,0);world.addBody(rail);
    for(const o of chunks){
      const b=new C.Body({mass:2,shape:new C.Box(new C.Vec3(.65,.35,.58))});
      b.position.copy(o.position);bodies.push(b);
    }
  }
  const drone=new T.Group(), fuselage=new T.Mesh(new T.SphereGeometry(.45,10,6),new T.MeshStandardMaterial({color:0x253138}));drone.add(fuselage);
  for(const x of [-.65,.65])for(const z of [-.65,.65]){
    const rotor=new T.Mesh(new T.CylinderGeometry(.47,.47,.035,12),stainMat);rotor.position.set(x,.12,z);drone.add(rotor);
  }
  scene.add(drone);drone.visible=false;
  const env=await fetch('engineering/forest.rgba16f').then(r=>r.arrayBuffer());
  const tex=new T.DataTexture(new Uint16Array(env),256,128,T.RGBAFormat,T.HalfFloatType);
  tex.mapping=T.EquirectangularReflectionMapping;tex.needsUpdate=true;const target=pmrem.fromEquirectangular(tex);tex.dispose();
  return function tick(dt,s){
    scene.environment=target.texture;
    const wet=Math.min(1,Math.max(0,s.wet)),blend=1-Math.exp(-4*dt);
    wetUniform.value=wet;wind.value+=dt;
    dirt.roughness+=(.92-.74*wet-dirt.roughness)*blend;dirt.clearcoat+= (.85*wet-dirt.clearcoat)*blend;
    roadMat.roughness=.87-.65*wet;roadMat.clearcoat=.82*wet;beacon.intensity=s.stop?9*wet:0;
    if(s.slide&&!started)launch(wet);if(!s.slide&&started)reset();started=s.slide;group.visible=started;
    if(started){
      const prev=elapsed;elapsed+=dt;
      if(world){
        for(let i=0;i<bodies.length;i++){const b=bodies[i];if(!b.world && elapsed>=i*.085){world.addBody(b);b.velocity.set(4+wet*2,0,Math.sin(i)*.4);b.angularVelocity.set(0,1,-1);}}
        world.step(1/60,Math.min(dt,.1),6);
      }
      chunks.forEach((o,i)=>{
        if(world){o.position.copy(bodies[i].position);o.quaternion.copy(bodies[i].quaternion);}
        else{const u=Math.min(1,Math.max(0,(elapsed-i*.085)/3.8)),h=o.userData.home;
          o.position.x=h.x+(12.2+i%4-h.x)*u;o.position.z=h.z+.5*Math.sin(i)*u;
          o.position.y=surfaceY(o.position.x,o.position.z)+.4+.25*Math.sin(u*7*Math.PI)*(1-u);o.rotation.z=-4*u;}
        impact(o);
      });
      for(const p of splashes){p.v.y-=9.81*dt;p.mesh.position.addScaledVector(p.v,dt);p.mesh.visible=p.mesh.position.y>.88;}
      drone.visible=elapsed>2 && elapsed<27;
      if(drone.visible){const u=(elapsed-2)/25*5,i=Math.floor(u),f=u-i;
        drone.position.set(11+(i%2?1-f:f)*5,5+Math.min(2,elapsed-2),-5+2*i);}
      if(Math.floor(elapsed*5)!==Math.floor(prev*5))renderer.shadowMap.needsUpdate=true;
    }else drone.visible=false;
    const volume=chunks.reduce((v,o)=>v+(o.userData.hit?o.userData.volume:0),0);
    return {physics:C?'Cannon rigid bodies':'Illustrative trajectories',volume,scanned:elapsed>=27};
  };
}
