"""A hand signal, ink bird and the answering nod."""
from rig import *
from ornament import *

PORTRAIT=Track([
 # pelvis x,z,yaw,bank, torso pitch/tilt/yaw, head pitch/tilt/yaw
 (0,.008,-.014,29,-2,  1, 0, 36,  4, 0,  8),
 (5,.011,-.013,30,-2,  0, 0, 36,  3, 1, 11),
 (9,.012,-.016,30, 0,  1, 1, 36,  0, 0, 27),
 (13,.016,-.020,29,2,  1,-2, 33, -2, 0, 44),
 (16,.018,-.022,24,4, -1,-4, 25, -3, 2, 55),
 (20,.021,-.018,19,5, -2,-6, 19, -5, 2, 61),
 (24,.027,-.015,15,5, -3,-6, 15, -7,-2, 62),
 (27,.021,-.020,12,4,  0,-4, 13, -2,-5, 33),
 (30,.015,-.018,12,3,  1,-1, 12,  5,-4,  6),
 (33,.019,-.015,15,4,  0,-3, 14,  3, 0, -1),
 (38,.024,-.014,13,5, -1,-5, 10,  2, 2, -5),
 (44,.025,-.016,12,5, -1,-5,  8,  3, 0, -6),
 (50,.024,-.020,11,4,  0,-4,  7,  3,-1, -5),
 (55,.021,-.018,11,4,  0,-5,  8,  1,-1, -4),
 (61,.021,-.015,12,5, -2,-6, 10,  0,-1, -3),
 (64,.018,-.017,12,5, -1,-5, 10,  2,-1, -1),
 (67,.020,-.025,15,4,  3,-3, 17,  9, 0, 17),
 (70,.018,-.028,20,4,  5, 0, 26, 15, 1, 38),
 (74,.019,-.019,22,5,  3,-2, 28,  8, 2, 36),
 (78,.023,-.013,22,5, -1,-5, 29,  4, 3, 38),
 (82,.025,-.015,21,5,  0,-4, 29,  4, 3, 40),
 (87,.024,-.017,22,5,  1,-3, 30,  6, 2, 40),
 (91,.021,-.019,22,5,  2,-1, 31,  7, 1, 39),
 (96,.017,-.017,23,4,  2, 0, 29,  6, 2, 37),
 (100,.019,-.014,23,4,  0,-3, 29,  4, 4, 38),
 (105,.022,-.014,23,5,  0,-3, 30,  5, 4, 39),
 (110,.020,-.018,24,5,  3, 0, 30,  9, 6, 41),
 (114,.018,-.024,25,5,  6, 2, 31, 17, 7, 43),
 (119,.016,-.025,25,5,  7, 4, 32, 16, 7, 42),
 (124,.018,-.020,25,5,  4, 1, 33, 10, 6, 42),
 (129,.021,-.017,26,5,  2,-1, 34,  7, 3, 46),
 (135,.023,-.015,27,5,  1,-2, 37,  6, 0, 56),
 (141,.024,-.016,28,5,  2,-2, 39,  7,-1, 61),
 (145,.024,-.018,28,5,  1,-2, 39,  7,-2, 62),
 (147,.020,-.024,26,4,  3, 0, 38, 10, 0, 56),
 (150,.018,-.012,21,4, -2,-5, 24,  1,-3, 42),
 (153,.016,-.015,18,4, -2,-5, 17, -4,-1, 32),
 (156,.015,-.019,19,2,  1,-2, 18, -3, 0, 18),
 (160,.011,-.016,24,0,  2, 2, 27,  2, 2, 11),
 (164,.006,-.014,29,-2, 1, 3, 37,  5, 1,  6),
 (169,.006,-.017,30,-2, 1, 1, 37,  3,-1,  7),
 (174,.007,-.015,29,-2, 0, 0, 36,  3,-1,  8),
 (177,.008,-.014,29,-2, 1, 0, 36,  4, 0,  8)],loop=177)

# Elbow lead, finger direction and independent wrist roll follow the flourish.
down=(.15,.16,-.96,.18,.18,-1,-1,0,.07,.17)
hold=(.46,.451,.128,.083,.09,1,-.18,.97,-.23,.64)
rest=(.382,.556,-.005,.71,.57,.14,-.19,.08,1,.022)
PALM=Track([(n,*k) for n,k in [
 (0,down),(8,down),
 (11,(.26,.28,-.79,.19,.43,-.8,-.76,.51,.02,.17)),
 (13,(.633,.33,-.48,.16,.36,-.88,-.68,.7,-.1,.15)),
 (15,(.782,.55,-.044,.37,.34,-1,-.55,.62,-.39,.15)),
 (16.5,(.695,.588,.048,.83,.2,-.44,-.11,.8,-.51,.09)),
 (17.2,(.636,.598,.078,.774,.16,.519,-.141,.96,-.26,.071)),
 (18.2,(.566,.611,.102,-.13,.038,1,-.19,1,-.13,.051)),
 (19.5,(.781,.426,.163,.60,.15,.80,-.26,.98,-.31,.042)),
 (21,(.872,.436,.136,.86,.31,.22,.21,.56,-.8,.016)),
 (22.5,(.804,.515,.19,.856,.221,.441,-.32,.97,-.15,.14)),
 (24,(.688,.547,.214,.25,.084,.93,-.86,.45,.18,.11)),
 (27,(.54,.407,.26,-.37,.331,.89,-.91,.34,-.22,.12)),
 (30,(.452,.457,.246,-.69,.403,.57,-.24,.65,-.61,.031)),
 (31.6,(.695,.476,.145,.38,.91,-.07,.24,.17,-.95,.06)),
 (33,(.853,.441,.136,.906,.21,-.29,-.03,.45,-.919,.075)),
 (35,(.744,.494,.079,.818,.251,.53,-.26,.884,-.35,.02)),
 (37,(.565,.443,.165,.261,.31,.912,-.37,.91,-.4,.32)),
 (39,hold),(44,(.445,.465,.124,.042,.081,1,-.19,.965,-.23,.64)),
 (49,(.427,.471,.105,.053,.06,1,-.17,.96,-.23,.67)),
 (52,(.42,.479,.096,.123,.09,1,-.25,.92,-.16,.64)),
 (55,(.417,.497,.07,.213,.11,.96,-.31,.91,-.06,.58)),
 (58,(.444,.5,.004,.561,.35,.75,-.45,.83,.25,.42)),
 (61,(.47,.548,-.061,.716,.56,.345,-.41,.22,.89,.15)),
 (63,(.449,.553,-.096,.714,.62,.177,-.095,.11,1,.045)),
 (65,(.438,.539,-.145,.746,.56,.135,-.16,.10,1,.1)),
 (68,(.46,.604,-.291,.69,.68,.031,-.01,.02,1,.081)),
 (70,(.44,.578,-.325,.67,.65,.01,-.03,.03,1,.042)),
 (73,(.401,.565,-.172,.71,.578,.139,-.09,.10,1,.024)),
 (76,(.363,.52,-.008,.69,.6,.205,-.22,.07,1,.031)),
 (80,(.339,.507,.068,.66,.551,.25,-.24,.048,1,.041)),
 (83,(.337,.509,.061,.68,.54,.279,-.25,.048,1,.046)),
 (87,rest),(91,(.392,.58,-.031,.774,.49,.151,-.17,.08,1,.037)),
 (96,(.382,.552,.022,.713,.61,.128,-.19,.08,1,.026)),
 (99,(.341,.531,.06,.661,.56,.23,-.191,.08,1,.046)),
 (103,(.36,.532,.045,.69,.543,.137,-.185,.08,1,.04)),
 (108,rest),(113,(.391,.581,-.038,.71,.61,.118,-.15,.08,1,.028)),
 (117,(.43,.562,-.013,.77,.55,.11,-.12,.07,1,.041)),
 (122,(.408,.572,-.025,.75,.56,.11,-.18,.08,1,.024)),
 (127,rest),(134,(.36,.572,.011,.664,.61,.149,-.22,.09,1,.048)),
 (141,(.322,.599,.026,.678,.622,.129,-.227,.077,1,.045)),
 (145,(.325,.583,.019,.68,.634,.172,-.19,.07,1,.038)),
 (147,(.351,.629,-.057,.719,.622,.078,-.13,.09,1,.033)),
 (149,(.557,.659,.058,.79,.535,.12,-.16,.04,1,.015)),
 (151,(.74,.541,.087,.815,.496,.23,-.24,.06,1,.017)),
 (153,(.823,.498,.006,.664,.621,.49,-.33,.2,.91,.025)),
 (155,(.706,.505,-.211,.603,.67,.476,-.65,.371,.739,.078)),
 (157,(.411,.488,-.561,.64,.45,-.366,-.843,.431,.38,.156)),
 (160,(.195,.26,-.86,.44,.32,-.84,-.932,.22,.24,.176)),
 (164,(.143,.114,-.976,.083,.109,-1,-1,0,.07,.17)),
 (170,down),(177,down)]],loop=177)


APPROACH=Track([
 # Flight is relative to the supporting fingers up to the second launch.
 # The last two columns are pitch and heading during flight.
 (48,.289,.095,.421,-19,-56),(52,.224,.031,.332,-24,-53),
 (54,.159,.037,.291,-22,-54),(56,.134,.028,.262,-14,-58),
 (58,.093,.009,.246,-27,-64),(60,.062,-.002,.206,-25,-71),
 (61.7,.036,-.011,.154,-15,-71),(63,.012,-.005,.052,-8,-69),
 (64.06,0,0,0,0,-65),(71.8,0,0,0,0,-64),(75,0,0,0,0,-74),
 (82,0,0,0,0,-88),(88,0,0,0,0,-79),(93,0,0,0,0,-73),
 (98,0,0,0,0,-90),(102,0,0,0,0,-105),(106,0,0,0,0,-95),
 (113,0,0,0,0,-74),(118,0,0,0,0,-73),(125,0,0,0,0,-92),
 (131,0,0,0,0,-94),(137,0,0,0,0,-81),(144,0,0,0,0,-68),
 (148.25,0,0,0,0,-68),(148.6,.006,.002,.02,-6,-79),
 (149,.018,.006,.041,-22,-91),(150,.057,.018,.11,-14,-133),
 (151.5,.114,.021,.199,-26,-202),(153,.197,.043,.275,-22,-286),
 (155,.327,.062,.441,-12,-299),(157,.52,.064,.647,7,-300),
 (159,.653,.077,.854,19,-302),(162,.721,.089,.87,20,-310)])
# Chest, tail, head and fanning wings have separate clocks. A head dip
# precedes the downward pressure on the hands on the two deep bows.
CALL=Track([
 (51,4,-2,-14,1,0),(60,6,1,-24,5,0),(63,-5,-22,3,-3,.2),
 (64.3,6,-6,-2,1,.47),(65.9,27,7,18,14,.39),
 (68.8,34,21,27,11,0),(70.2,26,13,17,6,0),(72,21,-3,15,2,.07),
 (73.1,27,-8,21,-4,.1),(75.2,16,-6,23,6,.02),
 (77.2,7,-9,11,13,0),(78.4,-5,-14,-8,5,.08),
 (80.1,-14,-25,-27,-5,.31),(81.9,-16,-20,-30,-9,.11),
 (83.7,-8,-6,-15,-4,.04),(85,8,6,-7,4,0),(87,2,2,-18,7,0),
 (89,-3,1,-22,4,0),(91,7,6,-8,3,0),(92.7,14,10,7,2,0),
 (94,23,3,9,0,.02),(95.6,29,-9,25,-3,.08),
 (97.4,13,-17,1,1,.21),(99,2,-14,-7,-5,.11),(101,-9,-15,-19,-7,.05),
 (103,-15,-20,-31,-2,.02),(105.6,-9,-11,-16,4,0),
 (108,2,0,-11,4,.02),(111,9,7,21,11,.11),(113.1,7,4,4,3,.12),
 (115,-2,4,-16,-5,0),(118,-4,-1,-23,-8,0),
 (121,2,13,-9,-4,.02),(124,20,18,13,-1,.04),(126.5,31,4,26,4,.11),
 (129,22,-9,21,5,.02),(131,6,-6,4,4,.06),(133,-6,-12,-22,1,0),
 (136,-2,-9,-27,-3,0),(139,3,-11,-19,-5,.01),
 (142,1,-13,-15,-7,0),(145,11,-17,4,-3,.07),
 (147.5,23,-18,17,5,.36),(148.7,-2,-4,-8,4,.67),
 (150,-12,13,-20,-2,.6),(154,2,3,-6,-1,0),(162,11,6,2,0,0)])

def companion(a,u,contact,normal,camera):
 visible=pulse(u,50.75,53.6,156,158.7)
 if not visible:
  a.mount('Bird_Bone_Root',(0,0,-4))
  return
 x,y,z,pitch,yaw=APPROACH(u)
 lean,tail,look,bank,fan=CALL(u)
 plant=pulse(u,62.86,64.02,148.28,148.95)
 flap=1-pulse(u,64.6,67.3,146.5,149.1)
 phase=(u-62.48)*2.66+3.98*step(u,100,145)+.17*sin(u*.747)
 wing=clamp(flap+fan)
 air=1-plant
 home=contact+V((x,y,z+air*(.01*cos(phase)+.011)+.021*peak(u,63.53,.98,.47)+.011*peak(u,148.65,.382,.65)))
 # After the last beat the hand falls away. The bird has independent
 # momentum in screen space; never drag it down with the wrist.
 depart=step(u,149.25,151.7)
 outward=V((.598+.04*(u-150),.012+.018*(u-150),1.565+.038*(u-150)))
 home=home.lerp(outward,depart)
 if home.z>1.679:home.z=1.679+.107*math.tanh((home.z-1.679)/.107)
 frame=V((0,0,1)).rotation_difference(normal)
 q=Q().slerp(frame,.54*plant)@rot(pitch,air*6.7*sin(u*.7),yaw)
 size=1.20*visible
 a.mount('Bird_Bone_Root',home,q,size)
 # Independent spine pitch preserves the grip through a bob. Rotate
 # about the shoulder centre and shorten the body slightly on impact.
 dip=.006*peak(u,66.9,2.8,4.3)+.004*peak(u,147.41,2.2,1.45)
 a.place('Par_Bird_Spine',rot(.83*lean,bank*.41,0),offset=(0,0,-dip))
 tucked=1-pulse(u,58.8,63.5,148.2,151.2)
 for s,c in ((1,'L'),(-1,'R')):
  stroke=sin(phase+.038*s)
  lift=mix(-7-2.6*sin(u*.6+s)+43*fan,16+63*stroke,flap)
  lift+=max(0,4-lift)*pulse(u,62.76,63.53,149,149.87)
  lift+=max(0,44-lift)*peak(u,63.96,1.23,1.63)
  a.turn(f'Ctr_Bird_Arm_{c}_01',-7-8*wing,-s*lift,s*mix(82,7+10*cos(phase),wing))
  a.turn(f'Ctr_Bird_Arm_{c}_02',-5,-s*(26*sin(phase-1.02)*flap-3),s*mix(9,4,wing))
  a.turn(f'Ctr_Bird_Arm_{c}_03',-3,-s*10*sin(phase-.62)*flap,4*s)
  a.turn(f'Skn_Bird_Leg_{c}',33*tucked,0,3*s)
  a.turn(f'Skn_Bird_Foot_{c}',22*tucked,0,s*(7-2*flap))
  for j in range(1,5):
   fold=peak(u,64.8,1.75,2.57)*14+peak(u,147.2,2.06,1.23)*13
   a.turn(f'Ctr_Bird_Toe_{c}_0{j}',(1 if j!=4 else -1)*(22*tucked+10*plant+fold),s*4,(j-2)*s*4)
  for j in range(1,10):
   a.turn(f'Skn_Bird_Wings_{c}_{j:02d}',-5*wing,-9*s*wing*sin(phase-.16*j),s*(j-4.5)*wing)
  a.turn('Ctr_Bird_Tail_'+c,2.4*sin(u*.8),0,s*(11*wing+6*fan))

 a.turn('Skn_Bird_Tail_01',1.62*tail+flap*6*sin(phase-.76),0,5*sin(.58*u))
 a.turn('Skn_Bird_Tail_02',.582*CALL(u-.64)[1]+3*cos(.61*u-1),0,4*sin(.58*u-.83))
 nod=peak(u,74,1.8)+peak(u,87,1.04)+peak(u,103,1.4)+peak(u,115,1.6)+peak(u,135,1.3)
 a.turn('Skn_Bird_Head',look-.41*lean+3*sin(u*.42),bank-5*sin(u*.56),7*cos(u*.296)+6*nod+11*plant)
 a.turn('Ctr_Bird_Mouth',31*nod+4*fan,0,0)
 if plant>.001:
  gold=getattr(a,'gold_jacket',False)
  stretch=.0039*pulse(u,62.91,64.42,66.94,68.77) if gold else 0.
  launch=.0027*peak(u,148.56,.36,.63) if gold else 0.
  home=a.perch.fit(normal,home,q,size,step(plant,.678,.986),stretch,launch)
 for s,c in ((1,'L'),(-1,'R')):
  p=a.loc('Ctr_Bird_Eye_'+c)+a.matrix('Skn_Bird_Head').to_quaternion()@V((s*.003,-.005,.001))
  light=visible*(1-max(peak(u,n,.53,.78) for n in (68,87,101,124,143)))
  camera.light(p,.0107,light*.83,0xffc549)
  camera.light(p,.0054,light,0xfff6ab,True)
 if flap>.1:
  for j in range(9):
   age=(u*.21+.38196*j)%1
   p=home+V((.058*cos(5*j)+.064*age,-.017,.036+(.12 if u<100 else -.13)*age+.023*sin(j)))
   camera.light(p,.007+.004*(j%2),visible*flap*sin(pi*age)**2*.86,0x102331)

def prepare(a,camera):
 from perch import Perch
 from dynamics import filter_rotations
 a.perch=Perch(a)
 a.elastic=True
 from silk import Silk
 a.filter={}
 motion=[]
 tracks={'L':[],'R':[]}
 for i in range(708):
  pose=bird(a,i*.02,camera,True)
  motion.append((pose.xyz.x,pose.xyz.z,deg(pose.pel.to_euler().y),pose.yaw,deg(pose.q.to_euler().z),pose.hips))
  for side in tracks:tracks[side].append(a.hands[side][1])
 a.silk=Silk(a,motion)
 for side,w in tracks.items():
  short=filter_rotations(w,8,1.86,.35)
  long=filter_rotations(w,13,3.12,.27)
  for i,(q,n) in enumerate(zip(short,long)):
   a.filter[i,side]=q.slerp(n,pulse(i,38,52,132,152)+pulse(i,586,609,644,657))

def bird(a,t,camera,solve=False):
 a.filter_frame=round(t*50)%708
 u=t*12.5;phase=tau*u/177
 original=getattr(a,'gold_jacket',False)
 x,z,yaw,bank,pitch,tilt,ch,hp,hr,hy=PORTRAIT(u)
 hips=pulse(u,8.13,15.32,149.24,160.34)
 study=pulse(u,66,73,144,151)
 look=pulse(u,9,17,23,28)+pulse(u,64,71,150,156)
 pressure=peak(u,68,4.7,6.3)+.6*peak(u,147.4,3.1,3.25)
 nod=peak(u,114,6.2,11)
 bank+=1.055*hips
 ch+=7.1*pulse(u,68,81,147,155)+13.6*peak(u,143,19.5,7.8)
 yaw+=6.6*hips+11.3*peak(u,143,21.4,7.91)
 pitch+=2.9*pressure+2.45*nod
 tilt+=2.41*nod-2*peak(u,19,5)
 hp+=study*3.36+4.07*pressure+4.86*nod
 hy-=9.67*peak(u,15.09,4.9,7.4)
 hy+=look*8.31+3.8*study-8.3*pulse(u,27,34,62,67)
 x+=.003*sin(phase*3)+.004*nod-.008*peak(u,79,7)+.015*hips
 z-=.006*pressure
 if original:
  hy-=11*peak(u,17,4.4,7.1)
  hr-=12.6*peak(u,17.2,3.37,5.4)
  hp-=6.1*peak(u,17.6,3.8,5)
  hy-=4.35*pulse(u,64,69,128,143)
  hp+=3*peak(u,95,5.8,5.3)
 b=Body(a,(x,.003,z),(0,bank,yaw),(pitch,tilt,ch),(hp,hr,hy),
        (foot(-.021,-.149,4),foot(.024,.143,43)),
        knees=(-5.7+1.2*pressure,38.9))
 dx,dy,dz,hx,hy2,hz,px,py,pz,curl=PALM(u)
 two=pulse(u,34.8,39,54,61.6)
 # Ease the path from the shoulder over both upward flicks. The fingers
 # can complete their rotation later than the elbow without a hard stop.
 coords=lambda n:np.array(PALM(n%177)[:3])
 dx,dy,dz=(.37*coords(u)+.235*(coords(u-.55)+coords(u+.55))+.08*(coords(u-1.12)+coords(u+1.12)))
 dx+=.222*(1-pulse(u,9,14,156,161))
 dy-=.073*(1-pulse(u,9,14,156,161))
 dx+=.091*peak(u,30.7,2.4,3.4)+.04*peak(u,20,4.2,5)-.139*study-.013*two-.041*peak(u,143,10,6)
 dz-=.085*peak(u,31.4,2.1,2.2)+.047*peak(u,73.7,3,4.7)+.067*peak(u,151.4,2.94,2.51)+.069*pulse(u,75,79,141,146)+.224*peak(u,155.6,2.48,4.05)
 hz-=.61*peak(u,31.37,1.87,2.2)+.049*study
 curl+=.149*peak(u,18,3.9,2.38)+.19*peak(u,25,3.2,3.9)+.238*peak(u,31.7,2,2)
 curl+=.084*study+.085*pressure-.097*peak(u,102,3.13,4.5)
 fan=.09+.3*peak(u,24,5)+.21*peak(u,53,5,6)+.09*cos(phase*5)

 # The index and middle fingers stay together during the signal, and
 # release into a nearly level palm before the landing.
 from wrist import constrain
 # Bring the elbow under the bird, forward of the waist. Keep the
 # upturned palm close to level as the claws settle and push off.
 perch_weight=pulse(u,65.7,74.5,143,149.1)
 pole=V((.68-.23*two,-.57,-1)).lerp(V((.243,.304,-1.103)),perch_weight)
 if original:
  # The shorter jacket leaves a deeper drop visible between the two
  # signals. First the elbow leads, then the wrist, finally the fingertips.
  fall=peak(u,14.62,2.74,2.8)
  reach=peak(u,22.5,2.3,2.9)
  dz-=.115*fall+.057*reach+.041*peak(u,32.8,1.3,2.3)
  dx-=.076*fall
  dy+=.047*fall
  pole=pole.lerp(V((.88,-.91,.531)),fall)
  hz-=.73*peak(u,15.27,2.03,2.74)+.24*reach
  hx-=.32*peak(u,14.85,2.16,1.93)
  curl+=.079*fall
  hx+=.21*peak(u,21.71,1.78,1.83)
  dz+=.07*peak(u,58,3,4.1)
 constrain(b,1,(dx,dy,dz),curl,pole=pole,hand=(hx,hy2,hz),rest=30,limit=48+(8*peak(u,15,2,3) if original else 0),amount=1-pulse(u,61,64,67.41,71.5),
       palm=(px,py,pz),fan=fan,index=curl*(1-.98*two)-.071*study)
 for i in ('','1','2'):
  name=a.key('L Finger2'+i)
  base=a.changes[name].to_quaternion()
  a.place(name,base.slerp(Q(),two*.953))
 a.turn(a.key('L Finger0'),-16*two-5*study,23*two+4*study,42*two+15*study)
 a.turn(a.key('L Finger01'),-12*two,22*two,20*two)
 pos,q,axis,normal,knuckle=a.hands['L']
 perch=knuckle+normal*.016+axis*(.0006+.0107*peak(u,64,1.85,1.34))
 # Tuck the free hand behind the waist. On both approaches the wrist
 # clears the outer corner of the peplum before going behind the back.
 arc=sin(pi*hips)
 wrist=V((-.241-.115*arc+.199*hips,
          -.026+.171*hips+.019*pulse(u,18,29,59,69)+.06*arc+.031*pulse(hips,.51,.781,.951,1),-.02+.169*hips+.017*arc+.003*sin(phase*3)))
 tuck=step(hips,.472,1.)
 b.arm(-1,(.216+.039*hips,.06,-.927+.274*hips),
       .17+.082*hips,pole=(.5+.71*hips,-.63-.14*hips,-.59+.31*hips),
       hand=(.128-1.031*tuck,.09-.367*tuck-.21*arc,-1+.793*tuck),palm=(-1+.78*tuck,.09+1.07*tuck,.093),
       world=a.loc(a.key("Pelvis"))+b.pel@wrist,fan=.113,index=.15)
 b.hips=hips
 if solve:return b
 # Independent phases give the inner and outer locks different inertia.
 echo=PORTRAIT((u-2.4)%177)
 wind=pulse(u,8,16,45,60)*.93+pulse(u,122,132,150,165)
 drift=clamp(echo[9]-hy,-31,31)
 b.drape(t,.4,wind*3,pitch,drift*.3,14.16)
 for s,c,lock in [(-1,'R','A'),(1,'L','B')]:
  for j in range(1,8):
   r=phase*7-.75*j-1.32*s
   w=(pulse(u-j*.58,6,16,44,59)+pulse(u-j*.47,121,132,148,161))
   amt=1 if j==1 else .42 if j<=3 else .22
   a.turn('Ctr_B_Hair'+lock+'_%02d'%j,
          (-hp*.35+2.8*cos(r)+w*6.43-3.12)*amt,(w*9.4+2.63*sin(r)-drift*.273)*amt,
          (drift*.43+13.5*w+4.7*sin(r))*amt)
 a.silk.apply(a,u,ch,hips)
 a.turn('Ctr_Bn_Gourd',3.6*sin(phase*4),.27*drift,5.1*cos(phase*3))
 blink=max(peak(u,i,1.16,1.45) for i in (8,27.5,49,67,81,103,118,140,154.5,170))
 smile=.12+.35*pulse(u,69,78,138,149)+.17*peak(u,113,6.1)
 a.face(blink,smile,.032+.061*peak(u,116,5),0,.068,0,
       (clamp((PORTRAIT((u+1.64)%177)[9]-(hy-look*8.31-3.8*study))*.49+study*7.5,-6.4,8),5.9*pulse(u,65,69,146,152)-3*peak(u,53,5)),.12+.12*peak(u,112,6))
 companion(a,u,perch,normal,camera)
 return b
