"""Sunna, afternoon set and day off. Wardrobe pieces on the supplied rig."""
from atelier import *
from math import hypot

def apparel(body):
 return [('Pelvis',822),('Spine',866),('Spine1',928),('Spine2',1008)]

def restore_vest(a,piece,top=False):
 # The knit warmers in the FBX extend onto the knuckles. End that surface
 # inside the new lace cuff and taper from the elbow down to the wrist.
 xyz=piece.v.copy()
 for sign,c,i in [(-1,'R',6),(1,'L',5)]:
  sel=np.unique(piece.tri[piece.id==i])
  p=asf(a.pos[a.key(c+' Forearm')])
  z=unit3(asf(a.pos[a.key(c+' Hand')])-p)
  x=xyz[sel]-p;u=(x*z).sum(1)
  r=x-u[:,None]*z
  h=fade(u,.018,.061)
  new=.026-.009*fade(u,.042,.164)+.0016*fade(u,.143,.169)
  x=(1-h[:,None])*r+h[:,None]*unit3(r)*new[:,None]
  xyz[sel]=p+x+np.minimum(.173,u)[:,None]*z
  piece.mat[(piece.id==i)&(piece.ax>316)&(piece.z<812)]=-1
 inv=asf(piece.g.matrix.inverted())
 piece.o.data.vertices.foreach_set('co',transform(xyz,inv).ravel())
 piece.o.data.update()

def seam_coords(piece,pick,uv):
 g=piece.g;indices=g.faces[pick].ravel();rest=piece.v[g.ids[indices]]*1000
 g.uv[indices]=np.column_stack(uv(*rest.T))

def triangle(a):return (2/pi)*np.arcsin(np.sin(a))
def stripes(i,k):return .5+.5*np.cos(i*k)

NAVY=0x292a43
INK=0x1e1c2e
LACE=0xf0f8ff
SHALE=0xb5ccde
RED=0xc81d36
PEACH=0xf2d8cd
GOLD=0xf6b74d
class Cafe(Atelier):
 def __init__(self,a,dance):
  super().__init__(a);self.dance=dance
  self.period=12.32 if dance else 15.44
  self.pearl=self.c(LACE);self.lead=self.c(0x37384f)
  self.navy=self.c(NAVY);self.red=self.c(RED)
  self.dark=self.c(INK);self.gold=self.c(GOLD,5);self.steel=self.c(SHALE,5)
  self.satin=self.c(0xdfe9ee);self.blue=self.c(0xa4b6c9)
  self.fabric();self.ears();self.collar();self.apron();self.socks();self.cuffs();self.dress()
  self.finish()
 def fabric(self):
  a=self.a
  face=Cut(a,'Summer_Body_2')
  face.hide(7,1)
  face.colors(self.c(0xffc643,5),8)
  face.colors(self.c(0x95c45a),14)
  face.colors(self.c(0xe9eef6),12,13,15)
  m=Cut(a,'Summer_Body_1')
  self.body=m
  m.hide(14,18,19,20,22,26,32,33,58,59,61,62,63,64,68,71,77,79,80)
  m.colors(m.shade(lambda r,g,b,l:glaze(0x561b2a,0xeb303c,fade(l,58,195))),7,8,29,34,38,57,78)
  # Preserve the pack's frame, buckles, zippers and little black sound holes.
  pack=m.shade(lambda r,g,b,l:glaze(np.stack(np.broadcast_arrays(r,g,b),-1),
    glaze(0x53162b,0xcc2e40,fade(l,74,204)),fade(r-g,8,28)))
  m.colors(pack,13,16,17,23,35,36,39,40,*range(44,57),60,65,66)
  m.hide(15,69,70)
  restore_vest(a,m)
  m.colors(self.c(0xe9d6d0,0),5,6)
  # Satin puff and the original scalloped trim are separate islands.
  puff=m.shade(lambda r,g,b,l:glaze(0x171827,0x3b3f5a,fade(l,165,237)))
  m.mat[(m.id==0)&(m.ax>93)&(m.z>995)&(m.z<1134)]=puff
  m.mat[np.isin(m.raw,[8,9])]=m.shade(lambda r,g,b,l:glaze(0xadbdcf,0xe0f0f8,fade(l,166,220)))
  m.mat[np.isin(m.raw,[15,16])]=puff
  # Remove the old belt under the flounce and bind the pin-tucks to the
  # bodice. UVs are assigned on corners, without splitting a skinned vertex.
  m.mat[(m.id==0)&(m.z<820)]=-1
  front=(m.id==0)&(m.ax<96)&(m.z>=820)&(m.z<1104)&(m.y<-7)&~np.isin(m.raw,[8,9,15,16])
  def bib(u,v):
   x=np.abs(u-.5)*2
   tuck=np.cos(u*23*pi*2)
   trim=fade(x,.72,.76)
   lace=glaze(0xc3d6e7,0xe4eef5,.68+.31*tuck)
   base=glaze(lace,0xc0cbdd,.37*line(v-.21,.008))
   stripe=glaze(0xb3c6d9,0xf0f6ff,.52+.38*np.cos(v*160))
   base=glaze(base,stripe,trim)
   return glaze(base,0x30324a,fade(x,.861,.898))
  m.mat[front]=ink(bib,384,512)
  seam_coords(m,front,lambda x,y,z:(np.clip(x*.0046+.5,.01,.99),np.clip((z-820)/307,.01,.99)))
  # A pair of stockings with a dark scalloped border. Seam lines, leg emblem
  # and cable knit stay attached to the posed surface during the high kick.
  def stocking(u,v):
   x=u*202-101;z=v*800
   scallop=574+18*triangle(x*.080+pi*.5)
   shade=(.4+.6*np.cos(x*.043))*(.58+.42*np.cos(z*.04))
   c=glaze(0xc6d2e6,0xe6edf6,.54+.36*shade)
   c=glaze(c,0x9daec6,.58*line(z-scallop+1,3,.85))
   c=glaze(c,0xf6fcff,.65*line(z-scallop+5,2,1.3))
   top=glaze(0x292941,0x47445f,.5+.44*np.sin(x*.07))
   cloth=glaze(c,top,fade(z-scallop,1,2))
   cloth=glaze(cloth,0x141626,line(z-606,2,1))
   cloth=glaze(cloth,0xe9d6cf,fade(z,607,608))
   return cloth
  st=ink(stocking,256,1024,k=0)
  high=m.select(1,4)&(m.z>304)
  m.mat[high]=st
  seam_coords(m,high,lambda x,y,z:((np.abs(x)-79+101)/202,z/800))
  knit=m.shade(lambda r,g,b,l:glaze(0xbdc9da,0xe6edf7,.85-.05*fade(r-g,10,58)))
  m.mat[m.select(1,4)&(m.z<=304)]=knit
  m.colors(m.shade(lambda r,g,b,l:glaze(
   glaze(0xaebacf,0xf4faff,fade(l,46,215)),glaze(0x171626,0x363654,fade(l,25,191)),fade(r-g,3,37))),9,10,41,42)
  m.colors(self.c(0xe1ee54),72,73)
  m.mat[m.select(9,10)&(m.z>4)]=self.lead
  m.mat[m.select(9,10)&(m.z>21)]=self.navy
  m.mat[m.select(1,4)&(m.z<54)]=self.navy
  m.mat[m.select(1,4)&(m.z>=54)&(m.z<74)]=self.blue
  m.colors(self.dark,41,42)
  def shoe(u,v):
   h=v*184-82
   y=u*266-188
   welt=2.85+2.8*np.cos((y+98)*.038)
   velvet=glaze(0x1c1e30,0x39384d,fade(h,2,54))
   upper=glaze(velvet,0xc9d4e3,.78*line(h-38,1.76,.8)*fade(y,-65,-72)*fade(y,-118,-113))
   rubber=glaze(0xdfe7f3,0xb5bfd7,fade(h,-14,-43))
   rubber=glaze(rubber,0xa3b4c9,.69*line(h-welt+4,1,.85))
   rubber=glaze(rubber,0x596175,fade(h,-38,-40))
   return glaze(rubber,upper,fade(h-welt,.2,1.15))
  pick=m.select(9,10)|(m.select(1,4)&(m.z<71))
  m.mat[pick]=ink(shoe,418,336)
  seam_coords(m,pick,lambda x,y,z:((y+188)/266,(z+82)/184))
 def ears(self):
  B='Head'
  # Tiara wreathed with folded cotton. The ears are two nested double-sided
  # panels. The central pink lining is recessed behind the velvet rim.
  a=np.linspace(-1.37,1.37,69)
  def arc(a,offset=0):
   return np.stack([(110+offset)*np.sin(a),-13+17*np.sin(a)**2,1290+(113+offset)*np.cos(a)],-1)
  self.cord(arc(a),10,self.dark,B,12)
  for c in [-1,1]:
   b='@ear'+str(c)
   base=asf([c*78,-3,1375])
   # Quadratic outline and bevels. Roots sit inside the headband.
   A=asf([-40,-13,-8]);tip=asf([14,0,83]);D=asf([27,-12,-40])
   def curve(s,t,z):
    u=np.linspace(0,1,15,endpoint=False)[:,None]
    return (1-u)**2*s+2*(1-u)*u*t+u*u*z
   outline=np.vstack([curve(A,[5,-2,88],tip),curve(tip,[35,5,70],D),curve(D,[-2,-13,-54],A)])
   outline=np.vstack([outline,outline[:1]])
   mid=asf([4,0,14])
   rings=[]
   for scale,y in ((.001,6),(.76,7),(.974,2),(1,-6),(.98,-12),(.83,-16),(.75,-16),(.68,-13),(.46,-11),(.001,-8)):
    rings.append(base+((outline-mid)*scale+mid+asf([0,y,0]))*asf([c,1,1]))
   self.patch(rings,asi([self.dark,self.dark,self.lead,self.dark,self.dark,self.lead,self.dark,self.c(0xe690b8),self.c(0xffbed2)])[:,None],b)
   self.ball((c*104,-9,1310),(10,16,24),self.navy,B)
  # Variable pleats instead of equally sized round beads.
  v=np.linspace(0,1,10)[:,None]
  a=np.linspace(-1.19,1.19,193)[None,:]
  scallop=np.sin(a*32)
  h=4+v*(13+3*np.cos(a*32))
  pts=np.stack([(110+h)*np.sin(a),-32-17*v+9*(scallop*v)+9*np.sin(a)**2,
    1289+(111+h)*np.cos(a)-3*v*np.cos(a*16)],-1)
  self.patch(pts,self.pearl,B,wrap=False)
  self.cord(pts[-1],1.6,self.satin,B)
  self.cord(pts[0],2.7,self.steel,B)
  for a in np.linspace(-1.11,1.11,11):
   self.ball([117*sin(a),-36+9*sin(a)**2,1289+118*cos(a)],(5.5,5.2,5.7),self.pearl,B,10,6)
 def collar(self):
  self.lathe([(1090,0,7,53,53),(1103,0,9,50,46),(1123,0,11,44,41),(1129,0,12,43,39)],
    asi([self.navy,self.navy,self.red])[:,None],'Spine2')
  # bell, clapper and two little ribbon tails
  p=asf([0,-60,1084]);b='Spine2'
  self.bow(p,1.57,self.red,self.dark,b,rot(2,0,0))
  self.ball([0,-73,1083],(16,14,17),self.gold,b,24)
  self.ball([0,-76,1079],(17,14,3),self.c(0xf8c555,5),b)
  self.ball([0,-87,1074],(2.5,2.2,4),self.dark,b,10,6)
  for s in [-1,1]:
   u=np.linspace(0,1,24)[:,None]
   v=np.linspace(-1,1,9)[None,:]
   x=s*(8+(21+6*s)*u+v*(7+5*u))
   y=-70-34*np.sin(pi/2*u)+1.33*v*v
   z=1086-(86+19*s)*u+8*u**5*(1-np.abs(v))
   self.patch(np.stack([x,y,z],-1),self.red,[('Spine2',1084),('Ctr_Lingdai_01',1060),('Ctr_Lingdai_02',1018)],wrap=False)
 def apron(self):
  b=apparel(self.a)
  self.lathe([(812,0,-9,105,87),(839,0,-12,108,84),(850,0,-14,111,86),(858,0,-16,105,82)],
             asi([self.pearl,self.satin,self.pearl])[:,None],b)
  for s in (-1,1):
   # Apron ruffles, following the contour of the fitted blouse
   u=np.linspace(0,1,89)[:,None];v=np.linspace(0,1,8)[None,:]
   x=s*(69+16*(1-u)**4-15*u+v*(12+4*np.cos(u*59)))
   y=-69-7*np.sin(pi*u*.84)+47*u**6-5*v+6*v*np.cos(u*65)
   z=844+252*u+v*4*np.sin(u*65)
   self.patch(np.stack([x,y,z],-1),self.pearl,b,wrap=False)
   path=np.stack([x[:,0],y[:,0]-1,z[:,0]],-1)
   self.cord(path,1.5,self.blue,b)
  for z,y in [(1000,-92),(952,-94),(904,-94),(855,-95)]:
   self.ball((0,y,z),(5.65,4,5.7),self.steel,b,12,8)

 def socks(self):
  for s,c in [(-1,'R'),(1,'L')]:
   b=c+' Thigh'
   self.lathe([(557,81*s,-15,54.7,57),(565,81*s,-15,55.7,58),(574,81*s,-15,56,58.7),(595,79*s,-15,59,62),(605,78*s,-14,60,65),(609,78*s,-14,60,65),(610,78*s,-14,56,58)],
     asi([self.pearl,self.blue,self.pearl,self.dark,self.navy,self.dark])[:,None],b,N=80,
     warp=lambda a,x,y,z:(x,y,z+18*triangle(a*5+pi*.5)*fade(z,557,595)*fade(z,606,595)))
   anchors=[(b,663),('Pelvis',790)]
   path=[(79*s,-80,596),(78*s,-85,614),(76*s,-89,657),(74*s,-90,697),(72*s,-90,735),(71*s,-88,768)]
   self.cord(path,4.2,self.navy,anchors,N=12)
   self.cord([(x+2,y-2,z) for x,y,z in path],1.28,self.lead,anchors)
   self.ball((79*s,-83,604),(15,7,14),self.lead,b,14)
   self.ball((79*s,-87,605),(11,5,10),self.dark,b,12)
   for i in (-1,1):self.ball([79*s+i*4,-91,607],(1.75,2,2.35),self.steel,b,8,5)
   self.ball((79*s,-84,624),(8,5,5),self.steel,b,12)
   if c=='L':
    self.lathe([(503,84,-16,48,52),(506,84,-16,48,52),(524,84,-16,48,53),(526,84,-16,48,53)],
      asi([self.blue,self.satin,self.blue])[:,None],b)
    self.ball((73,-67,514),(18,5,16),self.lead,b,24)
    for j in range(-2,3):
     self.ball((73+j*4,-72,514),(1,1,5-abs(j)),self.satin,b,8,4)
   b=c+' Calf'
   # Ribbed socks, pearl trim and the red ankle bows
   def rib(a,x,y,z):
    w=1.05*np.cos(23*a+z*.008)
    return x+w*np.sin(a),y-w*np.cos(a),z
   levels=[(63,102*s,1,48,57),(71,102*s,0,54,59),(80,102*s,-3,53,60),
       (97,102*s,-5,49,58),(154,102*s,3,46,53),(180,102*s,5,46,55),(193,102*s,6,47,56),
       (240,104*s,10,50,56),(258,104*s,8,50,55),(265,104*s,8,50,55),(275,104*s,8,49,54),
       (290,103*s,7,49,55),(298,103*s,6,48,53),(301,103*s,5,43,48)]
   self.lathe(levels,asi([self.blue,self.satin,self.satin,self.satin,self.satin,self.satin,self.satin,self.satin,self.blue,self.pearl,self.satin,self.blue,self.satin])[:,None],
     [(c+' Foot',60),(b,161)],N=96,warp=rib)
   t='@bow'+c
   self.bow((146*s,-29,268),1.23,self.red,self.c(0xa51b34),t,rot(11,-s*6,s*50),tails=14)
   shoe=c+' Foot'
   self.ball((s*100,-85,26),(33,33,25),self.dark,shoe)
   self.ball((s*100,-115,32),(12,4,4),self.c(0xe4ec5e),shoe,10,6)
   for n in range(3):
    self.ball((s*101,-106+n*10,44+3.5*n),(23,3,2.2),self.blue,shoe,12,7)
 def cuffs(self):
  for s,c in [(-1,'R'),(1,'L')]:
   # Three folds, pale scalloped edge, fitted black centre, little bow.
   arm=c+' Forearm';wrist=c+' Hand'
   mat=asi([self.pearl,self.satin,self.blue,self.dark,self.navy,self.lead,self.blue,self.pearl])[:,None]
   def edge(a,x,y,z):
    w=(fade(z,137,120)+fade(z,155,169))
    p=np.sin(9*a)*w*4
    return x+p*np.sin(a),y-p*np.cos(a),z+np.cos(a*9)*3*w
   levels=[(115,28,28),(121,34,33),(132,25,26),(135,26,26),(139,27,27),
    (155,26,26),(159,25,25),(162,29,29),(168,33,32)]
   self.limb(arm,wrist,levels,mat,[(arm,147),(wrist,193)],72,warp=edge)
   P=self.point(arm);Z=unit3(self.point(wrist)-P)
   self.bow(P+143*Z+[0,-24,0],.52,self.lead,self.steel,arm,rot(0,-s*30,0))
 def dress(self):
  # The underskirt closes at the top of the legs. Nothing depends on the
  # direction of the camera. The two hems have different weights and crests.
  torso=[('Pelvis',820),('Spine',891)]
  self.lathe([(684,0,-9,152,103),(703,0,-8,163,107),(749,0,-6,156,108),
      (787,0,-10,143,107),(824,0,-12,122,100)],self.dark,torso,N=64,tag='skirt')
  for layer in range(3):
   def wave(a,x,y,z):
    w=fade(z,808,679)
    n=(27,21,12)[layer]
    phase=n*a+(z-690)*.011+layer*1.5
    fold=np.sin(phase)+.22*np.sin(phase*2)
    press=fold*(.5+w*11)
    out=np.sin(a)*press+y*0
    bow=(8*np.sin(3*a+.7)+5*np.cos(5*a)+9*np.sin(phase-1.36))*w
    return x+out,y-press*np.cos(a),z+bow
   if layer==0:
    shape=[(724,127,104),(712,150,122),(693,181,145),(676,190,155),(661,199,163),(657,197,163),(659,184,153),(679,150,130),(691,139,97)]
    mats=[self.blue,self.satin,self.blue,self.satin,self.pearl,self.satin,self.blue,self.navy]
   if layer==1:
    shape=[(761,134,102),(746,149,116),(719,178,137),(698,205,161),(680,217,174),(677,216,174),(678,201,162),(691,180,153)]
    mats=[self.satin,self.blue,self.satin,self.pearl,self.blue,self.satin,self.blue]
   if layer==2:
    shape=[(829,109,86),(813,119,94),(786,140,111),(754,177,146),(731,204,160),(719,222,174),(715,225,177),(713,221,175),(727,210,162),(740,184,141)]
    mats=[self.navy,self.navy,self.navy,self.navy,self.navy,self.lead,self.navy,self.dark,self.dark]
   def silk(u,v):
    a=(u*2-1)*pi
    pleat=np.sin(a*12+1-1.2*v)
    ink=glaze(0x191a2a,0x414560,fade(pleat,-.9,.97)*.85)
    ink=glaze(ink,0x7a8497,.27*line(v-.62,.006,.004))
    return glaze(ink,0x1e2034,fade(v,.67,.7))
   if layer==2:mats[:6]=[ink(silk,1024,160)]*6
   self.lathe([(z,0,-2 if z<756 else -8,w,d) for z,w,d in shape],asi(mats)[:,None],torso,N=192,warp=wave,tag='skirt')
  def peplum(a,x,y,z):
   p=fade(z,848,790)
   return x+np.sin(a*21)*p*5,y-np.cos(a)*np.sin(a*21)*p*5,z+p*(5*np.cos(a*21)-6*np.cos(a))
  self.lathe([(854,0,-13,112,91),(834,0,-12,127,102),(812,0,-8,151,121),(794,0,-4,170,141),(791,0,-3,173,143),(794,0,-4,168,136)],
    asi([self.pearl,self.pearl,self.pearl,self.satin,self.blue])[:,None],torso,128,peplum,tag='skirt')
  self.bow((0,119,834),1.8,self.satin,self.pearl,'Pelvis',rot(4,0,180),tails=47)
 def update(self,t,source):
  super().update(t,source)
  self.phase=phase=tau*t/self.period
  u=source*12.5
  from sunna import DANCE
  self.wind=0;self.lift=0;self.roll=0
  if self.dance:
   now=DANCE(u);before=DANCE((u-1.42)%154);ahead=DANCE((u+.44)%154)
   self.wind=clamp((before[3]-now[3]+180)%360-180,-75,75)
   self.lift=clamp(100*(before[2]-now[2])+50*(ahead[2]-now[2]),-10,10)
   self.roll=clamp((before[9]-now[9]),-22,22)
  for s,c in [(-1,'R'),(1,'L')]:
   self.pin('@ear'+str(s),'Head',(s*78,-4,1375),rot(.4*self.lift+1.6*sin(phase*8+s),.16*self.roll+s*(1.3*sin(phase*6+s)),.063*self.wind))
   self.pin('@bow'+c,c+' Calf',(146*s,-29,268),rot(1.48*self.lift+4*sin(phase*12+s),.24*self.wind,s*(3*sin(phase*12)+self.lift)))
  if self.dance:
   # A shorter intake of breath, then lift the cheeks at the end of the spin.
   for key in self.a.keys:
    if key.name=='Fac_Mth_Uu':key.value=max(key.value,.31*peak(u,51.4,1.95)+.13*peak(u,119,3))
    if key.name=='Fac_Ebr_R_Up':key.value+=.15*peak(u,106,1.85)
    if key.name=='Fac_Eye_LowlidUp':key.value+=.12*peak(u,138,4.18)
    if key.name=='Fac_Mth_L_Up':key.value+=.08*peak(u,34,3.21)
  else:
   for key in self.a.keys:
    if key.name=='Fac_Eye_HalfClose':key.value+=.1*peak(u,71,7.4)
    if key.name in ('Fac_Mth_Uu','Fac_Ebr_R_Up'):key.value+=.29*peak(u,102,2.25)
    if key.name=='Fac_Mth_L_Up':key.value+=.16*peak(u,151,5.35)
 def adjust(self,xyz):
  a=self.a;mat=a.matrix(a.key('Pelvis'));inv=mat.inverted()
  if not hasattr(self,'rim'):
   self.rim=np.concatenate([np.arange(i.start,i.stop) for i,_,_ in self.tags['skirt']])
  q=transform(xyz[self.rim],asf(inv))
  x=q[:,0].copy();y=q[:,1].copy();z=q[:,2].copy()
  a0=np.arctan2(x,-y)
  hem=fade(z,.839,.665)
  turn=rad(self.wind)*.108*hem
  q[:,0]=x*np.cos(turn)-y*np.sin(turn)
  q[:,1]=x*np.sin(turn)+y*np.cos(turn)
  q[:,2]+=hem*(self.lift*.0016+np.sin(self.phase*12+2*a0)*.003+.004*np.sin(self.phase*8+5*a0))
  q[:,2]+=hem*(abs(self.wind)*.00064+self.roll*.00044*np.sin(a0))
  for c in 'RL':
   root=inv@a.loc(a.key(c+' Thigh'));end=inv@a.loc(a.key(c+' Calf'))
   vec=end-root;sn=-vec.y/hypot(vec.y,vec.z);cs=-vec.z/hypot(vec.y,vec.z)
   gain=step(sn,.04,.5)
   # Follow the lateral component before the knee curls back. Keep both
   # sides of the doubled lace outside the thigh during the final fan.
   side=1 if c=='L' else -1
   lateral=step(side*vec.x,.047,.145) if self.dance else 0.
   if lateral>0:
    lift=lateral*fade(side*x,.022,.134)*fade(z,.807,.68)
    q[:,0]+=side*.049*lift
    q[:,1]+=max(0,vec.y)*.19*lift
    q[:,2]+=.024*lift
   if gain==0:continue
   reach=np.clip((q-asf(root))@asf(vec)/vec.length_squared,0.,1.)
   gap=np.abs(q[:,0]-root.x-vec.x*reach)
   weight=fade(gap,.182,.059)*fade(z,.842,.776)*fade(y,.02,-.063)*gain
   padding=.083+.46*np.clip(-y-.089,0,.112)
   diff=padding-(-(q[:,1]-root.y)*cs+(q[:,2]-root.z)*sn)
   raiseby=.5*(diff+np.sqrt(diff*diff+.00013))*weight
   q[:,2]+=raiseby*sn*.88
   q[:,1]-=raiseby*(1-sn*sn*.88)/max(.39,cs)
  if getattr(self,'pleat',0)>0:
   side=fade(np.abs(x),.075,.204)*fade(z,.842,.715)*fade(y,.065,-.04)
   q[:,2]+=.062*self.pleat*side
   q[:,0]+=np.sign(x)*.038*self.pleat*side
  clear_thighs(a,inv,q,self.rest[self.rim])
  xyz[self.rim]=transform(q,asf(mat))
  self.refold('skirt',xyz)

