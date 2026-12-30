"""Knee-led tucks and travelling pivots for the solo.
The three short steps and the travelling turn do not use the same solver.
Tucks specify the arc of both joint centres in a body-size drawing grid.
Pivots are metered in world coordinates, with independent floor locks.
"""
from stage import *
from dynamics import envelope

# Beat, kneecap, heel, ankle pitch / heading / roll. The shoe is kept
# beneath the heel, which follows the knee by a few exposures.
R1=Track([
 (1.6,246,358,243,466,  2,  -3, 0),
 (2.3,256,353,244,459,  8,  -1,-1),
 (3.0,280,346,252,423, 29,   4,-2),
 (3.6,299,327,252,381, 45,   9,-4),
 (4.1,308,317,247,357, 59,  14,-5),
 (5.1,305,310,238,324, 75,  18,-6),
 (6.1,304,309,237,307, 83,  21,-7),
 (6.8,300,310,234,312, 82,  24,-6),
 (7.4,297,311,234,322, 79,  23,-6),
 (8.1,290,317,238,348, 67,  20,-5),
 (9.0,281,326,246,374, 53,  11,-4),
 (10.,268,343,258,441, 24,  -4,-2),
 (10.8,264,352,270,462, 8, -13, 0),
 (11.6,264,355,272,467, 0, -18, 0)])
L2=Track([
 (12,299,353,300,465,  0, -5, 0),
 (13,298,349,323,458, 18, -7, 1),
 (13.83,292,351,325,435, 33,-11, 3),
 (14.44,288,347,339,361,61,-13, 4),
 (15,288,337,349,318, 84,-17, 5),
 (15.57,288,335,350,309,90,-20,7),
 (16.3,286,334,350,307,92,-21,7),
 (16.88,287,337,348,307,91,-20,6),
 (17.39,290,342,343,347,77,-16,5),
 (18.02,294,349,329,422,39,-11,4),
 (18.88,298,355,321,438,29,  0,3),
 (19.65,301,357,315,453,17, 11,1),
 (20.6,299,361,304,467,  0, 16,0)])
R3=Track([
 (21.3,269,358,272,467,  0, 2, 0),
 (22,272,351,270,458,  7, 4,-1),
 (23,295,322,267,384, 46, 5,-2),
 (24,299,313,251,338, 67,13,-4),
 (24.55,291,308,238,309,80,18,-5),
 (25.2,282,305,226,294,87,24,-6),
 (25.8,278,309,229,306,85,22,-6),
 (26.3,276,312,232,320,79,20,-5),
 (27,268,322,244,355,65,13,-4),
 (28,264,339,262,427,29, 0,-2),
 (28.9,263,352,265,462, 9,-13,-1),
 (29.8,263,357,271,467, 0,-20, 0)])
EARLY=Track([
 # Lateral and fore/aft weight transfer. Let the pelvis counter the
 # shoulders; the opening knees are deliberately turned in, not out.
 (0,-.033,.010,9),(1.7,-.009,.013, 6),(3.8,.019,.021,12),
 (5.4,.009,.032,7),(7.1,-.002,.029,3),(9.5,-.006,.006,-9),
 (11.4,-.014,.022,-18),(12.6,-.011,.018,-13),(14,.001,.022,-9),
 (15.9,.006,.028,-7),(17.1,-.002,.030,-5),(19,-.018,.019,8),
 (21,-.01,.009,12),(22,-.004,.018,10),(23.7,.013,.029,14),
 (25.3,.006,.020,8),(26.3,.001,.015,3),(28.6,-.006,.013,-11),
 (30,.002,.019,-22),(32,-.016,.01,3)])
TRAVEL=Track([
 # x, y, compression, bank, yaw. After the first heel flies back there
 # are two changes of supporting foot before the little closing step.
 (121,-.06,.02,-.089,1,5),(124,-.052,.017,-.015,-5,8),
 (126,-.037,.012,-.014,-7,12),(128,-.031,.019,-.046,-5,9),
 (129,-.018,.024,-.055,-1,7),(130,-.037,.008,-.014,4,-7),
 (131,-.048,-.019,.042,1,-18),(132,-.027,-.029,.062,-4,-36),
 (133,-.018,-.033,.029,-7,-47),(134,-.014,-.032,-.002,-7,-53),
 (135,-.031,-.034,-.007,-7,-59),(136,-.073,-.028,-.024,-5,-68),
 (137,-.117,-.021,-.03,-4,-76),(137.94,-.205,-.006,-.077,0,-87),
 (139,-.322,.022,-.011,5,-104),(140,-.396,.053,.009,5,-122),
 (141,-.431,.061,.002,3,-141),(142,-.467,.048,-.018,3,-163),
 (143,-.436,.039,-.052,2,-180),(144,-.392,.031,-.022,0,-205),
 (145,-.351,.025,.008,-5,-225),(146,-.319,.012,.003,-7,-242),
 (147,-.275,.004,-.01,-7,-260),(148,-.236,.031,-.038,-3,-278),
 (149,-.196,.059,-.009,4,-299),(150,-.182,.068,.001,4,-321),
 (151,-.163,.059,.004,3,-335),(152,-.126,.018,-.032,-1,-346),
 (153,-.078,.020,-.022,-4,-351),(154,-.033,.01,-.019,-3,-351)])
# World tracks. x y are not recomputed from a rotating hip. Heel direction
# stays unwrapped across the seam, and the sole grounds on the forefoot.
PIVOT_R=Track([
 # time   x       y     yaw   lift   point roll    knee-heading
 (120,-.147,-.035,-8,0,0,0,-6),(125,-.147,-.035,-5,0,6,0,-4),
 (129,-.147,-.035,-5,0,0,0,-4),(129.64,-.147,-.035,-5,0,5,0,-5),
 (130.38,-.127,-.036,-10,.011,13,0,-10),
 (131.1,-.065,-.013,-13,.033,18,-1,-13),
 (132.1,.022,.018,-21,.041,20,-2,-23),
 (132.96,.065,.042,-27,.009,14,-2,-34),
 (133.46,.074,.056,-32,0,7,-1,-38),
 (134.1,.074,.056,-34,0,3,0,-39),
 (135.6,.074,.057,-42,0,0,0,-43),
 (136.9,.082,.075,-55,0,1,0,-48),
 (137.76,.086,.094,-69,0,7,0,-55),
 (138.31,.093,.11,-78,0,14,-1,-66),
 (138.95,.092,.099,-90,.103,43,-2,-80),
 (139.9,-.053,-.012,-104,.405,95,-3,-111),
 (140.65,-.18,-.103,-117,.455,106,-4,-136),
 (141.5,-.282,-.204,-133,.409,101,-5,-155),
 (142.15,-.338,-.219,-163,.276,83,-4,-167),
 (142.92,-.408,-.125,-190,.023,26,-1,-183),
 (143.48,-.445,-.057,-196,0,11,0,-196),
 (144.54,-.452,-.061,-207,0,2,0,-208),
 (145.75,-.47,-.04,-225,0,6,-1,-218),
 (147,-.478,-.011,-246,0,11,-2,-236),
 (148.35,-.473,.009,-269,0,10,0,-258),
 (149.5,-.468,.014,-287,0,14,0,-279),
 (150.6,-.451,.019,-300,0,18,0,-287),
 (151.18,-.426,.023,-313,.009,18,1,-299),
 (152.05,-.357,.118,-329,.046,25,2,-328),
 (153,-.202,.058,-351,.022,20,1,-345),
 (153.79,-.126,-.015,-363,0,4,0,-356),
 (154,-.124,-.02,-364,0,0,0,-357)])
PIVOT_L=Track([
 (120,.145,.028,9,0,2,0,10),(123,.179,.041,14,.023,12,1,16),
 (125,.26,.02,22,0,7,1,21),(127,.26,.02,22,0,5,0,21),
 (129,.26,.02,22,0,0,0,18),(129.75,.274,.035,17,.017,11,0,14),
 (130.45,.352,.083,-3,.093,27,2,4),
 (131.06,.443,.136,-26,.2,46,3,-11),
 (131.9,.548,.111,-48,.374,74,6,-26),
 (132.55,.515,.106,-59,.533,96,8,-42),
 (133.3,.475,.09,-64,.617,106,9,-51),
 (134.1,.448,.060,-68,.627,109,9,-56),
 (135,.421,.034,-74,.593,104,8,-66),
 (136,.29,.014,-82,.464,94,6,-76),
 (136.95,.094,-.023,-88,.243,77,4,-84),
 (137.96,-.211,-.129,-94,.016,25,1,-91),
 (138.9,-.512,-.131,-103,0,5,0,-104),
 (139.54,-.594,-.112,-112,0,2,0,-120),
 (140.63,-.614,-.119,-125,0,1,0,-133),
 (141.85,-.64,-.132,-144,0,3,0,-150),
 (142.82,-.623,-.115,-158,0,5,0,-161),
 (143.34,-.628,-.127,-166,0,13,1,-169),
 (144.1,-.677,-.19,-188,.14,46,2,-189),
 (145.04,-.693,-.138,-227,.359,89,4,-208),
 (146.02,-.653,-.081,-244,.406,101,5,-222),
 (147.03,-.592,-.039,-259,.339,87,4,-242),
 (147.86,-.383,.038,-271,.078,43,3,-264),
 (148.5,-.196,.085,-286,.009,14,2,-298),
 (149.12,-.103,.104,-319,0,2,0,-326),
 (150.3,-.089,.107,-332,0,0,0,-341),
 (151.49,-.065,.063,-333,0,3,0,-351),
 (152.43,-.036,.024,-333,0,6,0,-331),
 (153.3,.025,.006,-342,.004,5,0,-339),
 (154,.045,0,-346,0,0,0,-346)])


def set_tracks(flow,u):
 # Condition each channel in real time. Compact windows leave the adjacent
 # hand sequences and the central portion of the performance untouched.
 def sample(track):return np.asarray([track(float(t)) for t in u])
 early=envelope(u,.3,2.7,29.4,32.6)
 end=envelope(u,121,126,154,155)
 x,y,yaw=sample(EARLY).T
 slope=360*u/154
 for value,i in ((x,0),(y,1),(yaw+slope,3)):
  flow.core[:,i]=mix(flow.core[:,i],flow.average(value,.04),early)
 turn=sample(TRAVEL);turn[:,4]+=slope
 for j,i in enumerate((0,1,2,4,3)):
  # Match the incoming seam around frame zero, without an edge hold.
  src=flow.core[:,i]
  merged=mix(src,turn[:,j],end)
  flow.core[:,i]=mix(src,flow.average(merged,.039),np.maximum(end,envelope(u,-.6,-.08,.3,1.9)))
 flow.tucks=[]
 for rail in (R1,L2,R3):
  q=sample(rail)
  if rail is L2:
   # Allow a little more room for the inside of the leg at the second
   # accent, and let the foot unwind on its own, slightly later arc.
   q[:,0]-=3.8*envelope(u,13.79,15.1,15.96,17.28)
   q[:,2]-=3.2*envelope(u,13.99,15.25,16.04,17.28)
  if rail is R3:
   q[:,0]+=4.3*envelope(u,23.9,24.9,27.32,28.41)
   q[:,1]+=4.6*envelope(u,23.6,24.8,27.21,28.8)
   q[:,3]+=8.8*envelope(u,23.18,24.85,26.14,27.89)
  for j in range(q.shape[1]):
   q[:,j]=flow.average(q[:,j],(.037 if j<4 else .045),.009 if j in (2,3) else .0)
  flow.tucks.append(q)
 flow.pivots=[]
 for i,track in enumerate((PIVOT_R,PIVOT_L)):
  f=sample(track)
  f[:,[2,6]]+=slope[:,None]
  open_end=flow.feet[i].copy()
  open_end[:,2]+=slope
  z=np.column_stack([open_end,open_end[:,2]])
  f=mix(z,f,end[:,None])
  for j in range(7):
   f[:,j]=flow.average(f[:,j],[.029,.035,.044,.024,.04,.048,.048][j])
  f[:,[2,6]]-=slope[:,None]
  flow.pivots.append(f)

def toss(a,side,hip,guide,orientation):
 # Reconstruct the articulated heel path in the plane of the camera, with
 # the thigh sweeping toward the viewer and the shin returning behind it.
 # Lengths are sampled from the supplied armature, never stretched to fit.
 key=lambda k:a.key(('L' if side>0 else 'R')+' '+k)
 thigh,knee,foot=[a.pos[key(n)] for n in ('Thigh','Calf','Foot')]
 ua,ub=(thigh-knee).length,(foot-knee).length
 ox=hip+orientation@(thigh-a.pos[a.key('Pelvis')])
 kx,ky,ax,ay,point,yaw,roll=guide
 angle=rad(6.7);cs=cos(angle);sn=sin(angle)
 def segment(p,x,y,length,direction):
  dx=(x-285.)/294-p.x
  dv=(493.-y)/294-p.y*sn-p.z*cs
  r=math.hypot(dx,dv)
  limit=length*.943
  if r>limit:
   e=length*.05
   fraction=(limit+e*(1-math.exp(-(r-limit)/e)))/r
   dx*=fraction;dv*=fraction
  depth=direction*sqrt(max(.000001,length**2-dx*dx-dv*dv))
  return V((dx,dv*sn+depth*cs,dv*cs-depth*sn))
 d0=segment(ox,kx,ky,ua,-1)
 d1=segment(ox+d0,ax,ay,ub,1)
 target=ox+d0+d1
 # The hinge bisector, rather than the azimuth of the shoe, steers the
 # kneecap. This lets the knee pass in front of the supporting leg.
 front=unit(d0/ua-d1/ub)
 shift=.126*a.scale*sin(rad(point))-(foot.z+.02)*(1-cos(rad(point)))+.036*abs(sin(rad(roll)))
 height=max(0,target.z-foot.z-shift)
 return (target.x,target.y,yaw,height,point,roll),front

def raw_pose(a,flow,u,body):
 x,y,z,yaw,bank=body[:5]
 hip=V((x,y,a.pos[a.key('Pelvis')].z+z));orientation=rot(0,bank,yaw)
 feet=[];knees=[]
 for j,s in enumerate((-1,1)):
  f=flow.at(flow.feet[j],u)
  k=mix(yaw,f[2],.39 if j==0 else .38)+6*s
  pole=rot(0,0,k)@V((0,-1,0))
  if u<31:
   seq=[(0,1.77,3.26,9.53,11.19),(2,21.5,23,28.36,29.92)] if s<0 else [(1,12.22,13.82,19.11,20.49)]
   for n,start,hit,release,stop in seq:
    w=pulse(u,start,hit,release,stop)
    if w<=0:continue
    guide=flow.at(flow.tucks[n],u)
    dst,normal=toss(a,s,hip,guide,orientation)
    f=tuple(mix(v,d,w) for v,d in zip(f,dst))
    pole=unit(pole.lerp(normal,w))
  if u>121 or u<1.9:
   x1,y1,angle,h,point,roll,heading=flow.at(flow.pivots[j],u)
   weight=step(u,121,124) if u>121 else 1-step(u,.1,1.9)
   f=tuple(mix(v,d,weight) for v,d in zip(f,(x1,y1,angle,h,point,roll)))
   aim=rot(0,0,heading)@V((0,-1,0))
   if j:
    # Hold the knee just below the hip on the first sweeping attitude.
    w=pulse(u,130,132.0,135.65,137.82)
    f=list(f)
    f[3]+=.066*w
    aim.z-=1.39*w
    # On the first pass the moving thigh comes towards the viewer.
    # On the return the boot travels behind the planted calf. Preserve
    # the visible horizontal arcs and clear the puffed fabric in depth.
    pass1=peak(u,136.31,2.61,1.78)
    pass2=peak(u,147.51,3.18,1.79)
    aim.y-=.34*pass1
    f[1]+=-.069*pass1+.196*pass2
    aim.z-=.48*pulse(u,143.4,145,147,148.28)
   else:
    aim.z-=.62*pulse(u,138.46,139.7,141,142.8)
   pole=unit(pole.lerp(aim,weight))
  feet.append(f)
  knees.append(pole)
 return feet,knees


def condition(a,flow):
 # Smooth in 3-D *after* lifting the knee from the camera plane. Depth,
 # especially in the first 80 ms of a tuck, is more sensitive than x or z.
 u=flow.t*12.5
 f=np.zeros((len(u),2,9))
 for i,v in enumerate(u):
  feet,knees=raw_pose(a,flow,v,flow.pose(v))
  for j in [0,1]:
   f[i,j,:6]=feet[j];f[i,j,6:]=list(knees[j])
 f[:,:,2]+=u[:,None]*(360./154)
 first=envelope(u,.7,1.9,29.4,32.25)
 turn=envelope(u,121,124,154,155)
 turn=np.maximum(turn,envelope(u,-1,-.01,.14,1.22))
 out=f.copy()
 for j,s in enumerate((-1,1)):
  lift=np.maximum(envelope(u,1.63,2.65,10,11.48),envelope(u,21.17,22.32,28.2,30)) if j==0 else envelope(u,12.1,13.04,19.26,20.83)
  for k in range(9):
   sigma=(.024,.055,.031,.021,.024,.033,.044,.048,.049)[k]
   gain=first*lift if k not in (6,7,8) else first
   x=flow.average(f[:,j,k],sigma,-.008)
   if k==1:
    # Keep the heel back on the preparation instead of shooting it
    # through the support calf as the knee begins to rise.
    x+=.051*envelope(u,12.14,13.3,13.59,14.35) if j else .047*envelope(u,1.91,2.67,2.9,4)
   out[:,j,k]=mix(f[:,j,k],x,gain)
   out[:,j,k]=mix(out[:,j,k],flow.average(f[:,j,k],sigma*.657),turn)
 # The take-off and the descent must meet the planted leg without a
 # reversal in acceleration. Filter through both joins, including depth.
 for j in (0,1):
  gate=envelope(u,0,1.31,30.1,32)
  for k,width in enumerate((.034,.048,.03,.028,.029,.032,.043,.043,.043)):
   src=out[:,j,k]
   out[:,j,k]=mix(src,flow.average(src,width),gate)
  # Retain the short high accent, in particular for the left heel.
  if j==1:
   out[:,j,3]+=.017*envelope(u,14.5,15.31,16.83,17.67)
   # Hold the second heel near the hem for one more accent. Release
   # into the downbeat, retaining a smooth vertical velocity on both sides.
   tap=.068*envelope(u,16.10,16.93,17.07,17.64)-.046*envelope(u,17.52,18.04,18.27,19.3)
   out[:,j,3]+=flow.average(tap,.037)
   out[:,j,3]-=.026*envelope(u,12.1,12.84,13.09,14.15)
   out[:,j,3]=np.maximum(out[:,j,3],0)
  out[:,j,2]=mix(out[:,j,2],flow.average(out[:,j,2],.026),turn)
  out[:,j,4]=mix(out[:,j,4],flow.average(out[:,j,4],.032),turn)
 out[:,:,2]-=u[:,None]*(360/154.)
 flow.footwork=out

def pose(a,flow,u,body):
 values=flow.at(flow.footwork,u)
 return [tuple(x[:6]) for x in values],[unit(x[6:]) for x in values]

