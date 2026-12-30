"""The two raised fingers, half-closed hand and return to a flat palm.
Reference times use the 12.5 Hz capture. X,Y,Z are wrist offsets from
the moving pelvis, not screen coordinates. The forearm travels around
the outside of the torso while the head anticipates the turn.
"""
from rig import *
# frame, wrist xyz, middle finger, palm, curl of the outer fingers
DRAW=Track([
 (155,.242,-.076,-.016, .37,-.17,-.91, -.89,.23,-.38,.2),
 (158,.218,-.077,-.025, .21,-.13,-.95, -.94,.2,-.18,.22),
 (160,.192,-.078,-.009, .09,-.15,-.96, -.91,.34,-.07,.21),
 (161,.143,-.153,.079,-.11,-.39,-.89,-.95,.24,-.13,.17),
 (162,.092,-.217,.19,-.48,-.41,-.63,-.67,.09,-.71,.18),
 (163,.058,-.246,.253,-.57,-.37,-.69,-.05,.51,-.84,.18),
 (164,.043,-.246,.332,-.62,-.32,-.66,.13,.34,-.86,.21),
 (165.5,.048,-.226,.397,-.74,-.34,-.56,.27,.12,-.72,.21),
 (167,.063,-.211,.427,-.82,-.27,-.34,.3,-.42,-.76,.25),
 (168,.09,-.218,.417,-.78,-.47,.09,.51,-.69,-.59,.32),
 (169,.123,-.213,.376,-.56,-.57,.55,.54,-.78,-.16,.56),
 (170,.139,-.21,.34,-.31,-.57,.75,.58,-.82,.07,.71),
 (171,.15,-.198,.32,-.27,-.6,.78,.58,-.82,.1,.742),
 (173,.14,-.189,.318,-.24,-.52,.8,.58,-.82,.13,.746)])
SIGN=Track([
 (202,.204,-.111,.331, .06,-.26, .92, .58,-.78, .03,.64),
 (206,.175,-.136,.317, -.045,-.19, .97, .41,-.91, .02,.77),
 (211,.194,-.179,.329, -.067,-.17, .98, .28,-.93, .03,.79),
 (214,.201,-.201,.306,-.17,-.11, .99, .09,-.97,-.16,.78),
 (216,.256,-.234,.283, .32,-.16, .93,-.12,-.95,-.21,.75),
 (218,.218,-.237,.224, .36,-.29, .92,-.48,-.88,-.23,.71),
 (220,.137,-.316,.218,.10,-.9, .39,-.91, .04, .35,.57),
 (222,.109,-.318,.242,-.39,-.8, .41,-.79, .58, .04,.48),
 (225,.085,-.29,.288,-.59,-.49, .58,-.71, .72,-.05,.62),
 (228,.096,-.286,.308,-.55,-.51, .69,-.72, .69,-.11,.72),
 (231,.108,-.279,.32,-.5,-.49, .72,-.68, .7,-.08,.68),
 (233,.124,-.269,.33,-.55,-.42, .72,-.59, .77, .06,.63),
 (234,.154,-.26,.35,-.51,-.43, .71,-.53, .81, .07,.58),
 (235.3,.262,-.222,.365, .11,-.49, .89,-.71, .54, .35,.35),
 (236.4,.294,-.231,.319, .39,-.52, .77,-.76, .11, .62,.113),
 (238,.191,-.335,.198, .68,-.69, .074,-.17, .10, .97,.064),
 (239,.068,-.385,.206,-.52,-.74, .27, .25, .18, .96,.053),
 (240.4,-.112,-.315,.258,-.85,-.39, .38, .31, .08, .84,.08),
 (242,-.146,-.295,.308,-.78,-.15, .59, .45, .27, .77,.1),
 (244,-.163,-.301,.311,-.62,-.42, .72, .31, .61, .57,.13),
 (246,-.17,-.29,.28,-.54,-.23, .67, .09, .78, .19,.14)])
def turn(u):
 # The back foot stays planted as the pelvis catches the chest, two
 # beats later. Keep the ribcage open until the knuckles come in.
 hold=pulse(u,213.3,220.3,230.3,235.1)
 waist=-14.1*hold-5.9*peak(u,214.9,3.9,4.3)
 chest=-11.9*hold-13.7*peak(u,214,4.8,4.4)+7.1*peak(u,235.1,3.2,2.9)
 gaze=11.2*peak(u,218.7,3.7,6)-13.2*peak(u,213,4.9,3.6)-6*peak(u,232,5.2,3.5)
 return waist,chest,gaze,hold

def hand(b,u,offset,direction,palm,curl):
 a=b.a
 first=u<180
 weight=pulse(u,155.7,158.35,170.4,173.75) if first else pulse(u,201,206.2,241.6,245.4)
 if weight<=0:return (offset,direction,palm,curl)
 x,y,z,h,k,l,r,s,t,d=(DRAW if first else SIGN)(u)
 def local(v):
  w=b.q.inverted()@v
  return V((w.x,-w.y,w.z))
 sh=b.shoulder(1)
 target=a.loc(a.key('Pelvis'))+V((x,y,z))
 shoulder,elbow,wrist=(a.pos[a.key('L '+e)] for e in ['UpperArm','Forearm','Hand'])
 span=(shoulder-elbow).length+(elbow-wrist).length
 aim=local(unit((h,k,l)))
 normal=local(unit((r,s,t)))
 return (offset.lerp(local((target-sh)/span),weight),direction.lerp(aim,weight),
         palm.lerp(normal,weight),mix(curl,d,weight))

STRAIGHT=(
 (40,-25,22,28,7,62),
 (1.5,2.7,-2,2,2,1.6),
 (6.9,-1.8,3.1,-2.1,2,-2.2),
 (62,4,134,1,189,0),
 (69,4,141,2,198,3))
CLOSED=(
 (50,-34,32,10,25,63),
 (36,-2,83,1,128,1),
 (45,1,97,1,145,0),
 (51,4,113,1,167,0),
 (59,6,121,3,180,1))

def gesture(a,u):
 # The pair holds close through the still part of the sign. Only open
 # the gap briefly when the palm turns over. The thumb leads the curl.
 weight=pulse(u,165.8,169.81,232.1,236.5)
 if weight<=0:return
 from swordhand import digits,handframe
 spread=peak(u,218.,3.46,2.14)
 lines=[]
 for f,delay in enumerate((-.64,.24,-.17,.36,.51)):
  line=[]
  for j,(start,end) in enumerate(zip(STRAIGHT[f],CLOSED[f])):
   d=delay+.11*(j//2)
   x=mix(start,end,step(u,218.04+d,221.25+d))
   if j%2==1:
    x+=spread*(-6.3 if f==1 else 6.5 if f==2 else 0.)
   line.append(x)
  lines.append(line)
 for name,new in digits(a,'L',lines,handframe(a,'L')):
  current=a.changes[name].to_quaternion()
  a.place(name,current.slerp(new,weight))

