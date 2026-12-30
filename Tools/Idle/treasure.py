"""A little brass orrery. An original interpretation of the three walkers'
city event, using their own local skeletons. The moving presentation hand
is the physical origin of the keepsake, including the tilt of the dial.
"""
from outing import *
from rig import Body,foot
from ornament import dust,spark
from sunbringer import small_parts,mid_parts,capes
from sole import Support
from dynamics import filter_rotations
DURATION=12.0
COUNT=600

class Dial(Atelier):
 def __init__(self,a):
  original=a.outfit
  super().__init__(a);a.outfit=original
  brass=self.c(0xe3982b,5);edge=self.c(0xffdf81,5);dark=self.c(0x784331)
  light=self.c(0xffffbb,6);coral=self.c(0xd55239,5);blue=self.c(0x203154)
  b='@body'
  # Foot with a dentil rim, enamellled night dial and two nested stars.
  self.lathe([(0,38,30),(4,49,35),(11,49,35),(16,44,32),(22,38,26),(37,26,23)],shells([edge,brass,dark,edge,brass]),b)
  for j in range(14):
   t=tau*j/14
   self.ball((47*sin(t),-34*cos(t),9),(4,4,5),edge,b,9,6)
  q=basis(rot(90,0,0))
  self.lathe([(-23,39,39),(-18,48,48),(-14,54,54),(-5,59,59),(12,59,59),(17,55,55),(20,52,52),(23,47,47),(23,1,1)],shells([brass,brass,edge,brass,edge,brass,dark,blue]),b,N=54,origin=(0,0,71),axes=q)
  for j in range(12):
   t=j*tau/12
   self.ball((42*sin(t),-24,71+42*cos(t)),(2.8,2.2,4 if j%3 else 6),edge,b,8,6,basis(rot(0,deg(t),0)))
  badge(self,(0,-26.4,71),31,brass,edge,light,'@star',count=4,notch=.35)
  self.ball((0,-36,71),7.3,coral,b,12,8)
  for s in (-1,1):
   self.ball((s*43,-2,45),(22,12,10),brass,b,18,9,basis(rot(0,-32*s,0)))
   p=asf((s*21,0,119));r=basis(rot(-5,18*s,0))
   tip='@ear'+str(s)
   self.lathe([(-3,8,6),(9,12,8),(27,15,8),(39,13,7),(54,5,3),(59,1,.5)],shells([brass,edge,brass,edge,edge]),tip,24,origin=p,axes=r)
   self.ball(p+r@asf((0,-6,29)),(7,4.4,22),coral,tip,15,8,axes=r)
   # Winder on the left side.
   self.ball((s*63,0,76),(11,8,9),edge,b,14,8)
  self.cord([(-67,0,76),(-82,0,76)],4,brass,b,8)
  for s in (-1,1):
   self.cord([(-80+10*cos(u),0,76+s*11+10*sin(u)) for u in np.linspace(0,tau,23)],3.8,edge,'@key',8,closed=True)
  self.finish()
 def seat(self,a,cam):
  """Set the heavy brass foot on the actual upturned, skinned fingers.
  The height comes from the tilted foot itself. It is independent of camera
  scale, the glint and the ears, and identical on single-frame reshoots.
  """
  from surface import Surface,BVHTree
  a.visible_checks=True
  palm=Surface(a,lambda tag,b,x,y,z:'L Hand' in b or 'L Finger' in b,
               lambda name:'Body' in name)
  self.heights=np.zeros(COUNT)
  faces=self.g.faces
  faces=faces[(self.rest[faces,2]<.042).all(axis=1)]
  ids=np.unique(faces);order=np.searchsorted(ids,faces).tolist()
  for i in range(53,499):
   t=i/50
   live=pulse(t,1.07,1.53,9.42,9.96)
   if live<.001:continue
   cam.sparks=[];cam.streaks=[]
   a.filter_frame=i
   offer(a,cam,t)
   mat=self.perform(cam,t,a,0)
   palm.sample({},bpy.context.evaluated_depsgraph_get(),True)
   pts=transform(self.rest[ids],asf(self.springs['@body']))
   normal=asf(mat.to_3x3()@V((0,0,1)))
   def touch(delta):
    other=BVHTree.FromPolygons((pts+delta*normal).tolist(),order,all_triangles=True)
    return bool(other.overlap(palm.tree))
   lo,hi=-.011,.062
   # Sweep the disk downwards. An overhanging thumb can leave an air
   # pocket under the fingertips, especially as the keepsake first unfolds.
   for gap in (.045,.035,.025,.016,.009,.003,-.003,-.009,-.016):
    if touch(gap):
     lo=gap;break
    hi=gap
   else:lo=hi
   for _ in range(7):
    gap=(lo+hi)*.5
    if touch(gap):lo=gap
    else:hi=gap
   self.heights[i]=hi+.00048
  # Ease only the leading edge of a contact. Never smooth down into a finger.
  self.heights=np.max([np.roll(self.heights,j)-.00076*j*j for j in range(-7,8)],axis=0)
 def perform(self,cam,t,a,light):
  live=pulse(t,1.07,1.53,9.42,9.96)
  if live<.001:return None
  palm,q,axis,inside,root=a.hands['L']
  p=palm+axis*.071+inside*.019
  drift=peak(t,3.45,.37,.59)-peak(t,5.06,.64,.7)+peak(t,7.52,.63,.85)
  turn=Q().slerp(V((0,0,1)).rotation_difference(inside),.58)
  turn=turn@rot(-7-4*drift,4*drift,6+18*drift+7*sin(t*4.1))
  # Keep the brass foot on the palm. The glint opens from under the
  # thumb. No scale is applied to any of the actors.
  if hasattr(self,'heights'):p+=turn@V((0,0,float(self.heights[a.filter_frame])))
  self.position=p
  m=affine(p,turn)
  self.springs['@body']=m
  start=step(t,4.84,5.48)
  buzz=pulse(t,5.07,5.4,7.66,8.94)
  for s in (-1,1):
   self.pin('@ear'+str(s),'@body',(21*s,0,119),rot(4*cos(t*13.3+s)*buzz, s*((1-live)*43+14*buzz*sin(14*t+.8*s)),1.6))
  self.pin('@star','@body',(0,-25,71),rot(0,start*78+234*step(t,5.33,8.95)+4*sin(t*8.14),0))
  self.pin('@key','@body',(-79,0,76),rot(start*369+113*step(t,5.4,7),0,0))
  # A thin gold rim is illuminated before the dial is fully visible.
  if live<1:
   # Unfold the ornament in its own local space. Mobile fingers
   # stay visible all the way through both appearances.
   for key,q0 in list(self.springs.items()):
    self.springs[key]=affine(p,Q(),.25+.75*live,p)@q0
  if not getattr(self,'study',False):self.show()
  pos=m@V((0,-.045,.073))
  cam.light(pos,.072+.083*buzz,.31*light+1-live,0xffca44)
  cam.light(pos,.056,.77*light+.26*buzz+.06,0xfff7be,True)
  if buzz>.001:
   for j in range(18):
    t0=(.85*t+.61791*j)%1
    az=j*5.1+t0*1.4;radial=sin(pi*(t0*.58))*(.12+.037*(j%5))
    v=(radial*cos(az),.5*radial*sin(az),.077*t0+.137*sin(t0*pi*.75))
    v=pos+V(v)
    amp=sin(pi*t0)**2*buzz
    spark(cam,v,.012+.007*(j%4),amp,0xffb33b,0xfffacb)
  return m

# Wrist path in world metres. The longer pauses are not frozen. Small
# weight transfers, alternating breaths and responses are superimposed.
DISPLAY=Track([
 (0,-.36,-.159,.863),(.6,-.356,-.177,.849),(.97,-.39,-.219,.931),
 (1.26,-.31,-.283,1.067),(1.74,-.165,-.34,1.178),(2.10,-.139,-.344,1.113),
 (2.63,-.119,-.329,1.134),(3.14,-.098,-.314,1.109),(3.56,-.084,-.311,1.128),
 (4.39,-.073,-.317,1.085),(4.73,-.085,-.303,1.08),(5.08,-.079,-.309,1.071),
 (5.34,-.085,-.316,1.048),(5.78,-.11,-.344,1.169),(6.11,-.139,-.343,1.141),
 (6.63,-.123,-.357,1.145),(7.39,-.09,-.311,1.095),(7.86,-.073,-.31,1.101),
 (8.56,-.108,-.329,1.119),(9,-.138,-.341,1.166),(9.32,-.202,-.368,1.114),
 (9.64,-.301,-.343,.979),(10.1,-.401,-.147,.902),(10.64,-.348,-.159,.891),
 (11.3,-.344,-.153,.873),(12,-.36,-.159,.863)],loop=12)

def lids(t,times):
 return max(peak(t,m,.074,.115) for m in times)
def aim(b,s,reach,world,direction,normal,curl=.23,pole=None,joint=None,fan=.18,raise_by=None):
 def local(v):
  w=b.q.inverted()@V(v)
  return (s*w.x,-w.y,w.z)
 return b.arm(s,reach,curl,pole=pole,world=world,hand=local(direction),palm=local(normal),fan=fan,index=joint,raise_by=raise_by)
def offer(a,cam,t):
 ph=tau*t/DURATION
 show=pulse(t,.81,1.97,9.12,10.45)
 notice=peak(t,2.1,.51,.81)+.5*peak(t,5.54,.28,.57)
 twist=pulse(t,3.86,4.51,5.3,5.84)
 bow=peak(t,3.4,.63,.55)+.68*peak(t,7.87,.86,.58)
 tick=pulse(t,5.45,5.88,7.63,8.18)
 laugh=peak(t,6.75,.38,.82)+.8*peak(t,9.21,.35,.34)
 settle=sin(4*ph+.8)
 x=-.526+.064*show+.009*settle+.021*bow-.015*tick
 lean=2.96*show+6.1*bow-3.8*laugh
 tilt=12*show+12.1*bow-10*notice+3.6*settle
 look=12+37*show+13*notice+25.5*twist-26*peak(t,6.46,.53,.73)
 b=Body(a,(x,-.012+.011*sin(3*ph),-.013+.0032*settle-.021*notice-.014*twist),
  (0,-3+6*show,9+7*show),(lean,3.4*show+2.1*settle,13+23*show+3.8*bow),
  (tilt,4.6*sin(5*ph)+8*notice-7*twist,look),
  (foot(-.657,-.087,-9),foot(-.393,.047,32)))
 dest=V(DISPLAY(t));dest.x+=.0042*settle;dest.z+=.0035*cos(7*ph)
 ease_out=1-pulse(t,.66,1.35,9.54,10.47)
 dest+=V((.054,-.113,.026))*ease_out
 act=pulse(t,.74,1.48,9.44,10.36)
 direct=V((-.03,-.24,-1)).lerp(V((1,-.31,.073+.052*settle)),act)
 inward=V((-1,.31,.04)).lerp(V((.01,-.004,1)),act)+V((.22,-.93,.07))*sin(pi*act)
 aim(b,1,(.45,.47,-.32),dest,direct,inward,.196-.081*show+.103*twist,pole=(.34,-.9+.51*pulse(t,3.48,4.44,5.36,6.05),-1),fan=.14)
 # She covers the surprise with her other hand, then draws it to her
 # collar and rests on her hip while her sisters examine the gift.
 cover=pulse(t,.43,1.34,1.47,2.13)+pulse(t,8.85,9.63,9.94,10.58)
 proud=pulse(t,1.93,2.62,8.7,9.13)
 hand=V((x-.265,-.19,.872)).lerp(V((x-.188,-.165,1.002+.023*settle)),proud)
 hand=hand.lerp(dest+V((-.116,-.068,.116)),cover)
 hand+=V((-.012,-.058,.015))*sin(pi*cover)
 pose=V((.33,-.7,-1)).lerp(V((.76,-.49,-.47)),proud).lerp(V((.91,-.08,.25)),cover)
 inward=V((.87,.3,.02)).lerp(V((.54,.78,0)),proud).lerp(V((0,.31,-1)),cover)
 aim(b,-1,(.21,.33,-.52),hand,pose,inward,.23-.1*cover,pole=(.91,-.52,-.23),joint=.14)
 mid_parts(b,ph,5*sin(7*ph)+12*show,4*settle+5*notice,6.4*bow)
 a.face(max(lids(t,[.41,1.3,2.87,4.2,5.29,7.24,8.61,9.66,11.4]),laugh*.88),.35+.19*show+.36*laugh,.035+.24*notice+.21*laugh+.08*twist,0,.08+.19*notice,0,
  (4.2*act+2.6*cos(7*ph),3.1*act+6.5*bow),.064+.18*laugh)
 return b

def examine(a,cam,t,position):
 ph=tau*t/DURATION
 near=pulse(t,.77,2.56,8.96,10.65)
 turn=pulse(t,.29,1.24,9.63,10.82)
 bend=pulse(t,1.43,2.86,8.64,9.83)
 reach=pulse(t,3.47,4.62,5.21,5.96)
 wind=peak(t,4.97,.34,.4)
 surprise=peak(t,5.63,.34,.62)
 smile=peak(t,6.17,.38,.56)+.69*peak(t,8.92,.52,.54)
 nod=peak(t,2.61,.32,.41)+.85*peak(t,7.12,.26,.48)+.64*peak(t,7.76,.24,.41)
 right=pulse(t,5.73,6.47,7.42,7.98)
 left=pulse(t,.44,.98,1.94,2.46)+pulse(t,8.3,9.27,9.51,10.62)
 breath=sin(4*ph+1.46)
 x=.041-.018*near+.018*sin(3*ph)+.016*right
 y=.12-.023*near+.012*breath
 z=-.012-.029*bend-.016*reach-.023*nod+.0047*breath+.031*surprise
 yaw=-5-13.5*turn+32*right-12.5*reach
 ch=1+16.8*bend+5.64*reach-8.3*surprise+5.6*nod
 tip=1.9*breath-4.51*reach+4.8*right
 hy=-8-39*left+51*right-12.2*turn+3*sin(3*ph)-5.3*reach
 b=Body(a,(x,y,z),(0,1.67*breath,-1-5.4*turn),
       (ch,tip,yaw),(4+22*bend+4*left+8.51*reach+8.1*nod-9*surprise,3*sin(3*ph)+4*left-6.6*right,hy),
       (foot(-.114,.013,-15),foot(.152,.181,18)))
 base=V((x-.214,y-.103,.988+.016*breath))
 pause=V((x-.168,y-.141,1.08+.023*breath))
 arm=base.lerp(pause,near)
 # The index finger traces the wind-up key with the rest of the hand
 # partly closed. Contact moves in a small arc, never across the face.
 key=position@V((-.080,-.01,.076)) if position else V((-.1,-.34,1.19))
 axis=unit((.24+.22*wind,-1,-.46-.36*wind))
 focus=key-axis*.151+V((-.022+.008*wind,.029,.026-.009*wind))
 # Lead with the knuckles, over the other performer's fur wristband.
 # Lift the elbow before bending the wrist towards the little brass key.
 arm=arm.lerp(focus,reach)+V((.019,-.031,.103))*sin(pi*reach)
 press=peak(t,4.816,.258,.218)
 arm+=V((.001,-.0216,-.0098))*(.86*press)
 tangent=V((.16,-.19,-1)).lerp(axis,reach)
 palm=V((1,.21,-.11)).lerp(V((.83,.3,-.5)),reach)
 aim(b,-1,(.16,.35,-.63),arm,tangent,palm,.17+.36*reach,pole=(.66-.46*reach,-.66,-.48),fan=.089,joint=.13-.116*reach)
 respond=pulse(t,5.49,6.34,7.95,8.74)
 hand=V((x+.262+.01*near,y-.124,.996+.009*breath))
 hand=hand.lerp(V((x+.155,y-.238,1.246+.049*nod)),respond)
 axis=V((.17,-.055,-1)).lerp(V((-.57,-.43,.72)),respond)
 palm=V((-1,.13,.17)).lerp(V((-.09,.89,.13)),respond)
 aim(b,1,(.24,.21,-.74),hand,axis,palm,.19-.052*respond,pole=(.85,-.65,-1),fan=.17+.36*respond)
 capes(b,t*210/DURATION,ph,ch,near)
 blink=lids(t,[.26,1.19,2.65,3.84,5.46,6.81,8.25,9.37,10.56,11.73])
 a.face(max(blink,.83*smile),.145+.22*bend+.31*smile,.047+.14*nod+.16*surprise+.12*right+.1*smile,
        0,.065+.13*reach+.21*surprise,.021*reach,
        (-5*left+3.3*right-3.7*reach+2.13*sin(6*ph),7.6*bend+1.34*breath),.089+.13*smile)

def delight(a,cam,t,position):
 ph=tau*t/DURATION
 engage=pulse(t,1.29,2.69,8.97,10.61)
 wave=pulse(t,1.48,2.09,3.14,3.84)
 look=pulse(t,.57,1.37,9.37,10.29)
 left=pulse(t,2.19,2.61,9.51,9.97)
 right=pulse(t,2.59,3.07,9.05,9.51)
 tuck=pulse(t,3.25,4.16,4.89,5.78)
 light=peak(t,5.66,.37,.43)
 hop=peak(t,5.97,.237,.24)+.58*peak(t,6.48,.19,.196)
 squash=peak(t,5.69,.19,.13)+.68*peak(t,6.215,.09,.14)+.53*peak(t,6.71,.09,.18)
 clap=pulse(t,5.44,5.83,6.82,7.42)
 close=peak(t,5.94,.18,.22)+peak(t,6.41,.16,.24)+peak(t,6.86,.16,.17)
 stretch=pulse(t,7.14,7.81,8.47,9.32)
 back=peak(t,8.74,.23,.59)
 breathe=sin(ph*5-.79)
 px=.64-.089*left-.069*right+.015*breathe-.022*tuck-.052*stretch
 py=-.084-.12*engage+.011*sin(ph*3)
 lift=.067*hop
 z=-.008+lift-.056*squash-.026*tuck+.004*breathe+.013*stretch
 ch=-8-32*look-8*tuck-13*stretch
 roll=-1-9.1*tuck+8*back+1.4*breathe
 t0=peak(t,2.4,.205,.206)+peak(t,9.74,.22,.22)
 t1=peak(t,2.811,.216,.24)+peak(t,9.272,.224,.21)
 bend=2.6+7.7*tuck-11*wave+6.1*squash-8.3*light
 b=Body(a,(px,py,z),(0,3*sin(3*ph),-14-9*engage),
   (bend,roll,ch),(-1.6+8*tuck-13*wave-11*hop+4*back,-.5+7*sin(ph*3)+7.7*light,-13-47*look-9.8*wave+11*hop),
   (foot(.54-.147*left,-.155-.107*left,-28-13*left,lift+.065*t0,14*t0+7*hop),
    foot(.735-.143*right,-.007-.137*right,-6-7*right,lift+.059*t1,11*t1+5*hop)))
 for s,c in SIDES:
  other=V((px+.265*s,py-.116,.781+breathe*.011))
  chest=V((px-.106+.059*s,py-.205-.045*s,1.003+lift-.041*squash))
  near=chest+V((.019*s,-.015*s,.033+.012*sin(5*ph)))
  meet=V((px-.19,py-.205,1.056+lift-.051*squash))
  meet+=V((s*(.092-.075*close),-s*(.088-.072*close),.002*s))
  hand=other.lerp(chest,.58*engage)+V((s*.033,-.115,.02))*sin(pi*.58*engage)
  hand=hand.lerp(near,.87*wave+.72*tuck)
  hand=hand.lerp(meet,clap)
  if getattr(a,'spacing',None) is not None:
   hand+=V((.73,-.68345,0))*(s*float(a.spacing[a.filter_frame]))
  reach=stretch*(1 if s<0 else .34)
  jewel=position@V((.049,-.029,.084)) if position else V((0,-.36,1.152))
  hand=hand.lerp(jewel+V((.095,-.012,-.028)),reach)
  nose=clamp(.44*engage+.7*wave+.75*tuck+.7*clap+.15*back)
  v=V((s*.09,-.16,-1)).lerp(V((-.68,-.56,.55)),nose)
  v=v.lerp(V((-.72-s*.108,-.77+s*.112,.82)),clap)
  palm=V((-s,.03,.19)).lerp(V((-.66*s,.73*s,.061)),nose)
  direction=v.lerp(V((-1,-.041,.176)),reach)
  aim(b,s,(.16,.38,-.47),hand,direction,palm,.21+.14*tuck+.14*reach-.11*clap,
      pole=(.74,-.62,-.76),fan=.42*clap+.16,joint=.093-.11*reach)
 small_parts(b,ph,5.5*sin(ph*5)-12*t0+11*t1,16*hop-8*squash+2.4*breathe,9*look)
 blink=lids(t,[.74,1.67,2.35,3.48,4.59,5.69,7.53,8.57,9.61,10.9])
 a.face(max(blink,.83*close),.266+.41*wave+.6*clap+.23*stretch,.076+.38*wave+.31*hop+.159*light+.127*back,
    .11*back,.126+.29*wave+.169*stretch,0,(-5.12*look+2.3*sin(6*ph),-4.7*wave+3.3*tuck),.12+.24*clap)

def palms(a,pose):
 """Resolve both collisions and approach to contact on the skinned fingers.
 Solve separation along the common palm normal, with a soft deceleration
 before contact. Keep the elbows and knuckles articulated throughout.
 """
 from surface import Surface,BVHTree
 hands=[Surface(a,lambda tag,b,x,y,z:any(c+' '+n in b for n in ['Hand','Finger']),lambda label:'Body_2' in label) for c in 'RL']
 R,L=hands
 axis=asf([.73,-.68345,0])
 span=list(range(288,352))
 extra=np.zeros(COUNT)
 for j in span:
  pose(j/50)
  cache={};graph=bpy.context.evaluated_depsgraph_get()
  for h in hands:h.sample(cache,graph,False)
  if not R.tree.overlap(L.tree):continue
  def overlaps(gap):
   shift=L.pts+axis*(2*gap)
   other=BVHTree.FromPolygons(shift.tolist(),L.indices,all_triangles=True)
   return R.tree.overlap(other)
  lo,hi=0.,.052
  for i in range(10):
   mid=.5*(lo+hi)
   if overlaps(mid):lo=mid
   else:hi=mid
  extra[j]=hi+.00036
 # Contact cannot exceed the local motion envelope. A Gaussian envelope
 # tapers the correction over the approach instead of clipping the pose.
 a.spacing=np.max([np.roll(extra,i)*exp(-.5*(i/2.18)**2) for i in range(-8,9)],axis=0)
 for trial in range(3):
  ok=True
  for j in span:
   if not a.spacing[j]:continue
   pose(j/50)
   cache={};graph=bpy.context.evaluated_depsgraph_get()
   for h in hands:h.sample(cache,graph,False)
   if R.tree.overlap(L.tree):
    ok=False;a.spacing[j]+=.0011
  if ok:break
 if not ok:raise ValueError('unresolved clap')
def layout(k,aa):
 pal=loadScene()
 cam=Camera(1600,1272,428,1200,5.1,0,k,aa)
 actors=[Actor(name,pal) for name in ('Eldreda','Lindverne','Dracaene')]
 elder,mid,small=actors
 for a in actors:
  a.elastic=True
  a.sole=Support(a)
  costume(a,DURATION)
 dial=Dial(mid)
 mid.ornament=dial
 def pose(t):
  moment=round(t*50)%COUNT
  for a in actors:a.filter_frame=moment
  offer(mid,cam,t)
  gear=dial.perform(cam,t,mid,.21+.69*peak(t,1.72,.36,.39)+.57*peak(t,5.61,.49,1.8))
  mid.dial=gear
  examine(elder,cam,t,gear)
  delight(small,cam,t,gear)
  for a in actors:a.outfit.update(t,t)
  dust(cam,t,DURATION,count=12,color=0xffdf97,glow=0xfa9a48,width=.94,low=.13,height=1.67)
 # Filter in quaternion space before skinning. The springs still respond
 # independently to each change of direction. The little girl's clap has
 # a narrower window to keep both contacts on the same exposure.
 dial.study=True
 hands={(i,s):[] for i in range(3) for s in 'RL'}
 for j in range(COUNT):
  cam.sparks=[];cam.streaks=[]
  pose(j/50)
  for (i,s),path in hands.items():path.append(actors[i].hands[s][1])
 for a in actors:a.filter={}
 for (i,s),path in hands.items():
  width=1.23 if i==2 else 2.26 if (i,s)==(1,'L') else 2.17
  for j,q in enumerate(filter_rotations(path,9,width,.116)):
   actors[i].filter[j,s]=q
 dial.seat(mid,cam)
 palms(small,pose)
 dial.study=False
 return COUNT,50,cam,actors,pose

