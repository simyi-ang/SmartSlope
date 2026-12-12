async function makeBloom(renderer,scene,camera,T){
  const [composerMod,renderMod,bloomMod,outMod]=await Promise.all([
    import('./three/postprocessing/EffectComposer.js'),import('./three/postprocessing/RenderPass.js'),
    import('./three/postprocessing/UnrealBloomPass.js'),import('./three/postprocessing/OutputPass.js')]);
  const composer=new composerMod.EffectComposer(renderer);
  composer.addPass(new renderMod.RenderPass(scene,camera));
  composer.addPass(new bloomMod.UnrealBloomPass(new T.Vector2(1,1),.19,.32,1.2));
  composer.addPass(new outMod.OutputPass());
  let w=0,h=0;
  return ()=>{const canvas=renderer.domElement;
    if(w!==canvas.clientWidth||h!==canvas.clientHeight){w=canvas.clientWidth;h=canvas.clientHeight;composer.setSize(w,h);}
    composer.render();};
}
function applySurfaceDetail(T,material,wet){
  material.onBeforeCompile=shader=>{
    shader.uniforms.uRainWet=wet;
    shader.vertexShader='varying vec3 slopeLocal;\n'+shader.vertexShader.replace('#include <begin_vertex>','#include <begin_vertex>\nslopeLocal=position;');
    shader.fragmentShader='uniform float uRainWet; varying vec3 slopeLocal;\n'+shader.fragmentShader.replace('#include <roughnessmap_fragment>',`#include <roughnessmap_fragment>
      float pool=sin(slopeLocal.x*4.7+sin(slopeLocal.y*2.1))*0.35+cos(slopeLocal.y*.92)*0.4+sin(slopeLocal.x*8.1+slopeLocal.y)*0.15;
      float film=smoothstep(.52,.8,pool+uRainWet*.55)*uRainWet;
      roughnessFactor=mix(roughnessFactor,.075,film);
      diffuseColor.rgb*=1.-film*.23;`);
  };
}
function addFerns(T,scene,surfaceY){
  const pos=[],idx=[];
  for(let j=0;j<10;j++){
    const a=j*2.4;
    for(let k=1;k<=7;k++){
      const u=k/8,r=u*.8,h=.18+.52*Math.sin(u*2.3),w=.17*(1-u*.7);
      for(const side of [-1,1]){
        const n=pos.length/3,X=Math.cos(a),Z=Math.sin(a);
        pos.push(X*r,h,Z*r,X*(r+.12),h+.02,Z*(r+.12),X*(r+.12)-Z*w*side,h+.04,Z*(r+.12)+X*w*side);
        idx.push(n,n+1,n+2);
      }
    }
  }
  const g=new T.BufferGeometry();g.setAttribute('position',new T.Float32BufferAttribute(pos,3));g.setIndex(idx);g.computeVertexNormals();
  const mat=new T.MeshStandardMaterial({color:0x60804a,side:T.DoubleSide,roughness:.79});
  const wind={value:0};
  mat.onBeforeCompile=shader=>{shader.uniforms.fernTime=wind;shader.vertexShader='uniform float fernTime;\n'+shader.vertexShader.replace('#include <begin_vertex>','#include <begin_vertex>\ntransformed.x+=sin(fernTime+instanceMatrix[3].z+position.y)*.085*position.y;');};
  const ferns=new T.InstancedMesh(g,mat,240),dummy=new T.Object3D();
  for(let i=0;i<240;i++){const x=-30+((i*1777)%3700)/100,z=-28+((i*3791)%5600)/100;
    dummy.position.set(x,surfaceY(x,z),z);dummy.scale.setScalar(.65+(i%8)*.13);dummy.rotation.y=i*1.94;dummy.updateMatrix();ferns.setMatrixAt(i,dummy.matrix);}
  ferns.receiveShadow=true;scene.add(ferns);return wind;
}
