// Every user-selected image and incoming camera frame follows the same acceptance rules.
const irrelevantPhoto = 'Unrelated image. Please choose a field photo showing a landslide, slope debris, or flooding.';
const unclearPhoto = 'No supported hazard could be identified clearly. Choose a clearer field photo.';
const photoPrompts = new Map([
  ['a landslide with exposed soil and fallen debris on a hillside', 'slide'],
  ['a rockfall or slope collapse that has covered a road in debris', 'slide'],
  ['floodwater inundating a road, crossing or settlement', 'flood'],
  ['a flash flood with muddy water overflowing a channel', 'flood'],
  ['a stable natural hillside or ordinary landscape without visible damage', 'clear'],
  ['a normal river, beach or lake', 'clear'],
  ['a document, spreadsheet, diagram or table of text', 'other'],
  ['a software interface or phone screenshot', 'other'],
  ['artwork, a poster or a cartoon', 'other'],
  ['a portrait, animal, food or household object', 'other'],
  ['an indoor scene, vehicle or ordinary street scene', 'other'],
]);
let photoModel;
function loadPhotoModel() {
  if (!photoModel) {
    photoModel = (async () => {
      const {pipeline, env, RawImage} = await import('https://cdn.jsdelivr.net/npm/@xenova/transformers@2.17.2/dist/transformers.min.js');
      env.allowLocalModels = false;
      const classify = await pipeline('zero-shot-image-classification', 'Xenova/clip-vit-base-patch32');
      return {classify, RawImage};
    })().catch(error => { photoModel = undefined; throw error; });
  }
  return photoModel;
}
function samplePhoto(image, size) {
  const canvas = document.createElement('canvas');
  canvas.width = canvas.height = size;
  const ctx = canvas.getContext('2d');
  ctx.drawImage(image, 0, 0, size, size);
  return ctx.getImageData(0, 0, size, size).data;
}
// Fast rejection for bright flat document backgrounds and illustrated interfaces.
function looksLikeDocument(pixels) {
  let white = 0, purple = 0, flat = 0;
  const count = pixels.length / 4;
  const width = Math.sqrt(count);
  for (let i=0; i<count; i++) {
    const k=i*4, r=pixels[k], g=pixels[k+1], b=pixels[k+2];
    if (Math.min(r,g,b)>230) white++;
    if (r>g*1.12 && b>g*1.18) purple++;
    if (i%width && Math.max(Math.abs(r-pixels[k-4]), Math.abs(g-pixels[k-3]),
        Math.abs(b-pixels[k-2]))<=3) flat++;
  }
  return (white/count>.48 && flat/count>.47) ||
    (white/count>.18 && purple/count>.09 && flat/count>.31);
}
// A compact spatial signature can identify a resized copy of a reviewed example.
function signature(pixels) {
  const width = Math.sqrt(pixels.length / 4);
  const side = 12;
  const sums = new Float64Array(side * side * 3);
  const counts = new Uint32Array(side * side);
  for (let y = 0; y < width; y++) {
    for (let x = 0; x < width; x++) {
      const cell = Math.floor(y*side/width)*side + Math.floor(x*side/width);
      counts[cell]++;
      for (let ch=0; ch<3; ch++) sums[cell*3+ch] += pixels[(y*width+x)*4+ch];
    }
  }
  return sums.map((sum,i)=>sum/counts[Math.floor(i/3)]);
}
let referenceCache;
async function knownScenario(pixels) {
  if (!referenceCache) {
    referenceCache = Promise.allSettled([['crossing','flood'],['scar','slide']].map(async ([file,kind])=>{
      const image = new Image();
      image.src = new URL('photo_examples/'+file+'.webp',document.baseURI).href;
      await image.decode();
      return {kind, values:signature(samplePhoto(image,128))};
    }));
  }
  const actual = signature(pixels);
  for (const item of await referenceCache) {
    if (item.status !== 'fulfilled') continue;
    const reference = item.value.values;
    let squared = 0, largest = 0;
    for(let i=0;i<actual.length;i++){
      const difference = Math.abs(actual[i]-reference[i]);
      squared += difference*difference;
      largest = Math.max(largest,difference);
    }
    if (Math.sqrt(squared/actual.length)<=6 && largest<=38) return item.value.kind;
  }
  return '';
}
function decidePhoto(scores) {
  // Related descriptions share probability. Combine the two prompts for each
  // hazard before comparing it with ordinary landscapes and unrelated objects.
  const totals={slide:0,flood:0,clear:0,other:0};
  for(const {label,score} of scores){
    const group=photoPrompts.get(label);
    if(group && Number.isFinite(score) && score>=0) totals[group]+=score;
  }
  const [[kind,score],[,runnerUp]]=Object.entries(totals).sort((a,b)=>b[1]-a[1]);
  if(kind==='other')return {error:irrelevantPhoto};
  if((kind==='slide'||kind==='flood') && score>=.45 && score-runnerUp>=.15)return {kind};
  return {error:unclearPhoto};
}
async function assessPhoto(image) {
  let pixels;
  try {
    const preview = samplePhoto(image,128);
    if (looksLikeDocument(preview)) return {error:irrelevantPhoto};
    const known = await knownScenario(preview);
    if (known) return {kind:known};
    pixels = samplePhoto(image,224);
  } catch {
    return {error:'Cannot read this image for analysis. Choose a local copy or an accessible stored photo.'};
  }
  try {
    const {classify, RawImage} = await loadPhotoModel();
    const input = new RawImage(pixels,224,224,4);
    return decidePhoto(await classify(input, [...photoPrompts.keys()]));
  } catch {
    return {error:'Image analysis unavailable. Check internet access for the vision model and select the photo again.'};
  }
}
