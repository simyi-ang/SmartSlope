const key = new URL(self.registration.scope).pathname + 'smartslope-static-02';
const paths = [
  "./",
  "./config.js",
  "./console.css",
  "./console.mjs",
  "./data.mjs",
  "./index.html",
  "./risk.mjs",
  "./terrain.html",
  "./vendor/morphdom.mjs",
  "./vendor/supabase.js",
  "./vendor/three/build/three.core.js",
  "./vendor/three/build/three.module.js",
  "./vendor/three/examples/jsm/controls/OrbitControls.js",
  "./vendor/three/examples/jsm/math/SimplexNoise.js",
  "./vendor/three/examples/jsm/objects/Sky.js",
  "./vendor/three/examples/jsm/postprocessing/EffectComposer.js",
  "./vendor/three/examples/jsm/postprocessing/GTAOPass.js",
  "./vendor/three/examples/jsm/postprocessing/MaskPass.js",
  "./vendor/three/examples/jsm/postprocessing/OutputPass.js",
  "./vendor/three/examples/jsm/postprocessing/Pass.js",
  "./vendor/three/examples/jsm/postprocessing/RenderPass.js",
  "./vendor/three/examples/jsm/postprocessing/ShaderPass.js",
  "./vendor/three/examples/jsm/postprocessing/UnrealBloomPass.js",
  "./vendor/three/examples/jsm/renderers/CSS2DRenderer.js",
  "./vendor/three/examples/jsm/shaders/CopyShader.js",
  "./vendor/three/examples/jsm/shaders/GTAOShader.js",
  "./vendor/three/examples/jsm/shaders/LuminosityHighPassShader.js",
  "./vendor/three/examples/jsm/shaders/OutputShader.js",
  "./vendor/three/examples/jsm/shaders/PoissonDenoiseShader.js",
  "./vendor/three/examples/jsm/utils/BufferGeometryUtils.js",
  "./views.mjs",
  "./vision.mjs",
  "./visuals.mjs"
];
const allowed = new Set(paths.map(path=>new URL(path,self.registration.scope).href));
self.addEventListener('install',event=>event.waitUntil((async()=>{
  const cache=await caches.open(key);
  await cache.addAll(paths);
  await self.skipWaiting();
})()));
self.addEventListener('activate',event=>event.waitUntil((async()=>{
  const prefix=new URL(self.registration.scope).pathname+'smartslope-static-';
  await Promise.all((await caches.keys()).filter(k=>k.startsWith(prefix)&&k!==key).map(k=>caches.delete(k)));
  await self.clients.claim();
})()));
self.addEventListener('fetch',event=>{
  if(event.request.method!=='GET')return;
  const url=new URL(event.request.url);
  url.hash='';
  const scope=self.registration.scope;
  const isShell=url.href===scope||url.href===new URL('index.html',scope).href;
  if(!isShell&&!allowed.has(url.href))return;
  event.respondWith((async()=>{
    const cache=await caches.open(key);
    const cacheUrl=isShell?new URL('index.html',scope).href:url.href;
    // A cached shell is immediately available for offline navigation. Network
    // updates refresh the versioned application assets independently.
    if(isShell){
      const shell=await cache.match(cacheUrl);
      if(shell)return shell;
    }
    try{
      const response=await fetch(event.request);
      if(response.ok)await cache.put(cacheUrl,response.clone());
      return response;
    }catch{
      return await cache.match(cacheUrl)||Response.error();
    }
  })());
});
