"""Two ensemble scenes, orchestrated on the original 70 ms and 40 ms clocks.
The origin is the flag bearer's stance in the first and the swordswoman's
stance in the second. Each guest has independent foot plants and eye lines."""
from rig import *
from constellation import *
import shaft

def lids(u,*times):
 return max((peak(u,t,1.17,1.65) for t in times),default=0)

def capes(b,u,phase,lean,hug):
 a=b.a
 breeze=sin(phase*9-.1)
 b.drape(u*.07,.84,-3.9-3.24*breeze,lean,2*breeze,14.7)
 a.turn('Ctr_B_Hair_D_02',6+3.5*sin(phase*8-.44),-9-5.3*sin(phase*7-.95),6*cos(phase*8))
 a.turn('Ctr_B_Cape_01',6+3*sin(phase*6),-4.6-5*breeze,3)
 a.turn('Ctr_B_Cape_02',2.1+2.7*sin(phase*8-1.8),-6-4.9*sin(phase*9-.61),4)
 for s,lr in ((-1,'R'),(1,'L')):
  a.turn('Ctr_'+lr+'_Clavicle',1.1,0,-5*s)
  for j in range(1,8):
   theta=phase*9-.48*j+.46*s
   flap=sin(theta)+.31*sin(phase*15-.59*j+s)
   drag=cos(phase*6-.29*j+.81*s)
   pin=1. if j>=3 else .38
   push=4.6*hug if j==2 else 0
   for k,f in [('C',1.),('D',.73)]:
    a.turn('Skn_'+lr+'_Cape_'+k+'_%02d'%j, (3.4+3.4*flap+push)*pin*f,
           (-2.93-2.75*flap+1.12*s*drag+1.45*s)*pin*f,(1.1-2.1*drag)*pin)
   if j<5:
    a.turn('Ctr_'+lr+'_Cape_E_A_%02d'%j,3.11*flap,-5.6*drag,3.2*sin(theta))
    a.turn('Skn_'+lr+'_Cape_C_A_%02d'%j,3.3*drag,-3.6*flap,-1.2*drag)
   if j<4:
    a.turn('Ctr_B_Hair_D_'+('A' if s>0 else 'B')+'_%02d'%j,2.8*drag,-6*flap,4*sin(theta-.23))
  a.turn('Ctr_'+lr+'_Hair_C_02',-1.7*cos(phase*8),-4.7*breeze,2)
  a.turn('Ctr_'+lr+'_Ear_01',4.8*peak(u,18+s,3.1)-7*peak(u,108+s,3.15),0,2*sin(phase*4+s))

def small_parts(b,phase,wind,bob,spin=0):
 a=b.a
 for s,lr in ((-1,'R'),(1,'L')):
  name='Ctr_Cpl_'+lr+'_'
  for j in range(1,5):
   p=phase*9-.49*j+.6*s
   r=phase*14-.64*j
   a.turn(name+'HairE_%02d'%j,1.59*sin(p)+.17*bob,-.28*wind+1.7*cos(p),-spin*.22+.66*sin(r))
   a.turn(name+'HairA_%02d'%j,.82*sin(r),-.15*wind+1.54*sin(p),-.09*spin)
   for letter in 'ABC':
    a.turn(name+'Skirt'+letter+'_%02d'%j,-.09*bob+1.45*sin(p),
           s*(1.2*cos(p)+.088*bob)-.09*wind,.17*spin-1.12*sin(r))
  a.turn(name+'Hairpin_01',.25*bob,2.8*sin(phase*12)+1.75*s,1.88*cos(phase*13))
  a.turn(name+'Wristband_01',1.8*sin(phase*13),2.4*sin(phase*11),2.3*cos(phase*12))
 a.turn('Ctr_Cpl_F_Skirt_01',-1.3*cos(phase*8)-.28*bob,1.2*sin(phase*9),-spin*.23)
 a.turn('Ctr_Cpl_T_HairB_01',.48*bob,4*sin(phase*13)-.45*wind,0)
 a.turn('Ctr_Cpl_T_HairA_01',.18*bob,3*sin(phase*13-.46)-.54*wind,0)

def mid_parts(b,phase,wind,bob,spin):
 a=b.a
 for s,lr in ((-1,'R'),(1,'L')):
  for j in range(1,7):
   p=phase*9-.44*j+s*.55
   r=phase*14-.69*j-.71*s
   mass=1 if j in (1,2,3) else .69
   for group,f in [('U',1.),('B',.78)]:
    a.turn('Ctr_Wis_'+group+lr+'_Hair_%02d'%j,
      (2.3+1.72*sin(p)+1.22*sin(r)+.23*bob)*mass*f,
      (2.12*sin(p)-.34*wind+1.14*s*cos(p))*mass*f,
      (2.12*cos(p)-.23*spin)*mass*f)
   a.turn('Ctr_Wis_'+lr+'_String_C_%02d'%j,
       2.7*sin(p-.62)+.37*bob+2.8,-.38*wind+4.41*sin(p),1.71*cos(r)-.29*spin)
   a.turn('Ctr_Wis_'+lr+'_Hair_%02d'%j,.92*cos(r),-.14*wind+1.34*sin(r),-.1*spin)
   for kind in 'ABC':
    a.turn('Ctr_Wis_'+lr+'_Skirt_'+kind+'_%02d'%j,1.2*mass*sin(p)+.18*bob,-.12*wind+.82*cos(p),-.17*spin)
  a.turn('Ctr_Wis_'+lr+'_Bow_A_01',1.3*sin(phase*9),2.6*cos(phase*12),.23*bob)
 a.turn('Ctr_Wis_T_Hair_01',2.7*cos(phase*7),3.6*sin(phase*12)-.42*wind,1.8)
 a.turn('Ctr_Wis_B_String_01',9+4.3*cos(phase*9)+.72*bob,-wind*.9,3.31*cos(phase*8)-spin*.42)

def hip(b,s,drift,rise=0,reach=0):
 b.arm(s,(.14+.021*drift,.204+.027*drift+reach,-.604+rise),.16+.028*drift,pole=(1.06,-.73,.08),
       hand=(-.47,.66,-.49),palm=(-.79,-.25,.26),fan=.26,raise_by=.059)

# Head tilt, tip, yaw. Looks anticipate the next arrival before the body moves.
matronLook=Track([
 (0,-2,1,-8),(10,-3,1.8,-3),(13,0,2,4),(18,12,5,27),(23,17,2.8,42),
 (27,15.5,4.6,38),(35,13,6,33),(40,9,4,20),(45,-2,-3,-17),
 (51,5,-4,-38),(55,4,-3,-35),(66,2,-6,-31),(73,1,-2,-16),
 (82,12.4,4,32),(88,9,4,29),(96,15,6,36),(101,9,4,10),
 (106,1,-2,-28),(111,6,-5,-40),(116,4,-5,-32),(121,3,1,-5),
 (127,15,5,27),(132,17,8,31),(138,12,4,19),(143,7,-3,-22),
 (149,5,-6,-37),(157,2,-4,-33),(164,10,3,23),(169,8,4,26),
 (175,-1,1,-4),(181,1,-4,-21),(187,-2,-2,-14),(196,-3,-1,-5),(210,-2,1,-8)],loop=210)
matron=Track([
 (0,.024,-.018,3,-5, -2,0,-7),(11,.029,-.022,3,-4,-1,1,-6),
 (20,-.021,-.029,1,5,2,1,12),(28,-.033,-.014,-3,9,3,3,16),
 (37,-.027,-.018,-2,6,2,2,11),(45,.005,-.037,0,-3,1,-2,-6),
 (53,.036,-.015,4,-8,-2,-4,-12),(65,.04,-.017,4,-9,-2,-3,-14),
 (76,.029,-.022,3,-3,0,-1,-5),(85,-.008,-.018,2,5,1,2,7),
 (95,-.029,-.029,-3,9,2,3,12),(102,-.021,-.02,-2,7,1,1,5),
 (109,.026,-.033,2,-9,2,-1,-12),(116,.04,-.023,4,-7,1,-3,-11),
 (125,.017,-.031,2,2,3,3,6),(132,-.009,-.042,-1,9,5,6,13),
 (137,-.025,-.029,-2,4,4,3,8),(145,.004,-.025,1,-3,1,-1,-7),
 (153,.032,-.013,4,-9,-2,-4,-14),(160,.025,-.021,3,-4,0,0,-2),
 (168,-.005,-.024,0,6,2,4,9),(177,.032,-.02,3,-3,-2,2,-5),
 (187,.039,-.023,4,-9,-2,-2,-11),(199,.027,-.015,3,-6,-3,0,-7),(210,.024,-.018,3,-5,-2,0,-7)],loop=210)
# Keep the lower blade and hand contact exactly where they were fitted.
# There are no collars, jewels or rings inside this straight shaft span.
# Lengthen only that tube to lift the upper mount clear of the headdress.
STAFF_RISE=.193
def prepare_standard(a):
 # The beret and its pin sit above the original head silhouette. Do not
 # move the carrier, the ground contact or the grip to make headroom.
 a.staff_rise=STAFF_RISE+(.058 if getattr(a,'outing',False) else 0.)
 g=a.props['Sunbringer_Weapon']
 h=transform(g.xyz,asf(g.matrix))[:,2]
 assert not np.any((h>1.61)&(h<1.875))
 lift=asf(g.matrix.inverted().to_3x3()@V((0,0,a.staff_rise)))
 g.xyz[h>=1.875]+=lift

def elder(a,flag,u,camera):
 phase=tau*u/210
 x,z,bank,yaw,pitch,lean,rotor=matron(u)
 tilt,tip,look=matronLook(u)
 breath=sin(phase*4+.77)
 z+=.0041*breath
 hug=pulse(u,98,116,152,169)
 cuddle=pulse(u,117,127,138,146)
 b=Body(a,(x,.023+.007*cos(phase*4),z),(0,bank,yaw),
  (pitch+.68*breath,lean+.51*cos(phase*4),rotor+.81*sin(phase*4-.59)),
  (tilt+.83*sin(phase*4-.62),tip+.54*cos(phase*4-.49),look),
  (foot(-.135,-.057,-14),foot(.144,.059,9)))
 # A stable grasp and a small counterturn of the pole at the contact point.
 angle=rot(-3+2*sin(phase*3),-7.65+1.28*cos(phase*3)+8.91*pulse(u,88,112,166,188),1.6*sin(phase*4))
 up=angle@V((0,0,1))
 size=.912
 mount=1.345
 center=V((-.358+.024*sin(phase*3)-.014*breath+.103*pulse(u,98,116,165,178),
           -.178+.109*pulse(u,94,111,167,182)-.009*sin(phase*2),mount*size*up.z+.052+.011*breath+.019*hug))
 staff=shaft.grip(b,center,up,(-.71,-.88,.035),(.52,-.61,-1),.141)
 hip=a.loc(a.key('Pelvis'))
 target=hip+b.pel@V((.229+.008*breath,-.072+.016*sin(phase*5),.017))
 if getattr(a,'outing',False):target+=b.pel@V((.042,-.021,.012))
 target=target.lerp(V((.364+.062*cuddle,.067,1.011+.067*cuddle)),hug)
 b.arm(1,(.16+.21*hug,.115+.216*hug,-.927+.365*hug),.168+.105*hug,
     pole=(.77,-.79,-.87),hand=(.018+.09*hug,.09+.01*hug,-1+.136*hug),
     palm=(-1,.24,.03),world=target)
 capes(b,u,phase,pitch,hug)
 a.deform.prepare(phase,hug)
 blink=max(lids(u,11.2,41.7,71,101.4,121,141.3,161.7,181.5),pulse(u,128,130,132,134)*.95)
 a.face(blink,.17+.32*hug+.15*cuddle,.052+.11*cuddle+.09*peak(u,54,5),
    0,.034+.16*peak(u,17,5)+.11*peak(u,107,3),.11*cuddle,
    (clamp(look*.085+(matronLook((u+2.31)%210)[2]-look)*.54,-8,8),-tilt*.22),.12*hug)
 a.prop('Sunbringer_Weapon',affine(staff,angle@rot(0,0,180),size,(.824,0,mount)))
 def at(z):return staff+up*((z-mount)*size)
 if flag:flag.show(at(2.147+a.staff_rise),angle,phase,camera)
 spark(camera,at(1.098)+V((0,-.045,0)),.045,.77+.2*breath,0x6694ff,0xd0edff)
 spark(camera,at(.053),.037,.63+.34*sin(phase*8),0x98abff,0xf3ffff)
 return b

# The little one lands on the outside foot, glances up, skips inward and
# makes a second much smaller step to nestle against the tall one.
littleR=Track([
 (0,.615,.047,-31,.012,8,0),(17,.617,.026,-26,.053,12,0),
 (20,.608,.0,-21,0,0,0),(26,.608,.0,-21,0,0,0),
 (28,.583,-.017,-29,.033,13,3),(31,.558,-.018,-35,0,0,0),
 (76,.558,-.018,-35,0,0,0),(81,.543,-.026,-31,.016,17,2),
 (85,.49,-.045,-28,0,0,0),(94,.49,-.045,-28,0,0,0),
 (98,.371,-.044,-33,.087,11,2),(101,.345,-.032,-34,0,0,0),
 (118,.345,-.032,-34,0,0,0),(123,.327,-.048,-29,.018,9,0),
 (127,.302,-.061,-28,0,0,0),(150,.302,-.061,-28,0,0,0),
 (156,.328,-.085,-31,.051,13,1),(159,.375,-.092,-24,0,0,0),
 (171,.375,-.092,-24,0,0,0),(175,.511,-.13,-19,.073,18,0),
 (179,.574,-.104,-16,.027,25,1),(210,.593,-.097,-25,0,0,0)])
littleL=Track([
 (0,.81,.097,-8,0,0,0),(16,.804,.096,-8,.142,24,0),
 (20,.797,.018,-14,.076,19,1),(23,.757,.092,-14,0,0,0),
 (31,.757,.092,-14,0,0,0),(34,.721,.052,-10,.034,17,2),(37,.692,.043,-9,0,0,0),
 (81,.692,.043,-9,0,0,0),(84,.681,.071,-13,.045,25,2),
 (87,.636,.038,-17,0,0,0),(98,.636,.038,-17,0,0,0),
 (101,.606,.095,-8,.053,23,4),(104,.521,.042,-8,.076,35,3),
 (107,.489,.027,-8,0,0,0),(125,.489,.027,-8,0,0,0),
 (130,.487,.068,-7,.024,21,2),(134,.499,.053,-7,.038,21,1),
 (139,.474,.039,-8,.017,19,1),(141,.474,.021,-8,0,0,0),
 (160,.474,.021,-8,0,0,0),(165,.486,.016,-7,.015,21,3),
 (168,.532,-.016,6,0,0,0),(170,.532,-.016,6,0,0,0),
 (174,.619,.026,3,.1,33,2),(180,.713,.03,-9,0,0,0),(210,.73,0,-7,0,0,0)])
littleBody=Track([
 (0,.714,-.01,-25,-14,0,-37),(16,.707,.056,-29,-15,-2,-44),
 (20,.674,-.018,-31,-13,-5,-57),(23,.685,-.034,-32,-20,-3,-48),
 (26,.712,-.019,-21,-16,-1,-26),(30,.658,-.023,-20,-9,2,-10),
 (34,.611,-.013,-23,4,-5,-25),(39,.629,-.019,-22,-16,-7,-39),
 (45,.609,-.02,-31,-15,-4,-54),(52,.611,-.01,-33,-13,-4,-57),
 (61,.628,-.019,-32,-19,-6,-44),(70,.647,-.02,-32,-11,-4,-41),
 (77,.618,-.043,-31,-17,-9,-50),(82,.593,.018,-22,-22,-3,-38),
 (86,.56,-.036,-18,-18,2,-21),(89,.572,-.013,-16,-11,3,-18),
 (94,.584,-.046,-28,-15,-6,-41),(98,.485,.04,-34,-21,-7,-50),
 (102,.391,-.046,-39,-16,-4,-53),(105,.382,-.021,-35,-22,1,-41),
 (108,.416,-.03,-22,-21,3,-32),(115,.43,-.018,-21,-17,-2,-30),
 (121,.414,-.033,-27,-14,-4,-37),(127,.371,-.018,-34,-21,-6,-45),
 (132,.354,-.019,-35,-26,-8,-44),(136,.37,-.018,-31,-22,-4,-37),
 (142,.384,-.031,-30,-19,-4,-28),(148,.383,-.012,-27,-16,-3,-53),
 (154,.426,-.024,-29,-21,-3,-46),(159,.43,-.013,-21,-14,3,-33),
 (164,.424,-.022,-18,-11,3,-16),(168,.469,-.035,-9,-16,-2,-33),
 (172,.513,.035,-12,-8,1,-25),(176,.604,.035,-13,-4,5,-27),
 (180,.644,-.032,-12,-13,4,-35),(210,.64,-.012,-15,-14,3,-31)])


def little(a,u,camera):
 phase=tau*u/210
 x,z,yaw,tilt,bank,look=littleBody(u)
 y=curve(u,(0,.1),(22,.052),(38,.031),(79,.023),(91,.026),(99,-.021),(105,.016),(124,.015),(130,-.014),(149,.004),(171,-.052),(210,0))
 old=littleBody(u-1.24)
 push=clamp((old[0]-x)*104,-16,16)
 bob=clamp((old[1]-z)*235,-20,20)
 tight=pulse(u,119,128,136,143)
 stepIn=pulse(u,93,98,103,107)
 airborne=peak(u,82,3.8)+peak(u,98,3.8)+peak(u,173.35,4.8)
 shift=peak(u,33.8,2.2)-peak(u,42,3.4)+peak(u,95,3.2)
 wobble=sin(phase*6+.78)
 dx,dy=.024,-.327
 x+=dx;y+=dy
 left=tuple(littleL(u));right=tuple(littleR(u))
 if getattr(a,'outing',False):
  # Broader furry boots. Complete the adjustment while the right boot
  # is in the air and lock its new footprint until the next toe-off.
  right=(right[0]-.051*pulse(u,154.63,158.26,168.19,174.34),*right[1:])
  left=(left[0]+.013*peak(u,164.61,3.28,2.96),*left[1:])
 lifts=tuple(foot(f[0]+dx,f[1]+dy,f[2],f[3]+airborne*.064,f[4]+airborne*6,f[5]) for f in (right,left))
 stand=pulse(u,23.5,35,73,77)+pulse(u,102,111,166,171)
 attention=pulse(u,25,38,71,86)+pulse(u,94,109,151,164)
 yaw-=16*attention
 look-=8.4*attention
 z+=.023*stand
 b=Body(a,(x,y,z+.005*wobble+.013*airborne),(0,2.5*shift+.18*push,yaw*.71),
  (-3+5.3*attention+shift*2+stepIn*5+2.71*peak(u,21,5)+1.16*wobble,bank*.56-.21*push,yaw),
  (tilt-1.4+1.02*sin(phase*6-.42),bank+.76*cos(phase*6+.4),look),lifts,knees=(right[2]-6.2,left[2]+6.1+4.6*peak(u,20,3.5)))
 # Hands settle behind the skirt. The elbows swing away from the fabric
 # as she lifts her hands and leans in to share the secret.
 greet=pulse(u,81,93,112,122)
 near=pulse(u,98,107,150,163)
 whisper=pulse(u,116,126.7,136.5,146.8)
 reach=pulse(u,22,34,72,88)+pulse(u,148,159,164,177)
 wave=sin(phase*10)
 waist=a.loc(a.key('Pelvis'))
 for s in (-1,1):
  behind=reach
  tuck=pulse(u,78,90,115,124)+pulse(u,115,124,138,149)
  lift=clamp(tuck)*(.979 if s>0 else .892)
  wavelet=s*sin(phase*7+.4)
  wide=V((s*(.249+.031*airborne+.009*wavelet),-.012-.047*airborne,.018+.019*airborne))
  lower=V((s*(.091+.009*wavelet),.239+.008*wave,.064+.029*wavelet))
  up=V((s*(.095+.016*wavelet),-.213-.005*s,.242+.045*whisper+.009*wave))
  local=wide.lerp(lower,behind).lerp(up,lift)
  local.x+=s*(.101*sin(pi*behind)+.047*sin(pi*lift))
  local.y-=.075*sin(pi*lift)
  if getattr(a,'outing',False):
   local.x+=s*.047*(1-lift)*(1-behind)
   local.y+=.034*behind
   local.y-=.036*lift
  target=waist+b.pel@local
  b.arm(s,(.261,.26-.55*behind,-.91+.74*lift),.159+.36*lift+.023*wave,
    pole=(.91-.64*lift,-.809+1.215*lift,-.27-.91*lift),
    hand=(.083-.47*behind-.4*lift,.137-.42*behind+.296*lift,-.957-.07*behind+1.66*lift),
    palm=(-.96,.04+.13*lift,.083),fan=.23+.17*lift,world=target)
 small_parts(b,phase,3.9+2.14*wave+push,bob+.34*wobble,old[2]-yaw)
 blink=max(lids(u,22.3,35,53,83.6,100,118.2,149.6,161.3),pulse(u,128,130.5,134,135.6))
 smile=.27+.25*near+.43*whisper+.13*airborne
 mouth=.12+.19*airborne+.195*max(0,sin(phase*28))*whisper+.13*peak(u,23,4)
 a.face(blink,smile,mouth,0,.11+.22*stepIn+.12*greet,.12*peak(u,42,7),
        (clamp((look-yaw)*.18,-6,6),4.6+shift),.11*whisper)
 transit(a,camera,u,(9.7,16.97,170.7,177.6),(x,y),1.39,False)

midR=Track([
 (0,-1.207,.124,9,0,0,0),(47,-1.187,.129,9,.068,13,2),
 (53,-1.172,.103,6,0,0,0),(66,-1.172,.103,6,0,0,0),
 (70,-1.19,.141,17,.029,11,0),(75,-1.21,.147,21,0,0,0),
 (100,-1.21,.147,21,0,0,0),(104,-1.19,.144,39,0,13,1),
 (108,-.948,.143,42,.146,36,0),(111,-.646,.149,34,.052,18,-2),
 (114,-.59,.128,16,0,0,0),(126,-.59,.128,16,0,0,0),
 (131,-.59,.135,17,0,8,0),(139,-.59,.135,17,0,8,0),(144,-.59,.128,16,0,0,0),
 (160,-.59,.128,16,0,0,0),(165,-.72,.135,24,.045,15,0),
 (168,-.79,.083,15,0,0,0),(185,-.79,.083,15,0,0,0),(210,-.79,.085,15,0,0,0)])
midL=Track([
 (0,-.93,-.064,27,0,0,0),(46,-.928,-.064,27,.177,19,0),
 (51,-.946,-.067,27,.025,26,1),(54,-.946,-.067,27,0,0,0),
 (96,-.946,-.067,27,0,0,0),(100,-.92,-.06,38,.004,15,0),
 (104,-.714,.017,54,.088,7,-5),(107,-.559,.039,49,0,-5,1),
 (109,-.559,.039,49,0,0,0),(111,-.559,.039,49,0,7,0),
 (114,-.411,.012,41,.047,14,1),(117,-.383,.008,38,0,0,0),
 (152,-.383,.008,38,0,0,0),(155,-.398,.036,39,.032,14,2),
 (158,-.441,.054,24,0,0,0),(169,-.441,.054,24,0,0,0),
 (173,-.486,.099,21,.023,25,2),(178,-.547,.05,21,0,0,0),
 (188,-.52,.034,25,.07,15,0),(210,-.55,.067,25,0,0,0)])
midBody=Track([
 (0,-1.075,-.008,21,0,1,37),(46,-1.073,.071,23,-3,-1,37),
 (51,-1.101,-.012,22,1,2,41),(54,-1.097,-.052,17,7,4,46),
 (59,-1.106,-.009,9,-4,6,35),(65,-1.116,-.015,12,-3,5,27),
 (71,-1.01,-.037,22,-3,2,32),(76,-1.056,-.018,24,-7,4,42),
 (83,-1.121,-.009,13,-5,6,37),(88,-1.114,-.019,14,-3,4,41),
 (95,-1.098,-.018,17,-6,5,32),(100,-1.117,-.042,29,2,7,47),
 (105,-.897,-.025,47,-9,7,54),(108,-.728,-.036,46,-5,2,44),
 (111,-.621,.039,38,-10,-3,38),(115,-.488,-.028,24,-4,1,33),
 (118,-.462,-.014,17,-8,4,31),(123,-.481,-.023,26,-7,4,42),
 (131,-.451,-.014,30,-8,7,39),(136,-.463,-.014,24,-6,4,34),
 (142,-.493,-.016,21,-9,0,42),(149,-.517,-.01,18,-6,-2,35),
 (155,-.54,-.019,22,-8,-1,32),(161,-.49,-.033,24,-6,2,37),
 (166,-.582,-.023,16,-4,3,19),(170,-.644,-.025,13,-5,0,18),
 (176,-.694,-.016,12,-4,3,21),(184,-.628,.017,26,-3,8,34),(210,-.626,-.01,26,-5,3,38)])
def mid(a,u,camera):
 phase=tau*u/210
 x,z,yaw,tilt,tip,look=midBody(u)
 y=curve(u,(0,.045),(68,.054),(73,.011),(85,.041),(101,.058),(109,.086),(121,.062),(140,.08),(169,.075),(210,.06))
 old=midBody(u-1.57)
 spin=old[2]-yaw
 wind=clamp((old[0]-x)*130,-24,24)
 bob=clamp((old[1]-z)*211,-19,19)
 enter=peak(u,52,4.2)
 jump=peak(u,111.59,3.26)
 near=pulse(u,103,114,155,166)
 run=pulse(u,96,105,111,116)
 shift=sin(phase*4+.8)
 dx,dy=-.118,-.372
 x+=dx;y+=dy
 outside=.049*peak(u,111.54,3.18,2.85) if getattr(a,'outing',False) else 0.
 legs=tuple(foot(f[0]+dx+s*outside,f[1]+dy,f[2],f[3]+jump*.046,f[4]+jump*7,f[5]) for s,f in [(-1,midR(u)),(1,midL(u))])
 yaw+=7*near
 z+=.012*near
 b=Body(a,(x,y,z+.005*shift),(0,-3+3.4*run+3.15*shift,yaw+3),
       (-2.2+12*run+3.9*enter+.96*shift,tip*.63+1.6*run,yaw-.15*spin+7*near+8*run),
       (tilt+sin(phase*4+.1),tip,look+19*near+6*run),legs,knees=(legs[0][2]-14*peak(u,110.86,3.15),legs[1][2]+7*peak(u,110.86,3.15)))
 # Hand on the hip until she breaks stride. The leading hand is raised
 # to the older woman's sleeve, free palm rotating toward the viewer.
 wave=sin(phase*6-.45)
 aside=pulse(u,95,105,167,180)
 bend=peak(u,107,6)
 waist=a.loc(a.key('Pelvis'))
 for s in (-1,1):
  out=aside if s<0 else run+.39*near
  close=near if s>0 else 0
  hip=V((s*(.192+.006*wave),-.157+.009*s*wave,.159+.009*wave))
  side=V((s*(.302+.028*bend),-.003+.031*run,.03+.031*run))
  reach=V((s*.206,-.231,.115+.024*wave))
  target=waist+b.pel@hip.lerp(side,clamp(out)).lerp(reach,close)
  target+=b.pel@V((.056*s,-.065,.019))*sin(pi*clamp(out))
  b.arm(s,(.18+.07*out,.23-.32*out+.29*close,-.55-.35*out+.49*close),
    .145+.16*run+.093*close,pole=(1.05,-.69+.62*close,-.064-.55*out-.47*close),
    hand=(-.51+.66*out-.565*close,.69-.73*out+.79*close,-.48-.51*out+.79*close),
    palm=(-.91,-.12,.24-.31*close),fan=.22,raise_by=.067+.118*close,world=target)
 mid_parts(b,phase,5.4+4.2*wave+wind,bob+2*run,spin)
 sweep=pulse(u,96,110,168,180)
 for s in (-1,1):
  lr='R' if s<0 else 'L'
  a.turn('Ctr_Wis_'+lr+'_String_C_01',3.2-7.5*sweep+3.8*wave+run*9,-4-.22*wind,2.9*wave+39*sweep)
 blink=max(lids(u,54,71,92,108.1,116.5,137,157,171),pulse(u,65,66.3,67,68.61))
 a.face(blink,.251+.23*near+.13*wave,.086+.18*peak(u,62,4)+.16*peak(u,146,4),
   .37*peak(u,151,2.46),.08+.063*wave+.18*run,.026,(2.8+.18*spin,2.7),.091*near)
 transit(a,camera,u,(39.81,49.6,178.3,187.05),(x,y),1.68,True)

def prepare_small(guest,camera):
 # The two wrists are loosely coupled. The outside hand follows the
 # leading one by a fraction of the lift, keeping the elbow arc intact.
 from dynamics import filter_rotations
 guest.elastic=True
 guest.filter={}
 path={'L':[],'R':[]}
 for i in range(735):
  camera.sparks=[];camera.streaks=[]
  little(guest,i/3.5,camera)
  for side in path:path[side].append(guest.hands[side][1])
 for side,lag in (('L',1.38),('R',.36)):
  for j,q in enumerate(filter_rotations(path[side],13,3.92,lag)):guest.filter[j,side]=q

def trio(cast,flag,t,camera):
 u=t/.07
 for a in cast:a.elastic=True
 a,b,c=cast
 c.filter_frame=round(t*50)%735
 elder(a,flag,u,camera)
 mid(b,u,camera)
 little(c,u,camera)
 phase=u*tau/210
 dust(camera,t,14.7,count=18,color=0xc7ebff,glow=0x637eff,width=.74,low=.026,height=1.62)
 for j in range(14):
  r=(u*(4+j%3)/210+.38196*j)%1
  p=V((.29*cos(3*j)+.18+.37*r,.39,.07+.51*r+.047*sin(phase*4+j)))
  spark(camera,p,.018+.012*(j%2),.76*sin(r*pi)**3,0x5271f9,0xa3d7ff)


class Mantle:
 """Shoulder-pinned cape with a soft supporting surface behind the thighs.
 The side panels lag slightly as she turns to the other two performers.
 """
 def __init__(self,a):
  self.obj=next(o for o in a.mesh if o.name.startswith('Sunbringer_Body_2'))
  o=self.obj
  bind=transform(array(o.data.vertices,'co'),asf(o.matrix_world))
  tags=['Cape' in g.name for g in o.vertex_groups]
  weights=asf([sum(g.weight for g in v.groups if tags[g.group]) for v in o.data.vertices])
  self.idx=np.flatnonzero(weights>.001)
  self.x,self.y,self.z=bind[self.idx].T
  self.pin=smooth(weights[self.idx],.007,.736)*smooth(self.z,1.386,1.038)
 def prepare(self,phase,hug):
  pulse=phase*9+self.z*4.4-.5*self.x
  self.guard=.144+.011*np.sin(pulse)+.04*smooth(-self.x,.155,.426)*hug
  self.drift=.016*np.sin(pulse-.29)+.009*np.cos(phase*6+6.7*self.z+self.x*3)
 def adjust(self,o,xyz):
  if o!=self.obj:return xyz
  p=xyz[self.idx]
  offset=self.guard-p[:,1]
  # The support is compliant. Retain the ridges of the incoming pleats.
  p[:,1]+=self.pin*(.487*(offset+np.sqrt(offset*offset+.036**2))+self.drift)
  xyz[self.idx]=p
  return xyz
 def __call__(self,o,g):
  if o!=self.obj:return
  pts=np.empty((len(o.data.vertices),3),dtype='f')
  pts[g.ids]=transform(g.xyz,asf(o.matrix_world))
  self.adjust(o,pts)
  g.xyz=asf(transform(pts,asf(o.matrix_world.inverted()))[g.ids])
