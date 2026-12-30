"""Let the front tier of the feather skirt ride over the raised thigh.
This is a corrective on the posed mesh. All calculations are in the pelvis
frame and away from the camera plane. The waist seam stays on the pelvis.
"""
from stage import *
def ramp(x,left,right):
 w=np.clip((x-left)/(right-left),0,1)
 return w*w*(3-2*w)

class Hem:
 def __init__(self,a):
  self.a=a
  o=next(o for o in a.mesh if o.name=='Summer_Body_2')
  self.bind=transform(array(o.data.vertices,'co'),asf(o.matrix_world))
  self.area=(self.bind[:,1]<.055)&(self.bind[:,2]<.838)
  self.indices=np.flatnonzero(self.area)
  self.v=self.bind[self.indices]
  self.on=False
 def prepare(self,u):
  self.on=False
  mask=pulse(u,1.55,3.31,9.73,11.91)+pulse(u,12.31,13.75,19.02,20.89)
  mask+=pulse(u,21.15,23.22,27.79,30.31)+pulse(u,133.48,136.48,138.36,140.31)
  if not mask:return
  base=self.a.matrix(self.a.key('Pelvis'))
  self.base=asf(base)
  inv=base.inverted()
  self.inv=asf(inv)
  self.arcs=[]
  for c in 'RL':
   r=inv@self.a.loc(self.a.key(c+' Thigh'))
   end=inv@self.a.loc(self.a.key(c+' Calf'))
   v=end-r
   # The leading normal of a cylinder swept from hip to knee.
   L=math.hypot(v.y,v.z)
   front=-v.y/L
   level=-v.z/L
   rise=step(front,.26,.65)*mask
   if rise<.001:continue
   self.arcs.append((asf(r),asf(v),front,level,rise))
  self.on=bool(self.arcs)
 def adjust(self,o,pts):
  if not self.on or o.name!='Summer_Body_2':return pts
  rest=self.v
  w=ramp(rest[:,2],.836,.773)*ramp(rest[:,1],.011,-.031)
  q=transform(pts[self.indices],self.inv)
  for start,v,sn,cs,gate in self.arcs:
   p=q-start
   xt=start[0]+v[0]*np.clip((p[:,1:]@v[1:])/np.dot(v[1:],v[1:]),0,1)
   gap=np.abs(q[:,0]-xt)
   # Reach under each pleat, preserving differences in radial thickness.
   padding=.104+.32*np.clip(-.067-rest[:,1],-.018,.068)
   wide=ramp(gap,.14,.084)
   span=-p[:,1]*cs+p[:,2]*sn
   need=padding-span
   lift=.5*(need+np.sqrt(need*need+.012**2))*wide*w*gate
   dz=sn*.63
   dy=(1-dz*sn)/max(.27,cs)
   q[:,1]-=lift*dy
   q[:,2]+=lift*dz
   # At the inseam the fold rolls toward the other leg. Taking this
   # short sideways path keeps the two attachments clear of both thighs.
   skew=ramp(np.abs(rest[:,0]),.122,.046)*ramp(rest[:,2],.811,.692)
   skew*=ramp(rest[:,1],-.117,-.044)*ramp(rest[:,1],.05,.018)
   q[:,0]-=np.sign(start[0])*.022*skew*gate
  pts[self.indices]=transform(q,self.base)
  return pts
 def __call__(self,o,g):
  if not self.on or o.name!='Summer_Body_2':return
  vert=np.zeros_like(self.bind)
  vert[g.ids]=g.xyz
  g.xyz=asf(self.adjust(o,vert)[g.ids])

