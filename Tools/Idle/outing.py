"""Evening walk. Three patterns for three different rigs, in millimetres.
The cloth hems are continuous surfaces. Pins for belts, ties and ears
follow the pose before applying their secondary motion.
"""
from atelier import *
from teatime import seam_coords
from math import exp
SIDES=((-1,'R'),(1,'L'))
def shells(layers):return asi(layers)[:,None]
def ring(p,x,y,z,w=0,d=0,n=41):
 t=np.linspace(-pi,pi,n)
 return asf(np.stack((x*np.sin(t),-y*np.cos(t),z+w*np.sin(t)+d*np.cos(t)),1))+asf(p)
def change(m,pick,shade,uv):
 m.mat[pick]=shade
 seam_coords(m,pick,uv)
def gingham(u,v,base=0x4d2a35,shadow=0x211d29,red=0x94222f,gold=0xe0a293):
 a=np.cos(2*pi*u);b=np.cos(2*pi*v)
 c=glaze(base,shadow,.64*((a>.21)*1.+(b>.21)*1.))
 c=glaze(c,red,.71*((a<-.46)*1.+(b<-.46)*1.))
 return glaze(c,gold, .52*((a<-.991)|(b<-.988)))
def zipper(a,pts,r,base,edge,bone,span=12):
 a.cord(pts,r,base,bone,8)
 for i,p in enumerate(pts[1:-1:2]):
  a.ball(asf(p)+[0,-r*.74,0],(span/2,1.8,1.36),edge,bone,9,5)
def ruff(a,p,r,mat,bone,axes=None,j=13,k=2.4):
 # Scalloped flounce with a double turn under the hem.
 def pleats(u,x,y,z):
  u=u*j
  m=1+(.043+.038*fade(z,-r*.4,r*.23))*np.cos(u)
  return m*x,m*y,z+np.sin(u)*r*.124+np.sin(u*2.0)*k
 a.lathe([(r*t,r*x,r*x) for t,x in ((-.43,.61),(-.33,.98),(-.19,1.03),(.18,1.08),(.34,.94),(.39,.49))],mat,bone,j*7,pleats,p,axes)
def fur(a,p,r,pal,bone,axes=None,j=14,ratio=1):
 # Layered, tapered clumps. A long point sits between two shorter ones.
 t=asf(np.linspace(-pi,pi,j*6+1))[None,:]
 f=np.arange(0,j*6+1)[None,:]//6
 vv=asf([-.53,-.27,-.12,.14,.4,.61])[:,None]
 tu=t+.099*vv
 peak=(.5+.5*np.cos(t*j))**.81
 te=vv+(.36*np.abs(vv)**1.4+.059)*np.sign(vv)*peak
 k=1-.36*(vv**2)+.12*np.cos(t*j+vv)+.05*np.cos(t*5)
 v=np.stack((np.sin(tu)*k,-np.cos(tu)*k*ratio,te+.048*np.sin(5*t)),axis=-1)*r
 if axes is not None:v=v@asf(axes).T
 ix=np.arange(j*6)[None,:]
 m=asi(pal)[np.clip((ix//6+3*(ix%6==0)+2*(ix%6==5))%len(pal),0,len(pal)-1)]
 a.patch(v+asf(p),m,bone)
def sling(a,joint,p0,p1,r,bone,mat):
 t=asf(np.linspace(0,1,16))
 a.cord(arc(t,p0,joint,p1),r,mat,bone)
def buckle(a,p,r,mat,bone,q=None):
 u=np.linspace(0,tau,33)
 v=asf(np.stack((r[0]*np.sign(np.cos(u))*np.abs(np.cos(u))**.38,0*u,r[1]*np.sign(np.sin(u))*np.abs(np.sin(u))**.38),1))
 if q:v=v@basis(q).T
 a.cord(v+asf(p),2.6,mat,bone,7,closed=True)

def coat_ink(u,v):
 # Print in anatomical coordinates to keep the zip and the notched
 # yoke registered on either side of the original UV seam.
 x=(u-.5)*500;z=v*660+879
 skin=glaze(0xf5c3b1,0xffe4d9,.22+.81*fade(z,1058,1175))
 skin=glaze(skin,0xba887e,.57*dots((x+3)/3.5,(z-1142)/8))
 t=np.abs(x)
 hem=1242-12*fade(t,30,136)
 top=1373-9*np.cos(x*.033)-14*fade(t,91,140)
 band=glaze(0x201e2b,0x514657, .26+fade(z,1257,1363)*.5+.058*np.cos(x*.44))
 band=glaze(band,0xc7d3d0,.27*line((z-hem-11)/18,.13,.042))
 band=glaze(band,0x171720,.61*line(z-top,4,1.))
 skin=glaze(skin,0xe7e6ec,fade(z,1064,1058))
 result=glaze(skin,band,fade(z,hem-1,hem+1)*fade(z,top+1,top-1))
 c=glaze(0x16273b,0x344c5d,.29+.28*fade(z,1349,1471)+.23*np.cos(x*.051))
 c=glaze(c,0x496e84,.76*line((t-64)-.52*(z-1382),2,1.1))
 c=glaze(c,0x9ea5ad,.71*line(x,2,1))
 edge=1382+32*fade(x,-34,120)+11*np.sin(.028*x)
 c=glaze(c,0x0d1724,.62*line(z-edge,7,2.2))
 return glaze(result,c,fade(z,edge-1.4,edge+1.4))

def bell_skirt(suit,v,names,low,waist,clearance):
 # Collect both the lining and the applied piping before adjusting the
 # pleats. Rings, tiny ties and appliqués must follow the skirt underneath.
 if not hasattr(suit,'bells'):
  suit.bells=np.concatenate([np.arange(i.start,i.stop) for key in names for i,_,_ in suit.tags[key]])
 ids=suit.bells
 a=suit.a
 base=a.matrix(a.key('Pelvis'));inv=base.inverted()
 q=transform(v[ids],asf(inv))
 rest=suit.rest[ids]
 x,y,z=rest.T
 # A short kick rounds the front panel. Let it settle along the thigh
 # instead of pulling the entire belt in the same direction.
 for s,side in SIDES:
  hip=inv@a.loc(a.key(side+' Thigh'));knee=inv@a.loc(a.key(side+' Calf'))
  d=unit(knee-hip)
  lift=step(-d.y,.21,.82)*fade(y,-.019,-.111)
  step_out=step(d.x*s,.19,.63)
  ramp=fade(s*x,-.068,.111)*fade(z,waist-.027,low)
  q[:,2]+=(.083*lift+.033*step_out)*ramp
  q[:,1]-=.042*lift*ramp
  q[:,0]+=s*.048*step_out*ramp
 clear_thighs(a,inv,q,rest,low,clearance,waist)
 v[ids]=transform(q,asf(base))
 suit.refold(names[0],v)

class Elder(Atelier):
 def __init__(self,a):
  super().__init__(a)
  self.silver=self.c(0xc1c8ce,5);self.gold=self.c(0xd6b668,5)
  self.blue=self.c(0x2a3c50);self.pine=self.c(0x29515b)
  self.teal=self.c(0x396575);self.black=self.c(0x221f2d)
  self.pale=self.c(0xf0eff0);self.gray=self.c(0x9b9eaf)
  self.seam=self.c(0x5d6c84);self.skin=self.c(0xffe6dd,0)
  self.base();self.section('tops',self.cropped);self.section('belts',self.belts)
  self.section('boots',self.boots);self.finish()
 def base(self):
  m=Cut(self.a,'Sunbringer_Body_1')
  self.a.raw['Sunbringer_Body_2'].surfaces[:]=-1
  # Original horns, hair, ears and topology of the fingers. Remove the
  # cape, the ankle ornaments and the badges from the unitard.
  m.keep(0,1,2,3,4)
  body=m.select(0)
  cloth=ink(coat_ink,1024,1200,0)
  torso=body&np.isin(m.raw,[0,1,8,27,28,29,30])
  change(m,torso,cloth,lambda x,y,z:(x/500+.5,(z-879)/660))
  m.mat[body&np.isin(m.raw,[2,3,13])]=self.skin
  m.mat[body&(m.ax>121)&(m.z>1028)&(m.z<1408)&(m.y>12)&~torso]=self.blue
  m.colors(self.skin,1,2)
  # Tailor the underlayer to the inside of the folded boots and shorts.
  # Leave the knee, hem openings, toe pivots and actual soles untouched.
  base=m.v.copy()*1000
  sel=np.unique(m.tri[np.isin(m.raw,[2,3,13])])
  x,y,z=base[sel].T
  pant=fade(z,903,927)*fade(z,1040,996)
  boot=fade(z,118,206)*fade(z,517,454)
  base[sel,0]=x-(x-np.sign(x)*(124+.03*(277-z)))*.23*boot-(x-np.sign(x)*87)*.055*pant
  base[sel,1]=y-(y-15)*.34*boot-(y-12)*.237*pant
  y=base[:,1];z=base[:,2]
  base[:,1]-=fade(z,892,925)*fade(z,1076,1018)*fade(y,87,141)*34
  m.mat[(m.y>22)&(m.z>925)&(m.z<1038)&(m.ax<174)&body]=self.pale
  edit_vertices(m,base*.001)
  m.colors(self.c(0x544439),3)
  m.colors(self.c(0x846137),4)
  # The original crown has longer tips. Taper them and keep the metal
  # base in its seat just above the fringe.
  h=Cut(self.a,'Sunbringer_Body_3')
  v=h.v.copy();v[:,2]-=.018*fade(v[:,2],1.753,1.869)
  edit_vertices(h,v)
  self.baseMesh=m
 def cropped(self):
  c=self.c;bone='Spine2'
  self.lathe([(1435,0,33,64,52),(1451,0,35,62,50),(1484,0,39,50,48),(1492,0,39,50,46),(1496,0,39,47,44)],shells([self.blue,self.blue,self.black,self.seam]),bone)
  p=asf([(0,-19,1490),(0,-21,1460),(-1,-36,1440),(-1,-68,1414),(-3,-108,1394),(-5,-140,1382)])
  self.cord(p,2.2,self.silver,bone)
  self.ball((0,-23,1467),(6,4,7),self.silver,bone)
  badge(self,(-4,-146,1382),17,self.silver,self.pine,self.blue,bone,rot(14,8,0),4)
  self.cord([(15,-152,1368),(34,-142,1389),(68,-86,1414),(97,-49,1420)],5.1,self.black,bone)
  # Raised rubber label on the fitted top.
  self.ball((0,-128,1270),(43,6,11),self.c(0x393741),bone,20)
  for j in range(6):
   self.cord([(j*9-24,-135,1267),(j*9-20,-135,1274)],1.84,self.silver,bone)
  for s,lr in SIDES:
   arm=lr+' UpperArm';fore=lr+' Forearm';hand=lr+' Hand'
   first=len(self.parts)
   self.ball((s*110,48,1419),(52,54,44),self.blue,arm,24,14)
   ax=frame(self.point(fore)-self.point(arm),(0,-1,0))
   # One shoulder opening and a folded turquoise sleeve at the watch.
   self.limb(arm,fore,[(-10,41,45),(13,49,53),(44,52,50),(58,46,49),(87,48,43),(159,42,40),(191,43,42),(207,40,38),(241,37,35),(256,31,32)],
     shells([self.blue,self.blue,self.pine,self.blue,self.blue,self.blue,self.seam,self.teal if s>0 else self.blue,self.blue]),N=40)
   if s>0:
    self.ball((113,15,1432),(45,23,31),self.skin,arm,24,14,axes=ax)
    self.cord([asf((113,15,1432))+ax@asf([42*cos(u),19,31*sin(u)]) for u in np.linspace(-pi,pi,34)],3.2,self.pine,arm,closed=True)
   win=self.teal if s>0 else self.blue
   def ripple(t,x,y,z):
    b=1+.047*np.cos(4*t+z*.093)+.036*np.cos(t*2-z*.071)
    return x*b,y*b,z+4*np.cos(3*t)
   self.limb(fore,hand,[(-16,27,30),(5,38,39),(26,40,40),(53,41,37),(69,42,40),(117,38,38),(149,34,35),(164,36,36),(190,29,30),(204,32,33),(216,30,31),(221,24,25),(232,23,23)],
    shells([self.blue,self.blue,self.black if s>0 else self.pine,win,win,win,win,win,win,win,self.black,self.pine]),
    bone=[(fore,96),(hand,241)],N=44,warp=ripple)
   a=frame(self.point(hand)-self.point(fore),(0,-1,0))
   origin=self.point(fore)
   for t in (91,109,169,191):
    self.ball(origin+a@asf((0,40 if t<130 else 33,t)),(6,3,4),self.silver,fore,12,7,axes=a)
   self.limb(hand,lr+' Finger2',[(-15,24,26),(3,27,28),(26,23,30),(39,21,31),(47,18,26)],shells([self.black,win,win,self.black]),hand,32)
   self.tagged(first,lr+'sleeve')
 def belts(self):
  # A curved pair of shorts tucked under the split belt. Separate leg
  # openings keep the outer corners from stretching when stepping.
  pin=[('Pelvis',979),('Spine',1089),('Spine1',1148)]
  self.lathe([(931,0,21,152,98),(955,0,22,166,118),(984,0,24,169,125),(1015,0,23,161,124),(1040,0,19,157,120),(1062,0,15,152,110),(1081,0,12,144,105)],shells([self.gray,self.pale,self.pale,self.pale,self.pale,self.gray]),pin,N=68)
  for s,l in SIDES:
   b=l+' Thigh'
   self.lathe([(912,s*92,16,89,101),(916,s*92,16,89,103),(937,s*92,19,90,111),(969,s*89,20,89,116),(995,s*87,23,88,116)],shells([self.gray,self.pale,self.pale,self.pale]),[(b,915),('Pelvis',987)],N=52,warp=lambda t,x,y,z:(x,y,z+14*np.sin(t)*s))
  # Thin sloping bands and a separate chain of nickel rings.
  def slope(t,x,y,z):return x,y,z-24*np.cos(t)+13*np.sin(t)
  self.lathe([(1009,0,19,168,124),(1014,0,18,172,126),(1043,0,18,167,124),(1053,0,18,162,122)],shells([self.seam,self.black,self.gray]),pin,N=72,warp=slope)
  for j,t in enumerate(np.linspace(.0,1.44,6)):
   x,y,z=(172*sin(t),17-128*cos(t),1026-24*cos(t)+13*sin(t))
   self.cord([(x+19*cos(h)*cos(t),y+17*cos(h)*sin(t),z+17*sin(h)) for h in np.linspace(0,tau,17)],4.2,self.silver if j%2==0 else self.seam,'Pelvis',closed=True)
  buckle(self,(-55,-109,1003),(21,12),self.silver,'Pelvis')
  self.cord([(-59,-109,1011),(-51,-112,977),(-48,-109,951)],8,self.black,'Pelvis')
  self.ball((-51,-117,972),(3,3,4),self.silver,'Pelvis')
  for j in range(3):
   self.cord([(-42,-113,933+17*j),(52,-113,933+17*j)],3,self.gray,'Pelvis')
   self.ball((52,-114,933+17*j),4,self.silver,'Pelvis',9,6)
  # Distinct side satchel and its dangling pull.
  bag='@satchel'
  self.lathe([(906,158,2,22,47),(915,157,2,34,67),(950,155,0,40,69),(986,150,-2,43,67),(1006,152,1,38,64),(1012,151,2,21,51)],shells([self.black,self.teal,self.pine,self.teal,self.black]),bag,N=40,warp=lambda t,x,y,z:(x,y,z+.19*y))
  self.cord([(169,-52,982),(177,-58,940),(188,-24,893),(204,4,855)],3.4,self.black,bag)
  buckle(self,(205,5,848),(7,13),self.silver,bag,rot(1,-28,25))
  badge(self,(113,-71,1086),20,self.silver,self.seam,self.blue,'Spine',rot(0,14,25),4)
 def boots(self):
  for s,l in SIDES:
   b=l+' Calf';f=l+' Foot'
   hot=s>0
   outer=self.c(0xa4874c if hot else 0x8599ba)
   trim=self.c(0xd8c078 if hot else 0xb2c9ed)
   lining=self.c(0xeee2d3 if hot else 0x493b35)
   def boot(u,v):
    t=(u-.5)*tau
    alt=.5+.5*np.sin(11*v+np.sin(t)*2.8)
    a=glaze(0x75532d if hot else 0x5d709a,0xc7a965 if hot else 0x9bb6d5,.29+.54*alt)
    b=glaze(0xbeb5af if hot else 0x302b31,0xfcf0df if hot else 0x645149,.42+.46*np.cos(t))
    f=np.abs(np.sin((t+.5*v*s)*2.15+v*7.3))
    c=glaze(a,b,fade(f,.71,.77))
    return glaze(c,0xd6cdd4,.55*line(f-.75,.032,.01))
   patterned=ink(boot,512,512)
   def drape(t,x,y,z):
    bend=fade(z,225,470)
    delta=4.4*np.cos(t*3.0+.056*z)*fade(z,97,184)
    return x+np.sin(t)*delta,y-np.cos(t)*delta,z+14*np.cos(t*2+.021*z)+bend*(-35*np.cos(t)+13*s*np.sin(t))
   rows=[(75,128,5,36,47),(124,129,13,45,52),(158,129,13,49,52),(193,128,9,46,52),(216,126,10,51,57),(236,125,12,44,51),(290,122,17,52,59),(340,121,21,59,74),(376,120,26,61,75),(431,117,28,64,78),(478,115,28,67,81),(489,115,27,72,85),(510,115,29,73,87),(516,115,29,67,82)]
   self.lathe([(z,x*s,y,w,d) for z,x,y,w,d in rows],shells([outer,outer,patterned,patterned,patterned,patterned,patterned,patterned,patterned,patterned,outer,trim,lining]),[(f,107),(b,211)],N=54,warp=drape)
   self.lathe([(61,129*s,-21,45,78),(67,129*s,-21,47,81),(81,129*s,-19,47,79),(84,129*s,-20,43,79)],shells([trim,outer,trim]),f,N=42)
   self.lathe([(-16,s*121,-76,40,48),(-10,s*121,-76,43,49),(-3,s*121,-76,43,48),(0,s*121,-76,41,48),(15,s*121,-74,41,43),(42,s*126,-65,38,40),(61,s*126,-55,37,40)],shells([self.black,self.black,trim,lining,outer,outer]),f,N=40)
   self.cord([(s*99,-99,48),(s*120,-110,47),(s*141,-100,49),(s*163,-67,67)],6,trim,f)
   badge(self,(120*s,-65,438),27,self.silver,self.seam,trim,b,rot(1,9,3),4,.43)
   for j in (-1,0,1):self.ball((s*126+j*22,-103 if j==0 else -95,73),4.3,self.silver,f,10,6)
 def update(self,t,source):
  super().update(t,source)
  w=tau*t/self.period
  self.pin('@satchel','Pelvis',(152,0,1005),rot(4.6*sin(9*w),4*cos(w*7),1.7*sin(w*10)))

def costume(a,period=15.5):
 cls={'Eldreda':Elder,'Lindverne':Middle,'Dracaene':Little}[a.model]
 suit=cls(a);suit.period=period
 return suit



def stripe_print(u,v):
 w=u*tau
 c=glaze(0x9b1d2e,0xe14144,.41+.48*np.cos(3*w)**2+.042*np.sin(96*w))
 black=glaze(0x201e28,0x3e3744,.47+.4*np.cos(4*w))
 return glaze(c,black,fade(np.sin(10*tau*v+.21*np.sin(2*w)),.13,.25))

def middle_top(u,v):
 x=(u-.5)*440
 z=v*570+782
 low=1043+9*np.sin(x*.019)
 high=1202+11*np.cos((np.abs(x)-48)*.041)-x*.048
 top=glaze(0xf4bfba,0xffe1d8,.81-.21*np.sin(x*.071))
 y=z+8*np.cos(.029*x)-6*np.sin(x*.011)
 bat=glaze(0x3a232e,0x201d29,fade(y,1052,1210))
 c=stripe_print(u,(y-1031)/357+.31)
 c=glaze(c,bat,np.maximum(fade(z,low+7,low+5),fade(z,high-8,high-5)))
 return glaze(top,c,fade(z,low-1,low+1)*fade(z,high+1,high-1))

class Middle(Atelier):
 def __init__(self,a):
  super().__init__(a)
  self.ink=self.c(0x241f2d);self.violet=self.c(0x3c3340)
  self.red=self.c(0xaf2035);self.berry=self.c(0x731b2b)
  self.brown=self.c(0x523c43);self.wine=self.c(0x4d2837)
  self.metal=self.c(0xcac1c1,5);self.steel=self.c(0x6b6473,5)
  self.black=self.c(0x181625);self.tulle=self.c(0xb8a5b6);self.ivory=self.c(0xefe4dc)
  self.skin=self.c(0xffe0d9,0)
  self.fuzz=[self.brown,self.violet,self.ink,self.c(0x51454f),self.c(0x453643)]
  self.section('core',self.body);self.section('tops',self.knit)
  self.section('trim',self.skirt);self.section('boots',self.shoes);self.tails()
  self.finish()
 def body(self):
  m=Cut(self.a,'Lindverne_Body_1')
  m.keep(0,1,2,3,32,33,35,36)
  core=m.id==0
  body=core&np.isin(m.raw,[11,12,14,20,27,33,34,35,36,37,38,39,46,49,50,82,83,84,144,145,146,154,167,168,169,170,171,174,175,192,193,194,195])
  m.mat[core&~body]=-1
  m.mat[body&(m.z<944)]=-1
  m.mat[body&(m.z>1245)]=self.skin
  change(m,body&(m.z>=944)&(m.z<=1245),ink(middle_top,1024,1024,0),lambda x,y,z:(x/440+.5,(z-782)/570))
  m.mat[body&((m.v[m.tri,2].min(1)<.957)|(m.y>82)|(m.ax>121)&(m.z<1005))]=-1
  m.mat[(m.id==1)&(m.z>407)]=self.skin
  m.mat[(m.id==1)&(m.z>752)&(m.z<955)]=self.ink
  m.mat[(m.id==1)&(m.z>=1035)]=self.red
  m.mat[(m.id==1)&(m.z<504)&(m.z>406)]=self.skin
  base=m.v.copy();ii=np.unique(m.tri[m.id==1])
  base[ii,1]-=.013*fade(base[ii,2],.74,.80)*fade(base[ii,2],.959,.92)*fade(base[ii,1],.029,.08)
  edit_vertices(m,base)
  m.mat[(m.id==1)&(m.z<=407)]=self.violet
  m.colors(self.skin,2,3);m.colors(self.ink,32,33,35,36)
  m.mat[body&np.isin(m.raw,[35,36,49,50])]=m.base
  h=Cut(self.a,'Lindverne_Body_2')
  h.hide(0)
  # Keep luminous hair tips in the normal look. The new costume has
  # a continuous silver gradient with warm reflections from the collar.
  hair=Cut(self.a,'Lindverne_Hair')
  hair.mat[:]=hair.shade(lambda r,g,b,l:glaze(glaze(0x444355,0xb9bdcb,fade(l,16,169)),0xf4f5fa,fade(l,145,246)),3)
 def knit(self):
  b='Spine2'
  self.lathe([(1260,0,19,50,47),(1266,0,19,49,46),(1295,0,19,46,45),(1300,0,19,45,45)],shells([self.ink,self.berry,self.ink]),b)
  for s,l in SIDES:
   upper=l+' UpperArm';fore=l+' Forearm';hand=l+' Hand'
   self.ball((s*50,-8,1281),(9,7,10),self.steel,b,12,8)
   self.ball((s*50,-13,1282),(6,6,6),self.red,b,10,6)
   path=arc(np.linspace(0,1,13),(s*18,-31,1266),(s*38,-95,1225),(s*54,-104,1187))
   self.cord(path,6.1,self.ink,b)
   for j,p in enumerate(path[1:13:4]):
    self.ball(p+[0,-6,0],(2.8,2.3,3),self.metal,b,8,5)
   first=len(self.parts)
   # Separate shoulder, knitted sleeve, fur wristband and leather cuff.
   self.ball(self.point(upper),(38,34,33),self.skin,upper,22,12)
   self.limb(upper,fore,[(-1,28,24),(24,34,30),(45,35,32),(51,36,35),(65,38,35),(73,37,35),(104,37,37),(148,32,33),(179,32,31),(215,31,31),(229,27,28),(237,24,25)],
     shells([self.skin,self.skin,self.ink,self.violet,self.ink]+[ink(stripe_print,384,600)]*6),N=40,
     bone=[(upper,179),(fore,259)])
   self.ball(self.point(fore),(30,29,28),self.ink,fore,18,11)
   self.limb(fore,hand,[(-13,26,26),(3,31,32),(29,34,35),(61,35,36),(107,30,34),(121,32,39),(139,37,36),(171,31,34),(188,28,31),(214,23,22)],ink(stripe_print,384,600),[(fore,150),(hand,219)],N=38)
   q=frame(self.point(hand)-self.point(fore),(0,-1,0))
   p=self.point(fore)+q[:,2]*171
   fur(self,p,44,self.fuzz,fore,q,14)
   fur(self,p-q[:,2]*38,45,self.fuzz[::-1],fore,q,14)
   self.limb(fore,hand,[(135,47,47),(141,48,48),(162,48,48),(166,47,47)],shells([self.violet,self.ink,self.violet]),fore,N=32)
   for t in np.linspace(0,tau,9)[:-1]:
    self.ball(p+q@asf((48*cos(t),48*sin(t),-20)),(7,7,7),self.steel,fore,7,4)
   self.limb(hand,l+' Finger2',[(-18,23,22),(4,24,22),(14,18,20)],self.ink)
   self.tagged(first,l+'sleeve')
  badge(self,(0,-113,1188),17,self.metal,self.ink,self.red,b,rot(12,0,4),4,.53)
  self.cord([(0,-39,1267),(0,-75,1227),(0,-111,1195),(0,-124,1160)],2.3,self.steel,b)
  self.lathe([(1036,0,-20,94,79),(1041,0,-20,93,80),(1054,0,-20,93,79),(1061,0,-21,92,78),(1074,0,-21,92,78),(1080,0,-21,89,76)],shells([self.ink,self.red,self.red,self.ink,self.red]),'Spine1')
  for s in (-1,1):
   self.cord([(s*77,-56,1045),(s*43,-84,1036),(s*6,-94,1023),(-s*62,-70,1010)],4.1,self.ink,'Spine1')
 def skirt(self):
  # Two independently pleated layers. Lay the lacing in the valleys
  # between the leather gores, with a small ring at each termination.
  def fold(t,x,y,z):
   v=fade(z,965,772)
   r=1+v*(.066*np.cos(t*18)+.017*np.sin(t*36))
   return r*x,r*y,z+v*(6*np.cos(18*t)+7*np.sin(t*5))
  pin=[('@pleat',854),('Pelvis',944),('Spine',996)]
  ruffle=self.c(0xc94046)
  self.lathe([(763,0,7,214,171),(769,0,7,221,178),(782,0,7,226,181),(796,0,8,207,170),(817,0,8,215,179),(845,0,8,197,159),(911,0,8,166,137),(977,0,-9,133,110)],
    shells([self.berry,self.red,ruffle,self.berry,self.red,self.wine,self.ink]),pin,N=144,warp=fold,tag='skirt')
  def hem(t,x,y,z):
   v=fade(z,979,807)
   r=1+v*(.023*np.cos(12*t)+.008*np.sin(17*t))
   return x*r,y*r,z-v*(10*np.cos(6*t)+9*np.sin(3*t))
  tartan=ink(lambda u,v:gingham(u*19,v*6),1440,512)
  self.lathe([(810,0,7,231,193),(815,0,7,236,194),(823,0,7,231,192),(850,0,8,218,182),(884,0,8,194,165),(920,0,4,169,144),(960,0,2,159,129),(974,0,0,151,120),(993,0,-6,127,107),(1004,0,-8,122,106)],
    shells([self.violet,self.tulle,tartan,tartan,tartan,tartan,tartan,self.ink,self.violet]),pin,N=144,warp=hem,tag='skirt')
  def surface(u,z):
   h=(z-811)/168
   return asf([(236-94*h)*sin(u),6-6*h-(202-80*h)*cos(u),z-9*cos(6*u)*(1-h)-9*sin(3*u)*(1-h)])
  for d in range(-3,3):
   theta=d*pi/3
   lo=theta-.203;hi=theta+.203
   grid=asf([[surface(u,z) for u in np.linspace(lo,hi,10)] for z in np.linspace(812,987,11)])
   self.patch(grid,self.violet,pin,wrap=False,tag='skirt')
   for side in (lo,hi):
    self.cord([surface(side,z) for z in np.linspace(812,982,12)],4.4,self.ink,pin)
   if d not in (-2,-1,0,1):continue
   for s in (-1,1):
    for j in range(4):
     a=theta+.524+.26*s*(1 if j%2 else -1)
     b=theta+.524-.26*s*(1 if j%2 else -1)
     za=829+j*36;zb=865+j*36
     q=asf([surface(mix(a,b,h),mix(za,zb,h)) for h in np.linspace(0,1,8)])
     self.cord(q,3.9,self.ink,pin)
     self.ball(q[0],5.2,self.steel,pin,10,6)
  for s in (-1,1):
   pinb='@pleat'
   p=surface(.71*s,830)
   buckle(self,p,(14,12),self.metal,pinb,rot(0,22*s,34*s))
   self.cord([p,p+asf([s*21,-6,-44]),p+asf([s*31,-12,-65])],[3.2,4.2,2.2],self.ink,pinb)
   self.ball(p+asf([s*33,-13,-65]),5.2,self.steel,pinb)
  buckle(self,(0,-118,987),(17,12),self.metal,'Spine')
  self.cord([(s*112,-58,985) for s in np.linspace(-1,1,17)],3.2,self.ink,'Spine')

 def shoes(self):
  # A single garter on the near thigh, with a pleated lower edge.
  bone='R Thigh'
  self.lathe([(683,-89,-12,68,77),(690,-89,-12,73,80),(696,-89,-12,69,77),(705,-89,-12,68,77),(732,-89,-12,70,81),(740,-89,-12,70,80)],shells([self.tulle,self.tulle,self.steel,self.ink,self.steel]),
    bone,N=66,warp=lambda t,x,y,z:(x,y,z+.17*x+14+np.cos(t*18)*fade(z,700,683)*3))
  buckle(self,(-91,-96,717),(16,10),self.steel,bone,rot(0,11,0))
  for s,l in SIDES:
   b=l+' Calf';foot=l+' Foot';pin=[(foot,67),(b,170)]
   self.lathe([(364,117*s,7,51,61),(379,115*s,7,50,60),(407,112*s,6,48,57),(439,109*s,4,45,53),(451,107*s,1,45,51)],self.skin,b,N=40)
   self.lathe([(391,114*s,2,51,58),(399,114*s,2,51,60),(425,112*s,3,51,61),(431,111*s,3,48,61)],shells([self.ink,self.violet,self.ink]),b,N=40,warp=lambda t,x,y,z:(x,y,z+12*np.sin(t+1.3*s)))
   self.lathe([(44,116*s,-53,36,59),(72,118*s,-32,39,64),(94,121*s,-15,40,52),(120,124*s,-9,39,47),(146,124*s,-6,38,44),(169,125*s,-2,38,47),(193,125*s,1,39,45),(220,125*s,3,41,47),(271,123*s,8,44,51),(296,122*s,11,46,53),(326,121*s,14,48,54),(354,118*s,14,47,55),(367,118*s,14,48,55),(375,118*s,12,48,54)],
     shells([self.ink,self.violet,self.violet,self.ink,self.violet,self.violet,self.violet,self.violet,self.violet,self.violet,self.ink,self.violet,self.ink]),pin,N=48,
     warp=lambda t,x,y,z:(x+2.7*np.cos(3*t+z*.07),y+3.2*np.sin(3*t+z*.06),z+5*np.cos(t*2+z*.025)))
   self.lathe([(1,114*s,-86,36,52),(8,114*s,-86,39,57),(17,114*s,-86,41,58),(31,114*s,-86,41,56),(43,116*s,-83,39,51),(67,118*s,-61,37,48),(92,120*s,-40,34,41)],
     shells([self.red,self.ink,self.ink,self.violet,self.ink,self.violet]),foot,N=40)
   self.lathe([(1,119*s,27,15,16),(12,119*s,27,17,18),(66,119*s,15,24,29),(90,119*s,9,29,31)],shells([self.red,self.berry,self.ink]),foot)
   for j,z in enumerate([69,204,288]):
    bone=foot if j==0 else b
    cx,cy,rx,ry=[(117,-51,41,62),(125,0,43,51),(123,10,48,57)][j]
    self.lathe([(z+h,s*cx,cy,rx,ry) for h in [-15,-11,11,15]],shells([self.violet,self.ink,self.steel]),bone,N=36)
    buckle(self,(s*(cx+13),cy-ry,z),(12,10),self.metal,bone)
    for g in (-1,1):self.ball((s*cx+g*27,cy-ry+7,z),4.5,self.steel,bone,N=8,M=5)
   for j in (-1,1):
    self.cord([(s*123+j*25,-39,302),(s*115-j*36,-47,353),(s*113+j*28,-45,411)],5.3,self.ink,b)
   self.ball((114*s,-142,31),(7,4,7),self.steel,foot,9,6)
 def tails(self):
  self.tips={}
  for s,l in SIDES:
   # Two interleaving arcs, each built about a smoothly transported
   # normal so that fur never pops inside out at the bottom of a turn.
   h=np.linspace(0,1,48)
   z=923-585*np.sin(.596*pi*h)+55*h**5
   y=87+275*np.sin(.54*pi*h)+46*h
   x=s*(60+110*np.sin(1.55*pi*h)-114*h*h)+57*h
   xyz=asf(np.stack((x,y,z),1))
   tangent=unit3(np.gradient(xyz,axis=0))
   n=unit3(np.cross(tangent,asf([0,1,0])))
   n2=unit3(np.cross(tangent,n))
   t=asf(np.linspace(0,tau,29))[None,:,None]
   r=asf(35+11*np.sin(h*pi)-39*fade(h,.861,1))
   edge=(np.sin(t)*n[:,None]+np.cos(t)*n2[:,None])
   pos=xyz[:,None]+edge*np.maximum(1,r)[:,None,None]*(1+.078*np.cos(11*t+np.arange(len(h))[:,None,None]*2.43))
   pos+=np.sin(t*9)*tangent[:,None]*4
   shade=ink(lambda u,v:glaze(glaze(0x45323d,0x897274,.41*v+.41+.18*np.cos(tau*u*6+2*v)),0xd2a4a0,fade(v,.801,.993)),384,768)
   chain=[]
   for j in range(8):
    name='@tail'+l+str(j)
    self.tips[name]=(xyz[min(len(xyz)-1,j*6)],s,j)
    chain.append((name,j/7))
   self.patch(pos,shade,chain,guide=h[:,None],normal=edge,tag='tails')
 def update(self,t,source):
  super().update(t,source)
  w=t*tau/self.period
  a=self.a
  drift=deg(a.matrix(a.key('Spine2')).to_quaternion().to_euler().z-a.matrix(a.key('Pelvis')).to_quaternion().to_euler().z)
  drift=deg(atan2(sin(rad(drift)),cos(rad(drift))))
  self.pin('@pleat','Pelvis',(0,0,956),rot(2+2*cos(w*8),2.42*sin(w*9),-.15*drift+2.2*sin(w*7)))
  for name,(p,s,j) in self.tips.items():
   b='Pelvis' if j==0 else name[:-1]+str(j-1)
   self.pin(name,b,p,rot(2.6*cos(w*7-.5*j-s)+1.22,1.27*sin(w*8-.35*j+s),.027*drift+2.6*sin(w*6-.57*j+s)+1.3*s))



 def adjust(self,v):
  bell_skirt(self,v,('skirt','trim'),.781,.964,.012)
  # The fur flattens on the inside of the wrist when the sword swings
  # through vertical. Do not change the hilt, fingers or planted tip.
  if 'Lindverne_Weapon' in self.a.props:
   rest=pulse(self.clock,1.83,2.09,2.27,2.51)
   if rest:
    if not hasattr(self,'band'):
     self.band=np.concatenate([np.arange(i.start,i.stop) for i,_,_ in self.tags['Rsleeve']])
    p=v[self.band]
    a=self.a
    elbow=asf(a.loc(a.key('R Forearm')))
    wrist=asf(a.loc(a.key('R Hand')))
    axis=unit3(wrist-elbow)
    depth=(p-elbow)@axis
    radial=p-elbow-depth[:,None]*axis
    squeeze=fade(depth,.057,.12)*fade(depth,.213,.187)*fade(radial[:,1],.021,-.025)
    p-=radial*(.274*rest*squeeze)[:,None]
    v[self.band]=p

class Little(Atelier):
 def __init__(self,a):
  super().__init__(a)
  self.gold=self.c(0xd7a14c,5);self.gilt=self.c(0xf2c879,5)
  self.honey=self.c(0xecc85c);self.lime=self.c(0xdfe493);self.butter=self.c(0xffeead)
  self.bark=self.c(0x583138);self.tan=self.c(0x9e5c42);self.brown=self.c(0x664036)
  self.iris=self.c(0x4a4259);self.lace=self.c(0xcabdc9)
  self.light=self.c(0xfffcf8);self.gray=self.c(0xe4dfe7)
  self.wine=self.c(0x753039);self.coal=self.c(0x1e1d2b);self.navy=self.c(0x2e3249)
  self.sky=self.c(0x42546a);self.night=self.c(0x1d263b)
  self.shoe=self.c(0x8e462f)
  self.puff=[self.light,self.gray,self.light,self.light,self.c(0xf9eeef)]
  self.section('arms',self.fit);self.section('trim',self.dress);self.section('jacket',self.coat)
  self.section('hat',self.hat);self.section('boots',self.boots)
  self.finish()
 def fit(self):
  a=self.a
  base=Cut(a,'CampusLead_Body_1')
  base.keep(0,1,2,3,4,12,17,18,19,20,21,22)
  base.colors(self.gold,3,4,17,18)
  pick=base.id==0
  def starry(u,v):
   # Little flowers in the knit. Bind to rest position so the motifs do
   # not slide when the legs bend.
   px=u*4;py=v*8
   x=(px+.5*(np.floor(py)%2))%1-.5;y=py%1-.5
   edge=(.18+.036*np.cos(np.arctan2(y,x)*5))-np.hypot(.9*x,y)
   return glaze(glaze(0xecc782,0xffedb9,.43+.24*np.cos(u*42)),0xfff3d6,line(edge,.014,.006)*.83)
  change(base,pick,ink(starry,720,1152),lambda x,y,z:(.5+x/400,(z+53)/1053))
  base.mat[pick&np.isin(base.raw,[7,8,11,12,13,16])]=-1
  base.mat[pick&(base.z<266)]=self.tan
  base.mat[pick&(base.z>650)]=self.navy
  out=Cut(a,'CampusLead_Body_2')
  out.keep(0,1,2,5)
  out.mat[(out.id==0)&~np.isin(out.raw,[14,15])]=-1
  out.colors(self.c(0xffe4d5,0),1,2)
  out.mat[(out.id==0)&(out.z<1129)&(out.mat>=0)]=self.coal
 def dress(self):
  def petal(t,x,y,z):
   a=fade(z,997,620)
   r=1+a*(.047*np.cos(14*t)+.013*np.cos(28*t))
   return r*x,r*y,z+a*(6*np.cos(7*t)+5*np.sin(4*t))
  bind=[('@flounce',723),('Pelvis',831),('Spine',894),('Spine1',990),('Spine2',1060)]
  def chiffon(u,v):
   d=(.37+.28*np.cos(14*tau*u)+.11*np.sin(28*tau*u))
   c=glaze(0xd1d780,0xfff4b6,d+.30*v)
   return glaze(c,0xfffcdb,.37*line(np.cos(28*tau*u),.038,.022))
  dress=ink(chiffon,1408,512)
  self.lathe([(600,0,-7,217,185),(618,0,-7,219,181),(646,0,-6,208,177),(693,0,-5,207,172),(762,0,-6,180,153),(817,0,-7,158,143),(862,0,-9,145,117),(919,0,-9,118,97),(997,0,-11,96,81),(1065,0,-9,90,66),(1097,0,-3,79,60)],dress,bind,140,petal,tag='dress')
  # The pale underskirt has two rows of overlapping soft points.
  for i in range(2):
   z=609+19*i
   def puff(t,x,y,z):
    j=23*t+i*.7
    s=(.5+.5*np.cos(j))**.7
    r=1+.064*s+.016*np.sin(t*7)
    return x*r,y*r,z-29*s+7*np.cos(4*t)+5*np.sin(13*t)
   self.lathe([(z-27,0,-6,198,171),(z-13,0,-5,223,190),(z+11,0,-6,229-i*4,199-i*3),(z+41,0,-5,213,180),(z+58,0,-5,199,159)],shells([self.lace,self.gray if i==0 else self.light,self.light,self.gray]),bind,N=184,warp=puff,tag='dress')
  lineTop=[]
  for t in np.linspace(-pi,pi,100):
   mult=1+.043*cos(14*t)+.017*cos(28*t)
   lineTop.append((215*sin(t)*mult,-6-179*cos(t)*mult,682+5*cos(8*t)+9*cos(t*7)))
  self.cord(lineTop,4,self.bark,bind,closed=True,tag='dots')
  for i in range(9):
   t=i*tau/9
   x=220*sin(t);y=-8-189*cos(t);z=679+9*cos(7*t)
   self.bow((x,y,z),.45,self.bark,self.gilt,'@flounce',rot(0,-6,t*180/pi))
   self.bow((x,y-4*cos(t),z),.34,self.light,self.gold,'@flounce',rot(0,-6,deg(t)))
  bell='@bell'
  self.cord([(135,-161,721),(140,-167,677),(152,-162,653)],3.2,self.brown,bell)
  self.ball((154,-166,656),(27,25,29),self.honey,bell,18,12)
  self.ball((154,-185,655),(13,9,14),self.gold,bell,16,9)
  self.cord([(153,-193,641),(153,-194,654)],2.9,self.bark,bell)
  self.bow((149,-162,686),.58,self.bark,self.gilt,bell,rot(0,-27,3))
 def coat(self):
  pin=[('@flounce',720),('Pelvis',816),('Spine',912),('Spine1',993),('Spine2',1071)]
  rows=asf([(716,0,-4,207,176),(728,0,-4,209,176),(775,0,-6,190,164),(824,0,-6,164,144),(887,0,-5,142,121),(954,0,-8,126,107),(1028,0,-4,121,89),(1066,0,4,112,78),(1100,0,10,99,60),(1120,0,16,45,43)])
  # Open flared jacket. Keep the rear continuous, flare both front edges.
  a=np.linspace(0,1,78)[None,:]
  z,x,y,w,d=(r[:,None] for r in rows.T)
  m=.047+.553*fade(z,1035,716);t=m+(tau-2*m)*a
  arr=asf(np.stack(np.broadcast_arrays((w+7)*np.sin(t),y-(d+7)*np.cos(t),z+12*np.cos(t*3)*fade(z,896,718)),2))
  self.patch(arr,shells([self.night,self.tan,self.sky,self.sky,self.sky,self.sky,self.sky,self.sky,self.night]),pin,wrap=False,tag='jacket')
  for s,l in SIDES:
   side=arr[:,0 if s>0 else -1]
   self.cord(side,4,self.night,pin)
   for i in range(2,7):
    p=side[i].copy();p[0]+=14*s;p[1]-=5
    self.ball(p,(10,7,10),self.brown,pin,13,7)
    self.ball(p+[0,-6,0],(7,5,7),self.gold if i%2 else self.tan,pin,13,7)
   # Scalloped white capelet. Sew the fine oxblood piping on top.
   t=np.linspace(0,1,28)[:,None]
   h=np.linspace(0,1,8)[None,:]
   v=1.5*np.sin(t*10*pi)
   grid=asf(np.stack(np.broadcast_arrays(s*(19+t*69+h*(18+15*t+6*np.cos(10*pi*t))), -125+78*t**2+h*5-4*np.sin(pi*h)+v,945+159*t+34*h-17*np.cos(t*10*pi)*h*(1-h)),2))
   self.patch(grid,self.light,pin,wrap=False)
   self.cord(grid[:,1]+[0,-2,0],2.2,self.wine,pin)
   self.cord(grid[:,0]+[0,-1,0],3.9,self.gray,pin)
   upper=l+' UpperArm';fore=l+' Forearm';wrist=l+' Hand'
   first=len(self.parts)
   self.ball(self.point(upper)+[s*7,-3,-7],(50,47,45),self.sky,upper,23,12)
   def pleat(t,x,y,z):
    fold=1.+.041*np.sin(7*t+z*.022)+.022*np.sin(4*t-z*.054)
    return fold*x,fold*y,z+3.6*np.cos(t*3)
   self.limb(upper,fore,[(-14,37,37),(7,49,47),(42,47,45),(59,47,46),(77,46,44),(123,46,47),(151,46,46),(180,46,48),(198,47,45),(213,37,39)],
    shells([self.sky,self.sky,self.navy,self.night,self.sky,self.sky,self.sky,self.navy,self.navy]),[(upper,140),(fore,230)],38,warp=pleat)
   self.limb(fore,wrist,[(-20,42,43),(0,47,48),(38,54,54),(72,58,58),(98,56,57),(113,53,54),(126,46,47),(136,41,40),(169,29,29),(186,24,24)],
     shells([self.navy,self.navy,self.sky,self.sky,self.sky,self.navy,self.night,self.gray,self.gray]),[(fore,123),(wrist,186)],44,warp=pleat)
   q=frame(self.point(wrist)-self.point(fore),(0,-1,0))
   p=self.point(fore)
   fur(self,p+q[:,2]*117,52,self.puff,fore,q,17)
   ruff(self,p+q[:,2]*149,40,self.light,fore,axes=q)
   self.ball(p+q@asf((0,44,152)),(11,6,11),self.brown,fore,12,7,axes=q)
   self.ball(p+q@asf((1,49,152)),(6,6,6),self.gold,fore,10,5)
   self.tagged(first,l+'sleeve')
  self.lathe([(1088,0,10,55,49),(1100,0,11,59,53),(1139,0,15,43,41),(1147,0,15,45,44)],shells([self.navy,self.coal,self.iris]),'Spine2')
  self.ball((0,-78,1058),(34,22,43),self.navy,'Spine2',22,14)
  self.ball((0,-95,1059),(23,10,22),self.c(0x6e6d80,5),'Spine2')
  self.bow((0,-104,997),1.01,self.navy,self.coal,'Spine1',rot(0,0,0),tails=67)
  badge(self,(0,-114,1006),17,self.iris,self.night,self.iris,'Spine1',count=4)

 def hat(self):
  b='Head'
  # The felt brim sits behind the bangs, following the tilt of the head.
  q=basis(rot(-19,-18,-6));p=asf([-3,47,1324])
  felt=self.c(0x79533f)
  self.lathe([(-32,112,104),(-28,126,114),(-13,127,119),(-8,126,117),(-2,138,124),(19,143,134),(43,134,124),(68,99,85),(78,51,48),(82,2,2)],
    shells([self.bark,self.brown,self.bark,self.tan,felt,felt,felt,self.brown,self.brown]),b,N=64,origin=p,axes=q,warp=lambda a,x,y,z:(x-6*np.sin(a*3),y,z+3*np.cos(a*4)))
  for i in (-1,1):
   angle=i*.63
   v=p+q@asf((126*sin(angle),-125*cos(angle),6))
   for j in range(4):
    l=tau*j/4+.15
    B=q@basis(rot(0,deg(l),i*18))
    self.ball(v+q@asf((sin(l)*17,0,cos(l)*17)),(11,6,19),self.brown,b,12,7,axes=B)
    self.ball(v+q@asf((sin(l)*16,-4,cos(l)*16)),(7,5,13),self.gold,b,11,6,axes=B)
   self.ball(v+[0,-6,0],(8,7,8),self.gilt,b)
  self.cord([p+q@asf((128*sin(t),-121*cos(t),-7)) for t in np.linspace(-pi,pi,53)],2.6,self.gold,b,closed=True)
  for s,l in SIDES:
   self.ball((s*81,95,1163),(21,21,20),self.gold,'Ctr_Cpl_'+l+'_HairE_03')
 def boots(self):
  suede=self.c(0xb97647);warm=self.c(0xd8a067)
  floc=[self.tan,suede,warm,self.c(0xb87250),suede]
  for s,l in SIDES:
   b=l+' Calf';f=l+' Foot'
   pin=[(f,63),(b,144)]
   # Rounded toe, heel and dark rubber outsole.
   self.lathe([(-18,s*98,-42,37,59),(-15,s*98,-42,41,67),(-6,s*98,-42,44,73),(0,s*98,-42,45,73),(9,s*98,-43,46,72),(29,s*98,-40,46,73),(49,s*99,-32,45,69),(67,s*99,-12,41,55),(97,s*102,-8,39,45)],
     shells([self.bark,self.bark,self.wine,self.bark,self.shoe,self.shoe,self.brown,suede]),f,N=40)
   self.cord([(s*98+x,-85-15*math.sqrt(max(0,1-(x/42)**2)),46-12*(x/42)**2) for x in range(-42,43,4)],2.8,self.tan,f)
   self.lathe([(61,s*103,-8,41,46),(76,s*103,-7,51,53),(105,s*104,-6,56,57),(171,s*103,-1,55,55),(204,s*102,2,61,59),(261,s*101,2,60,62),(283,s*100,4,63,64),(315,s*99,2,61,61),(334,s*99,1,63,62),(349,s*98,1,56,59)],shells([self.brown,self.tan,suede,suede,self.tan,suede,suede,warm,suede]),pin,N=64,warp=lambda a,x,y,z:(x+4*np.sin(7*a+z*.038),y+4*np.cos(7*a+z*.049),z+6*np.sin(a*13)))
   fur(self,(s*103,-6,111),56,floc,f,j=17)
   fur(self,(s*102,1,204),60,floc,b,j=19)
   fur(self,(s*100,3,291),61,floc,b,j=17)
   self.lathe([(224,s*101,0,63,65),(230,s*101,0,64,67),(252,s*101,0,65,67),(257,s*101,0,65,66)],shells([self.bark,self.brown,self.bark]),b,N=42)
   self.lathe([(305,s*98,1,51,53),(350,s*98,0,55,56),(385,s*96,1,51,56),(391,s*96,2,47,51)],shells([self.gray,self.light,self.gray]),b,N=80,
      warp=lambda a,x,y,z:(x+1.7*np.cos(a*25),y+1.7*np.sin(a*25),z+4.5*np.cos(a*2)))
   self.bow((s*96,-66,315),.89,self.brown,self.bark,b,rot(2,7*s,2),tails=26)
   badge(self,(s*99,-67,239),16,self.bark,self.tan,self.tan,b,count=4,notch=.6)
 def update(self,t,source):
  super().update(t,source)
  w=tau*t/self.period
  front=self.a.matrix(self.a.key('Pelvis')).inverted()
  rate=[]
  for _,c in SIDES:
   rel=front@self.a.matrix(self.a.key(c+' Thigh'))
   rate.append(clamp(deg(rel.to_quaternion().to_euler().x),-41,38))
  self.pin('@flounce','Pelvis',(0,0,850),rot(1.8*cos(w*8)+.13*sum(rate),3.3*sin(w*7),2*cos(w*9)))
  self.pin('@bell','@flounce',(138,-139,727),rot(8*sin(w*12),9*cos(w*9),2.1*sin(w*12)))
 def adjust(self,v):
  bell_skirt(self,v,('dress','trim','dots','jacket'),.636,.848,.003)


