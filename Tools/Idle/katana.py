"""The open hand, the articulated left gauntlet and the sheathed blade.
Each moves on its own arc, including on the way back to the idle pose.
All coordinates are metres in the same space as the character."""
from rig import *

# The open right hand travels in the chest frame. Keep the wrist
# comfortably above the waistband, never locked to the sheathed sword.
def free_hand(a,b,u):
 from wrist import constrain
 phase=tau*u/112
 front=pulse(u,16,23.5,80,89)
 load=peak(u,26.95,3.6,5.1)+peak(u,88.7,4.3,4.94)
 drift=peak(u,61,9.3,16.3)
 reach=peak(u,18,5,8)+.79*peak(u,86.8,7.2,7.8)
 settle=peak(u,94.36,3.67,6.2)
 high=.094*front+.017*sin(phase*3)+.018*load+.071*reach-.021*settle
 grip=.14+.112*front-.105*reach
 line=(-.067+.079*front+.039*drift,.478+.097*front+.032*reach,-.369+high)
 elbow=(.68+.21*reach,-.61,-.55)
 axis=(-.79,.328,-.065+high-.29*settle)
 palm=(.16,.34,-1)
 # Start from the relaxed, torso-relative arc. The other wrist keeps
 # its own trajectory. Clear the grip in both depth and screen space.
 b.arm(-1,line,grip,pole=elbow)
 turn=pulse(u,15.6,22.1,81.8,87.7)
 toward=peak(u,45.4,12,12.5)+.76*peak(u,79,8.4,5.2)
 wrist=a.hands['R'][0]
 wrist+=V((-.058*turn-.026*toward-.013*reach,-.048*turn-.021*toward,
           .034*turn+.016*reach+.014*toward-.009*settle))
 # Leave a visible window next to the grip when the sword turns edge-on.
 # The lift peaks just before the body turns. Release as the tail of
 # the sleeve catches up, keeping the sword arm completely independent.
 clear=peak(u,22.6,3.71,4.56)+peak(u,55.06,6.63,5.72)+peak(u,82.16,5.03,3.68)
 wrist+=V((-.021,-.018,.021))*clear
 wrist+=V((.014,-.006,-.002))*peak(u,64.7,6.21,7.51)
 # Pass outside the diagonal handle in the frontal view. Move down
 # with the hanging sleeve instead of tracing the sword as it turns.
 clear_front=(.83*pulse(u,33.7,39.94,54.55,60.3)+.27*peak(u,42,4.5,6.3)
              +.52*pulse(u,68.3,73.34,79.6,84.12)+.62*peak(u,79.05,4.4,3.35))
 wrist+=V((-.031,-.006,-.018))*clear_front
 # Follow with the index first, carrying a shallow arc through the
 # knuckles. Let the little finger relax later than the wrist.
 lead=peak(u,16.53,4.72,4.1)+.81*peak(u,84.2,5.9,5)
 brush=peak(u,26.12,4.33,5.72)+.81*peak(u,60.8,5.22,5.89)
 axis=V(axis)+V((.023*brush,.044*lead,-.128-.024*brush+.019*lead))
 palm=V(palm)+V((.037*lead,.315-.468*turn+.13*brush+.109*lead,.031*drift))
 grip+=.032*brush+.039*settle-.047*turn+.075*lead+.013*(1-front)
 if getattr(a,'garden',False):
  hover=pulse(u,16,20.74,81,86.7)
  check=peak(u,30.61,6.1,9)+.47*peak(u,63.81,9,8)
  wrist+=V((.004*hover-.022*check,-.027*hover,.003+.012*check))
  axis[2]+=.273*hover+.152*check
  palm[1]-=.46*hover
  grip+=.043*hover+.012*check
 constrain(b,-1,line,grip,pole=elbow,hand=axis,palm=palm,world=wrist,
           rest=24,limit=40,fan=.354+.24*lead,index=.074+.058*lead+.123*settle+.028*(1-front))
 k=lambda n:a.key('R Finger'+n)
 bend=unit(a.pos[k('1')]-a.pos[k('4')])
 for j in range(1,5):
  delay=u-.42*j
  relax=peak(delay,14.78,5.3,4.71)+peak(delay,83.3,5.6,4.93)
  touch=peak(delay,24.17,4.8,5.5)+.85*peak(delay,59.03,5.6,6.4)+peak(delay,92.63,3.9,4.54)
  amount=([-1.1,1.4,3.72,6.21][j-1]+(touch-.48*relax)*(3.7+.67*j)
          +1.5*sin(phase*6-.41*j))
  for hinge,mult in [('',.76),('1',.82),('2',.43)]:
   n=k(str(j)+hinge)
   a.place(n,Q(bend,rad(amount*mult))@a.changes[n].to_quaternion())
 a.turn(k('0'),-7.1-2.34*turn,-5.4-3.04*lead,-10.3-3.88*turn)
 a.turn(k('01'),-1.5,-6.2,-3.81)

# Left palm centre and the guard-to-tip vector. In profile the scabbard
# is far behind the belt. During the turn it swings out and in front. Its
# direction changes faster than the forearm as the tip clears the hem.
GUARD=Track([
 (0,.161,.152,.77,-.675,.561,-.48),
 (8,.163,.154,.77,-.678,.56,-.478),
 (13,.166,.127,.772,-.644,.581,-.47),
 (16,.188,.094,.78,-.578,.673,-.475),
 (18,.21,.032,.796,-.432,.729,-.583),
 (19,.225,-.023,.813,-.251,.765,-.633),
 (20.4,.215,-.102,.823,.032,.663,-.752),
 (22,.178,-.145,.837,.298,.344,-.885),
 (24,.145,-.157,.831,.366,.231,-.899),
 (26,.135,-.142,.819,.397,.202,-.911),
 (28,.122,-.137,.814,.419,.194,-.902),
 (32,.118,-.168,.831,.432,.237,-.884),
 (37,.142,-.164,.827,.436,.252,-.873),
 (43,.149,-.142,.835,.381,.239,-.899),
 (48,.157,-.124,.841,.345,.257,-.905),
 (53,.151,-.135,.833,.36,.236,-.903),
 (56,.117,-.163,.828,.386,.223,-.891),
 (60,.089,-.192,.82,.416,.225,-.872),
 (64,.063,-.205,.806,.451,.251,-.832),
 (69,.068,-.207,.805,.465,.223,-.828),
 (73,.077,-.205,.802,.45,.234,-.844),
 (77,.084,-.198,.808,.429,.215,-.886),
 (80,.111,-.166,.815,.388,.231,-.902),
 (82,.135,-.138,.818,.315,.31,-.907),
 (83,.163,-.103,.814,.26,.405,-.879),
 (84,.201,-.074,.805,.181,.544,-.801),
 (85,.219,-.03,.786,.007,.673,-.736),
 (86,.226,.027,.778,-.19,.754,-.616),
 (87,.225,.073,.77,-.34,.764,-.519),
 (89,.205,.131,.758,-.542,.685,-.461),
 (91,.184,.146,.752,-.632,.601,-.472),
 (94,.156,.157,.778,-.699,.52,-.498),
 (98,.159,.153,.773,-.681,.547,-.49),
 (103,.164,.155,.769,-.664,.566,-.47),
 (112,.161,.152,.77,-.675,.561,-.48)],loop=112)

def gesture(a,b,u):
 inv=b.q.inverted()
 def local(v,s):
  x,y,z=inv@V(v)
  return s*x,-y,z
 free_hand(a,b,u)
 slow=pulse(u,18,24,78,85)
 profile=1-pulse(u,13.9,20,83,90)
 x,y,z,dx,dy,dz=GUARD(u)
 front=pulse(u,20.6,24,80.5,84.6)
 turn=peak(u,84.36,5.6,3.14)+.28*peak(u,20.26,2.44,3.47)
 x+=-.042*profile+.018*front+.095*turn+.039*peak(u,17.48,3.2,2.91)+.019*peak(u,86,1.95,2.75)
 y+=.101*profile-.065*front-.058*turn+.016*peak(u,13.21,3.1,2.89)+.028*peak(u,17.51,2.84,1.97)
 z-=.016*profile
 d=unit(V((dx-.058*profile,dy-.204*front,dz+.068*profile)))
 fingers=unit((b.q@V((-1,0,0))).cross(d))
 inside=unit(d.cross(fingers))
 target=V((x,y,z))-.055*fingers-.066*inside+.005*d
 b.arm(1,(.144,.212+.103*slow,-.909+.13*slow),.505,
       pole=(.52-.28*profile,-.945,-.511),hand=local(fingers,1),palm=local(inside,1),
       world=target,index=.451,raise_by=-1.68*profile-.179*slow)
 wr,q,axis,palm,knuckle=a.hands['L']
 grip=knuckle+.066*palm-.012*axis-.005*d
 weapon=fit((1,0,0),(0,0,1),d,-axis)
 a.prop('Unagi_Weapon02',affine(grip,weapon,1.,(-.159,-.0035,1.924)))
 a.prop('Unagi_Weapon04',affine(grip-.081*d,weapon,.984,(-.256,.006,-1.882)))
