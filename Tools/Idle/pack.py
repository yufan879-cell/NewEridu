"""Make individually seekable RGBA images. No decoder depends on another frame."""
import argparse, hashlib, io, json, sys, time
from pathlib import Path
from PIL import Image,features

ROOT=Path(__file__).resolve().parents[2]
STUDIO=ROOT/'.build'/'Idle21'
DEST=ROOT/'Resources'/'Idles'
# Expected exposures, resolution, floor registration and standing actor height.
CLIPS={
 'dance':(616,1440,1152,1057,983),
 'phone':(780,1032,1152,1057,993),
 'spirit':(448,1072,1280,1216,838),
 'bird':(708,1072,1152,1066,931),
 'blade':(1244,1392,1152,1064,960),
 'trio':(735,1600,1272,1200,806),
 'duet':(698,1424,1152,1074,920),
 'wing':(800,1472,1280,1188,917),
 'moon':(800,1472,1280,1188,917),
 'teaDance':(616,1440,1152,1057,991),
 'teaPhone':(772,1032,1152,1057,999),
 'pinkDance':(616,1440,1152,1057,983),
 'pinkPhone':(780,1032,1152,1057,993),
 'garden':(492,1072,1280,1216,838),
 'cloud':(708,1072,1152,1066,932),
 'dawn':(1244,1392,1152,1064,937),
 'parade':(775,1600,1272,1200,796),
 'treasure':(600,1600,1272,1200,799),
 'secrets':(708,1424,1152,1074,924),
 'tide':(800,1472,1280,1188,919),
}
def pack(name,quality):
 count,w,h,ground,standing=CLIPS[name]
 source=STUDIO/'frames'/name
 assert features.check('webp')
 paths=[source/f'{n:04}.png' for n in range(count)]
 for p in paths:
  if not p.is_file():raise FileNotFoundError(p)
 assert len(list(source.glob('*.png')))==count
 DEST.mkdir(parents=True,exist_ok=True)
 dist=STUDIO/'pack'
 dist.mkdir(exist_ok=True)
 tmp=dist/(name+'.frames')
 toc=dist/(name+'.json')
 begin=time.monotonic()
 meta={'revision':1,'width':w,'height':h,'ground':ground,'standing':standing,'fps':50,'rows':[]}
 spans=[];minimum=1000;dup=0;prev=None
 with tmp.open('wb') as data:
  for i,p in enumerate(paths):
   with Image.open(p) as im:
    assert im.size==(w,h) and im.mode=='RGBA'
    a=im.getchannel('A')
    # Do not hide torn silhouettes at the edge of a canvas in packaging.
    l,t,r,b=a.point(lambda x:255 if x>38 else 0).getbbox()
    margin=min(l,t,w-r,h-b)
    if margin<minimum:minimum=margin;nearest=i
    if margin<2:raise ValueError(f'{name} {i}, clipped at {l},{t},{r},{b}')
    l,t,r,b=a.getbbox()
    if l>0:l-=1
    if t>0:t-=1
    if r<w:r+=1
    if b<h:b+=1
    crop=im.crop((l,t,r,b))
    out=io.BytesIO()
    crop.save(out,'WEBP',quality=quality,alpha_quality=100,method=4)
    raw=out.getvalue()
    assert 64<len(raw)<(4<<20) and raw[:4]==b'RIFF' and raw[8:12]==b'WEBP'
    if prev==raw:dup+=1
    prev=raw
    meta['rows'].append((l,t,r-l,b-t,len(raw)))
    data.write(raw)
    spans.append(len(raw))
    if i%100==0:print(name,i,'/',count,'%.1fs'%(time.monotonic()-begin),flush=True)
 toc.write_text(json.dumps(meta,separators=(',',':'))+'\n')
 assert tmp.stat().st_size==sum(spans)
 print(name,count,'exposures',sum(spans),'bytes','closest',nearest,minimum,'px; repeated',dup,flush=True)
 if dup:raise RuntimeError('check repeated image data')
 tmp.replace(DEST/tmp.name);toc.replace(DEST/toc.name)

if __name__=='__main__':
 parser=argparse.ArgumentParser()
 parser.add_argument('clips',nargs='+',choices=list(CLIPS))
 parser.add_argument('--quality',type=int,default=96)
 options=parser.parse_args()
 for clip in options.clips:pack(clip,options.quality)
