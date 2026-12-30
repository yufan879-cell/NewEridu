"""Ye's hands. Joint angles are absolute directions in a palm or grip
frame. Convert to local rotations before mixing them with the free pose.
The hilt's actual half extents are 10.812 and 4.994 mm.
"""
from stage import *

TILT=rad(30.)
ROLL=rad(.95)
# Three phalanges per finger, flexion and lateral angle per phalanx.
GRIP=(
 (47.67,-41.15,19.53,-46.62,4.27,10.48),
 (23.02,-1.91,110.08,1.96,172.25,-1.07),
 (40.35,2.2,119.,1.,191.,0.),
 (47.57,6.94,121.,4.,180.,1.),
 (44.55,8.83,108.84,-2.,170.,-2.))
def handframe(a,side):
 k=lambda label:a.pos[a.key(side+' '+label)]
 sign=1 if side=='L' else -1
 x=unit(k('Finger2')-k('Hand'))
 z=unit(k('Finger4')-k('Finger1'))
 y=unit(z.cross(x))*sign
 z=unit(x.cross(y))*sign
 return M((x,y,z))

def joint_frame(x):
 y=unit(V((0,0,1)).cross(x))
 return M((x,y,x.cross(y))).transposed()

def digits(a,side,angles,frame):
 result=[]
 for f,line in enumerate(angles):
  names=[a.key(side+' Finger'+str(f)+suffix) for suffix in ('','1','2')]
  p=[a.pos[name] for name in names]
  previous=Q()
  for i,name in enumerate(names):
   j=min(1,i)
   src=unit(frame@(p[j+1]-p[j]))
   t,r=map(rad,line[i*2:i*2+2])
   dest=V((cos(t)*cos(r),sin(t)*cos(r),sin(r)))
   # Carry the nail normal with each joint, controlling twist even when
   # a fingertip is nearly antiparallel to the rest direction.
   q=(frame.transposed()@joint_frame(dest)@joint_frame(src).transposed()@frame).to_quaternion()
   result.append((name,previous.inverted()@q))
   previous=q
 return result

def grip(a,point,normal):
 if not hasattr(a,'sword_digits'):
  x=V((cos(TILT),0,sin(TILT)))
  y=V((0,1,0))
  z=V((-sin(TILT),0,cos(TILT)))
  g=M((x*cos(ROLL)+y*sin(ROLL),y*cos(ROLL)-x*sin(ROLL),z))
  a.sword_digits=digits(a,'R',GRIP,g@handframe(a,'R'))
 for key,q in a.sword_digits:a.place(key,q)
 wr,_,axis,inside,_=a.hands['R']
 return wr+axis*.06486+inside*.02505,Q(point,ROLL)@fit((0,0,-1),(0,-1,0),point,normal)

