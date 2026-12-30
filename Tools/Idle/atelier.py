"""Garment construction in the FBX bind space.

Lengths in a pattern are in mm. Each vertex is bound to the supplied
armature or to a secondary joint. We render folds before sampling the
silhouette so that ornaments, cuffs and hems turn behind the wearer too.
"""
from stage import *
from collections import Counter

def fade(v,a,b):
 w=np.clip((v-a)/(b-a),0.,1.)
 return w*w*(3-2*w)
def tone(i):
 return asf([(i>>16)&255,(i>>8)&255,i&255]) if isinstance(i,(int,np.integer)) else i
def glaze(base,top,mask):
 return tone(base)+(tone(top)-tone(base))*np.clip(np.asarray(mask),0,1)[...,None]
def rgb(v):
 return np.ascontiguousarray(np.clip(v+.5,0,255),dtype='uint8')
def dots(x,y,r=1):return 1-fade(np.hypot(x,y)/r,.86,1.06)
def line(x,width,edge=.005):return 1-fade(np.abs(x),width-edge,width+edge)
def unit3(v):return v/np.maximum(1e-9,np.linalg.norm(v,axis=-1,keepdims=True))
def rgba(c,alpha=1):
 out=np.empty(c.shape[:-1]+(4,),dtype='u1')
 out[...,:3]=rgb(c);out[...,3]=rgb(np.asarray(alpha)*255)
 return out

def dye(src,fn,k=0):
 x=np.arange(2,257,4,'f')
 r,g,b=np.meshgrid(x,x,x,indexing='ij',sparse=True)
 l=(.28*r+.55*g+.17*b)
 c=fn(r,g,b,l)
 a=rgba(np.broadcast_to(c,l.shape+(3,)))
 mat=cpu.dye(int(src),k,a.ctypes.data)
 if mat<0:raise ValueError('dye')
 return mat
def ink(fn,width=1024,height=512,k=7):
 """UV 0,0 is at the bottom, 1,1 at the top."""
 x=(.5+np.arange(width,dtype='f')[None,:])/width
 y=1-(.5+np.arange(height,dtype='f')[:,None])/height
 c=fn(x,y);alpha=1
 if isinstance(c,tuple):c,alpha=c
 a=rgba(np.broadcast_to(c,(height,width,3)),alpha)
 mat=cpu.textile(a.ctypes.data,width,height,k)
 if mat<0:raise ValueError('textile')
 return mat

class Cut:
 """Connected components in file order. Hide faces, never vertices.
 The original FBX deformation, UV seams and normal order remain intact."""
 def __init__(self,a,part,weld=True):
  o=next(o for o in a.mesh if o.name.split('.')[0]==part)
  self.o=o;self.a=a
  g=a.raw[part];self.g=g
  self.v=transform(array(o.data.vertices,'co'),asf(g.matrix))
  self.tri=g.ids[g.faces];self.mat=g.surfaces
  self.base=int(Counter(self.mat.tolist()).most_common(1)[0][0])
  self.uv=g.uv[g.faces].mean(1)
  self.x,self.y,self.z=self.pos=self.v[self.tri].mean(1).T*1000
  self.side=np.sign(self.x);self.ax=np.abs(self.x)
  self.closed={};self.raw=self.seams(False);self.id=self.seams(True) if weld else self.raw
 def seams(self,weld):
  cl=np.arange(len(self.v))
  def root(i):
   while cl[i]!=i:cl[i]=cl[cl[i]];i=cl[i]
   return i
  def join(i,j):
   p=root(i);q=root(j)
   if p!=q:cl[max(p,q)]=min(p,q)
  for x,y,z in self.tri:join(x,y);join(x,z)
  if weld:
   found={}
   for i,u in enumerate(np.rint(self.v*1e5).astype('i')):
    point=tuple(u)
    if point in found:join(found[point],i)
    found[point]=i
  group=[root(j) for j in self.tri[:,0]]
  ids={k:i for i,(k,cnt) in enumerate(Counter(group).most_common())}
  return asi([ids[i] for i in group])
 def select(self,*ids):return np.isin(self.id,ids)
 def keep(self,*ids):self.mat[~self.select(*ids)]=-1
 def hide(self,*ids):self.mat[self.select(*ids)]=-1
 def colors(self,c,*ids):self.mat[self.select(*ids)]=c
 def shade(self,fn,k=0):return dye(self.base,fn,k)
 def c(self,h,k=0):return self.a.paint.color(h,k)

def tie(pairs,u):
 """Partition of unity along a chain with rounded joint transitions."""
 if not isinstance(pairs,(list,tuple)):return {pairs:1}
 if not pairs:return {}
 times=[j[1] for j in pairs]
 if times[0]>times[-1]:return tie(pairs[::-1],u)
 weights={};prior=1
 for i,(b,t) in enumerate(pairs):
  gate=fade(u,t,times[i+1]) if i+1<len(pairs) else 0
  weights[b]=weights.get(b,0)+prior*(1-gate)
  prior=gate
 return weights

def plane(n,m,wrap=False):
 faces=[]
 i,j=np.indices((n-1,m-1),dtype='i')
 a=(i*m+j).ravel()
 faces=np.stack([a,a+1,a+1+m,a,a+1+m,a+m],1).reshape(-1,3)
 return asi(faces)

def norms(v,wrap=True):
 def diff(v,ax):
  q=np.roll(v,-1,axis=ax)-np.roll(v,1,axis=ax)
  if ax==0:
   q[0]=v[1]-v[0];q[-1]=v[-1]-v[-2]
  elif wrap:
   q[:,0]=q[:,-1]=v[:,1]-v[:,-2]
  else:
   q[:,0]=v[:,1]-v[:,0];q[:,-1]=v[:,-1]-v[:,-2]
  return q
 return unit3(np.cross(diff(v,1),diff(v,0)))
def frame(u,v):
 z=unit3(asf(u))
 y=asf(v);x=unit3(np.cross(y,z));y=np.cross(z,x)
 return np.stack([x,y,z],axis=-1)
def basis(q):return asf(q.to_matrix())
def column(r,x=0,y=0,z=0):return (z,x,y,r,r)

class Atelier:
 def __init__(self,a):
  self.a=a;a.outfit=self
  self.parts=[];self.springs={};self.t=0;self.period=1
  self.g=None;self.force=None
  self.clock=0;self.shutter=0
 def bind(self,b):return b if b in self.a.pos or b.startswith('@') else self.a.key(b)
 def point(self,b):return asf(self.a.pos[self.bind(b)])*1000
 def matrix(self,b):
  if b.startswith('@'):return self.springs[b]
  return self.a.matrix(self.bind(b))
 def pin(self,b,parent,pivot,q,offset=(0,0,0)):
  origin=V(pivot)*.001
  self.springs[b]=self.matrix(parent)@affine(origin+V(offset)*.001,q,anchor=origin)
 def c(self,v,k=7):return self.a.paint.color(v,k)
 def patch(self,xyz,material,bone,uv=None,wrap=True,guide=None,normal=None,tag=''):
  v=asf(xyz)
  n,m,_=v.shape
  if uv is None:uv=np.stack(np.meshgrid(np.linspace(0,1,m),np.linspace(0,1,n)),axis=-1)
  if normal is None:normal=norms(v,wrap)
  if not isinstance(bone,dict):
   bone=tie(bone,v[:,:,2] if guide is None else guide)
  bones={self.bind(b):asf(np.broadcast_to(w,(n,m))).ravel() for b,w in bone.items()}
  tri=plane(n,m)
  mat=asi(np.broadcast_to(material,(n-1,m-1))).repeat(2)
  ok=mat>=0
  self.parts.append((asf(v.reshape(-1,3)*.001),asf(normal.reshape(-1,3)),asf(uv.reshape(-1,2)),tri[ok],mat[ok],bones,tag,(n,m),wrap))
  return self
 def lathe(self,levels,material,bone,N=48,warp=None,origin=(0,0,0),axes=None,tag='',bounds=(-pi,pi),guide=None,coords=None):
  """z, centre x/y, transverse and sagittal radii. Front is angle zero."""
  a=np.linspace(*bounds,N+1,dtype='f')[None,:]
  r=asf(levels)
  if r.shape[1]==3:
   r=np.column_stack([r[:,0],np.zeros((len(r),2),'f'),r[:,1:]])
  z,x,y,w,d=[q[:,None] for q in r.T]
  x=x+w*np.sin(a);y=y-d*np.cos(a);z=z+0*x
  if guide is None:guide=z
  if warp is not None:x,y,z=warp(a,x,y,z)
  pts=np.stack(np.broadcast_arrays(x,y,z),axis=-1)
  if axes is not None:pts=pts@asf(axes).T
  pts+=asf(origin)
  if coords is None:
   uv=np.stack(np.broadcast_arrays((a-bounds[0])/(bounds[1]-bounds[0]),np.linspace(0,1,len(r))[:,None]),axis=-1)
  else:uv=np.stack(np.broadcast_arrays(*coords(a,x,y,z)),axis=-1)
  return self.patch(pts,material,bone,uv,abs(bounds[1]-bounds[0]-tau)<.01,guide=guide,tag=tag)
 def ball(self,p,r,material,bone,N=16,M=10,axes=None,tag=''):
  radius=asf(np.broadcast_to(r,(3,)))
  a=np.linspace(-pi,pi,N+1,dtype='f')[None,:]
  b=np.linspace(-pi/2+.004,pi/2-.004,M+1,dtype='f')[:,None]
  normal=asf(np.stack([np.sin(a)*np.cos(b),-np.cos(a)*np.cos(b),np.sin(b)+0*a],axis=-1))
  v=normal*radius
  normal=unit3(normal/radius)
  if axes is not None:v=v@asf(axes).T;normal=normal@asf(axes).T
  return self.patch(v+asf(p),material,bone,normal=normal,tag=tag)
 def cord(self,path,r,material,bone,N=8,tag='',up=(0,1,0),closed=False):
  path=asf(path)
  rz=np.broadcast_to(r,(len(path),))[:,None,None]
  dz=unit3(np.gradient(path,axis=0))
  if closed:dz[0]=dz[-1]=unit3(path[1]-path[-2])
  dx=unit3(np.cross(dz,asf(up)))
  dy=np.cross(dx,dz)
  a=np.linspace(0,tau,N+1,dtype='f')[None,:,None]
  normal=dx[:,None]*np.cos(a)+dy[:,None]*np.sin(a)
  return self.patch(path[:,None]+normal*rz,material,bone,normal=normal,tag=tag)
 def limb(self,b,c,levels,material,bone=None,N=32,tag='',warp=None,up=(0,-1,0),offset=(0,0,0)):
  p=self.point(b)
  z=self.point(c)-p
  self.lathe(levels,material,bone or b,N,warp,p+offset,frame(z,up),tag)
 def bow(self,p,r,material,centre,bone,rotation=None,tag='',tails=0):
  q=basis(rotation) if rotation else np.eye(3)
  o=asf(p)
  for s in (-1,1):
   u=np.linspace(0,1,12)[:,None]
   v=np.linspace(-1,1,10)[None,:]
   x=s*(3+u*24-2*v*v*(2*u-1))
   y=-2.5*np.sin(pi*u)+np.sin(v*pi*1.45)*(1.4+.6*u)-3*(1-v*v)*u
   z=(u*4+(5+9*u)*v)*np.sqrt(1-.19*u**8)
   pts=np.stack(np.broadcast_arrays(x,y,z),axis=-1)
   self.patch(o+r*pts@q.T,material,bone,wrap=False,tag=tag)
   self.patch(o+r*(pts*asf([1,-.85,1]))@q.T,material,bone,wrap=False,tag=tag)
   if tails:
    pts=np.stack(np.broadcast_arrays(s*(4+u*11+v*(3+2*u)),3+u*5+np.sin(u*pi*2)+v*v,-3-u*tails+np.cos(v*pi)*u**5*2),axis=-1)
    self.patch(o+r*pts@q.T,material,bone,wrap=False,tag=tag)
  self.ball(o+asf([0,-4*r,0])@q.T,r*asf([5.1,4.6,5.3]),centre,bone,12,8,axes=q,tag=tag)
 def section(self,tag,build):
  """Keep named triangle groups available for the offscreen contact pass."""
  first=len(self.parts)
  build()
  self.tagged(first,tag)
 def tagged(self,first,tag):
  for j in range(first,len(self.parts)):
   v,n,uv,f,m,chains,old,shape,wrap=self.parts[j]
   if not old:self.parts[j]=(v,n,uv,f,m,chains,tag,shape,wrap)
 def finish(self):
  if not self.parts:return
  points=[];normal=[];uvs=[];faces=[];materials=[]
  indices={};self.tags={};j=0
  for v,n,uv,f,m,chains,tag,shape,wrap in self.parts:
   points.append(v);normal.append(n);uvs.append(uv);faces.append(f+j);materials.append(m)
   if tag:self.tags.setdefault(tag,[]).append((slice(j,j+len(v)),shape,wrap))
   for k,w in chains.items():
    pick=np.flatnonzero(w>.000001)
    if len(pick):indices.setdefault(k,[]).append((j+pick,w[pick]))
   j+=len(v)
  self.g=g=Geometry(np.vstack(points),np.vstack(normal),np.vstack(uvs),np.vstack(faces),np.concatenate(materials))
  self.rest=g.xyz.copy();self.n=g.normals.copy()
  self.weights=[]
  mass=np.zeros(j)
  for b,groups in indices.items():
   sel=np.concatenate([i for i,w in groups]);w=np.concatenate([w for i,w in groups])
   mass[sel]+=w
   self.weights.append((b,sel,w[:,None],self.rest[sel],self.n[sel]))
  if np.max(np.abs(mass-1))>.0004:raise ValueError(('unbound garment',mass.min(),mass.max()))
  self.parts=[]
 def adjust(self,v):pass
 def refold(self,tag,v):
  for idx,shape,wrap in self.tags[tag]:
   self.g.normals[idx]=norms(v[idx].reshape(*shape,3),wrap).reshape(-1,3)
 def update(self,t,source):
  self.t=t;self.clock=source
 def show(self):
  g=self.g
  if not g:return
  g.xyz.fill(0);g.normals.fill(0)
  for b,ids,w,rest,normal in self.weights:
   m=asf(self.matrix(b));R=m[:3,:3].T
   g.xyz[ids]+=w*(rest@R+m[:3,3])
   g.normals[ids]+=w*(normal@R)
  self.adjust(g.xyz)
  g.shutter=self.shutter
  if getattr(self,'visible',True):g.show()


def poster(path):
 """Read colors of an existing local article of clothing in the wardrobe.
 Input pixel coords increase downwards. The print is resampled once, never
 projected from the camera or flattened during animation."""
 img=bpy.data.images.load(str(ROOT/'Resources'/'Packs'/path))
 img.colorspace_settings.name='Non-Color'
 w,h=img.size
 if not w*h:raise ValueError(path)
 data=np.empty(w*h*4,dtype='f');img.pixels.foreach_get(data)
 data=data.reshape(h,w,4)[::-1,:,:3]*255
 bpy.data.images.remove(img)
 def at(x,y):
  x=np.clip(x,0,w-1.01);y=np.clip(y,0,h-1.01)
  i=x.astype('i');j=y.astype('i')
  a=(x-i)[...,None];b=(y-j)[...,None]
  return (1-b)*((1-a)*data[j,i]+a*data[j,i+1])+b*((1-a)*data[j+1,i]+a*data[j+1,i+1])
 return at

def edit_vertices(m,xyz):
 inv=asf(m.g.matrix.inverted())
 m.o.data.vertices.foreach_set('co',transform(xyz,inv).ravel())
 m.o.data.update()
def badge(a,p,r,border,inner,jewel,bone,q=None,count=5,notch=.52,tag=''):
 theta=np.arange(2*count+1)*pi/count
 radius=np.where(np.arange(2*count+1)%2==0,1,notch)
 edge=np.stack([np.sin(theta)*radius,theta*0,np.cos(theta)*radius],1)
 side=np.stack([edge*scale+[0,-depth,0] for scale,depth in
   ((.02,-.02),(.99,-.02),(1,.09),(.88,.16),(.81,.15),(.54,.19),(.001,.25))])
 if q is not None:side=side@basis(q).T
 a.patch(r*side+asf(p),asi([border,border,border,border,inner,jewel])[:,None],bone,tag=tag)
def skin_guide(a,p,drv,rest):
 m=a.matrix(a.key(drv))
 return (m@(V(rest)*.001)-V(p)*.001)*1000
def arc(t,a,b,c):
 v=t[...,None]
 return (1-v)**2*asf(a)+2*(1-v)*v*asf(b)+v*v*asf(c)


def clear_thighs(a,inv,q,rest,zlo=.722,allowance=.0,anchor=.857):
 """Support the folded edge on the two upper thighs in pelvis coordinates.

 Normal pressure uses the nearest point on each moving femur. At a high
 knee the vertical component lifts the front panels, on the return kick the
 same construction lifts the back. The smooth positive part spreads pressure
 to adjacent folds. No temporal state, width or camera fitting is involved.
 """
 x,y,z=rest.T
 band=fade(z,anchor,zlo+.031)
 side=np.hypot(x,y+.008)
 for name in ('R','L'):
  hip=asf(inv@a.loc(a.key(name+' Thigh')))
  d=asf(inv@a.loc(a.key(name+' Calf')))-hip
  t=np.clip(((q-hip)@d)/(d@d),0,1)
  n=q-hip-t[:,None]*d
  r=np.linalg.norm(n,axis=1)
  n/=np.maximum(.001,r)[:,None]
  # Keep the narrow return edge inside the scalloped lip, while preserving
  # the quilting relief where the underskirt lies against a stocking.
  need=.085-.024*fade(t,.12,.81)+.095*np.clip(side-.123,-.018,.085)+allowance
  m=need-r
  q+=n*(.5*(m+np.sqrt(m*m+.000057))*band)[:,None]

