"""Preening in three costumes. Spin the outer primaries around the wrist of the
wing, then wrap them forward. Each row is still bound to the supplied mesh.
The two hands and the gaze lead the feathers by different amounts.
"""
from rig import *
from ornament import *
import featherwork

PERIOD=16.0
# Seven linked transforms per side, from the shoulder to the primary tip.
# The binder uses three siblings then four children. All calculations below
# are in the spine frame to prevent a seam at the wrist on the return.
FOLD=np.array([[21,-10,-12],[16,-5,-11],[6,62,-15],[-6,96,5],[-8,91,12],[-7,84,16],[-13,74,19]],dtype=float)
OPEN=np.array([[27,-20,-16],[19,-19,-21],[9,18,-22],[-7,56,-4],[-6,49,6],[-1,32,9],[1,20,12]],dtype=float)
SIDE=np.array([[16,-15,-9],[16,-6,-27],[14,44,-47],[-4,77,-65],[-11,67,-85],[-12,56,-91],[-18,41,-108]],dtype=float)
LAP=np.array([[24,-9,-17],[17,-9,-38],[5,20,-78],[4,44,-115],[3,29,-141],[11,25,-159],[15,19,-168]],dtype=float)
RISE=np.array([[31,-16,-13],[17,-25,-27],[4,14,-54],[-4,34,-98],[-4,28,-103],[-7,21,-109],[-7,14,-117]],dtype=float)
ARCH=np.array([[31,-19,-11],[16,-22,-26],[13,-2,-50],[-64,-21,-99],[-61,-42,-126],[-43,-38,-161],[-28,-29,-174]],dtype=float)
CURL=np.array([[26,-19,-14],[15,-21,-20],[11,4,-39],[-56,4,-99],[-64,-15,-118],[-52,-28,-146],[-36,-45,-176]],dtype=float)
# Open, reach, wrap low, turn up, brush down the upper leading edge.
RIGHT=Track([
 (0,.051,0,0,0,0,0),(1.11,.146,0,0,0,0,0),(1.91,.061,0,0,0,0,0),
 (2.56,.105,0,0,0,0,0),(3.72,.038,0,0,0,0,0),(4.93,.165,0,0,0,0,0),
 (5.76,.087,0,0,0,0,0),(6.58,.151,0,0,0,0,0),
 (7.23,.273,0,0,0,0,0),(7.74,.121,.64,0,.07,0,0),
 (8.12,0,.35,0,.65,0,0),(8.64,0,0,0,.33,.34,.33),
 (9.22,0,0,0,0,.89,.11),(9.68,0,0,0,.008,.66,.332),
 (10.33,0,0,0,0,.96,.04),(10.93,0,0,0,.02,.52,.46),
 (11.31,0,0,0,.035,.62,.345),(11.97,0,0,0,.12,.39,.49),
 (12.33,.019,.14,0,.34,.09,.411),(12.77,.084,.52,0,.267,.01,.13),
 (13.27,.36,.38,0,.06,0,0),(13.77,.21,.009,0,0,0,0),
 (14.12,.053,0,0,0,0,0),(14.49,.192,0,0,0,0,0),
 (15.22,.103,0,0,0,0,0),(16,.051,0,0,0,0,0)],loop=PERIOD)
LEFT=Track([
 (0,.108,0,0,0,0,0),(.85,.04,0,0,0,0,0),(1.53,.164,0,0,0,0,0),
 (2.13,.374,0,0,0,0,0),(2.61,.208,.21,0,0,0,0),
 (3.06,.024,.782,.039,0,0,0),(3.57,.0,.405,.595,0,0,0),
 (3.94,0,.039,.961,0,0,0),(4.31,0,0,.921,.079,0,0),
 (4.86,.008,.054,.938,0,0,0),(5.32,0,.016,.984,0,0,0),
 (5.81,0,.26,.742,0,0,0),(6.31,.1,.661,.141,0,0,0),
 (6.92,.45,.04,0,0,0,0),(7.28,.13,0,0,0,0,0),
 (7.63,.035,0,0,0,0,0),(8.06,.155,0,0,0,0,0),
 (9.14,.07,0,0,0,0,0),(10.33,.13,0,0,0,0,0),
 (11.96,.076,0,0,0,0,0),(12.82,.21,0,0,0,0,0),(13.74,.139,0,0,0,0,0),
 (14.26,.021,0,0,0,0,0),(15.22,.18,0,0,0,0,0),(16,.108,0,0,0,0,0)],loop=PERIOD)
RANGE=np.array([OPEN,SIDE,LAP,RISE,ARCH,CURL])-FOLD
KEYS=('01','02','03','YuA_01','YuA_02','YuA_03','YuA_04')

def mantle(a,side,t,moon,camera,time):
 name='Skn_'+('L' if side>0 else 'R')+'_WingA_'
 phase=tau*t/PERIOD
 rail=(LEFT if side>0 else RIGHT)
 drift=.31 if moon else 0
 base=a.matrix(a.key('Spine1'))
 bq=base.to_quaternion()
 pos=base@a.pos[name+'01']
 if getattr(a,'seashade',False):
  from tide import drop
  pos.z-=drop(time)
 before=None
 chain=[]
 for i,suffix in enumerate(KEYS):
  # Heavier feathers follow the motion at a delay, retaining a slight bend
  # on reversals and an independent tremor from the fresh air.
  f=i/6
  delay=.13*f**1.22+drift*.065*f
  w=rail((t-delay)%PERIOD)
  x,y,z=FOLD[i]+np.array(w)@RANGE[:,i]
  feather=sin(phase*10-.33*i+.64*side+drift)+.23*sin(phase*23-.71*i+side)
  air=cos(phase*6-.64*i-.73*side+drift)
  x+=1.33*air+.99*feather*f
  y+=(.98+f*1.49)*feather-.71*air+drift*(4.63*f-2.1)
  z+=1.33*air+.99*feather*f+.75*side*sin(phase*7)
  # The open wing is supported at the middle of the leading edge.
  # In the relaxed silhouette let that edge fall below the shoulder.
  slack=1-step(sum(w[1:]),.012,.53)
  y+=[0,4.3,6.8,6.4,2.6,1.2,-1.2][i]*slack
  if getattr(a,'seashade',False):
   # A relaxed arch along the trailing edge. The stroking hand takes up
   # the slack before either sweep makes contact with the flight feathers.
   quiet=1-max(pulse(time,1.51,3.52,6.18,7.35),pulse(time,6.46,7.88,12.71,14.22))
   y+=quiet*(2.+5.9*f+.87*cos(phase*7-.8*i))
   z+=quiet*2.94*air
  n=name+suffix
  if before:pos+=q@(a.pos[n]-a.pos[before])
  q=bq@rot(x,side*y,side*z)
  # A hooked rather than a flat rising primary. Its leading segment
  # bows away from the wrist and the outer barbs curve back over the head.
  spread=rail(t)
  wrap=spread[4]+spread[5]
  if wrap>0:
   d=(a.pos[name+KEYS[i+1]]-a.pos[n]) if i<6 else V((side*.182,-.04,.012))
   q=featherwork.primary(q,d,i,time,step(wrap,.025,.91),moon)
  a.mount(n,pos,q)
  chain.append((pos.copy(),q))
  before=n
 # Independent coverts, secondary and tertiary feathers. Hinge corrections
 # stay local so the rows do not shear away from the raised primary edge.
 weight=rail(t)
 tuck=weight[2]
 comb=weight[4]+weight[5]
 for i,(key,count) in enumerate([('B',3),('C',2),('D',2),('E',1),('F',1)]):
  for j in range(count):
   suffix='Yu'+key+'_%02d'%(j+1)
   wave=sin(phase*10-.6*j-.7*i+.4*side+drift)
   drag=sin(phase*6-.7*i-1.03*j+.86*side)
   x=2.41*wave+.97*drag
   y=-1.9*wave+(6 if i==1 else 2)*tuck
   z=1.75*drag+(1.1 if moon else -1.1)*wave
   if i==0 and j==0:
    y-=4.95*tuck+4*comb
    x+=11.4*comb
    z-=6.6*comb
   if i==1 and j==0:y+=8.2-7*comb
   a.turn(name+suffix,x,side*y,side*z)
 return chain

# Counterweight, sternum, roll, sightline. Keys are in seconds.
TORSO=Track([
 (0,-.012,.005,-.011,-2.7,6,-3,-1.7,4,-2,-1,4),
 (.6,-.021,.011,-.015,-4,5,-4,-3,2,-4,-4,-3),
 (1.23,-.006,.013,-.021,-3,3,-1,1,7,2,1,13),
 (1.81,.017,.016,-.012,2,9,-3,4,13,-4,6,25),
 (2.37,.034,.012,-.015,5,13,-5,7,19,-7,8,31),
 (2.78,.037,.008,-.018,5,11,-3,8,18,-2,7,33),
 (3.31,.024,-.002,-.026,3,7,1,3,13,6,3,21),
 (3.76,.007,-.017,-.033,0,-2,4,-2,3,12,-4,13),
 (4.22,.02,-.013,-.021,3,1,2,2,8,9,3,17),
 (4.67,.008,-.011,-.016,2,3,3,-1,6,11,-1,8),
 (5.16,-.006,-.017,-.023,-1,-3,5,-5,-3,14,-6,-5),
 (5.53,-.017,-.009,-.021,-3,-5,3,-7,-8,8,-7,-11),
 (5.92,.009,.005,-.029,1,3,0,1,3,4,1,12),
 (6.29,.026,.009,-.015,4,8,-3,5,15,-1,5,21),
 (6.80,.014,.017,-.017,2,6,-5,2,10,-6,3,16),
 (7.19,-.007,.014,-.022,-1,1,-1,-3,2,1,-3,-8),
 (7.65,-.031,.004,-.025,-3,-7,2,-6,-13,4,-9,-25),
 (8.17,-.038,-.013,-.012,-5,-12,-4,-8,-22,-3,-11,-36),
 (8.83,-.03,-.018,-.011,-4,-11,-7,-7,-26,-12,-9,-41),
 (9.29,-.023,-.021,-.018,-3,-9,-3,-5,-22,-11,-8,-34),
 (9.76,-.018,-.016,-.013,-2,-8,-6,-3,-19,-16,-6,-37),
 (10.43,-.026,-.009,-.012,-4,-9,-4,-6,-17,-8,-9,-29),
 (10.92,-.034,-.016,-.018,-4,-11,-3,-8,-21,-11,-11,-35),
 (11.33,-.03,-.02,-.013,-3,-8,-6,-6,-18,-13,-8,-32),
 (11.88,-.02,-.016,-.019,-4,-6,-2,-3,-13,-4,-4,-22),
 (12.31,-.024,-.007,-.026,-4,-8,1,-5,-20,0,-7,-29),
 (12.83,-.037,.007,-.017,-5,-11,-4,-7,-24,-6,-9,-36),
 (13.29,-.021,.015,-.01,-3,-7,-6,-3,-14,-8,-5,-24),
 (13.89,.003,.016,-.024,0,-1,0,1,-3,2,2,-2),
 (14.41,.016,.007,-.013,3,2,-5,4,7,-4,6,9),
 (15.16,.004,.004,-.019,1,4,-2,1,6,1,3,7),
 (16,-.012,.005,-.011,-2.7,6,-3,-1.7,4,-2,-1,4)],loop=PERIOD)


def edge(chain,x):
 i=min(int(x),len(chain)-2);w=x-i
 p,q=chain[i];r,h=chain[i+1]
 return p+(r-p)*w,q.slerp(h,clamp(w))

def remielle(a,t,camera,moon):
 phase=tau*t/PERIOD
 a.elastic=True;a.filter_frame=round(t*50)
 u=featherwork.BEAT(t)[0]
 x,y,z,bank,yaw,pitch,lean,ch,hp,ht,hy=a.flight[a.filter_frame]
 low=pulse(u,2.5,3.67,5.89,6.92)
 high=pulse(u,7.36,9.05,11.72,13.72)
 spring=peak(t,1.87,.58,.74)+peak(t,6.4,.57,.54)+peak(t,12.91,.49,.56)
 wave=sin(phase*5+.315*moon)
 if moon:
  bank-=1.23;lean+=1.9*sin(phase*4);ht+=2.9*sin(phase*3+.27)
  ch+=1.186*cos(phase*5);hy+=3.8*sin(phase*2-.44)
  x+=.008*wave
 if getattr(a,'seashade',False):
  # The lower tier of feathers sways at the waist. Look to the tips on
  # release and let the head return a fraction later than the shoulder.
  ht+=2.12*sin(phase*4+.24)
  hy+=4.3*peak(t,6.48,.74,.8)-5.4*peak(t,13.11,.78,.74)
  hp+=3.6*low-1.42*high+1.8*wave
 legs,poles,dip=featherwork.feet(t,low,high,spring,yaw)
 height=z+.0032*wave+.008+.006*low+.004*high
 hip=(0,bank,yaw)
 torso=(pitch+.76*wave,lean,ch)
 head=(hp-.74+.71*sin(phase*5-.44),ht+.84*cos(phase*5),hy-.86*sin(phase*6))
 level=featherwork.guide_height(a,t,low,high,spring,(x,y,height),hip,torso,head)
 b=Body(a,(x,y,height-dip),hip,torso,head,legs,knees=poles)
 b.heave=b.xyz.z-level
 chains={s:mantle(a,s,u,moon,camera,t) for s in (-1,1)}
 for s in [-1,1]:featherwork.stroke(b,s,t,chains,moon)
 smile=.26+.22*low+.18*high+.116*sin(phase*6)
 blink=max(peak(t,v,.081,.11) for v in (.69,2.79,3.86,5.92,6.78,8.05,9.77,12.48,13.62,15.26))
 blink=max(blink,pulse(t,4.97,5.12,5.35,5.49),pulse(t,11.43,11.61,11.913,12.19))
 mouth=.067+.09*spring+.141*peak(t,5.4,.52)+.152*peak(t,11.9,.65)
 a.face(blink,smile,mouth,0,.11+.09*high,.02+.03*low,(.21*(hy-ch),2.46-5.75*low+3.65*high),.11+.14*low)


 if getattr(a,'flow',None) is not None:
  clothing(a,t,phase,moon)
  flecks(camera,u,chains,moon)

def prepare(a,camera,moon):
 from dynamics import Timing,filter_rotations
 from sole import Support
 a.sole=Support(a)
 # Fit the arm arcs on the same clock as the wing. End poses are joined
 # before solving so both a preview loop and a single shot settle cleanly.
 timeline=Timing(PERIOD,50)
 samples=[];wrists=[]
 a.flight=featherwork.body_motion(timeline,TORSO)
 a.filter={};a.filtered_arm={};a.flow=None
 for t in timeline.t:
  remielle(a,float(t),camera,moon)
  samples.append({c:[a.matrix(a.key(c+' '+name)).to_quaternion() for name in ('UpperArm','Forearm','Hand')] for c in 'RL'})
  wrists.append([tuple(a.hands[side][0]) for side in 'RL'])
 for side in 'RL':
  upper,fore,hand=map(list,zip(*(f[side] for f in samples)))
  upper=filter_rotations(upper,10,2.64,-.52)
  fore=filter_rotations(fore,10,2.13,-.04)
  hand=filter_rotations(hand,12,3.51,.48)
  for i in range(timeline.count):
   a.filter[i,side]=hand[i]
   a.filtered_arm[i,side]=upper[i],fore[i]
 def limit(seq,maxval):
  return maxval*np.tanh(seq/maxval)
 body=a.flight
 old=timeline.spring(body,2.3,.57)
 acc=timeline.spring(timeline.derivative(timeline.average(body[:,0],.05),2),1.86,.49)
 heading=timeline.spring(body[:,10],3.0,.54)-body[:,10]
 twitch=timeline.spring(body[:,8],3.3,.59)-body[:,8]
 heave=timeline.spring(body[:,2],1.87,.41)-body[:,2]
 air=timeline.spring(body[:,7],1.37,.55)-body[:,7]
 wr=np.asarray(wrists)
 trailing=timeline.spring(wr,2.58,.53)-wr
 a.flow=timeline
 a.follow=np.column_stack([limit(heading,7),limit(twitch,4),limit(acc*8,9),
                           limit(heave*692,11),limit(air,14),old[:,6]])
 a.swirl=limit(trailing*132,13)
 from preen import Preen
 def pose(t):
  camera.begin()
  remielle(a,t,camera,moon)
 a.deform=Preen(a,pose)

def clothing(a,t,phase,moon):
 # Falling ribbons swing more slowly than the bob. Moon's loose cuffs
 # are driven from the wrist paths instead of the hair animation.
 spin,nod,push,heave,gust,cant=a.follow[a.filter_frame]
 swing=sin(phase*8+.86)
 a.turn('Ctr_F_Hair_01',.53*nod+.64*swing,.41*spin,.36*spin)
 a.turn('Ctr_F_Hair_02',-.33*nod,.96*sin(phase*12+.83)+.48*spin,-.2*spin)
 a.turn('Ctr_F_Hair_05',.42*nod,-.64*spin+.97*cos(phase*11),.36*spin)
 a.turn('Ctr_T_HairC_02',nod,spin*.63,spin)
 a.turn('Skn_B_Skirt_01',4.5+heave*.78+1.91*cos(phase*7),2.54*swing+.41*push,.48*gust)
 a.turn('Skn_B_Skirt_02',heave*.71+2.72*sin(phase*7),-.42*push+2.95*swing,.69*gust)
 for j,(s,c) in enumerate([(-1,'R'),(1,'L')]):
  tag='Ctr_'+c+'_';root='Skn_'+c+'_'
  x,y,z=a.swirl[a.filter_frame,j]
  for k in range(1,5):
   h,r,u,o,w,tilt=a.flow.sample(a.follow,t-.036*k)
   wave=sin(phase*9-.47*k+.38*s)
   delay=cos(phase*6-.72*k-.68*s)
   m='_%02d'%k
   a.turn(tag+'HairB'+m,.56*r+1.46*delay,-.77*h+1.59*wave,.79*h+.46*delay)
   a.turn(tag+'HairA'+m,.44*r+.33*delay,.64*h+.71*wave,.22*h)
   if k<3:
    a.turn(tag+'HairTie'+m,.63*r+.78*wave,.93*h+1.63*wave,.72*h)
    if j==0:a.turn('Ctr_B_HairB'+m,.78*r+.64*wave,-.62*h+.96*delay,.36*h)
    a.turn(root+'SkirtD'+m,.89*o+3.7*delay+4,-2.7*wave+.63*u+.27*w-s*1.82,.33*w)
    a.turn(root+'SkirtC'+m,.55*o+2.2*wave+1.2,.49*u+.19*w-s*2.76,.19*w)
    if moon:
     a.turn(root+'SkirtA'+m,.63*o-4.1*wave-3.6,-.57*u-s*1.61,.36*w)
     a.turn(root+'ArmTape'+m,z*.42,1.64*wave-.57*x,.36*w)
     a.turn(root+'FootTie'+m,.31*o,.83*wave+.23*w,.55*delay)
     a.turn(tag+'SleeveTie'+m,z*.61+2*wave,x*.69+2.43*delay,.36*w)
     for i,n in enumerate('ABCD'):
      a.turn(tag+'Sleeve'+n+m,.41*z+1.43*delay,.48*x+s*1.29*wave,.41*y+.86*sin(i+phase*12))
  # Tapering tails. Bend along the length and delay the reversal
  # at the hem. The root is shared with the short side drape.
  for k in range(1,7):
   h,r,u,o,w,tilt=a.flow.sample(a.follow,t-.048*k)
   sway=sin(phase*6-.64*k-.31*s)
   sway2=cos(phase*8-.51*k+.48*s)
   a.turn('Skn_Ori_'+c+'_SkirtC_%02d'%k,
          [-9.,-6.5,-2.,1.6,3.6,1.3][k-1]+1.43*sway+.39*o,
          s*[8.8,7.7,4.6,1.,-3.6,-3.1][k-1]+1.65*sway2+.24*u+.11*w,
          .24*w+.99*sway-.42*tilt)
  a.turn('Skn_Ori_'+c+'_SkirtD_01',heave+3.43*delay,4.77*wave+.76*push,.82*gust)

def flecks(cam,t,chains,moon):
 blue=0x8595fe if moon else 0xb9e8ff
 glint=0xf8d5fc if moon else 0xfffefa
 dust(cam,t,PERIOD,count=18,color=glint,glow=blue,width=.83,low=.13,height=1.38)
 # A faint moving highlight follows the same piece of geometry as the
 # brushing fingers. Occasional bright motes catch the light on release.
 for start,duration,side,weight in [(3.46,2.32,1,.81),(5.39,1.62,1,.43),(8.51,2.55,-1,.82),(10.94,2.71,-1,.76)]:
  f=(t-start)/duration
  if not 0<f<1:continue
  for i in range(6):
   g=f-i*.051
   if g<=0:continue
   p,q=edge(chains[side],3.47+3.34*g)
   shine=sin(pi*g)**2*weight*step(1-f,0,.13)
   p+=V((.013*sin(13*g+i),-.073,.024*cos(i*1.9)))
   spark(cam,p,.036 if i==0 else .019,shine*(1-i*.11),blue,glint)
 for start,side in [(6.25,1),(12.86,-1)]:
  for j in range(15):
   f=(t-start-.061*j)/1.17
   if not 0<f<1:continue
   hue=0xffd5cf if j%3==1 else glint
   pos=V((side*(.51+.106*sin(j*1.74)+.33*f),-.073+.074*cos(j*2),.76+.39*cos(j*1.27)+.19*sin(pi*f)-.19*f*f))
   spark(cam,pos,.012+.019*(j%3==0),.97*sin(pi*f)**2,blue,hue)

