"""Fixed contacts measured on the two models, in the handle's local frame.
The fitted degrees of freedom are the middle knuckle (mm), hand Euler angles,
base and middle thumb Euler angles, thumb tip flexion and four sets of
flexion / proximal / terminal / fan angles. No bone lengths are changed.
"""
from stage import *

PRESETS={
 'Eldreda':(30.899,-23.3439,1.3602,-12.651,-.8052,17.0968,21.3393,25.772,3.4619,
            -17.2039,18.1804,21.0746,-8.,48.4652,59.4441,40.9565,-13.4416,
            53.2795,55.2642,38.7148,-9.3577,53.5609,54.047,37.628,-.9238,41.773,47.8945,31.1929,6.0704),
 'Lindverne':(31.6492,-20.7127,1.4282,-12.6928,-4.8805,16.5116,
              16.1169,23.3391,-1.9758,-2.9124,16.1428,24.2626,-8.,
              47.2973,58.6497,41.6883,-20.,49.6001,60.0798,45.4519,-16.1497,
              48.4391,58.3043,41.5795,-8.5134,34.8858,52.4328,33.4421,-1.422)
}

def grip(b,center,up,aim,pole,raise_by):
 a=b.a
 k=lambda n:a.key('R '+n)
 x=PRESETS[a.model]
 mid=V((-x[0],x[1],x[2]))*.001
 base=a.pos[k('Finger2')]-a.pos[k('Hand')]
 across=a.pos[k('Finger4')]-a.pos[k('Finger1')]
 normal=-unit(across.cross(base))
 bend=-unit(across)
 coord=fit((0,0,1),(0,-1,0),up,aim)
 hand=rot(*x[3:6])@fit(base,across,(0,-1,0),(0,0,-1))
 offset=coord@(mid-hand@base)
 q=coord@hand
 def local(v):
  r=b.q.inverted()@q@unit(v)
  return (-r.x,-r.y,r.z)
 b.arm(-1,(.45,.36,-.44),.75,pole=pole,hand=local(base),palm=local(normal),
       fan=-.12,world=center+offset,raise_by=raise_by)
 for j,tag in [(6,'Finger0'),(9,'Finger01')]:
  a.turn(k(tag),x[j],-x[j+1],-x[j+2])
 a.place(k('Finger02'),Q(bend,rad(x[12])))
 for j in range(4):
  first,second,third,fan=x[13+4*j:17+4*j]
  name=k('Finger'+str(j+1))
  a.place(name,Q(bend,rad(first))@Q(normal,rad(-fan)))
  a.place(name+'1',Q(bend,rad(second)))
  a.place(name+'2',Q(bend,rad(third)))
 return a.hands['R'][0]-offset

def plant(b,axis,tip,span,aim,weight,raise_by):
 """Resolve a rigid blade about its tip before posing the wrist.
 Project the hand goal onto the elbow's reachable disc. Soft margins
 leave room for elbow flexion and make the transition into a rest C1.
 """
 if weight<=0:return axis
 a=b.a
 k=lambda n:a.key('R '+n)
 a.place(k('Clavicle'),rot(0,raise_by*13,3.24))
 shoulder=a.loc(k('UpperArm'))
 x=PRESETS[a.model]
 base=a.pos[k('Finger2')]-a.pos[k('Hand')]
 across=a.pos[k('Finger4')]-a.pos[k('Finger1')]
 local=V((-x[0],x[1],x[2]))*.001-rot(*x[3:6])@fit(base,across,(0,-1,0),(0,0,-1))@base
 proxy=axis
 for j in range(3):
  offset=fit((0,0,1),(0,-1,0),-proxy,aim)@local
  wrist=tip-span*proxy+offset
  delta=wrist-shoulder
  length=delta.length
  excess=length-.382
  extra=.5*(excess+sqrt(excess**2+.019**2))
  delta.z=0
  proxy=unit(proxy+delta*(extra*length/(max(.01,delta.length_squared)*span)))
 return unit(axis.lerp(proxy,weight))
