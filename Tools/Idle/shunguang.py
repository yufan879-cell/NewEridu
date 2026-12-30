"""Ye Shunguang. The casing, rotating core and sword are separate local meshes.
Wind, cloth, sparks and the cutting arcs have independent clocks.
"""
from rig import *
from ornament import *
from dynamics import filter_rotations
from turning import Panels,WEIGHT,stance
import seal as signs

def attach_case(a):
 src=a.src.parent/'Objects'/'Case'/'Case.fbx'
 old=set(bpy.context.scene.objects)
 bpy.ops.import_scene.fbx(filepath=str(src),use_anim=False,use_image_search=False)
 for o in list(set(bpy.context.scene.objects)-old):
  key=o.name.split('.')[0]
  if o.type=='MESH' and key in ('Zhenzhen_Weapon_1','Zhenzhen_Weapon_2'):
   a.props[key]=geometry(o,src,a.paint)
  bpy.data.objects.remove(o,do_unlink=True)
 assert all('Zhenzhen_Weapon_'+i in a.props for i in ('1','2','4'))

# Preserve the quiet lead-in of the capture. The preview can also jump
# directly to the appearance of the case.
FACING=Track([
 # x z bank hip-yaw chest pitch/tilt/yaw head pitch/bank/yaw
 (0, .019,-.013,  2,-12, 0, -2,-18,   1,  1, -4),
 (13,.017,-.011,  2,-12,-1, -2,-17,   0,  2, -4),
 (25,.017,-.014,  2,-13, 1, -2,-17,   1,  0, -5),
 (42,.015,-.012,  2,-14,-1, -1,-18,   0,  1, -6),
 (58,.018,-.016,  3,-13, 1, -2,-17,   1,  2, -4),
 (71,.019,-.012,  2,-12,-1, -2,-17,   0,  2, -3),
 (84,.022,-.016,  3,-12, 1, -3,-18,   1,  1, -3),
 (98,.021,-.012,  3,-12,-1, -2,-19,   0,  0, -4),
 (113,.017,-.015, 2,-13, 1, -1,-19,   1,  1, -5),
 (128,.015,-.011, 2,-13,-1, -1,-18,   0,  2, -5),
 (141,.018,-.014, 2,-12, 1, -2,-18,   1,  2, -4),
 (149,.017,-.012, 2,-12, 0, -2,-18,   2,  2, -4),
 (152,.013,-.017, 1,-10, 2, -2,-15,   5,  2,  1),
 (155,.002,-.023,-2,-12, 3, -1,-12,   3,  5,  9),
 (158,.001,-.028,-2,-17, 4,  1,-17,   7,  6, 15),
 (161,.011,-.032, 1,-22, 4, -3,-29,   7,  0, -5),
 (164,.022,-.017, 4,-24, 0, -4,-32,   2, -1,-12),
 (167,.022,-.012, 5,-12,-2,  0,-11,   1,  4,  0),
 (170,.016,-.017, 3,  5, 2,  6, 18,   8,  9, 10),
 (172,.015,-.036, 2, 18, 7,  3, 27,  13,  7, 13),
 (174,.012,-.022, 1, 21, 4,  0, 31,   7,  2, 19),
 (178,.012,-.014, 0, 24, 2, -3, 36,   5,  0, 25),
 (185,.014,-.014, 1, 24, 2, -3, 35,   6, -1, 26),
 (193,.014,-.016, 1, 24, 3, -2, 36,   6,  0, 30),
 (199,.015,-.015, 1, 24, 3, -2, 36,   7,  0, 33),
 (204,.019,-.011, 2, 24,-3, -3, 37,  -6,  1, 42),
 (208,.021,-.010, 3, 23,-4, -3, 30, -11,  2, 31),
 (212,.020,-.015, 4, 18,-4, -6, 18,  -9,  0,  6),
 (215,.011,-.024, 2,  2,-2, -7, -5,  -5, -4,-23),
 (218,.009,-.018, 1,-20,-1, -4,-31,  -6, -4,-42),
 (222,.012,-.010, 3,-31,-4,  0,-45,  -7,  5,-25),
 (227,.015,-.013, 3,-33,-3, -2,-43,  -5,  7,-18),
 (232,.013,-.018, 2,-32, 0, -3,-37,   2,  4,  4),
 (236,.007,-.021, 0,-26, 2, -5,-26,   6, -1,  9),
 (239,-.008,-.025,-2,-15,2, -1,-17,   6,  1, -1),
 (242,-.019,-.019,-4,-19,1,  3,-28,   5,  6,-22),
 (246,-.016,-.012,-3,-17,0,  1,-19,   6,  2,-15),
 (249,-.013,-.021,-2,-11,2, -2, -7,   5, -1, -5),
 (252,-.008,-.029,-1, -5,4, -4,  4,   9, -6,  2),
 (255,.005,-.025, 2,  8, 4,  1, 19,   8, -3, 13),
 (258,.016,-.019, 4,  3, 1,  4, 11,   4,  5, 18),
 (261,.021,-.012, 5,-18,-3,  7,-13,   2, 11, 18),
 (264,.023,-.014, 6,-27,-3,  4,-25,   2,  9, 12),
 (268,.029,-.018, 6,-29,-1,  1,-27,   3,  5, 15),
 (271,.028,-.023, 5,-16, 2, -1,-11,   5,  0, 18),
 (274,.019,-.029, 3,  2, 3, -4, 14,   3, -3, 25),
 (277,.012,-.024, 2, 19, 2, -4, 29,   2, -4, 15),
 (280,.008,-.021, 1, 21, 2, -4, 26,   3, -5,  3),
 (283,.005,-.018, 1, 15, 1,  2, 17,   5, -1,  2),
 (287,.010,-.021, 1,  3, 2,  3,  3,   6,  3,  4),
 (291,.014,-.016, 2,-10, 1,  0,-11,   3,  1, -1),
 (296,.018,-.012, 3,-14, 0, -2,-17,   0,  1, -4),
 (301,.020,-.014, 3,-13, 1, -3,-19,   2,  2, -4),
 (307,.018,-.014, 2,-12, 0, -2,-18,   1,  1, -4),
 (311,.019,-.013, 2,-12, 0, -2,-18,   1,  1, -4)
],loop=311)


SHEATH=Track([
 # center, pitch/bank/yaw, size
 (152.35,.607,.09,.955, 2, 14,-79,.749),
 (154,.599,.10,.962,0, 16,-72,.768),
 (155,.563,.12,.96,-2, 15,-68,.76),
 (158,.563,.09,.944,-2,16,-33,.793),
 (161,.583,.03,.897,2,19,-17,.797),
 (164,.587,-.02,.883,5,21,-11,.80),
 (166,.599,-.02,.896,4,18,-52,.796),
 (168,.674,.08,.907,1,13,-103,.754),
 (170,.741,.14,.94,4,12,-142,.732),
 (172,.747,.23,.964,4,11,-163,.709),
 (173,.741,.23,.964,4,11,-163,0),
 (261,.747,.047,.899,3,13,-234,.695),
 (262,.741,.05,.902,2,16,-255,.715),
 (263,.681,.07,.894,3,17,-271,.764),
 (265,.579,.08,.882,4,19,-318,.801),
 (267,.548,.083,.90,2,16,-351,.81),
 (269,.54,.08,.911,0,15,-404,.81),
 (272,.526,.057,.898,-3,13,-450,.8),
 (275,.502,.033,.878,-3,12,-497,.785),
 (278,.515,.011,.866,2,20,-539,.783),
 (280,.554,.048,.882,5,21,-580,.792),
 (282,.562,.085,.923,2,19,-611,.789),
 (285,.576,.092,.905,3,16,-620,.785),
 (289,.579,.103,.893,2,14,-613,.796),
 (293,.578,.106,.909,1,13,-610,.797),
 (296,.593,.113,.894,2,14,-611,.787),
 (298.5,.601,.118,.903,2,14,-602,.756),
 (299.6,.607,.132,.918,2,16,-585,.744),
 (301,.607,.147,.932,3,17,-571,.733)])
def case(a,u,camera):
 density=pulse(u,152.18,157.5,166.57,171.21)+pulse(u,261.5,266.67,297.33,301.18)
 if density<.002:return
 x,y,z,p,b,r,k=SHEATH(u)
 if k<.002:return
 center=V((x+.099*peak(u,162,10,11)-.042*peak(u,169.75,2.65,2.3)-.039*peak(u,262.3,2.41,3.54),y-.221*peak(u,161,8,10),z))
 if hasattr(a,'outfit'):
  # Let the floating case pass outside the long overskirt. Keep its
  # core, reflections, lattice and sparks in this same moving frame.
  center.x+=.082*peak(u,163.9,6.3,6.2)+.091*peak(u,276.7,5.62,6.46)+.078*peak(u,286.8,5.7,6.3)
  # Lead the outer folded hem as it swings past the bottom of the case.
  # Both derivatives flatten to zero outside the first sweep.
  clearance=pulse(u,158.5,163.65,165.1,170.5)
  center.x+=.036*clearance*clearance*(3-2*clearance)
 q=rot(0,b,0)@rot(p,0,r)
 core=V((0,0,1.8306))
 transform=affine(center,q,k,(0,0,1.1675))
 spin=rot(26*sin(u*.217),u*8,1.6*u)
 etch=(density,1.67,-2 if u<162 or 261<u<294 else 2)
 a.prop('Zhenzhen_Weapon_1',transform,etch)
 a.prop('Zhenzhen_Weapon_2',transform@affine(core,spin,1,core),etch)
 fire=peak(u,155,2.3,4)+peak(u,169.9,4,2)+peak(u,265.8,3.2,5)+peak(u,299,3.1,2)
 axis=q@V((0,0,1))
 source=transform@core
 camera.light(source-V((0,.135,0)),.16,.79*fire,0xffe7ae)
 # Delicate diamond mesh repeats down the two enamel panels.
 for sign in (-1,1):
  for i in range(4):
   for direction in (-1,1):
    p=transform@V((-.135,sign*.161,.734+.155*i-.102*direction))
    q1=transform@V((.135,sign*.161,.734+.155*i+.102*direction))
    camera.beam(p,q1,.0025,.53,0xefdaca)
 for j in range(9):
  t=(j/8-.5)*1.60
  p=center+axis*k*t
  camera.light(p-V((0,.18,0)),.24*min(1.,k*2.3),.71*fire,0xffefcb)
  p=p+V((.093*cos(u*.46+j*2.4),-.16,.07*sin(.512*u+j*2.7)))
  spark(camera,p,.026+(.03 if j%3==0 else .0),fire*(.59+.39*sin(u*.93+j*2.3)),0xffbd77)
 # Lattice nodes are on the two broad faces.
 exposed=abs(cos(rad(r)))*.6*density
 for i in range(3):
  for s in (-1,1):
   p=transform@V((s*.105,-.16 if cos(rad(r))>0 else .16,1.034+.154*i))
   spark(camera,p,.024,exposed*(.64+.33*sin(u*.88+i)),0xfbca95)

L0=(.386,.085,-.888,.64,.05,-.68,.14)
seal=(-.221,.443,-.057,-.531,.07,.851,.17)
raisePalm=(.336,.55,.148,.11,.18,.98,.17)
public=(.666,.5,-.328,.83,.45,.29,.12)
ARM=Track([(n,*k) for n,k in [
 (0,L0),(149,L0),(154,(.32,.26,-.786,.57,.35,-.79,.22)),
 (158,(.297,.405,-.672,.46,.41,-.776,.22)),
 (161,(-.131,.568,-.52,-.733,.21,-.59,.32)),
 (163,(-.26,.49,.049,-.823,.213,.144,.212)),
 (165,(-.366,.462,.108,-.76,.072,.162,.16)),
 (167,(-.367,.417,.085,-.643,.093,.661,.257)),
 (170,(-.218,.412,-.009,-.49,.051,.914,.247)),
 (172,(-.235,.432,-.044,-.344,.118,.967,.244)),
 (175,seal),(187,(-.246,.446,-.064,-.552,.077,.823,.165)),
 (197,(-.241,.443,-.059,-.541,.04,.858,.161)),
 (202,(-.183,.434,-.066,-.37,.088,.925,.159)),
 (207,(.016,.438,-.062,-.103,.12,.981,.178)),
 (212,(.233,.427,-.072,.161,.148,.94,.072)),
 (215,(.338,.367,-.12,.417,.19,.92,.046)),(218,(.306,.366,-.162,.5,.282,.86,.102)),
 (221,(.124,.382,-.211,-.097,.248,.91,.187)),
 (225,(-.075,.431,-.241,-.536,.396,.834,.235)),
 (230,(-.066,.538,-.091,-.321,.131,.915,.31)),
 (233,(.099,.471,-.118,.572,.329,.761,.097)),
 (236,(.353,.506,-.121,.621,.247,.733,.108)),
 (238,(.462,.502,-.268,.674,.614,.31,.085)),
 (240,(-.119,.624,-.283,-.865,.27,.235,.123)),
 (242,(-.47,.469,-.076,-.85,.192,.51,.157)),
 (244,(-.443,.381,.029,-.621,.299,.726,.179)),
 (246,(-.337,.447,.13,-.441,.078,.89,.29)),
 (249,(-.31,.515,.07,-.46,.23,.86,.32)),
 (251,(-.205,.623,-.09,-.246,.37,.93,.24)),
 (253,(.01,.632,-.067,.785,.475,.266,.117)),
 (255,(.581,.466,-.139,.793,.379,-.342,.198)),
 (257,(.701,.319,-.283,.814,.377,-.258,.132)),
 (259,public),(261,(.557,.364,-.154,.768,.239,.595,.103)),
 (263,(.266,.354,.034,.264,.256,.911,.314)),
 (266,(.184,.354,.061,-.175,.185,.98,.61)),
 (269,(.157,.378,.036,-.212,.273,.951,.593)),
 (272,(.395,.416,.005,.369,.222,.951,.154)),
 (275,(.391,.63,-.286,.574,.513,.45,.109)),
 (278,(.407,.69,-.555,.45,.873,.32,.1)),
 (281,(.159,.494,-.779,.18,.52,-.733,.23)),
 (284,(.146,.33,-.826,.12,.33,-.93,.26)),
 (289,(.152,.261,-.921,.08,.17,-.92,.19)),(295,L0),(304,L0),(311,L0)]],loop=311)

SWORD=Track([
 # shoulder to wrist, sword point direction (on the unit sphere)
 (0,.164,.229,-.937,-.61,.539,-.63),
 (149,.164,.229,-.937,-.61,.539,-.63),
 (155,.243,.31,-.887,-.526,.43,-.721),
 (161,.355,.26,-.879,-.541,.3,-.777),
 (165,.335,.253,-.893,-.55,.263,-.801),
 (170,.315,.291,-.884,-.319,.243,-.893),
 (173,.293,.18,-.906,.031,.241,-.959),
 (177,.27,.069,-.934,.051,.26,-.969),
 (196,.275,.075,-.94,.012,.282,-.956),
 (205,.259,.033,-.927,-.174,.331,-.91),
 (211,.217,.062,-.929,-.236,.368,-.831),
 (215,.191,.149,-.919,-.466,.437,-.71),
 (218,.168,.216,-.942,-.625,.506,-.594),
 (223,.138,.156,-.945,-.696,.435,-.543),
 (230,.196,.173,-.944,-.621,.519,-.613),
 (236,.246,.237,-.911,-.509,.531,-.644),
 (241,.244,.255,-.921,-.584,.374,-.764),
 (248,.232,.26,-.908,-.572,.403,-.731),
 (252,.237,.313,-.856,-.41,.33,-.816),
 (256,.364,.209,-.862,-.337,.402,-.886),
 (262,.387,.12,-.856,-.142,.366,-.903),
 (269,.346,.18,-.895,-.282,.391,-.836),
 (272,.285,.23,-.906,-.19,.375,-.877),
 (276,.227,.258,-.91,.024,.312,-.931),
 (280,.212,.275,-.908,-.105,.303,-.91),
 (285,.223,.25,-.916,-.367,.46,-.802),
 (290,.203,.239,-.926,-.546,.508,-.669),
 (295,.174,.248,-.93,-.608,.542,-.627),
 (300,.164,.229,-.937,-.61,.539,-.63),
 (311,.164,.229,-.937,-.61,.539,-.63)],loop=311)


def slash(a,u,camera,contact):
 # Crossed light strokes, hot core, a broken orbit in three depths and
 # white-hot embers. Keep the highest intensity clear of the eyes.
 if 170.2<u<211:
  fire=pulse(u,170.2,173.7,183,203)
  blast=peak(u,172.7,2.3,4.4)+.71*peak(u,181,4,13)
  v=step(u,173,206)
  origin=V((.302-.083*v,-.37,1.199-.026*v))
  camera.light(origin,.757,.391*fire+.215*blast,0xff8656)
  camera.light(origin,.334,.41*fire+.57*blast,0xff8063)
  camera.light(origin,.136,.47*fire+.97*blast,0xffde91)
  for i,(angle,span,limit) in enumerate(((24,.874,1),(-51,.571,.73),(-34,.465,.49),(105,.439,.52))):
   orient=rad(angle-1.3*v)
   v1=V((cos(orient),0,sin(orient)))
   amp=peak(u,175+i*.94,4.34,24-i*2.1)*limit
   ext=span*(.73+.183*amp+.06*sin(u*.72+2*i))
   if v1.z<-.1:ext=min(ext,.422/-v1.z)
   p=origin-v1*ext
   q=origin+v1*min(.764,ext)
   for width,weight,color in [(.11,.54,0xff6145),(.021,.75,0xffa76d),(.007,1.41,0xffffd7)]:
    camera.beam(p,q,width,weight*amp,color)
  for j in range(11):
   s=j/11*tau+u*.29
   p=V((.175+.43*cos(s),.092+.39*sin(s),1.22+.233*sin(s)+.117*cos(s)))
   q=p+V((-.13*sin(s),.021,.086*cos(s)-.045*sin(s)))
   camera.beam(p,q,.036,.41*fire,0xff8367)
   camera.beam(p,q,.009,.66*fire,0xffcea1)
  # A feathered circle travels through three depths. Particles inside
  # the circle break up first and the last streaks fall to the ground.
  for j in range(22):
   az=j*tau/22-.083*u
   e=az+tau/22*1.7
   body=pulse(u,172+j*.038,178+j*.043,187+j*.051,199+j*.061)
   def point_on_ring(ang):
    return V((.218+.512*cos(ang),.116+.426*sin(ang),
              .97+.232*sin(ang)+.197*cos(ang)+.079*cos(u*.46+.45*ang)))
   pp=point_on_ring(az)
   qq=point_on_ring(e)
   alpha=body*(.34+.59*sin(.71*j+.31*u)**2)
   camera.beam(pp,qq,.018,.62*alpha,0xff7662)
   camera.beam(pp,qq,.004,alpha,0xffe3ac)
  for j in range(5):
   h=step(u,170.2+.46*j,180+.53*j)
   a0=V((.171+(j-2)*.225,-.123-.099*sin(j*3.55),.118))
   b0=a0+V((.008,.02,1.433*h))
   p0=a0.lerp(b0,step(u,173.7+.57*j,182+.84*j))
   strength=sin(h*pi)
   camera.beam(p0,b0,.041,.59*strength,0xff7965)
   camera.beam(p0,b0,.009,.94*strength,0xffe3b0)
  for j in range(69):
   age=((u-171)/16+.381966*j)%1
   a0=j*2.4
   strength=sin(age*pi)**1.83
   x=.11+sin(a0)*(.09+age*.75)
   z=.4+((j*.413)%1)*1.05+.19*age
   y=.34*cos(a0)-.18
   p=V((x,y,z))
   q=p+V((.073*sin(a0),0,.031+.031*sin(a0*2.3)))
   r=.009 if j%4 else .019
   camera.beam(p,q,r,(fire*.64+blast*.26)*strength,0xffbb80)
   camera.beam(p,q,r*.36,(fire*.9+blast*.42)*strength,0xfffac3)
   if j%3==0:spark(camera,p,.034,fire*strength,0xfca456)
 # A second, restrained arc conforms to the hand before the case returns.
 if 233<=u<=271:
  hit=peak(u,240,5,5)+peak(u,250,5,5)+peak(u,257,3.6,4.4)
  camera.light(contact,.168,.48*hit,0xff835a)
  spark(camera,contact,.057,hit,0xff704e)
  for i in range(8):
   a0=(u*.32+i*.39)
   p=contact+V((.192*cos(a0),.072*sin(a0),.067*sin(a0)-.028))
   q=contact+V((.192*cos(a0+.46),.072*sin(a0+.46),.067*sin(a0+.46)-.028))
   camera.beam(p,q,.015,.45*hit,0xff8258)
   camera.beam(p,q,.005,.95*hit,0xffddae)
  for i in range(18):
   age=(u*.105+i*.618034)%1
   p=contact+V((.44*cos(i*2.55),-.08,.63*(age-.39)))
   camera.beam(p,p+V((.054*cos(i*2.55),0,.064)),.006,hit*sin(pi*age)**2,0xffb680)

# Sideways wind at the shoulder. The part around the nape takes a much
# smaller excursion than the loose ends and the ribbons.
BREEZE=Track([
 (0,-.08),(27,.12),(66,-.08),(96,.15),(124,-.096),(146,.0),
 (154,.13),(159,-.28),(163,-.65),(167,-.25),(171,.62),(174,-.59),
 (181,-.91),(189,-.82),(195,-.84),(204,-1.0),(212,-.77),(216,-.17),
 (220,.74),(224,.78),(229,.45),(233,.247),(235,.06),(238,-.49),(242,.38),
 (246,.69),(250,.26),(254,.64),(258,-.87),(262,-.48),(266,-1.0),
 (271,-.83),(276,-.82),(282,-.29),(285,.14),(291,-.16),(302,-.11),(311,-.08)
],loop=311)
def mantle(a,u,b,hp):
 w=BREEZE(u)[0];phase=tau*u/311
 behind=FACING((u-2.8)%311)
 current=FACING(u)
 sway=clamp(behind[-1]-current[-1],-27,27)
 b.drape(u/12.5,.52,-w*3,0,sway*.21,24.88)
 for s,c in [(-1,'R'),(1,'L')]:
  r=phase*16+s
  loft=17.9*peak(u,212,4.2,5.4)+9.4*peak(u,218,4,5)-5*peak(u,228,3,7)
  a.turn(f'Ctr_DF_B{c}_Hair_01',-hp*.61+19*abs(w)-10+loft+2.5*sin(r)+27*peak(u,264,5.7,8.7),
        -22*w+2.4*cos(r),sway*.49-17*w)
  for j,lag in [(2,1),(3,2.6),(4,4.2),(5,5.4),(6,6.9),(21,3.5),(31,1),(26,1)]:
   flow=BREEZE((u-lag)%311)[0]
   a.turn(f'Ctr_DF_B{c}_Hair_{j:02d}',(abs(flow)*6-2)+2*sin(r-.51*j),-5.6*flow+2.7*cos(r-.57*j),sway*.16-6*flow)
  for j in range(1,8):
   drag=BREEZE((u-1.1*j)%311)[0]
   a.turn(f'Ctr_{c}_HeadBandC_New_{j:02d}',4*cos(r-.9*j)+7*abs(drag),-drag*(23 if j==1 else 5),-drag*(29 if j==1 else 4))
  a.turn(f'Ctr_{c}_HeadBandA_New_01',10*sin(r)+25*abs(w),s*(16+24*abs(w)),sway*.25)
  a.turn(f'Ctr_{c}_Ear_01',5*sin(r*.5),-s*4*abs(w),sway*.45)
  a.turn(f'Ctr_{c}_HeadBandB_New_01',-4*sin(r),-s*(27-17*w),sway*.28)
  a.turn(f'Skn_{c}_ArmTapeB_01',16+5*sin(r),s*31,s*2)
  # Each silk strip is attached at the upper arm. Solve its tangents in
  # the world frame so the free end trails in the gust and falls on its
  # own arc even as she raises the hand and rolls the shoulder.
  for j in range(1,11):
   v=(j-.5)/10
   delay=(.42+j*.545)
   flow=BREEZE((u-delay)%311)[0]
   p0=phase*12+s*.68-5.32*v
   p1=phase*17+.67*s-5.14*v
   air=abs(flow)
   tip=step(v,.64,1.)
   out=s*(.301+.47*sin(p0)*v+.186*(1-v)) + flow*(.253+v*1.17)
   depth=.28+.58*(1-v)**2+.23*sin(p1)+.104*air
   up=-.895+air*.592+.34*cos(p1+.45)+.454*tip+.237*math.sin(p0)
   # Several centimetres of slack let the underside show at each curl.
   loose=1-.68*air
   out+=.46*loose*s*sin(p0-4*v+.37*s)
   up+=.46*loose*cos(p0-3.7*v+.37*s)
   drift=pulse(u,204,213,232,241)
   up+=drift*(.172+(.63-.58*v)*sin(p0+.6*s))+.29*peak(u,239,4,4)*s
   if s<0:
    back=pulse(u,211,215,231,239)
    out+=back*(.75-.23*cos(p1))
    up-=.14*back
    depth+=.481*back
   out+=s*drift*(.324+.29*cos(p0-.53*s))
   tangent=V((out,depth,up))
   rest=V((s*.0558,0,-.0541))
   edge=unit(V((-up,0,out)) if abs(out)+abs(up)>.011 else V((1.,0,0)))
   normal=unit(edge*.94+V((.07*cos(p1),-.31-.27*cos(p1-.56),.153*sin(p0))))
   a.place(f'Skn_{c}_ArmTapeA_{j:02d}',fit(rest,(0,-1,0),tangent,normal),absolute=True)
 # The tail guides use the pelvis as their common parent. Rotate them about
 # the root, not about themselves, to maintain length through a gust.
 root=a.pos['Skn_Tail_01']
 for j in range(1,6):
  flow=BREEZE((u-.74*j)%311)[0]
  follow=pulse(u,209,216,233,239)
  toss=peak(u,217.94+.13*j,4.73+.43*j,4.89+.64*j)
  air=peak(u,240.2+.31*j,3.6,4.52)
  lift=2+33*abs(flow)+3.5*sin(phase*10-j*.41)
  lift+=toss*(46.5+(j-3)*1.41)-8*follow+28*air-4.4*peak(u,226,4,3)
  a.place(f'Skn_Tail_{j:02d}',rot(lift,-11*flow+13*toss,
        -33*flow+4.3*sin(phase*9-j*.52)+follow*(13-13*toss)-21*air),pivot=root)
 for side in ('F','B'):
  for j in range(1,8):
   flow=BREEZE((u-j)%311)[0]
   lift=(7 if side=='F' else 5)+3*abs(flow)
   pitch=((-1 if side=='F' else 1)*(lift if j==1 else (2*cos(phase*12-j)+.46)))
   bank=4.6*flow+2.39*sin(phase*13-.58*j)
   for p in ('','L_','R_'):
    a.turn('Skn_'+side+'_'+p+'Cheongsam_%02d'%j,pitch,bank,flow*2.3)


def prepare(a,camera):
 a.elastic=True
 a.deform=Panels(a)
 a.filter={}
 raw=[]
 for i in range(1244):
  blade(a,i/50,camera,True)
  raw.append(a.hands['L'][1])
 small=filter_rotations(raw,9,2.37,.52)
 broad=filter_rotations(raw,16,4.37,.79)
 for i,(q,r) in enumerate(zip(small,broad)):
  dynamic=(pulse(i,931,951,1036,1057)+.89*pulse(i,623,642,674,693)
           +.86*pulse(i,845,861,875,893)+.38*pulse(i,1066,1076,1086,1101))
  a.filter[i,'L']=q.slerp(r,dynamic)

def blade(a,t,camera,solving=False):
 a.filter_frame=round(t*50)%1244
 u=t*12.5;phase=tau*u/311
 x,z,bank,hip,lean,tilt,ch,hp,hr,hy=FACING(u)
 first=pulse(u,152,160,167,175)
 stride=pulse(u,167,176,212,219)
 later=pulse(u,212,220,274,284)
 travelling=peak(u,154,3.5,5.25)+peak(u,165,4.56,5.3)+peak(u,215,4.25,6.9)+peak(u,275,5.57,5.65)
 wx,wy=WEIGHT(u)
 x+=wx-.015*peak(u,217,4,6)-.018*first
 z-=.011*travelling+.011*peak(u,172,2.3,3)
 # During the long hold the torso is in profile. The gaze rises before
 # the hip reverses. Separate the head from the following blade and tail.
 hip-=4.5+29.6*pulse(u,164,173,211,218)+15*pulse(u,272,278,283,290)
 ch+=9.6*stride-11.7*later-6.4*peak(u,162,6,5)+11.8*peak(u,211,5,5)
 hy-=6.8*(1-pulse(u,148,155,283,292))
 hy+=14*stride-9*peak(u,213,3.7,7)+7*peak(u,268,6,7)
 hp+=4*peak(u,162.74,6.9,5.4)+3.4*stride-4.8*peak(u,204,4,6)
 bank-=2.4*stride+3.8*peak(u,218,7.8,5)
 tilt+=4.2*first-2.3*stride+6.1*peak(u,228,4.6,8.3)-2.6*peak(u,267,9,7)
 waist,open_chest,gaze,fold=signs.turn(u)
 hip+=waist;ch+=open_chest;hy+=gaze
 draw=pulse(u,155.7,159.7,164.7,169.3)
 hip-=6.2*draw
 ch-=8.42*draw
 hr+=6.2*draw
 hp+=6.1*draw+3.15*peak(u,168,3,3.33)
 hy-=8.15*peak(u,161.4,4.21,4.58)
 lean-=3.8*fold+2.42*peak(u,215,4,4)
 tilt-=6.6*fold+5.8*peak(u,214,4.34,5.98)
 ch-=13*pulse(u,236.3,238.3,240.8,243.4)
 hip-=8.5*peak(u,238,3.8,5.2)
 hp-=10.1*pulse(u,210.8,214,223,229)+5.6*peak(u,215,3.3,3.51)
 hy-=12.3*peak(u,215.2,3.7,5.75)
 hr-=4.1*peak(u,214.6,3,4)
 hy+=12*peak(u,234.8,4,3.34)
 hr-=6.4*peak(u,212.6,4.3,4.7)
 knee=(hip*.72-5.3-11*peak(u,274,5,4),hip*.63+12+6*peak(u,217,5))
 b=Body(a,(x,wy,z),(0,bank,hip),(lean,tilt,ch),(hp,hr,hy),stance(u),knees=knee)
 ox,fw,up,hx,fy,hz,curl=ARM(u)
 stride1=pulse(u,160,165,201,212)
 openHand=pulse(u,230,236,239,244)+pulse(u,251,255,262,265)
 gesture=pulse(u,199,208,219,227)+pulse(u,268,272,274,278)
 breath=sin(phase*11)
 up-=stride1*.031+.035*peak(u,266,5)
 # The sign is held through the flare. Keep a single roll direction
 # from the slash to the two lifted fingers, including while the body turns.
 twin=pulse(u,161.6,165.3,204,206.4)
 palm=V((-.94,.095,.146)).lerp(V((-.15,.91,.13)),stride1)
 palm=palm.lerp(V((-.11,.87,-.46)),peak(u,165.8,5.36,5.37))
 curl=mix(curl,.732,twin)
 palm=palm.lerp(V((.13,.134,.97)),openHand)
 palm=palm.lerp(V((.05,.998,.013)),gesture)
 arc=pulse(u,162,168,201,206)+pulse(u,241.1,244,249,251.6)
 fw+=.144*arc
 offset,aim,palm,curl=signs.hand(b,u,V((ox+.014*breath,fw+.013*cos(phase*11),up+.012*breath)),V((hx,fy,hz)),palm,curl)
 if hasattr(a,'outfit'):
  # Sweep past the close side of the pouch at the two lower reversals.
  reach=V(offset)
  left=peak(u,160.14,2.6,2.35)
  finish=pulse(u,279,284.2,289.84,295.3)
  delta=b.q.inverted()@V((.067*left+.048*finish,-.046*left-.091*finish,.011*finish))
  offset=reach+V((delta.x,-delta.y,delta.z))/.414
 pole=V((.693+.197*stride1+.083*fold+.26*arc,-.437+.162*fold+.454*arc,-.981+.45*stride1))
 pole=pole.lerp(V((1.23,-.39,.51)),pulse(u,158,164.4,167,171.4))
 pole=pole.lerp(V((.65,-.43,-1.53)),pulse(u,202,207,217,221))
 from wrist import constrain
 # Keep the sign upright. Let the elbow travel underneath the hand
 # before the palm rolls back towards her chin after the flash.
 handover=pulse(u,198,205,217,222)+pulse(u,247,251,258,263)
 pole=pole.lerp(V((.23,.084,-1.41)),.32*handover)
 constrain(b,1,offset,curl,rest=32,limit=49,amount=handover,
       pole=pole,hand=aim,
       palm=palm,fan=.155+openHand*.366+gesture*.22,index=curl*(1-.75*stride1-.59*openHand))
 if solving:return b
 for finger in range(1,5):
  name=a.key('L Finger'+str(finger))
  bend=(finger-2.2)*2.7*gesture+1.35*sin(phase*13+.51*finger)
  a.place(name,a.changes[name].to_quaternion()@rot(bend,0,-bend*1.19))
 signs.gesture(a,u)
 contact=a.hands['L'][4]+V((0,-.019,.014))
 ex,ey,ez,dx,dy,dz=SWORD(u)
 # The tip stays on the camera side of the front knee. Preserve the
 # projected length by resolving the axis along the optical normal. This
 # keeps the hand and sword together as the lighter lining passes behind.
 px=clamp(.826*dx-.012+.036*first+.162*stride+.121*peak(u,214.6,4,3.8)+.032*fold,-.596,.48)
 pz=clamp(dz-.007+.132*stride,-.63+.083*stride,-.431)
 point=unit((px,sqrt(max(.018,1.-px*px-pz*pz)),pz))
 view=V((0,cos(camera.angle),-sin(camera.angle)))
 point=unit(point-2*point.dot(view)*view)
 aim=V((1,-.14+.18*stride,-.06))
 fingers=unit(aim.cross(point))
 normal=unit(point.cross(fingers))
 # The knuckles roll around the grip, not around the projected blade.
 def local(v):
  p=b.q.inverted()@v
  return (-p.x,-p.y,p.z)
 side=.24+.29*(ex-.164)+.008*sin(phase*9)+.057*peak(u,274.6,4.36,3.27)
 elbow=pulse(u,166,172,210,218)+.72*pulse(u,271,276,280,287)
 hand=b.xyz+V((-side+.054*elbow,.028-.22*ey-.18*elbow,.845+.169*(ez+.937)+.004*cos(phase*9)))
 hand+=V((-.013,-.062,.011))*(.35+.65*stride)
 hand+=V((.011,.034,-.011))*fold+V((-.036,.016,.002))*peak(u,225,4.85,5.42)
 if hasattr(a,'outfit'):
  space=1-pulse(u,149,159,211,218)
  turn=pulse(u,213,219,234,241)
  hand+=V((-.042*space-.034*turn,-.025*space-.034*turn,.009*space+.011*turn))
 from swordhand import grip,TILT
 axis=unit(fingers*cos(TILT)+point*sin(TILT))
 b.arm(-1,(ex,ey,ez),.97,pole=(.23,-.89,-.66),hand=local(axis),palm=local(normal),
       world=hand,fan=-.18,index=.88)
 hilt,orient=grip(a,point,normal)
 a.prop('Zhenzhen_Weapon_4',affine(hilt,orient,.979,(0,0,-.344)))
 a.deform.prepare(u,b,BREEZE(u)[0])
 flare=peak(u,178,6,18)+.67*peak(u,277,4,8)
 camera.beam(hilt+point*.15,hilt+point*1.056,.0038,.53*flare,0xffcd84)
 spark(camera,hilt+point*(.12+.45*(1-cos(phase*8))),.031,.39*max(0,cos(phase*12)),0xffd296)
 mantle(a,u,b,hp)
 case(a,u,camera)
 slash(a,u,camera,contact)
 close=max(pulse(u,168,170,203,207),pulse(u,211.6,213.1,214.94,216.2),
        max(peak(u,n,1.04,1.27) for n in (19.4,62.5,89,130,151,163.5,241.5,252,263,285.6,301)))
 a.face(close,.08+.24*peak(u,222,8.5)+.13*peak(u,294,9),.013+.069*peak(u,203,6),0,.05,.129*pulse(u,159,165,210,215),
        (clamp(.64*(FACING((u+2)%311)[9]-hy),-5,6),.67),.12)
 return b
