"""Sunna's handheld. All grips live in the (tilted) case coordinate frame.
Angles are degrees. Positions in the fitting table are millimetres.
"""
from stage import *
from rig import Body,foot
from dynamics import Timing,filter_rotations

# Middle knuckle XYZ, palm elevation / depth / roll, opposed thumb joints,
# then flexion at MCP, PIP, DIP and abduction per finger. Fit against the
# surfaces of the supplied hands and casing. Each pair is release / press.
GRIP={
 'R1':np.array([
  [50.5272,-28.4869,-27.5292,70.5309,33.8538,9.598,21.3723,35.1056,-20.5139,27.3517,-3.026,-0.8146,4.0454,
   29.6945,11.0257,4.1769,-4.1146,34.1462,12.623,4.7864,0.6799,36.4507,12.0074,5.5908,8.3083,29.8394,10.3768,5.8145,11.8756],
  [50.6044,-28.4531,-27.5407,70.5132,33.8561,9.5981,21.7658,36.5284,-22.1556,35.7784,-5.4267,2.5391,3.6359,
   29.6927,11.0249,4.1767,-4.1147,34.1442,12.6221,4.7861,0.6798,36.4485,12.0066,5.5905,8.3084,29.8379,10.376,5.8142,11.8755],
 ]),
 'L1':np.array([
  [51.6955,-28.6517,-20.8946,71.6772,35.6196,9.711,25.0376,38.9967,-21.288,27.9204,-4.4802,-3.3019,8.755,
   31.1077,12.3649,3.9312,-8.6633,34.9666,14.7171,4.9331,-3.7777,36.4797,15.4473,5.9989,4.0397,30.5239,12.3709,5.5732,8.0559],
  [51.7261,-28.5837,-20.9068,71.6597,35.645,9.7399,26.4169,42.5115,-23.1157,36.4465,-7.3435,0.8795,7.8953,
   31.1052,12.3639,3.9309,-8.6631,34.9643,14.7161,4.9328,-3.7775,36.4776,15.4463,5.9986,4.0398,30.5218,12.3698,5.5727,8.0538],
 ]),
 'R0':np.array([
  [41.6849,-29.3713,-17.8563,38.1647,28.1317,5.3694,8.8,38.6384,-20.3231,29.6637,-20.7987,8.6227,13.3432,
   24.2854,12.1071,3.9988,-5.7594,28.1648,13.4278,4.6608,-3.1777,29.4906,13.7375,5.6423,1.6014,23.4618,10.8547,5.3019,5.8818],
  [41.6949,-29.3359,-17.8603,38.1562,28.1612,5.3968,12.0881,39.6055,-21.5456,34.7286,-24.4251,12.7586,12.6189,
   24.2834,12.107,3.9987,-5.7591,28.1648,13.4278,4.6608,-3.1775,29.4906,13.7375,5.6423,1.6015,23.4617,10.8546,5.3019,5.8819],
 ]),
}

CASE=Track([
 # X, Y, Z from the chest; pitch, roll and yaw. Keep the single-handed
 # lift on the right. After the last look she rolls the display inwards.
 (19,-.172,.058,-.003,  6,69,-19),
 (22,-.173,.05,.007,   8,72,-16),
 (24,-.19,.014,-.012,  4,70,-23),
 (25,-.203,-.063,-.014,11,62,-25),
 (26,-.169,-.108,.052,  12,51,-29),
 (27,-.125,-.163,.117, 19,29,-23),
 (28,-.086,-.198,.187,17,10,-13),
 (30,-.028,-.219,.216,17,-7,-2),
 (32,-.017,-.216,.235,20,-6,1),
 (35,-.027,-.214,.211,22,-5,-3),
 (40,-.014,-.222,.205,22,-4,2),
 (45,-.011,-.211,.202,21,-6,3),
 (48,-.011,-.212,.211,25,-4,1),
 (50,-.002,-.219,.214,24,-2,0),
 (53,-.006,-.216,.207,28,-6,0),
 (56,-.015,-.208,.197,26,-8,-3),
 (59,-.009,-.223,.21,26,-5,-3),
 (64,.011,-.226,.191,33,6,3),
 (67,.012,-.211,.211,21,4,1),
 (70,-.004,-.221,.207,22,0,0),
 (74,-.009,-.216,.202,22,-3,1),
 (79,.001,-.222,.208,22,-1,0),
 (90,.0,-.219,.201,23,0,0),
 (95,.002,-.221,.211,24,0,1),
 (98,.007,-.215,.219,22,2,1),
 (99.5,.015,-.205,.222,21,7,2),
 (100.5,-.002,-.226,.198,27,2,1),
 (102,-.049,-.258,.151,48,-9,-2),
 (104,-.064,-.253,.145,45,-11,-4),
 (108,-.058,-.225,.173,28,-9,-4),
 (113,-.054,-.221,.172,29,-10,-3),
 (121,-.056,-.222,.172,29,-10,-4),
 (126,-.053,-.229,.169,32,-8,-5),
 (136,-.052,-.229,.18,29,-9,-6),
 (141,-.038,-.223,.194,26,-7,-3),
 (145,-.019,-.218,.202,24,-4,0),
 (148,-.013,-.22,.206,25,-4,0),
 (151,-.017,-.221,.204,24,1,0),
 (152.6,-.01,-.22,.196,21,13,-1),
 (154,.025,-.222,.151,30,39,0),
 (155,.042,-.209,.094,37,63,0),
 (156,.018,-.204,.029,36,105,-6),
 (157,-.039,-.216,-.016,24,122,-13),
 (158,-.107,-.193,-.001,17,109,-23),
 (159,-.143,-.125,.039,9,95,-31),
 (160,-.194,-.058,.018,7,78,-35),
 (161,-.18,.024,.022,4,69,-28),
 (163,-.152,.049,-.004,5,57,-21),
 (166,-.167,-.055,.057,-3,37,0)])
RATE=50
COUNT=780
def rhythm(u,c):
 game=pulse(u,48.7,51,96.4,98.3)
 beats={'L':(51.1,54.3,59,64,67,70,78.4,80.6,88,94.3),
        'R':(55.9,58,63,69,75,81,83.6,86,93)}
 return game*sum(peak(u,f,.91,1.02) for f in beats[c])
class Console(Timing):
 def __init__(self,body):
  super().__init__(COUNT/RATE,RATE)
  u=self.t*12.5
  raw=np.asarray([body(n) for n in u])
  self.body=self.average(raw,.031,.0)
  self.body[:,7:10]=self.average(raw[:,7:10],.046,-.023)
  device=np.array([CASE(n) for n in u])
  for i,n in enumerate(u):
   d=rhythm(n,'L')-rhythm(n,'R')
   w=abs(d)
   play=pulse(n,48,54,94,98)
   device[i,0]+=.0031*play*sin(n*1.34)+.0023*d
   device[i,1]-=.0039*w
   device[i,2]+=.0026*play*sin(n*1.067)-.0028*w
   device[i,3]+=1.63*w
   device[i,4]+=2.4*d+.9*play*cos(n*1.4)
  self.track=self.average(device,.028)
  acc=self.derivative(self.average(device[:,:3],.092),2)
  tilt=self.spring(self.body[:,6],2.3,.52)-self.body[:,6]
  self.charm=[]
  for j in range(3):
   x=self.spring(acc[:,0]*-.092,3.44-.76*j,.51-.07*j)
   y=self.spring(acc[:,1]*-.128,3.23-.73*j,.49-.067*j)
   turn=self.spring(device[:,4],3.36-.86*j,.61)-device[:,4]
   self.charm.append(np.stack([x+.65*np.sin(u*.764-j*.53),y,np.clip(turn*.48+.62*tilt,-35,35)],axis=1))
  self.swing=self.spring(self.body[:,6],1.94,.59)-self.body[:,6]
  self.bob=self.spring(self.body[:,1],2.85,.54)-self.body[:,1]
 def place(self,a,i,u,center,q,size):
  active=size>.0001
  if active:a.mount('Ctr_Phone_01',center,q@rot(0,0,180),1.16*size)
  else:a.mount('Ctr_Phone_01',(0,0,-9))
  if not active:return
  # The cord falls past the fingers rather than following the case roll.
  for j,name in enumerate(('Ctr_Phone_09','Ctr_Phone_10','Ctr_Phone_11')):
   dx,dy,r=self.charm[j][i]
   guide=q@V((1,0,0))
   wt=(.86,.42,.13)[j]
   # The loop slides up over the approaching knuckle and falls off
   # the back edge when she takes the other hand away.
   lift=peak(u,47.8,2.56,3.74)+peak(u,96.78,3.3,3.41)
   target=(guide*wt+V((.27+.36*dx,-.45+.36*dy,-.65-.18*j))+
           V((.46,-.31,.845+.174*j))*lift).normalized()
   edge=q@V((0,-1,0))
   axis=fit((-1,0,0),(0,1,0),target,edge)
   a.place(name,Q(target,rad(r+7*sin(.44*u-j*.86)))@axis,absolute=True)

def frame(a,s,data):
 c='L' if s>0 else 'R'
 k=lambda name:a.key(c+' '+name)
 px,py,pz,alpha,beta,roll=data[:6]
 mid=V((px*s,py,pz))*.001
 t=rad(alpha);r=rad(beta)
 axis=V((-s*cos(t)*cos(r),-sin(r),sin(t)*cos(r)))
 side=Q(axis,rad(s*roll))@V((-s*sin(t),0,-cos(t)))
 base=a.pos[k('Finger2')]-a.pos[k('Hand')]
 across=a.pos[k('Finger4')]-a.pos[k('Finger1')]
 q=fit(base,across,axis,side)
 root=mid-q@base+V((0,.00103 if s<0 else .00017,0))
 bend=unit(across)*s
 normal=unit(across.cross(base))*s
 pose=[rot(*[x*v for x,v in zip(data[j:j+3],(1,s,s))]) for j in (6,9)]
 pose.append(Q(bend,rad(data[12])))
 for f in range(4):
  j=13+f*4
  c0,c1,c2,fan=data[j:j+4]
  pose.extend([Q(bend,rad(c0))@Q(normal,rad(s*fan)),Q(bend,rad(c1)),Q(bend,rad(c2))])
 return root,q,pose

def take(a,b,s,u,active,center,q,grasp,both,strap,hip,approach):
 c='L' if s>0 else 'R'
 i=a.filter_frame
 press=rhythm(u,c)
 def pose_at(label):return GRIP[label][0]*(1-press)+GRIP[label][1]*press
 data=pose_at(c+'1')
 if s<0:data=data*both+pose_at('R0')*(1-both)
 root,frameq,digits=frame(a,s,data)
 k=lambda label:a.key(c+' '+label)
 phase=tau*u/195
 # Relax to the side of the frills. Arc into the shoulder strap from
 # outside, then fold inward when the palm reaches the bag.
 base=a.loc(a.key('Pelvis'))
 wrist=base+b.pel@V((s*(.247+.009*sin(phase*4+s)),-.072+.007*sin(phase*5+s),.011+.003*cos(phase*4+s)))
 if getattr(a,'cafe',False):
  # The outer satin ruffle is wider than the uniform. Keep the arc of
  # the free fingers outside it. The two-handed playing grip is invariant.
  wrist+=b.pel@V((.053*s,-.012,.009))
 pole=V((.7,-.69,-.61))
 direction=V((.04,.127,-.967))
 palm=V((-.953,.08,.07))
 curl=.196+.065*cos(phase*7+s)
 if s>0:
  wrist=wrist.lerp(b.point((.09,-.116,.151)),strap)
  wrist+=b.q@V((.045,-.097,.017))*(4*strap*(1-strap))
  pole=pole.lerp(V((.49,-.19,-1)),strap)
  direction=direction.lerp(V((-.325,.012,.934)),strap)
  direction.y+=2.58*strap*(1-strap)
  palm=palm.lerp(V((-.72,-.78,.054)),strap)
  curl=mix(curl,.75,strap)
  wrist=wrist.lerp(b.point((.167,-.08,.033)),hip)
  pole=pole.lerp(V((1.31,-.65,-.14)),hip)
  direction=direction.lerp(V((-.72,.46,-.49)),hip)
  palm=palm.lerp(V((-.35,-.96,-.37)),hip)
  curl=mix(curl,.294,hip)
  # A last reach with the left fist, without gripping a second time.
  wrist=wrist.lerp(b.point((.109,-.171,.149)),approach)
  direction=direction.lerp(V((-.427,.276,.786)),approach)
  direction.y+=2.75*approach*(1-approach)
  palm=palm.lerp(V((-.874,-.61,.009)),approach)
  curl=mix(curl,.85,approach)
  pole=pole.lerp(V((.47,.022,-1)),approach)
  hold=pulse(u,19,22,28,34)+pulse(u,156,160,163,167)
  pole=pole.lerp(V((.62,-.28,-.78)),hold)
  wrist+=b.q@V((.009,-.034,-.023))*hold
  wrist+=b.q@V((.031,-.056,0))*4*hip*(1-hip)
 reach=V((.31,.28,-.651))
 carry=V((.53+(.38*(1-both) if s<0 else 0),-.08,-1))
 pole=pole.lerp(carry,grasp)
 reach=reach.lerp(V((.073,.59,-.16)),max(approach,grasp,strap))
 b.arm(s,reach,curl,pole=pole,hand=direction,palm=palm,world=wrist,fan=.077)
 if grasp<1e-5:return
 wr,neutral,*_=a.hands[c]
 e=neutral.slerp(q@frameq,grasp)
 fold=0.
 axis=unit(a.pos[k('Finger2')]-a.pos[k('Hand')])
 span=a.pos[k('Finger4')]-a.pos[k('Finger1')]
 norm=unit(span.cross(axis))*s
 def local(v):
  h=b.q.inverted()@e@v
  return (s*h.x,-h.y,h.z)
 goal=wr.lerp(center+q@root,grasp)
 if s<0:
  # Close around the case while it is still in the bag. The wrist
  # straightens before the fingers fan out on the visible side.
  fold=pulse(u,17.43,20.42,22.78,24.09)+pulse(u,160.65,162.04,164.03,167.93)
  e=e.slerp(neutral,.51*fold)
  pocket=pulse(u,16.02,21.18,24.34,26.45)+pulse(u,158.54,161.36,164.47,167.48)
  goal=goal.lerp(base+b.pel@V((-.167,.183,.166)),pocket)
  pole=pole.lerp(V((1.04,-.853,-.607)),pocket)
  goal+=b.pel@V((-.009,-.009,.027))*peak(u,19.45,2.1,1.86)
  goal+=b.pel@V((-.057,-.012,.062))*4*pocket*(1-pocket)
 if s>0:
  goal+=b.q@V((.089,-.10,-.028))*4*grasp*(1-grasp)
  goal+=q@V((.027,0,0))*peak(u,47.53,1.65,.97)
 from wrist import constrain
 # During a one-handed release, follow the radius into the pocket. The
 # case follows the actual palm transform. Lock both hands during play.
 free=(1-pulse(u,27.9,35,125,144)) if s<0 else 0.
 constrain(b,s,reach,curl,pole=pole,hand=local(axis),palm=local(norm),
           world=goal,fan=.077,rest=25,limit=42,amount=free)
 if active and s<0:
  # The hidden grip is already formed when the case clears the side
  # seam. During the reveal keep it in wrist space through the arc.
  actual=a.hands[c][1]@frameq.inverted()
  seat=a.hands[c][0]-actual@root
  a.console.place(a,i,u,seat,actual,active)
 if active>.999 and grasp>.999 and (s>0 or 26.67<u<158.3):
  a.grip_error[c]=round((a.loc(k('Hand'))-goal).length*1000,4)
 for f in range(5):
  for j,extra in enumerate(('','1','2')):
   name=k(f'Finger{f}'+extra)
   neutral=a.changes[name].to_quaternion()
   posed=neutral.slerp(digits[f*3+j],grasp)
   if fold and f:
    bend=unit(a.pos[k('Finger4')]-a.pos[k('Finger1')])*s
    posed=posed@Q(bend,rad(fold*(17,34,24)[j]))
   a.place(name,posed)
 # Roll the elastic cuff back at the lower corners of the handheld.
 for j,f in [(1,.28),(2,1.),(3,1.),(4,.17)]:
  diff=q@V((s*.018,-.002,-.012))*f*grasp
  e=a.hands[c][1]
  a.place(f'Ctr_{c}_Hand_{j:02d}',Q(),offset=e.inverted()@diff)

def perform(a,u,t):
 i=a.filter_frame=round(t*RATE)%COUNT
 a.grip_error={}
 x,z,bank,yaw,pitch,lean,ch,tilt,roll,look=a.console.body[i]
 step0=pulse(u,16,22,173.4,179)
 step1=pulse(u,51,59,165,172.3)
 step2=pulse(u,59,65.5,169.3,175)
 heel=15.4*(1-step0)
 feet=(foot(-.064-.011*step0-.01*step2,.061-.072*step0-.013*step2,8.7-14.1*step0,
            .013*peak(u,19.8,3.57)+.009*peak(u,62.2,3.1)+.018*peak(u,175.5,4.13),heel),
       foot(.043+.042*step1,-.041+.013*step1,-6.1-3.9*step1,
            .018*peak(u,55.9,4.8)+.012*peak(u,168.8,3.8)))
 relax=1-step0
 x+=.004*sin(tau*u/195*4)
 shoulder=pulse(u,97,102.4,142.5,148)
 b=Body(a,(x,0,z),(0,bank,yaw),(pitch,lean,ch),(tilt+2.3*pulse(u,26,31,155,162),roll,look),feet,
        knees=(-4.1-2.9*relax,2.25+.17*step1))
 dx,dy,dz,tip,spin,heading=a.console.track[i]
 q=b.q@rot(tip,spin,heading)
 pos=b.point((dx,dy,dz))
 active=pulse(u,24.13,25.58,159.53,160.76)
 if not active:a.console.place(a,i,u,pos,q,active)
 both=pulse(u,43.6,48,97.6,100.9)
 grasp=pulse(u,16.85,22.81,162.45,169.5)
 take(a,b,-1,u,active,pos,q,grasp,both,0,0,0)
 take(a,b,1,u,active,pos,q,pulse(u,42,48.5,96.12,100.46),both,
      1-pulse(u,16.3,22.7,166,173.5),shoulder,pulse(u,141.38,148,153.68,158.46))
 return b,pos,active


def prepare(a,body):
 a.elastic=True
 a.console=Console(body)
 # The case is a rigid constraint. Smooth the free swing, with a taper
 # before the hand takes the weight and after the thumb leaves the screen.
 tracks={c:[[],[],[]] for c in 'LR'}
 for i in range(COUNT):
  perform(a,i*.25,i/RATE)
  for c in 'LR':
   for n,tag in enumerate(('UpperArm','Forearm','Hand')):
    tracks[c][n].append(a.matrix(a.key(c+' '+tag)).to_quaternion())
 a.filter={};a.filtered_arm={}
 for c in 'LR':
  q0,q1,q2=tracks[c]
  short=[filter_rotations(track,9,1.94) for track in tracks[c]]
  long=[filter_rotations(track,14,3.32) for track in tracks[c]]
  for i in range(COUNT):
   u=i*.25
   if c=='R':
    free=1-pulse(u,24.35,26.43,158.34,160.86)
    smooth=pulse(u,14,17.6,24,26.3)+pulse(u,158,159.46,166,169)
   else:
    free=1-pulse(u,45.1,47.73,96.52,99.72)
    smooth=pulse(u,16,18,22.87,26)+pulse(u,95,99,102,106)+pulse(u,151,154,169,173)
   def blend(n):
    return tracks[c][n][i].slerp(short[n][i].slerp(long[n][i],smooth),free)
   a.filtered_arm[i,c]=(blend(0),blend(1))
   a.filter[i,c]=blend(2)

