"""A crossing spirit, a weight transfer and a two-step pivot."""
from rig import *
from ornament import *

# Absolute orbit. The transitions from behind the hair to in front of it
# cross the camera plane ONLY when the flame is clear of the ears.
ORBIT=Track([
 # centre, pitch, bank, heading. The fast traversals happen at 5–7,
 # 29–32 and 48–52. Keep the pauses outside the actor's silhouette.
 (0,.448,.035,1.744, 0, 2, -7),
 (3.3,.461,.081,1.737, 1, -3,-10),
 (4.56,.466,.143,1.713, -3,-12, -7),
 (5.14,.406,.211,1.697,0,9,-4),
 (6.,-.082,.318,1.637,2,25,13),
 (6.94,-.296,.329,1.591,-6,29,26),
 (8.65,-.303,.311,1.602,-4,21,23),
 (9.73,-.292,.245,1.574,3,16,17),
 (10.76,-.267,.201,1.39,7,-9,14),
 (12.26,-.169,.143,1.194,6,-26,24),
 (13.7,-.203,.011,1.226,4,-17,25),
 (15.47,-.352,-.091,1.18,1,8,23),
 (16.86,-.613,-.135,1.215,-5,36,37),
 (18.24,-.796,-.216,1.309,-8,37,34),
 (20.3,-.787,-.242,1.343,-7,40,32),
 (23.8,-.800,-.226,1.358,-4,47,22),
 (26.37,-.778,-.196,1.334,-2,49,18),
 (28.4,-.743,-.238,1.366,-6,37,22),
 (29.09,-.692,-.284,1.437,-11,42,24),
 (30,-.299,-.253,1.846,-11,58,9),
 (31,-.082,-.159,2.047,-1,66,15),
 (32,.12,-.144,2.061,3,74,23),
 (33,.456,-.119,1.966,6,96,24),
 (34.45,.769,-.055,1.927,13,141,29),
 (36,.833,.032,1.938,11,147,43),
 (38,.832,.118,1.906,7,112,62),
 (40,.816,.167,1.872,7,110,90),
 (42,.816,.168,1.852,0,62,96),
 (44.1,.817,.127,1.841,-4,11,78),
 (46,.815,-.026,1.843,-6,-13,43),
 (47.9,.805,.049,1.787,-5,-18,12),
 (49,.641,.216,1.613,-5,-44,-24),
 (50,.16,.461,1.453,-7,-61,-28),
 (51,-.151,.522,1.454,-5,-61,-21),
 (52,-.618,.271,1.526,-1,-46,-19),
 (53,-.669,.107,1.471,4,6,-9),
 (54,-.665,-.016,1.446,2,28,-10),
 (55,-.721,-.104,1.49,-6,35,8),
 (56.24,-.66,-.152,1.468,-7,52,25),
 (58,-.722,-.075,1.439,-2,49,108),
 (60,-.756,.052,1.479,3,38,169),
 (62,-.781,.071,1.487,4,37,183),
 (64.5,-.795,.026,1.516,2,27,188),
 (65.9,-.766,-.07,1.41,1,27,249),
 (67.5,-.566,-.228,1.284,-2,38,312),
 (68.3,-.462,-.277,1.221,-5,42,328),
 (70,-.34,-.394,1.267,-4,24,350),
 (71,-.25,-.432,1.284,0,5,361),
 (72,-.195,-.462,1.22,4,-7,367),
 (73.23,-.067,-.467,1.128,5,-15,359),
 (74.7,.037,-.454,1.138,3,-9,355),
 (76,.077,-.453,1.192,0,12,361),
 (77.53,.115,-.441,1.267,0,21,365),
 (79.67,.156,-.339,1.173,2,22,379),
 (80.84,.194,-.276,1.16,0,36,392),
 (82,.243,-.229,1.239,-3,38,391),
 (83,.342,-.192,1.353,-2,19,383),
 (84.27,.457,-.163,1.627,-1,8,367),
 (86,.481,-.076,1.731,-3,-8,358),
 (89,.457,.005,1.785,-4,-3,351),
 (92,.438,.033,1.782,0,7,352),
 (97,.418,.072,1.718,1,2,351),
 (102,.41,.098,1.669,-2,-3,352),
 (106,.421,.081,1.689,-3,2,354),
 (112,.448,.035,1.744,0,2,353)],loop=112)
TURN=Track([
 # base x,z, pelvis + chest headings, chest tilt and lean, head pitch bank yaw
 (0,-.016,-.013,56,64,1,-1,  2, -1,18),
 (6,-.011,-.009,56,64,0,-1,  1, -2,18),
 (9,-.012,-.013,55,62,1,-1,  3, -2,10),
 (13,-.012,-.018,53,59,2, 1,  6,  0, 4),
 (16,-.016,-.023,50,49,2, 2,  3,  1,-5),
 (20,-.022,-.015,40,25,1, 2,  2,  2,-19),
 (23,-.018,-.011,33, 9,0, 2,  0,  3,-33),
 (26,-.023,-.017,25, 3,2, 3,  1,  3,-34),
 (28,-.063,-.032,12,-3,3, 6,  3,  1,-38),
 (31,-.072,-.025, 4,-8,1, 5, -6,  2,-39),
 (33,-.065,-.016, 3,-9,0, 3,-13,  4,-24),
 (36,-.039,-.023, 4,-6,2, 2,-15,  4, -3),
 (39,-.025,-.021, 5, 2,1, 0,-13,  2, 22),
 (43,-.021,-.014, 6,11,-1,0, -8, -1, 44),
 (47,-.022,-.012, 8,14,-2,1, -5, -3, 56),
 (50,-.021,-.015, 8,14,-2,2, -2, -4, 61),
 (53,-.012,-.018, 7,14, 0,1,  0, -2, 53),
 (55,-.008,-.020, 6,11, 0,-1, 0,  1, 22),
 (57,-.009,-.022, 5, 4, 0,-3,-2,  3, -6),
 (60,-.017,-.017, 2,-3, 0,-3,-1,  3,-31),
 (64,-.026,-.014,-1,-11,1,-2, 1, -1,-45),
 (68,-.038,-.024,-2,-11,2, 0, 2, -3,-41),
 (71,-.046,-.024,-2,-10,2,1,4,1,-19),
 (74,-.050,-.019,0,-8,2,3,8,2,2),
 (77,-.043,-.016,2,-3,2,3,6,2,11),
 (79,-.034,-.012,5,5,1,2,5,4,17),
 (81,-.023,-.014,11,15,1,1,4,2,21),
 (83,-.022,-.018,15,30,2,-1,1,-1,22),
 (85,-.026,-.023,21,47,2,-3,-1,-4,20),
 (87,-.031,-.026,29,58,1,-2,-1,-4,19),
 (89,-.027,-.030,38,65,2,1,1,-1,20),
 (91,-.018,-.021,50,69,3,1,5,0,25),
 (93,-.013,-.013,57,69,1,0,7,1,26),
 (96,-.013,-.010,58,65,0,-1,4,1,23),
 (101,-.014,-.012,56,63,0,-1,2,-1,19),
 (108,-.015,-.011,55,64,1,-1,2,-1,18),
 (112,-.016,-.013,56,64,1,-1,2,-1,18)],loop=112)

# The toe that faces us stays planted. The back heel opens in two
# stages, holds through the inspection, and lands well after the torso.
HEEL=Track([
 (0,-.040,.096,20,0,0),(23,-.04,.096,20,0,0),
 (24.72,-.036,.092,19,.003,3),(25.99,-.015,.093,17,.029,11),
 (27.45,.052,.085,15,.044,17),(28.9,.114,.078,13,.026,15),
 (30.47,.135,.066,14,.002,6),(32.2,.139,.062,15,0,0),
 (53,.139,.062,15,0,0),(85,.139,.062,15,0,0),
 (86.83,.127,.069,15,.001,4),(88.11,.101,.083,15,.014,14),
 (89.35,.042,.108,13,.038,21),(90.66,-.011,.122,15,.035,18),
 (91.94,-.042,.109,20,.012,9),(93.7,-.041,.097,20,0,0),
 (94.88,-.04,.096,20,0,0),(112,-.04,.096,20,0,0)],loop=112)

def wisp_look(a,u,phase,hy,hp,hr,swish):
 # The irises lead the head on reversals, with a soft angular limit.
 x,y,z,*_=ORBIT((u-.48)%112)
 later=TURN((u+1.42)%112)
 horizontal=7.1*math.tanh((x-.004*hy)*2.03)+.35*(later[8]-hy)
 vertical=6.1*math.tanh((1.421-z)*4.2)+.28*(later[6]-hp)
 easeout=1-.57*pulse(u,88,94,109,112)
 for i,side in [(1,1),(2,-1)]:
  twitch=peak(u,8+i,1.1,1.88)+peak(u,30+i*.75,1.56,2.4)+peak(u,53+i*.6,1.31,2.1)+peak(u,86+i*.7,1.36,1.9)
  a.turn('Ear%d_01'%i,-9*twitch+2*sin(phase*4+.63*i),side*7*twitch,-4*side*twitch)
  a.turn('Ear%d_02'%i,6*twitch,side*(6*twitch+1.9*sin(phase*5+i)),-side*5*twitch)
  a.turn('Eye_'+('L' if side>0 else 'R'),clamp(vertical,-5.8,6),0,clamp(horizontal*easeout,-8.4,8.4))
 squint=.092+.20*peak(u,46,6)+.235*peak(u,69,3.3)
 a.face(max(peak(u,n,1.01,1.31) for n in (14.2,30.72,54.77,76.5,90.14)),
        .045+.073*peak(u,97,8),0,brow=.03+.104*peak(u,32.5,5),squint=squint)
 for k in a.keys:
  if k.name=='Eye_认真_Unagi':k.value=.19*peak(u,55,3.75)
  if k.name=='EB_困扰_Unagi':k.value=.18*peak(u,27,3.5)
  if k.name=='Mouth_oo→_Unagi':k.value=.16*peak(u,63,5)
 # Fine motion at the ends of the cut fringe, large movement at the back.
 for j in range(1,5):
  a.turn(f'HairF{j}_02',.082*swish,.036*swish+1.01*sin(phase*5+j),-.047*swish)
 for side,s in enumerate([1,-1],1):
  a.turn(f'HairS{side}_02',.17*swish,.16*swish+s*1.4*sin(phase*4),-.14*swish)

def wisp(a,u,camera):
 x,y,z,pitch,bank,heading=ORBIT(u)
 center=V((x,y,z));q=rot(pitch,bank,heading)
 # The ball and the horns are the supplied prop. Model the transient tongue
 # of fire by advecting successive cross sections along the orbit.
 a.prop('Unagi_PET',affine(center,q,1.104,(.399,-.005,2.093)))
 speed=(center-V(ORBIT((u-.5)%112)[:3])).length
 phase=tau*u/112
 art=Details(a.paint)
 for side in (-1,0,1):
  p=[];width=[]
  for i in range(14):
   h=i/13
   history=V(ORBIT((u-1.75*h)%112)[:3])
   delta=history-center
   if delta.length>.246:delta=unit(delta)*.246
   wake=delta*h*h*.82
   drift=(.022*sin(phase*25-h*7+side*.4)+.014*cos(phase*14-h*6))*h
   extent=.256+.031*sin(phase*17-.7*side)-.096*abs(side)-min(.123,.54*speed)
   pos=center+V((side*(.064-.037*h)+drift,.045,.018+extent*h))+wake
   p.append(pos)
   width.append((.162-abs(side)*.090)*(1-h**1.23)*(1+.07*sin(phase*16+h*3)))
  art.wire(p,width,0x375eea)
  art.wire([s-V((0,.003,0)) for s in p],[.57*w for w in width],0x35bdfc)
  art.wire([s-V((0,.006,0)) for s in p],[.28*w for w in width],0x95faff)
  for j in (3,6,9,12):
   camera.light(p[j]+V((0,-.074,0)),.191*(1-.039*j),.58,0x2688ff)
   if j<10:camera.light(p[j]+V((0,-.076,0)),.086*(1-.027*j),.62,0x55ebff)
 art.show()
 # Most of the bloom is a backlight. Light the actual sculpted iris
 # independently, without painting a flat disk over the turning sphere.
 camera.light(center+V((0,.119,0)),.335+.013*sin(phase*15),.78,0x3265ff)
 camera.light(center+V((0,.055,0)),.181,.95,0x40dbff)
 camera.light(center+V((0,-.086,.011)),.163,.18,0x384aff)
 facing=step((q@V((0,-1,0))).dot(V((0,-1,.15))),.04,.74)
 p=center+q@V((0,-.105,-.021))
 camera.light(p,.119,.36*facing,0xff51c2)
 camera.light(p,.057,.22*facing,0xff94bc)
 camera.light(p+q@V((-.015,-.023,.016)),.013,.89*facing,0xfffdf9,True)
 # A trailing flare only on the fast changes of side. Keep wake samples
 # behind the same occluders as the travelling companion.
 for j in range(9):
  k=(j+1)/10
  v=V(ORBIT((u-.61*k)%112)[:3])
  camera.light(v+V((0,.032,.005)),.121*(1-.39*k),step(speed,.052,.17)*.23*(1-k),0x6394ff)
 for j in range(11):
  age=(phase*6/tau+.381966*j)%1
  back=V(ORBIT((u-age*1.46)%112)[:3])
  p=back+V((.144*cos(j*2.39)+.014*sin(13*phase+j),-.013,.195*age+.057*sin(j)))
  spark(camera,p,.007+.009*(j%3),sin(pi*age)**2*.95,0x5ca8ff,0xbafaff)

def spirit(a,t,camera):
 u=t*12.5;phase=tau*u/112
 x,z,base,chest,pitch,roll,hp,hr,hy=TURN(u)
 a.elastic=True
 front=pulse(u,16,23.5,80,89)
 load=peak(u,26.95,3.6,5.1)+peak(u,88.7,4.3,4.94)
 drift=peak(u,61,9.3,16.3)
 x+=.031*front-.031*drift+.024*peak(u,39,9)+.012
 base+=9.4*drift
 chest+=5*peak(u,46,12)-7*peak(u,67,8)
 hy+=9.4*peak(u,44,9)+5.6*peak(u,18,8)-7.4*peak(u,65,8)
 roll-=4.3*drift
 # Move the head first, followed by the upper back and then the hips.
 rfoot=foot(-.014,-.092,10.7-8.1*front,0,.6*load)
 lfoot=foot(*HEEL(u))
 b=Body(a,(x,.008,z),(0,-2+3.8*load+2.74*drift,base),(pitch,roll,chest),(hp,hr,hy),(rfoot,lfoot),
        knees=(5.1+5.6*front+1.4*load,18.4+6.3*front+9.7*load))
 echo=TURN((u-1.7)%112)
 sway=clamp(echo[3]-chest,-17,17)
 from katana import gesture
 gesture(a,b,u)
 b.drape(t,.43,sway*.46,pitch,sway*.18,8.96)
 # Keep each of the three furisode anchor rows attached to the arm.
 # The cloth under them hangs vertically even for a rolled forearm.
 for j in (1,2,3):
  for suffix in (['','.001'] if j==3 else ['']):
   tag='Furisode%d_01'%j+suffix
   a.place(tag,rot(-1.8+(j-2)*1.9+.113*sway,3.8+(2-j)*5.6*front+.11*sway,0)@rot(0,0,111+chest*.65+.16*sway),absolute=True)
   tag2='Furisode%d_02'%j+suffix
   a.place(tag2,rot(4*cos(phase*4-.8*j),2.5*sin(phase*4-j)+sway*.28,sway*.22),
           offset=(0,.003*j,-.033+.004*(j-2)))
 a.turn('Furisode_B_01',-6+.16*sway,-7+.29*sway,4*sin(phase*4))
 a.turn('Furisode_B_02',2*sin(phase*4-1.3),.17*sway,2*cos(phase*4))
 # Coat panels, hanging sleeve, ear flicks, eyes and long locks.
 for j in range(1,9):
  phi=pi*(j-1)/4
  a.turn(f'Skirt{j}_01',-5.9*cos(phi)-.19*abs(sway)+1.7*sin(phase*3+phi),
       -4*sin(phi)+.29*sway,.51*sway)
  a.turn(f'Skirt{j}_02',.7*cos(phase*3+phi),1.9*sin(phase*3+phi)+.21*sway,.14*sway)
 for j in range(1,4):
  a.turn(f'HairB{j}_01',-hp*.64+4.4+2.1*sin(phase*5+j),.318*(hy-echo[8])+2.8*sin(phase*4+j),.51*(echo[8]-hy))
  a.turn(f'HairB{j}_02',2.3*cos(phase*4+j),.19*(hy-echo[8])+2.6*cos(phase*5+j),.25*(echo[8]-hy))
  late=TURN((u-3.45)%112)[8]
  a.turn(f'HairB{j}_03',-3.8*cos(phase*4+j),.137*(hy-late)+2.5*sin(phase*4+j),.205*(late-hy))
  a.turn(f'HairB{j}_04',1.8*cos(phase*5-j),.081*(hy-late)+2.7*sin(phase*5-j*.18),.075*(late-hy))
  a.turn(f'LD_{j:02d}',-2+1.15*cos(phase*4+j),sway*.22,sway*.16)
 a.deform.prepare(u,phase,sway)
 wisp_look(a,u,phase,hy,hp,hr,sway)
 # The luminous fastening sits at the right-hand root of the black ribbons.
 anchor=a.matrix(a.key('Head'))@V((-.109,.071,1.429))
 gleam=.51+.22*sin(phase*7)+.26*peak(u,12,4)
 if not getattr(a,'garden',False):spark(camera,anchor,.042,gleam,0xb51bd1,0xff70f9)
 wisp(a,u,camera)
 return b
