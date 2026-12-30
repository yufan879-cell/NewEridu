"""Contact-constrained posing in the bind geometry of each performer.
Coordinates are metres. Forward is -Y, up is +Z. Sides refer to the actor.
"""
from stage import *

def two_bone(p,end,a,b,pole,elastic=False):
 n=unit(end-p);d=clamp((end-p).length,abs(a-b)+.003,a+b-.00025)
 if elastic:
  # Keep the limb just short of locking, with a smooth approach to maximum
  # reach even as the animation guide briefly runs outside the IK sphere.
  radius=(a+b)*float(elastic)
  reach=a+b-radius
  if d>reach:d=reach+radius*(1-math.exp((reach-(end-p).length)/radius))
 l=(d*d+a*a-b*b)/(2*d)
 tangent=pole-n*pole.dot(n)
 if tangent.length<.001:tangent=n.orthogonal()
 j=p+n*l+tangent.normalized()*sqrt(max(0,a*a-l*l))
 return j,p+n*d

def foot(x,y=0,yaw=0,lift=0,point=0,roll=0):
 return (x,y,yaw,lift,point,roll)

def paired(x=0,y=0,yaw=0,width=.07,lead=.02,spread=7):
 return tuple(foot(*(V((x,y,0))+rot(0,0,yaw)@V((s*width,s*lead,0)))[:2],yaw+s*spread) for s in (-1,1))

class Body:
 def __init__(self,a,xyz=(0,0,-.012),pelvis=(0,0,0),chest=(0,0,0),head=(0,0,0),feet=None,knees=None,neck=.37):
  self.a=a
  a.reset();key=a.key
  x,y,z=xyz
  sole=getattr(a,'sole',None)
  if sole:z+=sole.base
  self.q=rot(*chest)
  self.h=rot(*head)
  self.pel=rot(*pelvis)
  self.yaw=pelvis[2]
  targets={}
  if not feet:feet=paired(x,y,pelvis[2],.06*a.scale,0,6)
  # Lock the lower of the two admissible hip heights before bending the legs.
  # During a hop all three tracks rise together. Toe pivots stay on the floor.
  origin=a.pos[key('Pelvis')]
  for j,(s,c) in enumerate(((-1,'R'),(1,'L'))):
   k=lambda b:key(c+' '+b)
   u,m,e=[a.pos[k(t)] for t in ('Thigh','Calf','Foot')]
   f=feet[j]
   tx,ty,yaw,lift,point,roll=f
   knee=knees[j] if knees is not None else yaw
   fq=rot(point,roll,yaw)
   dist=.126*a.scale if point>=0 else -.061*a.scale
   heel=dist*sin(rad(point))-(e.z+.02)*(1-cos(rad(point)))+.036*abs(sin(rad(roll)))
   p=sole.solve(c,f,fq) if sole else V((tx,ty,e.z+lift+heel))
   tx,ty=p.x,p.y
   lengths=((m-u).length,(m-e).length)
   hip=V((x,y,origin.z))+self.pel@(u-origin)
   maxZ=p.z+sqrt(max(.01,(sum(lengths)-.00035)**2-(hip.x-tx)**2-(hip.y-ty)**2))-hip.z
   if getattr(a,'elastic',False):
    # Cubic soft minimum prevents the planted knee from snapping straight.
    jolt=max(.0,.043-abs(z-maxZ))/.043
    z=min(z,maxZ)-.00716*jolt**3
   else:z=min(z,maxZ)
   targets[c]=(p,fq,knee,lengths)
  self.xyz=V((x,y,z));a.place(a.base,Q(),offset=V((x,y+0.-origin.y,z)))
  a.place(key('Pelvis'),self.pel)
  for role,w in [('Spine',.44),('Spine1',.86),('Spine2',1)]:
   # The tiny actor's third spine guide is an offset helper.
   label=key(role)
   q=self.pel.slerp(self.q,w)
   if role=='Spine2' and a.model=='Dracaene':
    a.place(label,q,pivot=a.pos[key('Spine1')]+V((0,0,.075)),absolute=True)
   else:a.place(label,q,absolute=True)
  a.place(key('Neck'),self.q.slerp(self.h,neck),absolute=True)
  a.place(key('Head'),self.h,absolute=True)
  for c,(p,fq,knee,lengths) in targets.items():
   k=lambda b:key(c+' '+b)
   t,m,e=[k(t) for t in ('Thigh','Calf','Foot')]
   org=a.loc(t);front=knee if isinstance(knee,V) else rot(0,0,knee)@V((0,-1,0))
   j,goal=two_bone(org,p,*lengths,front)
   h0=a.pos[m]-a.pos[t];h1=a.pos[e]-a.pos[m]
   q0=fit(h0,(0,-1,0),j-org,front)
   # Preserve the continuous hinge plane when a trailing heel passes 90°.
   q1=(q0@h1).rotation_difference(goal-j)@q0
   if getattr(a,'follow_calf',False):
    # At the top of a tuck, tame roll about the shin without pulling the
    # ankle off its path. The foot resumes its own orientation before contact.
    lift=feet[0 if c=='R' else 1][3]
    relative=(q1.inverted()@fq)
    angle=2*math.acos(clamp(abs(relative.w)))
    k=step(lift,.045,.28)*step(angle,rad(18),rad(43))*.42
    fq=fq.slerp(q1@rot(5),k)
   a.place(t,q0,absolute=True);a.place(m,q1,absolute=True)
   a.place(e,fq,absolute=True)
   for tag,amt in [('Knee_Fix_01',.33),('Knee_Fix_New',.47),('Knee_Fix_02',.76)]:
    a.place(a.skin+c+'_'+tag,q0.slerp(q1,amt),absolute=True)
   a.place(a.skin+c+'_Foot_Fix',q1.slerp(fq,.58),absolute=True)
   a.contacts[c]=(a.loc(e),p)
  if a.model=='Dracaene':self.restore_leg_helpers()
 def restore_leg_helpers(self):
  # Several helper clusters in this FBX are attached to bones on the
  # opposite side. Their bind coordinates and the mirrored vertex weights
  # identify the intended driver. Redirect only this instance's pose.
  a=self.a
  if a.pos[a.skin+'R_Thigh_Shake'].x<0:return
  def follow(n,driver):
   name=a.skin+n
   d=a.matrix(driver)
   a.mount(name,d@a.pos[name],d.to_quaternion())
  for name,driver in (
      ('R_Thigh_Twist02','Pelvis'),('L_Chest','Pelvis'),
      ('L_Pelvis_04','R Thigh'),('L_Knee_Fix_02','R Thigh'),
      ('L_Calf_Adv','L Thigh'),('L_Knee_Fix_New','L Calf'),
      ('L_Knee_Fix_01','L Calf')):
   follow(name,a.key(driver))
  knee=a.loc(a.key('L Calf'))
  upper=a.matrix(a.key('L Thigh')).to_quaternion()
  lower=a.matrix(a.key('L Calf')).to_quaternion()
  for tag,mix in [('R_Thigh_Shake',.33),('L_Thigh_Shake',.47),('L_Calf_Shake',.76)]:
   name=a.skin+tag
   q=upper.slerp(lower,mix)
   a.mount(name,knee+q@(a.pos[name]-a.pos[a.key('L Calf')]),q)
 def shoulder(self,s):
  return self.a.loc(self.a.key(('L' if s>0 else 'R')+' UpperArm'))
 def point(self,relative):
  a=self.a
  first=a.key('Spine1')
  return a.loc(first)+self.q@(V(relative)*a.scale)
 def arm(self,s,reach,curl=.12,twist=0,pole=None,hand=None,palm=None,fan=0,world=None,raise_by=None,index=None):
  """reach is relative to the shoulder, in multiples of the length of the arm.
  Elbow and wrist frames are solved independently. Distribute roll across all
  forearm twist guides to preserve sleeve volume around a closed fist.
  """
  a=self.a;side='L' if s>0 else 'R'
  k=lambda label:a.key(side+' '+label)
  extra=lambda tag:a.skin+side+'_'+tag
  ua,fa,wr,mcp=map(k,('UpperArm','Forearm','Hand','Finger2'))
  x0=a.pos[fa]-a.pos[ua];x1=a.pos[wr]-a.pos[fa]
  total=x0.length+x1.length
  def axes(x):return self.q@V((x[0]*s,-x[1],x[2]))
  if raise_by is None:raise_by=clamp((reach[2]+.3)*.6+max(reach[0],0)*.25,0,.86)
  a.place(k('Clavicle'),rot(0,-s*(raise_by*13),-s*clamp(reach[1]*9,-8,9)))
  sh=a.loc(ua)
  target=V(world) if world is not None else sh+axes(reach)*total
  if pole is None:
   pole=(.51+.6*clamp(-reach[0]),-.33-clamp(-reach[2])*.55,-.95)
  hint=axes(pole)
  j,end=two_bone(sh,target,x0.length,x1.length,hint,elastic=(.081-.048*step(reach[0],.47,.924)) if getattr(a,'elastic',False) else False)
  d0=(j-sh).normalized();d1=(end-j).normalized()
  # Swing the sleeve from rest. Allow part of the upper arm roll implied
  # by the elbow bend, keeping a cap on shoulder rotation near full reach.
  swing=x0.rotation_difference(d0)
  bicep=self.q@x0
  swing=bicep.rotation_difference(d0)@self.q
  forward=V((0,-1,0))
  opening=(d1-d0).length
  q0=swing
  if opening>.12:
   y0=swing@forward;y0-=d0*y0.dot(d0)
   y1=d1-d0*d1.dot(d0)
   alpha=atan2(d0.dot(y0.cross(y1)),y0.dot(y1))
   amount=.57*step(opening,.12,.75)
   q0=Q(d0,clamp(alpha,-1.68,1.68)*amount)@swing
  q1=(q0@x1).rotation_difference(d1)@q0
  if getattr(a,'filtered_arm',None) and hand is not None:
   q0,q1=a.filtered_arm[a.filter_frame,side]
   j=sh+q0@x0;end=j+q1@x1;d1=unit(end-j)
  a.place(ua,q0,absolute=True);a.place(fa,q1,absolute=True)
  a.elbow[side]=j
  # Orientation follows the index-to-little-finger axis instead of a guessed
  # roll in the imported (and differently oriented) hand bone.
  base=a.pos[mcp]-a.pos[wr];across=a.pos[k('Finger4')]-a.pos[k('Finger1')]
  y0=unit(across.cross(base))*s
  axis=unit(axes(hand)) if hand is not None else d1
  q2=(q1@base).rotation_difference(axis)@q1
  if palm is not None:
   normal=axes(palm)
   v=normal-axis*normal.dot(axis);weight=step(v.length,.03,.30)
   if weight>0:q2=q2.slerp(fit(base,y0,axis,normal),weight)
  q2=Q(axis,rad(twist*s))@q2
  if hand is not None and getattr(a,'filter',None):
   q2=a.filter.get((a.filter_frame,side),q2)
   axis=unit(q2@base)
  a.place(wr,q2,absolute=True)
  a.hands[side]=(end,q2,axis,q2@y0,a.loc(mcp))
  unbend=axis.rotation_difference(d1)
  q3=unbend@q2
  tw=(q3@q1.inverted())
  angle=2*atan2(V((tw.x,tw.y,tw.z)).dot(d1),tw.w)
  angle=(angle+pi)%(2*pi)-pi
  if getattr(a,'elastic',False):
   # Cap cloth torsion separately from the hand. The lower sleeve should
   # never invert when the wrist passes the other side of the roll axis.
   angle=atan2(sin(angle),.83+.97*cos(angle))*step(abs(pi-abs(angle)),0,.56)
  for tag,amt in [('ForeArm_Twist01',.09),('ForeArm_Twist02',.36),('ForeArm_Twist03',.73)]:
   a.place(extra(tag),Q(d1,angle*amt)@q1,absolute=True)
  for tag,v in [('Elbow01',.28),('Elbow02',.73)]:
   a.place(extra(tag),q0.slerp(q1,v),absolute=True)
  a.place(extra('Finesse'),q1.slerp(q2,.76),absolute=True)
  bend=unit(across)*s
  for finger in range(1,5):
   curl1=curl if index is None or finger!=1 else index
   amt=clamp(curl1*(.9+.055*finger),-.22,1.0)
   j0=k('Finger'+str(finger))
   q=Q(bend,rad(amt*61.0))@Q(y0,rad(s*(finger-2.34)*(2.1+fan*6.5)))
   a.place(j0,q)
   a.place(j0+'1',Q(bend,rad(amt*81)))
   a.place(j0+'2',Q(bend,rad(amt*47)))
  a.place(k('Finger0'),rot(-10*curl,14*s*curl,25*s*curl))
  a.place(k('Finger01'),Q(bend,rad(23*curl)))
  a.place(k('Finger02'),Q(bend,rad(34*curl)))
  return end
 def drape(self,t,strength=1,wind=0,lean=0,spin=0,period=None):
  a=self.a
  cycle=lambda rate: t*rate if period is None else tau*t/period*max(1,round(rate*period/tau))
  for n in a.names:
   if 'Hair' in n and a.parent[n]==a.key('Head') and (n.endswith('01') or n.endswith('1')):
    p=a.pos[n]
    forward=p.y<0
    factor=(.17 if forward else 1.0)*strength
    a.turn(n,(1.5*sin(cycle(4.2)+4*p.x)-lean*.46+wind*.22)*factor,
        (3.3*sin(cycle(3.2)+7*p.x)+.9*wind)*factor,(-spin+wind*.4)*factor)
 def relax(self,s,x=.15,y=.22,z=-.925):
  self.arm(s,(x,y,z),.2,pole=(.44,-1,-.3),hand=(x*.5,y*.4,-1))

