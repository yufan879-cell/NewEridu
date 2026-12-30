"""Pose supplied armatures in world axes, then render each exposure offscreen."""
import bpy, ctypes as ct, math, sys, os, time
from pathlib import Path
import numpy as np
from mathutils import Matrix as M, Vector as V, Quaternion as Q, Euler
from math import sin,cos,tau,pi,radians as rad, degrees as deg,atan2, sqrt

ROOT=Path(__file__).resolve().parents[2]
WORK=ROOT/'.build'/'Idle21'
cpu=ct.CDLL(str(WORK/'Raster.dylib'))
I,F,P,S=ct.c_int,ct.c_float,ct.c_void_p,ct.c_char_p
for name,kind,params in [
 ('reset',None,[]),('dye',I,[I,I,P]),('textile',I,[P,I,I,I]),('materialize',None,[F,F,F]),('fabric',I,[P,I,I]),('pigment',I,[S,I,I,F,F,F]),('begin',None,[I,I,I,F,F,F,F]),
 ('streak',None,[F,F,F,F,F,F,F,F,I,I]),('moving',None,[I,P,P,P,I,P,P,P,F]),('draw',None,[I,P,P,P,I,P,P]),('resolve',None,[]),('shine',None,[F,F,F,F,F,I,I,I]),('save',I,[S])]:
 fn=getattr(cpu,name);fn.argtypes=params;fn.restype=kind

TRANS=M.Translation
def rot(x=0,y=0,z=0):return Euler(tuple(map(rad,(x,y,z))),'XYZ').to_quaternion()
def mat(q):return q.to_matrix().to_4x4()
def affine(o,q=Q(),scale=1.0,anchor=(0,0,0)):
 return TRANS(V(o))@mat(q)@M.Scale(scale,4)@TRANS(-V(anchor))
def unit(x):
 a=V(x)
 if a.length<1e-7:raise ValueError('zero vector')
 return a.normalized()
def fit(v,w,a,b):
 """Rotate v to a and the component of w across v toward b."""
 v=unit(v);a=unit(a)
 m=v.rotation_difference(a)
 y=m@V(w);y-=a*y.dot(a);u=V(b)-a*V(b).dot(a)
 if u.length<1.e-6 or y.length<1.e-6:return m
 return Q(a,atan2(a.dot(y.cross(u)),y.dot(u)))@m
def clamp(q,lo=0,hi=1):return max(lo,min(hi,q))
def ease(u):
 h=clamp(u)
 return h*h*(3-2*h)
def step(t,a,b):return ease((t-a)/(b-a))
def pulse(t,a,b,c,d):return step(t,a,b)*(1-step(t,c,d))
def peak(t,c,left,right=None):
 return step(t,c-left,c) if t<=c else 1-step(t,c,c+(right or left))
def mix(a,b,t):return a+(b-a)*t

# Continuous non-overshooting tracks. Tangents are weighted by the lengths of
# the two neighboring intervals, with zero velocity at a stop or a reversal.
class Track:
 def __init__(self,keys,loop=0):
  self.k=keys;self.loop=loop
  assert all(len(x)==len(keys[0]) for x in keys),keys
  assert all(a[0]<b[0] for a,b in zip(keys,keys[1:])),keys
  self.s=[]
  for n,b in enumerate(keys):
   if not loop and n in (0,len(keys)-1):
    self.s.append([0]*(len(b)-1));continue
   a=keys[n-1] if n else keys[-2]
   c=keys[n+1] if n+1<len(keys) else keys[1]
   da=b[0]-a[0]+(loop if not n else 0)
   dc=c[0]-b[0]+(loop if n+1==len(keys) else 0)
   row=[]
   for i in range(1,len(b)):
    u=(b[i]-a[i])/da;v=(c[i]-b[i])/dc
    if n in (0,len(keys)-1) and loop:
     u=(keys[-1][i]-keys[-2][i])/da;v=(keys[1][i]-keys[0][i])/dc
    row.append(3*(da+dc)/((2*dc+da)/u+(dc+2*da)/v) if u*v>0 else 0)
   self.s.append(row)
 def __call__(self,t):
  if t<=self.k[0][0]:return self.k[0][1:]
  if t>=self.k[-1][0]:return self.k[-1][1:]
  j=next(j for j,r in enumerate(self.k) if r[0]>t)
  a=self.k[j-1];b=self.k[j];d=b[0]-a[0];u=(t-a[0])/d;e=ease(u)
  return tuple(mix(r,s,e)+d*u*(1-u)*((1-u)*p-u*q) for r,s,p,q in zip(a[1:],b[1:],self.s[j-1],self.s[j]))
def curve(t,*keys):
 return Track(keys)(t)[0]
def asf(v):return np.ascontiguousarray(v,dtype=np.float32)
def asi(v):return np.ascontiguousarray(v,dtype=np.int32)
def transform(p,x):return asf(p@x[:3,:3].T+x[:3,3])
def array(items,name,count=3,kind=np.float32):
 a=np.empty(len(items)*count,dtype=kind)
 items.foreach_get(name,a)
 return a.reshape(-1,count) if count>1 else a

class Geometry:
 def __init__(self,xyz,normals,uv,faces,surfaces):
  self.xyz=asf(xyz);self.normals=asf(normals);self.uv=asf(uv)
  self.faces=asi(faces);self.surfaces=asi(surfaces)
  assert self.xyz.shape==self.normals.shape==(len(self.uv),3) and self.uv.shape[1]==2
  assert self.faces.shape==(len(self.surfaces),3) and self.faces.min()>=0 and self.faces.max()<len(self.xyz)
 def show(self,matrix=None):
  v=self.xyz;n=self.normals
  if matrix is not None:
   x=asf(matrix)
   v=transform(v,x)
   n=asf(n@x[:3,:3].T)
  args=(len(v),v.ctypes.data,n.ctypes.data,self.uv.ctypes.data,len(self.faces),self.faces.ctypes.data,self.surfaces.ctypes.data)
  if getattr(self,'shutter',0):
   if hasattr(self,'previous'):cpu.moving(*args,self.previous.ctypes.data,self.shutter)
   self.previous=v.copy()
  else:cpu.draw(*args)

class Camera:
 def __init__(self,w,h,units,ground,angle=6,cx=0,k=1,aa=2):
  self.width=round(w*k);self.height=round(h*k)
  self.units=units*k;self.cx=cx;self.ground=ground*k
  self.angle=rad(angle);self.aa=aa
 def begin(self):
  cpu.begin(self.width,self.height,self.aa,self.units,self.cx,self.ground,self.angle)
  self.sparks=[];self.streaks=[]
 def pixel(self,p):
  return (self.width*.5+(p[0]-self.cx)*self.units,self.ground-self.units*(p[2]*cos(self.angle)+p[1]*sin(self.angle)))
 def light(self,p,size,alpha,color=0xffffff,star=False,layer=0):
  if alpha>.001 and size>0:self.sparks.append((*p,size,alpha,color,int(star),layer))
 def beam(self,a,b,r,alpha,color=0xffdc89,layer=0):
  if alpha>.001 and r>0:self.streaks.append((*a,*b,r,alpha,color,layer))
 def write(self,path):
  cpu.resolve()
  for entry in self.streaks:cpu.streak(*entry)
  for entry in self.sparks:cpu.shine(*entry)
  if not cpu.save(os.fsencode(path)):raise IOError(path)

class Palette:
 def __init__(self):
  cpu.reset();self.cache={}
 def color(self,rgb,k=0):
  key=(rgb,k)
  if key not in self.cache:self.cache[key]=cpu.pigment(None,k,0,(rgb>>16)&255,(rgb>>8)&255,rgb&255)
  return self.cache[key]
 def load(self,m,src,override=None):
  name=m.name
  if (src,name,override) in self.cache:return self.cache[src,name,override]
  files=[Path(n.image.filepath).name for n in m.node_tree.nodes if n.type=='TEX_IMAGE' and n.image and '_D' in n.image.filepath] if m.node_tree else []
  if not files:
   if 'Screen' in name:return self.color(0x96ffe6,6)
   raise ValueError('Missing diffuse map '+name)
  file=files[0];path=(src.parent/file).resolve()
  if path.parent!=src.parent.resolve() or path.suffix.lower()!='.png':raise ValueError(file)
  k=0;tag=name.lower()
  if 'eyebrow' in tag or '_eye' in tag:k=2
  elif '_face' in tag:k=1
  elif 'hair' in tag or ('Summer_Body_2' in name):k=3
  elif 'wings' in tag:k=4
  elif 'weapon' in tag or 'phone' in tag:k=5
  elif 'unagi_body' in tag:k=9
  tint=(1.0,1.0,1.0)
  if 'Summer_Body_2' in name or 'Summer_Hair' in name:tint=(.99,1.025,1.015)
  if 'YiXuan_Yuansy' in name:tint=(.42,.70,1.08)
  if 'Remielle_Wings' in name:tint=(1.04,1.02,1.09)
  if 'MAT_Lindverne_Body_1_UI' in name:k=15
  if 'MAT_Lindverne_Weapon' in name:k=16
  if override is not None:k=override
  r=cpu.pigment(os.fsencode(path),k,int('_Alpha' in file),*tint)
  if r<0:raise ValueError('Cannot decode '+str(path))
  self.cache[src,name,override]=r
  return r

def geometry(o,src,pal,materials=None):
 m=o.data
 v=array(m.vertices,'co')
 ids=array(m.loops,'vertex_index',1,np.int32)
 uv=array(m.uv_layers.active.data,'uv',2)
 faces=array(m.loop_triangles,'loops',3,np.int32)
 matId=array(m.loop_triangles,'material_index',1,np.int32)
 override={'Unagi_PET':11,'Zhenzhen_Piaodai':12,'Zhenzhen_Weapon_1':13,'Sunbringer_Body_2':14,'Lindverne_Hair':17}.get(o.name.split('.')[0])
 mats=asi([pal.load(z,src,override) for z in m.materials] if materials is None else materials)
 try:n=array(m.corner_normals,'vector')
 except AttributeError:n=array(m.vertices,'normal')[ids]
 g=Geometry(v[ids],n,uv,faces,mats[matId])
 g.ids=ids;g.matrix=o.matrix_world.copy()
 return g

def loadScene():
 bpy.ops.wm.read_factory_settings(use_empty=True)
 return Palette()

class Actor:
 def __init__(self,model,palette,props=(),rigged=()):
  self.model=model;self.paint=palette
  base={'Dracaene':'Bip003','Lindverne':'Bip002'}.get(model,'Bip001')
  self.base=base
  self.skin={'Dracaene':'Skn_Cpl_', 'Lindverne':'Skn_Wis_'}.get(model,'Skn_')
  src=next(ROOT.parent.glob('*/*/'+model+'.fbx'),None)
  if src is None or not src.resolve().is_relative_to(ROOT.parent):raise FileNotFoundError(model)
  self.src=src
  old=set(bpy.context.scene.objects)
  bpy.ops.import_scene.fbx(filepath=str(src),use_anim=False,use_image_search=False)
  new=[o for o in bpy.context.scene.objects if o not in old]
  self.arm=next(o for o in new if o.type=='ARMATURE')
  self.mesh=[];self.props={};self.keys=[];self.raw={}
  self.bones=self.arm.pose.bones
  self.names=list(self.bones.keys())
  self.key=lambda n:base+' '+n
  self.rest={n:self.arm.matrix_world@b.bone.matrix_local for n,b in self.bones.items()}
  self.pos={n:r.translation for n,r in self.rest.items()}
  self.inv={n:r.inverted() for n,r in self.rest.items()}
  self.parent={n:(b.parent.name if b.parent else '') for n,b in self.bones.items()}
  self.changes={};self.world={}
  for obj in list(new):
   if obj.type!='MESH':continue
   name=obj.name.split('.')[0]
   if '_UV' not in name and name in props:
    self.props[name]=geometry(obj,src,palette)
   skip=('_UV','_HairShadow','_Weapon','_PET','_Phone','_FX','_Shy','_Body_Screen','_Pro','_Yuansy','_Jiao','_Fashi_4','_Cannon','_Floater','_Sticker','_Ramiel_Mask')
   if name not in rigged and any(q in name for q in skip):
    bpy.data.objects.remove(obj,do_unlink=True);continue
   self.mesh.append(obj)
   self.raw[name]=geometry(obj,src,palette)
   if obj.data.shape_keys:self.keys.extend(list(obj.data.shape_keys.key_blocks)[1:])
  if set(props)-set(self.props):raise ValueError((model,set(props)-set(self.props)))
  for b in self.bones:b.rotation_mode='QUATERNION'
  self.scale=self.pos[self.key('Pelvis')].z/.776
  self.elbow={};self.hands={};self.contacts={}
  self.reset()

 def reset(self):
  for name in self.changes:self.bones[name].matrix_basis=M.Identity(4)
  self.changes.clear();self.world.clear()
  self.offsets=[];self.etches={};self.elbow.clear();self.hands.clear();self.contacts.clear()
  for k in self.keys:k.value=0
 def place(self,name,q,offset=None,pivot=None,absolute=False):
  if name not in self.rest:return
  p=self.pos[name] if pivot is None else V(pivot)
  if absolute:q=self.matrix(self.parent[name]).to_quaternion().inverted()@q
  local=affine(p+V(offset) if offset is not None else p,q,anchor=p)
  self.bones[name].matrix_basis=self.inv[name]@local@self.rest[name]
  self.changes[name]=local
  self.world.clear()
 def mount(self,name,point,q=Q(),size=1.):
  """Move a separately skinned prop by its root, compensating for its parent."""
  transform=affine(point,q,size,self.pos[name])
  local=self.matrix(self.parent[name]).inverted()@transform
  self.bones[name].matrix_basis=self.inv[name]@local@self.rest[name]
  self.changes[name]=local;self.world.clear()
 def turn(self,name,x=0,y=0,z=0):
  self.place(name,rot(x,y,z))
 def matrix(self,n):
  if not n:return M.Identity(4)
  if n in self.world:return self.world[n]
  p=self.matrix(self.parent[n])
  d=p@self.changes[n] if n in self.changes else p
  self.world[n]=d
  return d
 def loc(self,name):
  return self.matrix(name)@self.pos[name]
 def face(self,blink=0,smile=0,mouth=0,wink=0,brow=.06,sad=0,gaze=(0,0),squint=0):
  self.facial=(blink,smile,mouth,wink,brow,sad,gaze,squint)
  r=min(1,blink+max(wink,0));l=min(1,blink+max(-wink,0))
  values={'Fac_Eye_Close':min(r,l),'Fac_Eye_L_Wink':l-min(l,r),'Fac_Eye_R_Wink':r-min(l,r),
      'Fac_Eye_HalfClose':squint*(1-blink),'Fac_Eye_LowlidUp':max(0,smile)*.1,
      'Fac_Mth_L_Up':smile,'Fac_Mth_R_Up':smile*.94,'Fac_Mth_Up':smile*.13,
      'Fac_Mth_Laugh':mouth,'Fac_Mth_Laugh2':mouth,'Fac_Mth_AaTalk':mouth*.14,
      'Fac_Ebr_L_Up':brow,'Fac_Ebr_R_Up':brow*.8,'Fac_Ebr_L_Relax':.16,'Fac_Ebr_R_Relax':.12,
      'Fac_Ebr_L_Sad':sad,'Fac_Ebr_R_Sad':sad,
      'Eye_Close_Unagi':blink,'Eye_半闭':squint*(1-blink),'EB_Relax_Unagi':.13,'EB_↑_Unagi':brow,
      'Mouth_↑_Unagi':smile,'Mouth_AaTalk_Unagi':mouth}
  for k in self.keys:
   if k.name in values:k.value=clamp(values[k.name])
  for c in 'LR':self.turn(self.skin+c+'_Eye',gaze[1],0,gaze[0])
 def show(self,extras=None):
  if hasattr(self,'appear'):cpu.materialize(*self.appear)
  dep=bpy.context.evaluated_depsgraph_get()
  for o in self.mesh:
   d=o.evaluated_get(dep)
   g=self.raw[o.name.split('.')[0]]
   pts=array(d.data.vertices,'co')
   g.xyz=asf(pts[g.ids])
   try:g.normals=array(d.data.corner_normals,'vector')
   except AttributeError:g.normals=asf(array(d.data.vertices,'normal')[g.ids])
   assert len(g.normals)==len(g.ids)
   if extras:extras(o,g)
   g.show(d.matrix_world)
  if hasattr(self,'outfit'):self.outfit.show()
  for label,matrix in self.offsets:
   g=self.props[label]
   if label in self.etches:cpu.materialize(*self.etches[label])
   g.show(matrix@g.matrix)
   if label in self.etches:cpu.materialize(1,1,1)
  if hasattr(self,'appear'):cpu.materialize(1,1,1)
 def prop(self,label,matrix,etch=None):
  self.offsets.append((label,matrix))
  if etch is not None:self.etches[label]=etch

