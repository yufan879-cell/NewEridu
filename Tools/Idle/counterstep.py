"""Opposition and changes of hand height during the solo.
The handoffs and the near-claps use the moving shoulder frame. Each wrist
can pass the tiered skirt without changing any pose of the supporting leg.
"""
from rig import *

# The lowered wrists are in front of the skirt on the two quarter turns.
# The wrist on the outside of the turn describes the wider arc.
# Time, reach out/forward/down on the R, then on the L, and finger pitch.
LOWER=Track([
 (0,.34,.24,-.887, .34,.24,-.887,-78),
 (1,.327,.498,-.775, .341,.383,-.812,-74),
 (2,.022,.779,-.603, .282,.541,-.756,-64),
 (3,.121,.651,-.43, .22,.63,-.47,-49),
 (4,.11,.614,-.07, .03,.574,-.03,22),
 (8,.24,.65,-.18, .06,.623,-.15,37),
 (9,.26,.69,-.465, .032,.662,-.331,-5),
 (10,.234,.719,-.572, .012,.762,-.436,-21),
 (11,.213,.726,-.596, -.043,.789,-.499,-19),
 (12,.242,.643,-.711, .218,.637,-.691,-51),
 (13,.27,.667,-.619, .266,.622,-.412,-36),
 (14,.14,.73,-.49, .239,.589,-.29,-27),
 (15,.027,.60,-.105, .198,.594,-.052,59),
 (18,.077,.625,-.23, .32,.646,-.251,42),
 (19,.019,.791,-.374, .327,.68,-.423,-9),
 (20,.047,.774,-.562, .234,.691,-.592,-18),
 (21,.017,.792,-.558, .206,.764,-.594,-25),
 (22,.194,.636,-.694, .243,.645,-.688,-55),
 (23,.206,.601,-.427, .175,.722,-.463,-35),
 (24,.19,.554,-.054, .041,.597,-.06,51),
 (28,.266,.611,-.149, .062,.648,-.277,36),
 (29,.236,.669,-.436, .061,.757,-.47,-18),
 (30,.176,.722,-.609, .091,.706,-.583,-43),
 (31,.105,.709,-.646, .146,.744,-.587,-44),
 (32,.097,.689,-.543, .214,.707,-.56,-35),
 (33,.012,.7,-.33, .214,.62,-.39,-16),
 (34,-.111,.594,-.027, .243,.58,-.104,22),
 (35,-.167,.567,.007, .268,.56,.018,47),
 (36,-.019,.61,-.154, .198,.574,-.249,23),
 (37,.145,.733,-.489, .217,.68,-.477,-11),
 (38,.237,.675,-.39, .13,.671,-.474,-14),
 (39,.227,.666,-.259, .012,.692,-.235,-6),
 (40,.084,.66,-.069, .022,.663,.016,41)])

# The hands come down together in the first profile, pass over the head
# in unison, then drift apart in a second profile. Do not force a common
# hand position during either passage.
SWEEP=Track([
 (40,.03,.611,-.05,54,.16,.68),
 (41,-.019,.646,-.043,59,.124,.61),
 (42,-.033,.708,-.218,33,.14,.74),
 (43,-.045,.74,-.512,-41,.128,.82),
 (44,-.052,.658,-.693,-62,.117,.71),
 (46,-.062,.596,-.768,-74,.098,.57),
 (48,-.06,.596,-.75,-70,.098,.57),
 (49,-.06,.614,-.745,-69,.099,.56),
 (50,-.068,.797,-.57,-36,.093,.55),
 (51,-.082,.986,-.063,2,.061,.36),
 (52,-.098,.788,.601,41,.067,.41),
 (53,-.104,.545,.837,56,.092,.45),
 (54,-.102,.687,.711,52,.061,.44),
 (55,-.102,.907,.389,29,.062,.41),
 (56,-.096,.968,.071,6,.067,.31),
 (57,-.089,.934,-.308,-15,.064,.29),
 (58,-.083,.815,-.521,-24,.08,.28),
 (59,-.056,.751,-.599,-29,.079,.43),
 (60,-.019,.751,-.589,-26,.08,.48),
 (61,.061,.777,-.547,-26,.085,.5),
 (62,.099,.844,-.44,-23,.091,.56),
 (63,.092,.899,-.23,13,.078,.49)])

# At the third clap the left cuff goes above the right and the two arms
# separate in a plie. Offset in depth as well as height through the crossing.
PASS=Track([
 # frame, reach, forward, up, rise of L wrist, depth of R wrist, finger axis
 (117.35,.083,.485,.16,.104,-.011,-.07,.244,.991),
 (118,.033,.525,.197,.139,-.018,-.13,.262,.979),
 (118.82,-.005,.578,.111,.05,.013,-.251,.299,.906),
 (119.18,-.041,.605,.057,.085,.057,-.434,.375,.754),
 (119.67,-.239,.687,-.172,.199,.087,-.786,.476,.118),
 (120.04,-.312,.728,-.369,.196,.082,-.862,.449,-.172),
 (120.43,-.148,.759,-.522,.165,.069,-.585,.567,-.462),
 (121,.081,.669,-.688,.061,.039,-.144,.599,-.768),
 (121.67,.319,.582,-.718,.008,.001,.308,.399,-.84),
 (122.14,.627,.441,-.605,.002,0,.589,.265,-.653),
 (123,.938,.167,-.255,.002,0,.906,.174,-.208)])

def rail(u,s,offset,pole):
 ox,fw,up=offset
 q=V(pole)
 over=V((0.,0.,0.))
 grip=1.
 active=(pulse(u,.24,1.23,2.92,4.02)+pulse(u,8.23,9.86,13.76,14.99)
         +pulse(u,18.07,19.17,22.94,24.04)+pulse(u,28.32,29.8,31.94,34.3)
         +pulse(u,35.5,36.91,38.87,40.44))
 z=None
 if active:
  row=LOWER(u-.067*s)
  x,y,h=row[3:6] if s>0 else row[0:3]
  ox=mix(ox,x,active);fw=mix(fw,y,active);up=mix(up,h,active)
  q=q.lerp(V((.88,.089,-.78)),active)
  z=rad(row[6])
  over=V((-.083+.105*s*sin(.8*u),cos(z),sin(z)))*active
 if 32<u<36.7:
  k=pulse(u,32,33.45,35.48,36.7)
  fw+=.052*k
  q=q.lerp(V((.771,.147,-.649)),k)
 sweep=pulse(u,39.88,41.23,61.75,63.62)
 if sweep:
  x,y,h,theta,spread,elbow=SWEEP(u)
  split=step(u,58,62.5)
  clasp=pulse(u,42,44,58.4,61)
  ox=mix(ox,x+.012*peak(u,43.23,1.18)-clasp*(.037*peak(u,46.38,2.91,4.95)+.003)+.018*s*split,sweep)
  fw=mix(fw,y-.068*s*split,sweep)
  up=mix(up,h-.051*s*split,sweep)
  q=q.lerp(V((elbow,.173,-.88)),sweep)
  z=rad(theta)
  over+=V((-spread-.015*clasp-.054*peak(u,53.1,1.07),cos(z),sin(z)))*sweep
 together=max(pulse(u,108.55,109.83,111.43,112.61),pulse(u,113.73,114.95,116.17,117.35))
 if together:
  close=.037*peak(u,110.54,1.26,1.38)+.057*peak(u,115.59,1.19)
  ox=mix(ox,.018-close+.044*s*peak(u,111,1.57),together)
  up=mix(up,.126+s*.022,together)
  fw=mix(fw,.517+s*.016,together)
  q=q.lerp(V((.738,-.16,-.855)),together)
  over+=V((-.173,.113,.978))*together
 ox+=.045*peak(u,116.89,1.09,1.36)
 drop=pulse(u,117.34,118.49,122.02,123.04)
 cross=pulse(u,119.06,119.83,120.23,121.64)
 if drop:
  x,y,h,dz,dy,a,b,c=PASS(u)
  ox=mix(ox,x,drop)
  fw=mix(fw,y-s*dy,drop)
  up=mix(up,h+s*dz,drop)
  q=q.lerp(V((.816,-.021,-.778)),drop)
  over=over.lerp(V((a,b,c)),drop)
 # Hold the right palm below the cheek on the tucked-leg beat.
 sign=peak(u,16.08,1.58,2.08)
 if s<0:
  ox+=.117*sign-.047*peak(u,4.12,1.15)
  up-=.079*sign+.039*peak(u,18,1.29)
  ox+=.338*peak(u,108.34,1.61,1.66)+.512*pulse(u,116.03,117.21,118.05,119.09)
  up+=.057*peak(u,108.39,1.2)-.062*peak(u,117.75,1.24)
 else:
  ox-=.066*sign
  up-=.095*sign
  ox+=.25*peak(u,113.46,1.65)
  up+=.126*peak(u,113.45,1.88)
  ox-=.063*peak(u,117.81,1.45)
  up+=.087*peak(u,117.62,1.31)
  up+=.092*peak(u,4.62,1.29)
 # Meet just to the right of centre, then follow the outside hand.
 shift=.126*peak(u,110.82,1.49)+.119*peak(u,115.54,1.61)+.154*peak(u,119.,.91)
 ox-=s*shift
 return (ox,fw,up),q,(over,active,sweep,together,cross,drop)

def wrist(s,v,axis,palm):
 over,active,sweep,together,cross,drop=v
 w=clamp(active+sweep+together+cross+drop)
 if w:
  axis=unit(axis.lerp(unit(over),w*.925))
  palm=palm.lerp(V((-.93,.25,-.13)),active*.84)
  palm=palm.lerp(V((-.97,.159,.072)),sweep*.96)
  palm=palm.lerp(V((-.814,.487,-.03)),together)
  palm=palm.lerp(V((-.47,.14,-.927)),cross)
 return axis,palm

