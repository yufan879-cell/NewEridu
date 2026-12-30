"""Hand choreography for the two supplied Remielle armatures.
Distances in metres, times refer to the projected 16-second performance.
The wing rails use their own pose parameter. Only those rails and the coarse
body keys share a clock. Hands, finger closure, gaze and feet keep their own.
"""
from stage import *
from rig import foot

BEAT=Track([
 (0,0),(.56,.76),(1.16,1.7),(2.1,2.12),(2.96,2.63),(3.53,3.26),(3.95,3.98),
 (4.68,4.50),(5.25,5.36),(5.58,5.84),(6.01,6.33),(6.49,6.91),
 (6.9,7.42),(7.24,7.75),(7.91,8.59),(8.35,8.96),(9,9.44),(10.05,10.37),
 (11.54,11.58),(12.04,12.116),(12.5,12.75),(13.09,13.54),(13.8,14.1),
 (14.72,14.85),(16,16)],loop=16)

# Follow a low feather to the end, let the wrist float off just before the
# tip. Hold the crook of the other wing and make two unequal passes over it.
# Each waypoint is (time, wrist x,y,z, finger tension, elbow opening).
GATHER=Track([
 (2.38,-.228,-.146,1.013,.18,.72),
 (2.91,-.193,-.205,1.038,.216,.86),
 (3.25,-.131,-.234,1.158,.31,.82),
 (3.61,-.051,-.226,1.247,.212,.88),
 (3.87,.029,-.247,1.251,.126,.87),
 (4.13,.052,-.246,1.203,.061,.78),
 (4.37,.047,-.256,1.214,.075,.91),
 (4.73,.003,-.261,1.173,.109,1.07),
 (5.14,-.105,-.250,1.100,.089,1.11),
 (5.32,-.155,-.251,1.083,.126,.93),
 (5.57,-.201,-.272,1.114,.228,.92),
 (5.91,-.204,-.224,1.065,.319,.81),
 (6.42,-.173,-.154,.977,.226,.66)])
CRADLE=Track([
 (1.58,.216,-.127,.962,.22,.73),
 (2.15,.274,-.127,1.011,.18,.7),
 (2.83,.325,-.148,1.066,.134,.71),
 (3.21,.328,-.192,1.059,.093,.77),
 (3.65,.273,-.169,.976,.097,1.006),
 (3.98,.231,-.154,.976,.163,1.07),
 (4.39,.229,-.151,1.008,.255,1.23),
 (4.71,.206,-.149,.987,.238,1.17),
 (5.18,.172,-.143,.958,.176,.99),
 (5.49,.198,-.166,.953,.115,1.17),
 (5.85,.27,-.147,.991,.094,.94),
 (6.26,.273,-.107,1.041,.217,.82),
 (6.76,.202,-.14,.981,.312,.76)])
BRUSH=Track([
 (6.5,-.218,-.118,1.002,.17,.854),
 (6.96,-.302,-.168,1.124,.158,.802),
 (7.28,-.358,-.171,1.226,.197,.71),
 (7.7,-.345,-.17,1.362,.303,.94),
 (8.11,-.323,-.185,1.484,.186,.969),
 (8.53,-.354,-.194,1.545,.098,.856),
 (8.81,-.353,-.195,1.526,.082,.811),
 (9.22,-.322,-.204,1.439,.123,.731),
 (9.58,-.308,-.193,1.375,.188,.672),
 (9.85,-.29,-.204,1.387,.249,.603),
 (10.21,-.298,-.217,1.456,.264,.731),
 (10.72,-.35,-.201,1.542,.088,.921),
 (11.04,-.357,-.187,1.527,.065,.994),
 (11.55,-.322,-.164,1.413,.161,.793),
 (11.93,-.289,-.173,1.374,.24,.831),
 (12.24,-.229,-.237,1.332,.32,.894),
 (12.68,-.276,-.226,1.191,.218,.854),
 (13.08,-.282,-.17,1.056,.108,.765),
 (13.74,-.221,-.104,.966,.217,.706)])
STEADY=Track([
 (6.71,.166,-.118,.98,.166,.64),
 (7.16,.077,-.225,1.059,.213,.67),
 (7.61,-.069,-.287,1.124,.255,.72),
 (8.03,-.151,-.263,1.166,.18,.85),
 (8.51,-.183,-.242,1.203,.153,.889),
 (8.85,-.186,-.223,1.19,.163,.852),
 (9.45,-.191,-.215,1.143,.253,.782),
 (9.84,-.18,-.229,1.126,.268,.751),
 (10.38,-.169,-.251,1.163,.186,.722),
 (10.86,-.19,-.231,1.181,.153,.811),
 (11.43,-.174,-.215,1.157,.22,.722),
 (11.84,-.154,-.222,1.11,.264,.676),
 (12.15,-.138,-.239,1.089,.214,.694),
 (12.57,-.042,-.285,1.103,.136,.822),
 (13.06,.111,-.231,1.043,.249,.63),
 (13.59,.194,-.142,.973,.19,.79)])

# Slow arcs at the hips and different phase shifts along the spine. Let the
# eyes seek the other wing before the torso unwinds from the first stroke.
def body_motion(time,base):
 body=np.array([base(BEAT(float(t))[0]) for t in time.t])
 data=np.empty_like(body)
 for i,(blur,lag,gain) in enumerate([
   (.094,.079,1.35),(.102,.069,1.23),(.093,.034,1.13),
   (.097,.066,1.22),(.09,.067,1.24),(.096,.024,1.24),
   (.087,.022,1.35),(.085,.002,1.12),(.102,-.091,1.16),
   (.097,-.058,1.24),(.102,-.124,1.17)]):
  data[:,i]=time.average(body[:,i],blur,lag)*gain
 for i,tm in enumerate(time.t):
  t=float(tm)
  bend=peak(t,3.91,.53,.43)+.86*peak(t,5.25,.66,.55)
  down=peak(t,9.66,.84,.8)+.68*peak(t,11.73,.68,.57)
  high=peak(t,8.49,.66,.73)+.83*peak(t,10.73,.71,.81)
  # Weight transferred through the left heel, then back into the right.
  data[i,0]+=.012*bend+.011*down-.009*high
  data[i,2]+=.0081*high-.0094*down-.004*bend
  data[i,3]+=1.25*bend-1.41*high
  data[i,5]+=2.4*bend+2.65*down-1.73*high
  data[i,6]+=.91*bend+1.76*down-1.53*high
  data[i,7]+=2.73*bend+3.38*down-3.47*high
  data[i,8]+=4.72*bend+6.83*down-3.75*high
  data[i,9]+=2.7*bend+2.41*down-1.86*high
  data[i,10]+=-3.17*bend+3.16*down-3.84*high
 return time.average(data,.045)

def feet(t,low,high,spring,yaw):
 # First the ball of the rear foot bears the weight, then the leg is
 # picked up for a short diagonal step. Only move the foot in the air.
 exchange=pulse(t,6.479,6.814,13.359,13.685)
 lift=.034*peak(t,6.65,.216,.191)+.027*peak(t,13.52,.219,.225)
 relax=peak(t,2.39,.93,1.05)+.77*peak(t,4.1,.74,.84)
 pull=peak(t,9.59,.92,.84)+.92*peak(t,11.86,.88,.74)
 stretch=peak(t,8.43,.83,1.02)+.8*peak(t,10.67,.79,.71)
 heel=4.5+8.76*low+5.12*spring-4.21*exchange+157*lift+7.1*relax
 toe=1.06+9.45*high+4.37*spring+6.1*stretch+4.23*pull
 legs=(foot(-.066+.019*exchange,.063+.045*exchange,-10-8*exchange,lift,heel),
       foot(.051,-.057,9,0,toe))
 # Subtle flexion as the hand reaches, then extend through the crest.
 dip=.008*relax+.011*pull-.006*stretch+.008*peak(t,5.41,.7,.59)
 dip+=.009*peak(t,6.77,.29,.45)+.009*peak(t,13.56,.31,.47)
 director=.76*yaw+2.85*low-5.41*high+2.72*pull
 inward=pulse(t,1.61,2.21,2.74,3.49)
 poles=(-4.2+director+7*relax-2.3*exchange-15.7*inward,5.1+.91*director-5.38*stretch+3.59*inward)
 return legs,poles,dip

def guide_height(a,t,low,high,spring,xyz,hip,torso,head):
 # The polishing paths are authored relative to the undipped body.
 # Calibrate that height once per pose with the same sole and hip limits.
 from rig import Body
 if not hasattr(a,'level'):a.level={}
 if a.filter_frame not in a.level:
  spread=pulse(t,6.47,6.83,13.32,13.72)
  rise=.0245*peak(t,6.65,.213,.193)+.019*peak(t,13.52,.211,.215)
  heel=5.4+9.86*low+5.72*spring-4.75*spread+183*rise
  ref=(foot(-.066-.021*spread,.063-.048*spread,-10-5*spread,rise,heel),
       foot(.051,-.057,9,0,1.13+10.45*high+4.37*spring+3.81*peak(t,10.66,.74,.71)))
  a.level[a.filter_frame]=Body(a,xyz,hip,torso,head,ref).xyz.z
 return a.level[a.filter_frame]

def primary(q,d,i,t,weight,moon):
 # Curve around the elbow, bringing the inside part of the arch into reach
 # before the first sweep. Flex back at the wrist on each release.
 if weight<=0:return q
 phase=tau*t/16
 target=V([(-.114,.152,.042),(-.147,.063,.097),(-.142,-.053,.037),
           (-.05,-.146,.11),(-.023,-.118,.175),(.112,-.078,.19),(.189,.00,.055)][i])
 drag=peak(t,9.74,.81,.71)+.75*peak(t,11.82,.8,.73)
 up=peak(t,8.62,.57,.65)+.86*peak(t,10.77,.71,.64)
 target.x+=.011*sin(phase*4-i*.47)+(.004*drag+.004*up)*i/6
 target.z+=.009*sin(phase*6-i*.4)+(.014*up-.018*drag)*i/6
 old=unit(q@d)
 forward=unit(old.lerp(unit(target),.92*weight))
 q=old.rotation_difference(forward)@q
 if i>=3:
  facing=fit(d,V((0,.062,-.148)),forward,V((.88,.17,-.29)))
  q=q.slerp(facing,.55*weight)
  # The leading edge turns away from the puff sleeve. Keep this twist
  # around the primary itself so it does not displace the next hinge.
  roll=-32*pulse(t,7.95,8.585,9.26,10.02)-25*pulse(t,9.96,10.45,11.05,11.48)
  roll+=6*peak(t,11.75,.47,.43)
  if moon:
   roll-=26*pulse(t,8.12,8.56,8.97,9.24)+31*pulse(t,10.09,10.6,11.08,11.45)
   roll+=6*peak(t,9.5,.28,.38)+4*peak(t,11.57,.23,.21)
  q=Q(unit(q@d),rad(weight*roll*(1. if i<5 else .44 if i==5 else 0.)))@q
 return q

def fingers(a,c,s,t,low,high,swing):
 # Give each knuckle an independent lag. The pad of the index finger lands
 # before the other three, and is the last to break contact on the return.
 k=lambda n:a.key(c+' Finger'+n)
 across=a.pos[k('4')]-a.pos[k('1')]
 normal=unit(across.cross(a.pos[k('2')]-a.pos[a.key(c+' Hand')]))*s
 bend=unit(across)*s
 def flex(time):
  light=(GATHER if s<0 else CRADLE)(time)[3]
  tip=(BRUSH if s<0 else STEADY)(time)[3]
  loose=.216+.053*swing-.038*sin(tau*time/16*7+s)
  return mix(mix(loose,light,low),tip,high)
 for j in range(4):
  delay=.024*j
  grouping=(1.0-.46*high-.27*low) if s<0 else 1.-.39*high-.18*low
  spread=(-1.4,-.4,.54,1.64)[j]*(1.6+3.11*(low+high)+.64*swing)*grouping
  n=str(j+1)
  for joint,bendAngle in enumerate([48,78,42]):
   amount=flex(t-delay-joint*.015)*(.68+.196*j)+.028*j
   if s<0:amount-=.026*low+.014*high-.013*j*high
   else:amount+=.022*high+.021*j*low
   if joint==0:
    q=Q(bend,rad(bendAngle*amount))@Q(normal,rad(s*spread))
   else:q=Q(bend,rad(bendAngle*amount))
   a.place(k(n+('' if joint==0 else str(joint))),q)
 thumb=.19+flex(t+.034)*.657+.146*(1-low-high)
 a.place(k('0'),rot(-12*thumb,15*s*thumb,29*s*thumb))
 a.place(k('01'),Q(bend,rad(25*thumb)))
 a.place(k('02'),Q(bend,rad(36*thumb)))

def stroke(b,s,t,chains,moon):
 a=b.a
 c='R' if s<0 else 'L'
 phase=tau*t/16
 under=pulse(t,2.28,3.61,5.86,6.59) if s<0 else pulse(t,1.55,2.89,5.92,6.96)
 up=pulse(t,6.49,7.67,12.44,13.75) if s<0 else pulse(t,6.81,7.86,12.48,13.59)
 swing=sin(phase*6+s*.92)+.42*cos(phase*10+.814*s)
 sway=sin(phase*4+.26*s)
 rest=b.shoulder(s)+b.q@V((s*(.145+.016*swing+.049*moon),-.106-.021*sway,-.383+.011*swing))
 low=(GATHER if s<0 else CRADLE)(t)
 high=(BRUSH if s<0 else STEADY)(t)
 lap=V(low[:3]);arch=V(high[:3])
 lap.z+=b.heave;arch.z+=b.heave
 grip=under+up
 opening=mix(mix(.68+.112*swing,low[4],under),high[4],up)
 if s<0:
  sweep=step(t,4.22,5.44)
  second=peak(t,9.68,.77,.62)+peak(t,11.81,.57,.67)
  along=V((.77-.49*sweep,-.49-.17*sweep,-.481-.012*sweep))
  pad=V((.112,.16+.37*sweep,-.94))
  follow=V((-.59-.01*second,.396,.87+.13*second))
  inner=V((-.737,.751,-.112+.19*second))
  pole=V((opening,-.71,-.81)).lerp(V((opening,.51,-.98)),under).lerp(V((.47*opening,1.03,-.81)),up)
  lap+=V((-.012,-.022-.008*moon,.013))
  lap.z-=.032*peak(t,4.31,.54,.34)
  lap+=V((-.004,-.034,.019))*peak(t,3.94,.369,.271)
  lap+=V((.005,.008,-.008))*pulse(t,4.35,4.57,4.96,5.19)
  lap+=V((.015,.0,-.025))*peak(t,5.11,.221,.206)
  lap+=V((-.024,0,.012))*peak(t,5.23,.33,.34)
  arch.y-=.039+.01*moon
  arch.x-=.008+.019*peak(t,8.44,.64,.52)
  arch.z-=.009
  arch+=V((.009,-.014,-.003))*pulse(t,8.2,8.53,9.07,9.48)
  arch+=V((-.007,-.017,-.004))*pulse(t,10.14,10.58,11.14,11.56)
  arch+=V((-.021,.012,-.008))*peak(t,11.89,.44,.39)
  arch+=V((.014,.012,.005))*peak(t,9.56,.53,.5)
  arch+=V((-.023,.007,.012))*peak(t,10.83,.77,.5)
  arch+=V((-.012,.008,.009))*peak(t,8.31,.37,.34)
  arch+=V((-.022,.007,-.003))*peak(t,11.84,.58,.36)*moon
  arch+=V((-.005,.009,.006))*peak(t,8.47,.3,.31)*moon
  if moon:
   arch+=V((.008,-.007,.011))*peak(t,9.116,.24,.29)
   arch+=V((-.006,-.014,-.002))*peak(t,10.86,.21,.29)
   arch+=V((-.022,.007,.003))*peak(t,11.33,.198,.24)
   ease=peak(t,11.284,.175,.229)
   pole.x-=.092*ease
   arch+=V((.013,-.007,.004))*ease
  lap+=V((-.002,-.009,.014))*pulse(t,4.03,4.32,4.71,4.91)*moon
 else:
  along=V((-.21,-.86,.157))
  pad=V((.095,.26,.915))
  follow=V((-.914,.32,.39))
  inner=V((-.11,.644,.87))
  pole=V((opening,-.67,-.774)).lerp(V((opening,-.39,-.39)),under).lerp(V((opening,1.23,-.47)),up)
  lap+=V((-.031+.018*moon,.009,-.016))
  lap+=V((.024,.012,.005))*pulse(t,4.06,4.31,5.12,5.4)
  lap+=V((-.039,.028,.009))*peak(t,3.82,.32,.22)
  lap+=V((-.045,.042,.009))*peak(t,5.76,.31,.31)
  lap+=V((.013,-.019,.014))*pulse(t,3.92,4.16,4.53,4.81)
  lap+=V((.017,-.058,.011))*peak(t,5.17,.8,.56)
  lap+=V((-.004,.011,-.009))*pulse(t,3.97,4.27,4.49,4.73)
  if moon:
   pole.x+=.368*under
   pole.y+=.433*under
   lap+=V((-.014,.023,-.007))*pulse(t,3.95,4.18,4.79,5.03)
   lap+=V((.047,.001,.018))*peak(t,3.81,.32,.24)
   lap+=V((.047,-.011,.024))*peak(t,5.84,.38,.49)
   lap+=V((.003,.017,.007))*peak(t,5.35,.41,.283)
   lap+=V((.018,-.009,.022))*pulse(t,3.62,3.99,4.25,4.74)
   lap+=V((.016,.003,.004))*pulse(t,4.47,4.81,5.45,5.71)
   lap+=V((-.009,.013,.007))*peak(t,5.68,.139,.244)
   lap+=V((-.005,.006,.003))*peak(t,5.526,.16,.153)
  arch+=V((-.028,-.032-.012*moon,.035))
  # Her left fingertips follow underneath the right elbow. The elbow
  # rises ahead of the support, so this is not a rigid two-hand hold.
  cradle=a.elbow['R']+V((.105,-.112+.004*moon,-.049+.005*moon))
  arch=arch.lerp(cradle,pulse(t,7.56,8.27,11.97,12.68)*.902)
  if not moon:
   arch+=V((.003,-.004,-.006))*peak(t,8.72,.46,.46)
 # Move out from the waist during a change of grip, opening the elbows
 # before extending the fingers. Never reverse the palm relative to the ulna.
 if getattr(a,'seashade',False):
  from tide import drop
  lap.z-=drop(t);arch.z-=drop(t)
  if s>0:
   # Pass in front of the pearl belt, then nest the inner fingers
   # under the feather edge as the wrist turns upward.
   lap+=V((.019,-.036,.012))*peak(t,3.854,.316,.291)
   lap+=V((-.001,-.008,.014))*pulse(t,4.02,4.20,4.4,4.59)
   # Circle the raised flower clasp, letting the forearm leave first.
   # The last three fingers trail along the outer curve on release.
   lap+=V((.030,-.007,.003))*pulse(t,5.27,5.54,5.80,6.04)
  else:
   lap+=V((.001,.004,-.005))*peak(t,5.07,.14,.17)
   arch+=V((-.019,.0,.005))*peak(t,9.158,.165,.179)
   arch+=V((.0,.003,.002))*peak(t,9.074,.09,.081)
   arch+=V((-.01,.009,-.001))*peak(t,10.613,.21,.23)
   arch+=V((-.0095,.0015,-.001))*peak(t,11.331,.18,.14)
  rest+=V((s*.029,-.028,-.015))
  spread=sin(pi*under)+sin(pi*up)
  rest.x+=s*.037*spread
 target=rest.lerp(lap,under).lerp(arch,up)
 target+=b.q@V((s*.019,-.062,.017))*sin(pi*up)
 target+=b.q@V((s*.022,-.051,.019))*sin(pi*under)
 reach=(.25-.37*grip,.22+.37*grip,-.92+.56*under+1.24*up)
 def solve(**opts):
  b.arm(s,reach,.17,pole=pole,raise_by=.057+.148*under+.298*up,world=target,**opts)
 def relative(world):
  v=b.q.inverted()@world
  return (v.x*s,-v.y,v.z)
 solve()
 fore=unit(a.hands[c][0]-a.elbow[c])
 guide=(b.q@V((s*.043,-.039,-.96))).lerp(along,under).lerp(follow,up)
 guide.y-=.514*sin(pi*grip)
 aim=unit(guide)
 angle=math.acos(clamp(fore.dot(aim),-1.,1.))
 bend=.513*math.tanh(angle/.513)
 axis=fore.slerp(aim,bend/max(.000001,angle))
 palm=(b.q@V((-.879*s,-.29,-.065))).lerp(pad,under).lerp(inner,up)
 if s<0:
  q1=a.matrix(a.key('R Forearm')).to_quaternion()
  k=lambda n:a.pos[a.key('R '+n)]
  base=k('Finger2')-k('Hand')
  flat=unit(base.cross(k('Finger4')-k('Finger1')))
  pad=(q1@base).rotation_difference(axis)@q1@flat
  # Roll from a relaxed presentation to brush with the side of the hand.
  show=Q(axis,rad(69+14*second+7*sin(phase*6)))@pad
  palm=(b.q@V((.879,-.29,-.065))).lerp(V((.112,.16+.37*sweep,-.94)),under).lerp(show,up)
 else:
  pad2=unit(axis.cross(palm)).cross(axis)
  palm=Q(axis,rad(16*under+5*up))@pad2
 solve(hand=relative(axis),palm=relative(palm))
 fingers(a,c,s,t,under,up,swing)

