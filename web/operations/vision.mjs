// Aligned repeat-photography screening. All pixel processing stays in the browser.
const SIZE=224;
const types=new Set(['image/jpeg','image/png','image/webp']);
const luminance=(data,i)=>data[i]*.2126+data[i+1]*.7152+data[i+2]*.0722;

async function image(file){
  if(!file || !types.has(file.type) || file.size>12*1024*1024) throw Error('Choose JPEG, PNG or WebP files up to 12 MB.');
  const bitmap=await createImageBitmap(file);
  const c=document.createElement('canvas');
  c.width=SIZE;c.height=Math.max(1,Math.round(SIZE*bitmap.height/bitmap.width));
  if(c.height>SIZE*2){bitmap.close();throw Error('Use a landscape or standard portrait image.');}
  c.getContext('2d',{willReadFrequently:true}).drawImage(bitmap,0,0,c.width,c.height);
  bitmap.close();
  return c;
}

export async function compareImages(before,after){
  const [a,b]=await Promise.all([image(before),image(after)]);
  if(a.height!==b.height)throw Error('Use two images with the same aspect ratio and camera viewpoint.');
  const width=a.width,height=a.height;
  const aData=a.getContext('2d').getImageData(0,0,width,height).data;
  const bContext=b.getContext('2d');
  const bData=bContext.getImageData(0,0,width,height).data;
  const overlay=document.createElement('canvas');overlay.width=width;overlay.height=height;
  const out=overlay.getContext('2d'), pixels=bContext.getImageData(0,0,width,height);
  const shifts=[];
  for(let i=0;i<aData.length;i+=4)shifts.push(luminance(bData,i)-luminance(aData,i));
  const ranked=[...shifts].sort((x,y)=>x-y), globalShift=ranked[Math.floor(ranked.length/2)];
  let changed=0;
  shifts.forEach((delta,p)=>{
    const i=p*4;
    if(Math.abs(delta-globalShift)<32)return;
    changed++;
    pixels.data[i]=Math.round(.35*pixels.data[i]+.65*245);
    pixels.data[i+1]=Math.round(.35*pixels.data[i+1]+.65*54);
    pixels.data[i+2]=Math.round(.35*pixels.data[i+2]+.65*110);
  });
  out.putImageData(pixels,0,0);
  return {a,b,overlay,percent:100*changed/shifts.length};
}

export async function screenImage(file){
  const canvas=await image(file);
  const {width,height}=canvas;
  const pixels=canvas.getContext('2d').getImageData(0,0,width,height).data;
  const levels=Array.from({length:width*height},(_,i)=>luminance(pixels,4*i));
  const clipped=levels.filter(level=>level<=12||level>=243).length;
  let gradient=0, count=0;
  for(let y=1;y<height-1;y++){
    for(let x=1;x<width-1;x++){
      const i=y*width+x;
      gradient+=Math.abs(levels[i+1]-levels[i-1])+Math.abs(levels[i+width]-levels[i-width]);
      count++;
    }
  }
  return {canvas,clipped:100*clipped/levels.length,contrast:count?gradient/(2*count):0};
}
