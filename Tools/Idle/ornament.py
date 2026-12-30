"""Small, separately shaded 3-D props and narrow light trails for each shot."""
from stage import *

class Details:
 def __init__(self,pal):
  self.pal=pal;self.v=[];self.n=[];self.f=[];self.ink=[]
 def tri(self,points,color,k=5,normals=None):
  p,q,r=map(V,points)
  face=(q-p).cross(r-p)
  if face.length<1.e-10:return
  j=len(self.v)
  self.v.extend([p,q,r])
  self.f.append([j,j+1,j+2])
  self.n.extend(normals if normals is not None else [face.normalized()]*3)
  self.ink.append(self.pal.color(color,k))
 def panel(self,pts,color,k=5):
  for i in range(1,len(pts)-1):self.tri((pts[0],pts[i],pts[i+1]),color,k)
 def shape(self,polygon,depth,color,k=5):
  # Convex contour on XZ; ordered boundary points in the front plane.
  p=[V(x) for x in polygon];q=[x+V((0,depth,0)) for x in p]
  self.panel(p,color,k);self.panel(q,color,k)
  for i in range(len(p)):
   self.panel((p[i],q[i],q[i-1],p[i-1]),color,k)
 def box(self,center,size,color,k=5):
  x,y,z=center;w,d,h=V(size)*.5
  self.shape([(x-w,y-d,z-h),(x-w,y-d,z+h),(x+w,y-d,z+h),(x+w,y-d,z-h)],d*2,color,k)
 def crystal(self,center,size,color,k=5):
  x,y,z=center;w,d,h=V(size)*.5
  side=[(x-w,y,z),(x,y-d,z),(x+w,y,z),(x,y+d,z)]
  for i in range(4):
   for s in (1,-1):self.tri((side[i-1],side[i],(x,y,z+h*s)),color,k)
 def wire(self,points,thickness,color,k=6,toward=(0,-1,0)):
  p=list(map(V,points));axis=V(toward)
  for i,r in enumerate(p):
   direction=p[min(len(p)-1,i+1)]-p[max(0,i-1)]
   width=(thickness[i] if isinstance(thickness,(tuple,list,np.ndarray)) else thickness)*.5
   d=direction.cross(axis).normalized()*width
   if i>0:self.panel((lastL,r-d,r+d,lastR),color,k)
   lastL=r-d;lastR=r+d
 def show(self,transform=None):
  if self.v:Geometry(self.v,self.n,np.zeros((len(self.v),2)),self.f,self.ink).show(transform)

def spark(camera,p,r,amount,cold=0xff78b3,tip=0xfffbed):
 if amount>.002:
  camera.light(p,1.8*r,.39*amount,cold)
  camera.light(p,r,amount,tip,True)
def dust(camera,t,period,count=12,color=0xfad6bd,glow=0xff9e9e,
         width=.49,low=.21,height=1.16,offset=0.,depth=.42):
 for i in range(count):
  u=(t*(3 if i%2 else 2)/period+.381966*i)%1
  strength=sin(pi*u)**3
  p=(offset+width*(.81*sin(i*4.28)+.19*cos(u*tau+i)),depth,low+height*((i*.417)%1)+.18*(u-.5))
  r=.019 if i%3 else .033
  camera.light(p,r*1.96,.16*strength,glow,False,1)
  camera.light(p,r,strength*.89,color,True,1)
