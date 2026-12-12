function terrainModel(map,center){
 const T=twinRuntime.THREE;
 return {id:'station-study',type:'custom',renderingMode:'3d',
  async onAdd(m,gl){
    this.valid=true;this.scene=new T.Scene();this.cam=new T.Camera();
    this.renderer=new T.WebGLRenderer({canvas:m.getCanvas(),context:gl});this.renderer.autoClear=false;
    this.scene.add(new T.HemisphereLight(0xffffff,0x61705b,2.6));
    try{const {GLTFLoader}=await import('./three/loaders/GLTFLoader.js');const glb=await new GLTFLoader().loadAsync('hillside.glb');
      if(this.valid){this.scene.add(glb.scene);m.triggerRepaint();}}catch(e){console.warn('Study model unavailable',e);}
  },
  render(gl,matrix){
    const z=map.queryTerrainElevation(center)||0,p=maplibregl.MercatorCoordinate.fromLngLat(center,z);
    const scale=p.meterInMercatorCoordinateUnits(),transform=new T.Matrix4().makeTranslation(p.x,p.y,p.z);
    transform.scale(new T.Vector3(scale,-scale,scale)).multiply(new T.Matrix4().makeRotationX(Math.PI/2));
    this.cam.projectionMatrix.fromArray(matrix).multiply(transform);this.renderer.resetState();this.renderer.render(this.scene,this.cam);
  },onRemove(){this.valid=false;this.scene.traverse(o=>{o.geometry?.dispose();if(o.material&&!Array.isArray(o.material))o.material.dispose();});this.renderer.dispose();}
 };
}
function advisoryRoute(lat,lon,bearing){
 const dx=Math.sin(bearing*Math.PI/180),dy=Math.cos(bearing*Math.PI/180);
 return Array.from({length:11},(_,i)=>[lon+50*i*dx/(111320*Math.cos(lat*Math.PI/180)),lat+50*i*dy/111320]);
}
