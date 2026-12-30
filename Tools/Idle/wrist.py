"""Soft wrist stops in the actual forearm frame, before temporal filtering."""
from stage import *

def arc(fore,guide,rest=24,limit=43):
 fore=unit(fore)
 guide=unit(guide)
 theta=deg(fore.angle(guide))
 if theta<=rest:return guide
 bound=rest+(limit-rest)*math.tanh((theta-rest)/(limit-rest))
 return fore.slerp(guide,bound/theta)

def constrain(b,s,reach,curl,pole,hand,palm,rest=24,limit=43,amount=1.,**options):
 # Keep the shoulder and wrist endpoints, advancing the elbow first. Use
 # the minimum rotation on the hand to keep its existing roll and grip.
 if amount>0:
  a=b.a
  c='R' if s<0 else 'L'
  b.arm(s,reach,curl,pole=pole,**options)
  line=unit(a.hands[c][0]-a.elbow[c])
  def world(u):return b.q@V((u[0]*s,-u[1],u[2]))
  def local(v):
   w=b.q.inverted()@v
   return V((w.x*s,-w.y,w.z))
  guide=unit(world(hand))
  dest=guide.slerp(arc(line,guide,rest,limit),amount)
  palm=local(guide.rotation_difference(dest)@world(palm))
  hand=local(dest)
 b.arm(s,reach,curl,pole=pole,hand=hand,palm=palm,**options)


def wrap_grip(a,c,centre,line,radius,strength=.982):
 """Fit the digital arches to a real cylinder. Preserve each phalanx length.
 The centre line is measured in the prop's posed frame. For the proximal
 and middle phalanx intersect a reach sphere and offset grip cylinder.
 Pick the branch on the curled side; soften the distal hinge afterwards.
 """
 axis=unit(line)
 hand,q,tangent,inside,knuckle=a.hands[c]
 # Orient all four curls alike, independently of the end chosen as tip.
 if axis.cross(-inside).dot(tangent)<0:axis=-axis
 maxmiss=0.
 for finger in range(1,5):
  tag=a.key(c+' Finger'+str(finger))
  z=(finger-2.3)*.0009
  anchors=[tag,tag+'1',tag+'2']
  for n in range(2):
   joint,nxt=anchors[n:n+2]
   r0=a.loc(joint)-centre
   r0-=axis*r0.dot(axis)
   local=a.pos[nxt]-a.pos[joint]
   dist=max(.0001,r0.length)
   # Distal joints rest a fraction closer than the first knuckles.
   offset=radius+(.0087 if n==0 else .0067)+(.002 if finger==1 else 0)-z
   length=local.length
   # Solve the chord while resisting motion along the axis, particularly
   # when the wrist reaches the stop and the grip axis tilts in the palm.
   sweep=clamp((dist**2+length**2-offset**2)/(2*dist*length),-.26,.913)
   normal=unit(r0)
   target=unit(-normal*sweep+axis.cross(normal)*sqrt(1-sweep**2))
   before=a.matrix(joint).to_quaternion()
   actual=unit(before@local)
   delta=actual.rotation_difference(target)
   weight=strength*(.94 if finger==1 else 1.)*(.96 if n else 1)
   correction=Q().slerp(delta,weight*min(1.,rad(57 if n else 48)/max(.001,delta.angle)))
   a.place(joint,correction@before,absolute=True)
   r1=a.loc(nxt)-centre
   error=abs((r1-axis*r1.dot(axis)).length-offset)
   maxmiss=max(maxmiss,error)
  p=anchors[-1]
  a.place(p,Q(axis,rad(44 if finger==1 else 52))@a.matrix(anchors[-2]).to_quaternion(),absolute=True)
 a.grip_error={c:round(maxmiss,6)}

 # Bring the thumb down last. Oppose the forefinger on the near flank
 # of the handle; the plane of the palm limits the thumb base.
 from rig import two_bone
 thumb=a.key(c+' Finger0');index=a.loc(a.key(c+' Finger1'))
 d=axis if (index-centre).dot(axis)>0 else -axis
 root=a.loc(thumb)
 
 shaft=tangent-d*tangent.dot(d)
 shaft=unit(-shaft+.29*inside)
 target=centre+.021*d+(radius+.0095)*shaft
 l0=a.pos[thumb+'1']-a.pos[thumb];l1=a.pos[thumb+'2']-a.pos[thumb+'1']
 pole=unit(d*2+inside)
 m,tip=two_bone(root,target,l0.length,l1.length,pole)
 for tag,ref,guide,cap in ((thumb,l0,m-root,30),(thumb+'1',l1,tip-m,41),(thumb+'2',l1,-.46*d+.69*inside+.29*tangent,42)):
  prev=a.matrix(tag).to_quaternion()
  turn=(prev@ref).rotation_difference(unit(guide))
  a.place(tag,Q().slerp(turn,min(.87,rad(cap)/max(.001,turn.angle)))@prev,absolute=True)

