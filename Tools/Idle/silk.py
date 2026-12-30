"""Trails of Ink. Shoulder, hanging panels, weighted hems, and lace.
The wide panels are sewn behind the fitted sleeves. We resolve the cloth
in 3D, before projection, so that a turn can hide either face of a panel.
"""
from stage import *
from dynamics import Timing,filter_rotations

# Signed lateral sweep of the signalling sleeve. A fold travels down the
# panel at each of the three upward flicks. The clasp and black tab lag.
WAVE=Track([
 (0,0,0,0),(8,0,0,0),(11,.03,.03,-7),(13,.35,.09,-16),
 (15,.8,.68,-24),(16.7,.93,1,8),(18.2,.78,.45,34),(20.3,.97,.14,7),
 (22.5,.64,.07,-13),(24.6,.54,.15,-22),(27,.34,.18,3),
 (29.5,.31,.07,16),(31.8,.34,.02,7),(34.2,.60,.16,-11),
 (36.8,.22,.074,1),(41,.23,.02,6),(47,.21,.01,-3),(54,.24,.02,6),
 (59,.42,.04,-4),(63.3,.72,.06,-7),(67,.59,.11,5),(70,.52,.13,8),
 (74,.78,.07,-1),(80,.86,.05,-6),(86,.79,.09,9),(91,.81,.13,-3),
 (98,.76,.035,4),(104,.79,.087,3),(109,.74,.053,-2),(114,.79,.124,8),
 (119,.77,.095,5),(126,.68,.061,-3),(133,.56,.046,-11),(143,.41,.033,3),
 (147,.28,-.05,7),(149.8,.54,-.11,-13),(152.4,.93,.34,7),(154.4,.99,.57,23),
 (156,.79,.23,1),(159,.18,-.13,-24),(161,-.01,-.04,-11),
 (164,-.03,.04,6),(169,.004,-.01,-2),(174,0,0,0),(177,0,0,0)],loop=177)

class Silk(Timing):
 def __init__(self,a,motion):
  super().__init__(14.16,50)
  v=np.asarray(motion)
  x,z,bank,yaw,ch,hips=v.T
  angles=np.asarray([WAVE(t*12.5) for t in self.t])
  self.cloth=[]
  for j in range(5):
   t=j/4
   push=self.spring(angles,3.6-2.03*t,.79-.225*t)
   push=self.average(push,.028,-.042)
   breeze=np.sin(tau*(6*self.t/14.16-.27*t))
   spin=self.spring(ch,2.7-1.55*t,.641)-ch
   swing=self.spring(x,1.91-.83*t,.66)-x
   self.cloth.append(np.column_stack([push,spin,breeze,swing]))
  self.hip=self.spring(yaw,2.75,.55)-yaw
  self.lace=self.spring(bank,2.17,.54)-bank
  self.lift=self.spring(z,3.4,.52)-z
  # Smooth the heavy cuff over a longer arc than the shoulder. Bake
  # absolute rotations, not vertex positions, to retain panel length.
  self.panels={}
  for s,c in [(1,'L'),(-1,'R')]:
   bones=[f'Ctr_{c}_SleeveB_{j:02d}' for j in range(1,7)]
   for j,name in enumerate(bones[:-1]):
    track=[]
    for i,t in enumerate(self.t):
     u=t*12.5
     phase=tau*u/177
     track.append(self.panel(a,bones,name,s,j,i,u,phase,ch[i],hips[i]))
    self.panels[name]=filter_rotations(track,14,1.32+.581*j,.08*j) if s>0 else track
 def panel(self,a,bones,name,s,j,i,u,phase,ch,hips):
  sweep,flip,roll,spin,air,lag=self.cloth[j][i]
  lag=clamp(lag,-.029,.029)
  if s<0:
   shift=peak(u-1.24*j,14.3,5.3,8.4)+peak(u-1.13*j,155,6,6)
   sweep=.24*hips+.45*shift
   flip=.13*shift
   roll=3*air+11*shift-12*hips+10*peak(u,84,7,12)
  # Angles along the centre line, in the turning frame of the chest.
  # Keep the upper panel behind the biceps, then let the edge roll in.
  out=[14,8,5,3,-2][j]+sweep*[32,29,21,18,15][j]
  back=[36,24,10,6,2][j]+flip*[4,9,23,2,-23][j]
  out+=flip*[15,20,-4,-27,-54][j]
  if s<0:
   out-=hips*[19,26,20,15,12][j]
   back+=3.3*(1-hips)
   back+=hips*[27,12,-8,-19,-4][j]
   back-=6*(1-hips)*(j>0)
   back+=peak(u,12.45,3.7,3.53)*[0,13,20,13,-2][j]
   back-=peak(u,143,11,6)*[0,9,12,6,1][j]
  else:
   back-=sweep*[4,13,20,18,9][j]
   small=pulse(u,22,28,55,64)
   back+=small*[2,7,10,7,2][j]
   out-=small*[4,11,11,5,5][j]
   flick=peak(u,16.03+.18*j,3.6+.19*j,2.49)
   lift=peak(u,20.21+.2*j,2.61,3.14)
   out=mix(out,[65,76,45,-18,-45][j],flick)
   back=mix(back,[16,-13,-18,-27,-12][j],flick)
   out=mix(out,[54,52,47,72,89][j],.97*lift)
   back=mix(back,[12,-5,16,56,87][j],.85*lift)
   out+=13*peak(u,154.7+.21*j,2.8,3.8)
   if j>0:out+=3.2*pulse(u,59,68,117,133)
   roll+=22*flick-31*lift
  out+=s*lag*63+air*.81
  back+=1.6*cos(phase*5+.33*s-.54*j)
  heading=ch+.65*spin
  world=rot(0,0,heading)
  direction=world@rot(back,-s*out,0)@V((0,0,-1))
  edge=rot(0,0,heading+s*(roll*(.16+.2*j)-6+1.43*air))@V((s,0,0))
  # Parallel-transport the cross direction through the high fling.
  # Projecting a fixed horizontal vector onto an almost horizontal
  # tangent would spin the cuff by a large angle in a single frame.
  if s>0:
   transport=V((0,0,-1)).rotation_difference(direction)
   edge=edge.lerp(transport@edge,pulse(u,11,14.7,22.25,26.4)+.92*pulse(u,149,152,155,158.5))
  orig=a.pos[bones[j+1]]-a.pos[name]
  shape=fit(orig,V((s,-.4,.09)),direction,edge)
  return shape
 def apply(self,a,u,ch,hips):
  i=a.filter_frame
  phase=tau*u/177
  for s,c in [(1,'L'),(-1,'R')]:
   root='Skn_'+c+'_Sleeve_S'
   bones=[f'Ctr_{c}_SleeveB_{j:02d}' for j in range(1,7)]
   upper=a.matrix(a.key(c+' UpperArm')).to_quaternion()
   # The first binding is at the rear seam. Follow the arm at the join
   # and keep a little ease as it rotates under the shoulder plate.
   q=rot(0,0,ch)
   # Ease at the join keeps the two layers separate as the elbow closes.
   relief=upper@V((0,.041+(.012*hips if s<0 else 0),0))
   if s<0:
    relief=relief.lerp(q@V((.012,.068,.004)),.68*hips)
   a.place(root,upper.slerp(q,.24 if s>0 else .16),offset=upper.inverted()@relief,absolute=True)
   for j,name in enumerate(bones[:-1]):
    shape=self.panels[name][i]
    a.place(name,shape,absolute=True)
   # The outer satin follows the pelvis. Ripple across the lace in a
   # separate phase, leaving waist and the metal fastening fully pinned.
   spin=self.hip[i];wobble=self.lace[i]
   wind=1.7*peak(u,19,8,14)+1.63*peak(u,154,7,9)
   for j,angle in enumerate([5,31,64,97,141,161,163,174,9],1):
    theta=rad(angle)*s
    arc=phase*5+2.8*theta
    swell=1.86+.74*sin(arc)+.59*sin(phase*3+theta)+wind
    swell+=s*.53*wobble+.14*s*spin+229*self.lift[i]
    factor=.42 if j in (1,6) else .78 if j==9 else 1.45
    a.turn(f'Skn_{c}_SkirtPf_{j:02d}',-cos(theta)*swell*factor,
           -sin(theta)*swell*factor,(.39*spin+.97*cos(arc))*factor)

