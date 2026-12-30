"""Original Yixuan. Drive the complete local PMX rig in its own rest pose.
The two suits share their acting and bird blocking, never their garments.
The body and all texture and expression data here come from Yixuan.pmx.
"""
from stage import *
from pmxreader import PMX

def space(x):return asf(x[:,[0,2,1]]*.08)
def bind(x):return space(x)-asf([0.,0.,.0478])

class Cloud:
 def __init__(self,a):
  self.a=a;a.outfit=self
  src=next(ROOT.parent.glob('仪玄/*/Yixuan.pmx'))
  m=self.m=PMX(src)
  assert len(m.names)==386 and m.names[284]=='左袖_0_1' and m.names[369]=='右足D'
  # Keep the animated bird, including its own leg and beak controllers.
  a.mesh=[o for o in a.mesh if 'YuansySmall' in o.name]
  assert len(a.mesh)==1
  self.p=[V(p) for p in bind(m.origin)]
  self.xyz=bind(m.xyz);self.normals=asf(m.normal[:,[0,2,1]])
  self.morph={m.morph[k]:(idx,space(d)) for k,(idx,d) in m.vertex.items()}
  uv=m.uv.copy();uv[:,1]=1-uv[:,1]
  cache={};mats=[]
  for j,item in enumerate(m.mat):
   # The original sphere map is a second coplanar copy of the hair.
   # Reflections are evaluated directly by the rasterizer.
   if j in (18,9):
    mats.append(-1);continue
   kind=1 if j<3 or j==7 else 2 if j<10 else 3 if j in (16,17) else 5 if j>=19 else 0
   use_alpha=j in (12,20)
   index=(item['base'],kind,use_alpha)
   if index not in cache:
    tex=m.maps[item['base']]
    v=cpu.pigment(os.fsencode(tex),kind,int(use_alpha),1.,1.,1.)
    if v<0:raise ValueError(tex)
    cache[index]=v
   mats.append(cache[index])
  surf=asi(mats)[m.groups]
  keep=surf>=0
  self.g=Geometry(self.xyz,self.normals,uv,asi(m.faces[keep]),surf[keep])
  # Palm and fingers get their own small collision surface. The bird's
  # feet are fitted to the skin actually drawn at each exposure.
  palm=np.sum(m.weight*((m.bone>=53)&(m.bone<=71)),axis=1)>.43
  faces=m.faces[np.all(palm[m.faces],axis=1)&keep]
  self.pad=np.unique(faces);self.faces=np.searchsorted(self.pad,faces).tolist()
  self.direct={};self.arm={}
  for k,name in ((5,'Pelvis'),(6,'Spine'),(7,'Spine1'),(8,'Spine2'),(9,'Neck'),(10,'Head')):
   self.direct[k]=(a.key(name),M.Identity(4))
  for side,arm,leg in [('L',41,373),('R',74,369)]:
   key=lambda k:a.key(side+' '+k)
   p=self.p
   def between(src,dst,child,nextName):
    target=key(dst)
    direction=a.pos[key(nextName)]-a.pos[target]
    q=(p[child]-p[src]).rotation_difference(direction)
    return affine(a.pos[target],q,anchor=p[src])
   self.direct[leg]=(key('Thigh'),between(leg,'Thigh',leg+1,'Calf'))
   self.direct[leg+1]=(key('Calf'),between(leg+1,'Calf',leg+2,'Foot'))
   foot=TRANS(a.pos[key('Foot')]-p[leg+2])
   self.direct[leg+2]=(key('Foot'),foot)
   self.direct[leg+3]=(key('Foot'),foot)
   self.direct[arm+1]=(key('Clavicle'),M.Identity(4))
   ua,fa,wr=arm+3,arm+8,arm+13
   upper=between(ua,'UpperArm',fa,'Forearm')
   lower=between(fa,'Forearm',wr,'Hand')
   for k in range(ua,fa):self.direct[k]=(key('UpperArm'),upper)
   for k in range(fa,wr):self.direct[k]=(key('Forearm'),lower)
   for i in range(3):self.direct[fa+2+i]=('Skn_'+side+'_ForeArm_Twist0'+str(i+1),lower)
   f=lambda k:a.pos[key('Finger'+str(k))]
   hand=fit(p[wr+8]-p[wr],p[wr+14]-p[wr+5],f(2)-a.pos[key('Hand')],f(4)-f(1))
   self.direct[wr]=(key('Hand'),affine(a.pos[key('Hand')],hand,anchor=p[wr]))
   for finger in range(5):
    start=wr+2+3*finger
    for j in range(3):
     bone=key('Finger'+str(finger)+(str(j) if j else ''))
     # Keep the original phalange lengths, matching the first knuckle.
     self.direct[start+j]=(bone,affine(f(finger),hand,anchor=p[start]))
   self.arm[side]=(ua,fa,wr,leg)
  self.order=list(range(len(self.p)))
  self.I=M.Identity(4)
  self.shutter=0
  self._guide()
 def _guide(self):
  a=self.a;p=self.p;self.guides={}
  # The black silk suit has five motion controls per panel. Resample the
  # direction field, including the roll around each tangent, at the 19
  # links of the gold coat. Do not stretch the shorter original panels.
  for c,start,s in [('L',284,1),('R',308,-1)]:
   guide=[f'Ctr_{c}_SleeveB_{j:02d}' for j in range(1,7)]
   dx=V((s,-.39,.085))
   for j in range(19):
    at=clamp((j+.5)/19*5-.5,0,4)
    lo=min(3,int(at));x=at-lo
    tangent=p[start+j+1]-p[start+j]
    def control(i):
     orig=a.pos[guide[i+1]]-a.pos[guide[i]]
     return guide[i],fit(tangent,dx,orig,dx)
    self.guides[start+j]=(control(lo),control(lo+1),x)
 def base(self):
  a=self.a;d={-1:self.I}
  for j,(name,correction) in self.direct.items():d[j]=a.matrix(name)@correction
  p=self.p
  for c,(ua,fa,wr,leg) in self.arm.items():
   for j,one,two,ratio in [(wr+17,wr-1,wr,.58),(wr+18,ua,fa,.27),(wr+19,ua,fa,.72),(377 if c=='L' else 379,leg,leg+1,.48)]:
    q=d[one].to_quaternion().slerp(d[two].to_quaternion(),ratio)
    d[j]=affine((d[one]@p[j]).lerp(d[two]@p[j],ratio),q,anchor=p[j])
   d[378 if c=='L' else 380]=d[leg]
  return d
 def weights(self,d,ids=None):
  ids=slice(None) if ids is None else ids
  arr=asf([d.get(k,self.I) for k in self.order])[:,:3]
  b=self.m.bone[ids];w=self.m.weight[ids]
  return np.einsum('ij,ijkl->ikl',w,arr[b],optimize=False)
 def landing(self):
  x=self.weights(self.base(),self.pad)
  return np.einsum('ijk,ik->ij',x[:,:,:3],self.xyz[self.pad])+x[:,:,3],self.faces
 def update(self,t,source):
  a=self.a;u=source*12.5;phase=tau*u/177
  p=self.p;d=self.base()
  blink,smile,mouth,wink,brow,sad,gaze,squint=a.facial
  xyz=self.xyz.copy()
  for name,amp in [('まばたき',blink),('じと目',squint*.56*(1-blink)),('口角上げ',smile*.83),('い',mouth*.42),('にこり',smile*.24),('上',brow)]:
   ii,offset=self.morph[name]
   xyz[ii]+=amp*offset
  for j in [13,15]:
   d[j]=d[10]@affine(p[j],rot(gaze[1],0,gaze[0]),anchor=p[j])
  opened=pulse(u,8.13,15.32,149.24,160.34)
  chest=d[8].to_quaternion()
  for j,((k0,q0),(k1,q1),x) in self.guides.items():
   q=(a.matrix(k0).to_quaternion()@q0).slerp(a.matrix(k1).to_quaternion()@q1,x)
   side=1 if j<308 else -1
   k=(j-284)%24
   hanging=(1-opened)+opened*(.34 if side<0 else .13)
   pivot=chest@V((.25*side,.937,.181))
   # Relax toward vertical below the clasp. The lower half of the coat
   # carries the rotation into the strap instead of rolling like a tube.
   h=clamp(k/18)
   delta=Q(pivot,rad(side*hanging*(12.3-8*h)))@Q(chest@V((1,0,0)),rad(-hanging*(13-6*h)))
   q=delta@q
   if side>0:
    # The gold coat curls behind the waist during the first beckoning
    # gesture. The hem stores that turn, then unfurls after the elbow.
    # Rotate around the local out-of-plane normal. Mixing bind and final
    # points here would visibly shorten the middle of the sleeve.
    coil=pulse(u-.98*h,11.5,14.3,16.2,19.2)
    wave=peak(u-1.7*h,20.6,2.74,4.13)
    final=peak(u-2.4*h,155.32,3.97,4.63)
    hidden=peak(u-.71*h,12.1,3.72,3.52)
    bank=(12+44*h)*coil+(23.4+10*h)*hidden
    out=coil*(11+57*h)+hidden*(11-3*h)
    out-=wave*(-10.1+63*h*h)+final*(20.4+41.6*h)
    q=Q(V((0,1,0)),rad(out))@Q(V((1,0,0)),rad(bank))@q
   else:
    fan=peak(u-2*h,15.16,6,8)+peak(u-2*h,151.6,6,7)
    q=Q(V((0,1,0)),rad(12*fan))@q
   par=d[self.m.parent[j]]
   joint=par@p[j]
   if j in (284,308):
    # The jacket is slung over the shoulder, not fixed to the elbow.
    offset=V((-.003*side,.009,.005))
    joint=joint.lerp(d[8]@p[j],.51)+d[8].to_quaternion()@offset
   d[j]=affine(joint,q,anchor=p[j])
  for lo,c in [(248,'A'),(266,'B')]:
   for i in range(18):
    j=lo+i;par=d[self.m.parent[j]]
    f=clamp((i+.4)/17*6,0,6);k=min(int(f),5)
    at=lambda n:a.matrix(f'Ctr_B_Hair{c}_{n+1:02d}').to_quaternion()
    q=at(k).slerp(at(k+1),f-k)
    drift=rot(1.83*sin(phase*5-.53*i),-1.1*cos(phase*7-.49*i),3.23*sin(phase*5-.43*i))
    flow=(peak(u-i*.121,31,4.7,9.91)+peak(u-i*.115,132,13,10)+peak(u-i*.094,157.51,5.4,7.82))
    d[j]=affine(par@p[j],rot(6.7*flow,18.3*flow,7.3*flow)@drift@q,anchor=p[j])
  for j in self.order:
   if j in d:continue
   par=d[self.m.parent[j]];q=None
   if 304<=j<=307 or 328<=j<=331:
    h=(j-304)%24;side=1 if j<308 else -1
    w=phase*6-.57*h+side
    scale=peak(u-h*.6,19,6,10)+peak(u-h*.55,156,5,8)
    tip=(peak(u-h*.42,22.83,3.36,4.39)+peak(u-h*.58,157.53,3.17,4.08)) if side>0 else 0.
    q=rot(-1+4.13*cos(w)-9*scale,side*(2.7*sin(w)+3.4*scale-15*tip),-4*sin(w))
   elif 332<=j<367:
    row,col=divmod(j-332,7)
    h=phase*6-.57*row-col*.45
    q=rot(.8+.53*sin(h),.66*cos(h),.34*sin(h))
   elif 114<=j<=131:
    k=(j-114)%9;s=1 if j<123 else -1
    w=phase*6-k*.6+s
    q=rot(-.72+.39*sin(w),s*(.32*cos(w)+.17),.62*cos(w))
   elif 143<=j<=194:
    h=phase*6-.68*(j%7)
    q=rot(.98*cos(h),1.19*sin(h),.28*cos(h))
   elif 31<=j<=39:
    w=phase*6-j*.6
    q=rot(1.63*sin(w),2.5*cos(w),1.02*cos(w))
   if q is None:d[j]=par
   else:d[j]=par@affine(p[j],q,anchor=p[j])
  x=self.weights(d)
  self.g.xyz=asf(np.einsum('ijk,ik->ij',x[:,:,:3],xyz)+x[:,:,3])
  self.g.normals=asf(np.einsum('ijk,ik->ij',x[:,:,:3],self.normals))
  self.d=d
 def show(self):
  self.g.shutter=self.shutter
  self.g.show()

