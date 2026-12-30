"""Pose-space skirt support for Miyabi. Preserve pleats in the rest pattern,
then distribute the cloth over both thighs before shading. The narrowest
section is the waistband, which stays attached to the animated body.
"""
from stage import *

def smooth(v,l,r):
 t=np.clip((v-l)/(r-l),0,1)
 return t*t*(3-2*t)
def positive(x,epsilon=.012):return .5*(x+np.sqrt(x*x+epsilon**2))

class Pleats:
 def __init__(self,a):
  self.a=a
  obj=next(o for o in a.mesh if o.name.startswith('Unagi_Body_2'))
  self.obj=obj
  self.bind=transform(array(obj.data.vertices,'co'),asf(obj.matrix_world))
  skirt=[g.name.startswith('Skirt') for g in obj.vertex_groups]
  mask=asf([sum(g.weight for g in v.groups if skirt[g.group]) for v in obj.data.vertices])
  self.index=np.flatnonzero(mask>.011)
  self.strength=smooth(mask[self.index],.02,.69)
  self.v=self.bind[self.index]
  self.x,self.y,self.z=self.v.T
  self.pin=smooth(self.z,.976,.852)*self.strength
  self.weight=smooth(self.z,.92,.522)
  self.axisX=.125+.158*(.9-self.z)
  self.axisY=.099+.077*(.9-self.z)
  self.center=.010*self.weight
  self.fibre=np.arctan2((self.y-self.center)/self.axisY,self.x/self.axisX)
 def prepare(self,u,phase,roll):
  a=self.a
  self.wave=phase
  self.drag=roll
  self.spin=.025*sin(4*phase)+rad(roll)*.49
  self.root=a.matrix(a.key('Pelvis')).to_quaternion()@V((1,0,0))
  self.legs=[]
  for side in 'RL':
   points=[asf(a.loc(a.key(side+' '+b))) for b in ('Thigh','Calf','Foot')]
   self.legs.append(points)
 def adjust(self,o,pts):
  if o!=self.obj:return pts
  q=pts[self.index]
  h=q[:,2]
  axes=[]
  for hip,knee,heel in self.legs:
   s=np.clip((hip[2]-h)/(hip[2]-knee[2]),0,1)
   below=np.clip((knee[2]-h)/(knee[2]-heel[2]),0,.45)
   mid=hip[None,:2]+(knee-hip)[None,:2]*s[:,None]+(heel-knee)[None,:2]*below[:,None]
   axes.append(mid)
  c=(axes[0]+axes[1])*.5
  d=(axes[1]-axes[0])*.5
  # Follow the plane of the hips, with the last third of the garment
  # free to follow a lifted knee. A smooth support radius preserves air.
  turn=math.atan2(self.root.y,self.root.x)
  ca,sa=cos(turn),sin(turn)
  dx=d[:,0]*ca+d[:,1]*sa
  dy=d[:,1]*ca-d[:,0]*sa
  angle=turn+np.arctan2(dy,.038+dx)*.68+self.spin*self.weight
  cs,sn=np.cos(angle),np.sin(angle)
  separation=np.sqrt((d*d).sum(axis=1))
  leg_radius=.055+.026*smooth(self.z,.544,.782)
  rx=self.axisX+positive(separation+leg_radius+.026-self.axisX)
  npin=np.abs(d[:,1]*cs-d[:,0]*sn)
  ry=self.axisY+positive(leg_radius+npin+.028-self.axisY)
  rx+=.032*self.weight
  ry+=.029*self.weight
  # Use the incoming pleat radius to retain the two thicknesses of trim,
  # and distribute the hem's motion instead of stretching the front slit.
  wind=.0045*np.sin(self.fibre*3.+self.wave*4)*self.weight
  xx=self.x*(rx+wind)/self.axisX
  yy=(self.y-self.center)*(ry+wind)/self.axisY
  target=c+np.column_stack([cs*xx-sn*yy,sn*xx+cs*yy])
  target[:,0]+=self.weight*(.005*sin(self.wave*4)-.0009*self.drag)
  q[:,:2]+=self.pin[:,None]*(target-q[:,:2])
  q[:,2]+=.009*self.weight*np.cos(self.fibre*2+self.wave*3)
  pts[self.index]=q
  return pts
 def __call__(self,o,g):
  if o!=self.obj:return
  mat=asf(o.matrix_world)
  pts=np.zeros_like(self.bind)
  pts[g.ids]=transform(g.xyz,mat)
  fixed=self.adjust(o,pts)
  g.xyz=asf(transform(fixed,asf(o.matrix_world.inverted()))[g.ids])
