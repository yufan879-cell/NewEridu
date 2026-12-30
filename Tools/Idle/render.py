"""See README in this directory. This runs inside Blender, in background mode."""
import sys,os,time,json,argparse
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
from stage import *
import sunna

def make(clip,k,aa,look=None):
 from wardrobe import SUITS,cast
 if clip in SUITS:return cast(clip,k,aa,make)
 pal=loadScene()
 if clip in ('dance','phone'):
  a=Actor('Sunna',pal,rigged=['Summer_Phone'] if clip=='phone' else [])
  a.cafe=look in ('teaDance','teaPhone')
  camera=Camera(1032,1152,667,1057,6.7,0,k,aa)
  if clip=='dance':
   camera=Camera(1440,1152,667,1057,6.7,-.165,k,aa)
   sunna.wrist_filter(a,camera,616,50)
  else:
   from handheld import prepare
   prepare(a,sunna.PHONE)
  return (616 if clip=='dance' else 780),50,camera,[a],lambda t:getattr(sunna,clip)(a,t,camera)
 from repertoire import layout
 return layout(clip,pal,k,aa,outing=look in ('parade','secrets'))

def render(opts):
 count,fps,cam,actors,pose=make(opts.clip,opts.scale,opts.aa)
 root=WORK/opts.dest/opts.clip
 root.mkdir(exist_ok=True,parents=True)
 if opts.indices:nums=sorted({int(round(float(i)*opts.mult)) for i in opts.indices.split(',')})
 else:nums=range(opts.start,opts.stop or count,opts.stride)
 shutter=.073 if opts.clip in ('dance','teaDance','pinkDance') and opts.aa==3 and not opts.motion_only else 0
 if opts.shutter is not None:shutter=opts.shutter
 last=None
 t0=time.time()
 def aslist(vec):return [round(x,6) for x in vec]
 for ix,n in enumerate(nums):
  dest=root/(f'{n:04}.png')
  if opts.resume and dest.is_file():continue
  if shutter and last!=n-1:
   cam.begin()
   pose(((n-1)%count)/fps)
   for a in actors:
    for obj in a.raw.values():
     obj.shutter=shutter
     if hasattr(obj,'previous'):del obj.previous
    if hasattr(a,'outfit') and a.outfit.g:
     g=a.outfit.g;a.outfit.shutter=shutter
     if hasattr(g,'previous'):del g.previous
    a.show(getattr(a,'deform',None))
  last=n
  cam.begin()
  pose(n/fps)
  if not opts.motion_only:
   for a in actors:
    if not getattr(a,'skip',False):a.show(getattr(a,'deform',None))
   cam.write(dest)
  if opts.measure:
   lines=[]
   for a in actors:
    pts={k:aslist(a.loc(a.key(k))) for k in ['Head','Neck','Pelvis']+[s+' '+j for s in 'RL' for j in ['Foot','Calf','Forearm','Hand','Finger2','Finger12','Finger42']]}
    q={k:aslist(a.matrix(a.key(k)).to_quaternion()) for k in ['Head','Pelvis']+[s+' '+j for s in 'RL' for j in ['Foot','Calf','Thigh','UpperArm','Forearm','Hand']]}
    if opts.clip=='treasure' and getattr(a,'dial',None) is not None:
     pts['brassKey']=aslist(a.dial@V((-.08,0,.076)))
     pts['dialFoot']=aslist(a.dial.translation)
    if a.model=='Sunna':
     q.update({n:aslist(a.matrix(n).to_quaternion()) for n in a.names if 'ForeArm_Twist' in n or 'Finesse' in n or 'HairD_04' in n or n=='Ctr_Lingdai_04'})
    if opts.clip in ('phone','teaPhone','pinkPhone'):
     for tag in ('01','09','10','11'):
      name='Ctr_Phone_'+tag
      pts[name]=aslist(a.loc(name))
    if a.model=='YixuanCostume':
     if opts.clip=='cloud':
      for i in (248,257,264,266,276,282,284,291,298,302,306,308,315,322,326,330):
       g=a.outfit
       tag='PMX_'+str(i)
       pts[tag]=aslist(g.d[i]@g.p[i]);q[tag]=aslist(g.d[i].to_quaternion())
     for c in 'LR':
      for j in range(1,7):
       tag=f'Ctr_{c}_SleeveB_{j:02d}'
       pts[tag]=aslist(a.loc(tag))
       q[tag]=aslist(a.matrix(tag).to_quaternion())
    if a.model.startswith('Remielle'):
     for tag in a.names:
      if '_WingA_' in tag or 'SkirtC_' in tag:
       q[tag]=aslist(a.matrix(tag).to_quaternion())
       pts[tag]=aslist(a.loc(tag))
    visibility=0 if getattr(a,'skip',False) else float(getattr(a,'appear',(1,))[0])
    lines.append({'name':a.model,'visible':visibility,'grip':getattr(a,'grip_error',{}),'pts':pts,'quat':q,
      'contact':{c:round((p-r).length,6) for c,(p,r) in a.contacts.items()}})
   (root/f'{n:04}.json').write_text(json.dumps(lines))
  if ix%20==0 or ix==len(nums)-1:print(opts.clip,n,'/',count,round(time.time()-t0,2),'s',flush=True)

if __name__=='__main__':
 arg=argparse.ArgumentParser()
 arg.add_argument('clip')
 arg.add_argument('--scale',type=float,default=1)
 arg.add_argument('--aa',type=int,default=3)
 arg.add_argument('--indices',type=str)
 arg.add_argument('--shutter',type=float)
 arg.add_argument('--start',type=int,default=0)
 arg.add_argument('--stop',type=int)
 arg.add_argument('--stride',type=int,default=1)
 arg.add_argument('--mult',type=float,default=1)
 arg.add_argument('--dest',type=str,default='frames')
 arg.add_argument('--measure',action='store_true')
 arg.add_argument('--resume',action='store_true')
 arg.add_argument('--motion-only',action='store_true')
 opt=arg.parse_args(sys.argv[sys.argv.index('--')+1:])
 if not opt.dest.isidentifier() or not 0.0<opt.scale<=2 or not 1<=opt.aa<=6:raise ValueError('invalid settings')
 render(opt)

