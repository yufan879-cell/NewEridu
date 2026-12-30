"""Sunna's off-duty set. Bind the printed tank, denim and accessories
to the supplied performer. The active leg can fold freely at the hip."""
from atelier import *
from teatime import seam_coords,apparel

class Street(Atelier):
 def __init__(self,a,dance):
  super().__init__(a);self.dance=dance;self.period=12.32 if dance else 15.6
  self.ivory=self.c(0xf0f6ff);self.rose=self.c(0xf092b7)
  self.cream=self.c(0xffebed);self.blue=self.c(0x658396)
  self.gold=self.c(0xffba46,5);self.ochre=self.c(0xdd7535)
  self.mint=self.c(0x5fc9bf);self.steel=self.c(0xb5d3d8,5)
  self.ink=self.c(0x33283d);self.teal=self.c(0x42676e)
  self.leather=self.c(0x241728);self.skin=self.c(0xfee4d8,0)
  self.fit();self.shoulders();self.singlet();self.shorts();self.braces()
  self.finish()
 def fit(self):
  a=self.a;m=Cut(a,'Summer_Body_1')
  h=Cut(a,'Summer_Body_2');h.hide(1)
  h.colors(self.ink,8,12,13,14,15)
  h.colors(self.c(0x88c9c9),13)
  # Preserve the trainer, flap, headphone case, straps and little wing hinges.
  m.hide(14,15,18,20,24,25,69,70,79,80)
  m.mat[m.id==0]=-1
  m.mat[np.isin(m.raw,[20,21])]=m.base
  def warmer(r,g,b,l):
   cross=fade(r-g,11,58)
   shade=glaze(0x41415e,0xd1edf0,fade(l,48,242))
   cyan=glaze(0x46667b,0x9fc9d9,fade(l,79,220))
   return glaze(shade,cyan,cross)
  knit=m.shade(warmer,7)
  m.colors(knit,5,6)
  m.mat[np.isin(m.raw,[17,18])]=-1
  high=m.select(1,4)
  m.mat[high&(m.z<300)]=knit
  m.mat[m.select(4)&(m.raw==0)]=self.skin
  m.mat[np.isin(m.raw,[107])]=self.skin
  m.mat[np.isin(m.raw,[218,244,519,520])]=self.teal
  m.colors(self.teal,22,26,33,58,59,61,62,63,64,68,71,77)
  m.colors(self.steel,22,26,63,68,71)
  m.colors(self.gold,19,72,73)
  def sock(u,v):
   t=(u-.5)*168;h=v*765
   point=549-np.abs(t+1)*1.17
   ice=glaze(0xc1d0ea,0xf6fbff,.46+.54*np.cos(.031*t))
   edge=glaze(ice,0x91a1b3,.55*line(h-point+4,1.2,.9))
   c=glaze(edge,0xffe4d8,fade(h-point,.18,1.24))
   for z in (544,602):
    c=glaze(c,0x557582,fade(np.abs(h-z),10,8))
    c=glaze(c,0x80a9af,fade(np.abs(h-z),8,6))
   return c
  sel=m.select(1)&(m.z>300)
  m.mat[sel]=ink(sock,296,768,0)
  seam_coords(m,sel,lambda x,y,z:(.5+(x+81)/168,z/765))
  # Pink vulcanized sole, black toecap and grey ankle flap.
  def shoe(u,v):
   y=u*267-186;z=v*186-80
   welt=3+2*np.sin(.03*(y+117))
   cap=glaze(0x241f33,0x463349,fade(z,1,37))
   outer=glaze(cap,0x9da2b7,fade(z,46,48))
   pink=glaze(0xb44e7b,0xfb96b9,.6+.3*np.cos(y*.043))
   pink=glaze(pink,0x6d3054,fade(z,-36,-40))
   pink=glaze(pink,0xfdb7cf,line(z-welt+6,1.5,1))
   pink=glaze(pink,0x733953,fade(np.sin(.16*y),.94,.998)*line(z-welt+10,2.2,1))
   return glaze(pink,outer,fade(z-welt,.1,1.5))
  low=m.select(9,10)|(high&(m.z<67))
  m.mat[low]=ink(shoe,400,320)
  seam_coords(m,low,lambda x,y,z:((y+186)/267,(z+80)/186))
  m.colors(self.steel,41,42)
  m.colors(self.c(0xdc8ea8),7,8,29,34,38,57,78)
  m.colors(self.ink,21,30,31)
 def shoulders(self):
  b=apparel(self.a)
  self.lathe([(909,0,-8,76,61),(952,0,-8,80,68),(993,0,-11,87,72),(1031,0,-10,87,66),
    (1084,0,4,92,50),(1100,0,11,94,47),(1110,0,12,82,42),(1121,0,16,45,37),
    (1143,0,16,36,36),(1175,0,13,35,36),(1193,0,14,41,41)],self.skin,b,N=64)
  self.lathe([(1129,0,16,44,42),(1132,0,16,43,42),(1146,0,16,42,42),(1148,0,16,40,40)],asi([self.ink,self.leather,self.ink])[:,None],'Neck')
  for j in range(-2,3):self.ball([j*13,-26+2.5*j*j,1139],(2.6,2,2.6),self.steel,'Neck',9,7)
  for s,c in [(-1,'R'),(1,'L')]:
   b=c+' UpperArm';d=c+' Forearm';e=c+' Hand'
   # Cap and upper arm turn with separate anchors, keeping the round shoulder
   # profile when the wrist sweeps past the face.
   self.ball(self.point(b)+[s*4,-9,-6],(36,37,35),self.skin,b,32,23)
   self.limb(b,d,[(-9,31,30),(15,35,36),(57,31,30),(96,28,28),(163,25,25),(191,22,22),(207,20,20)],
     self.skin,[(b,153),(d,237)],N=32)
   self.limb(d,e,[(-31,21,22),(0,24,24),(24,25,25),(75,22,22),(140,17,17)],
     self.skin,[(b,-32),(d,12)])
   self.limb(d,e,[(-13,24,24),(-10,25,25),(2,25,25),(6,24,24)],asi([self.teal,self.mint,self.teal])[:,None],d)
   self.limb(d,e,[(7,24,24),(23,31,31),(42,31,31),(62,29,29)],self.blue,d)
 def singlet(self):
  art=poster('千夏/第二套.webp')
  def tank(u,v):
   x=(u-.5)*460;z=v*414+730
   fold=.13*np.cos(2.4*x*.043+.02*z)+.073*np.cos(.17*x+z*.06)+.062*np.cos(z*.23+x*.11)
   c=glaze(0xd27292,0xffc9d6,.47+.46*fade(z,747,1035)+fold-.35*fade(abs(x),68,134))
   # Unwrap the three printed emblems from the user's own front illustration.
   # The edge is feathered on the jersey, beyond the outline of the print.
   py=327+(991-z)*.867
   py-=fade(py,408,467)*(20*fade(py,435,518)-8)
   py=py+.089*x*fade(py,430,485)
   px=141+(.649+.131*fade(py,414,462))*x+.062*(z-945)
   sample=art(px*1.564,py*1.564)
   region=fade(px,82,101)*fade(px,198,180)*fade(py,308,319)*fade(py,507,495)
   sat=np.max(sample,axis=-1)-np.min(sample,axis=-1)
   alpha=np.maximum(fade(210-sample[:,:,0],-9,14),fade(sat,56,87))
   alpha=np.maximum(alpha,fade(sample[:,:,1]-sample[:,:,0],-9,8))
   mask=region*(.15+.85*alpha)
   return glaze(c,sample,mask)
  bt=apparel(self.a)
  def hem(a,x,y,z):
   front=fade(np.cos(a),.55,1)
   low=fade(z,891,754)
   wave=2.3*np.sin(a*13+.019*z)+1.8*np.sin(a*10-.02*z)
   f=.54+low
   sag=low*(-46*front+33*np.sin(a)-8*np.sin(3*a+.1))
   return (x+f*np.sin(a)*wave-3*low,y-f*np.cos(a)*wave-3*low,z+sag+4*low*np.sin(2*a-1))
  levels=[(770,0,-6,160,126),(779,0,-6,157,123),(789,0,-6,155,120),
   (816,0,-9,152,117),(827,0,-7,142,114),(847,0,-10,130,109),
   (873,0,-11,124,107),(912,0,-10,102,95),(955,0,-12,96,89),(990,0,-13,94,85),
   (1012,0,-14,91,81),(1030,0,-9,90,78)]
  self.lathe(levels,ink(tank,720,680),bt,N=112,warp=hem,tag='tank',
   coords=lambda a,x,y,z:(np.clip(a*.25+.5,.01,.99),np.clip((z-730)/414,.01,.99)))
  # Teal jersey underneath a scoop, thin pink shoulder binding on top.
  t=np.linspace(0,1,17)[:,None]
  a=np.linspace(-pi,pi,145)[None,:]
  x=np.sin(a)*(90-7*t);y=-9-78*np.cos(a)+t*(13+30*np.cos(a))
  z=1029+(39+6*np.cos(2*a))*t
  self.patch(np.stack((x,y,z),-1),self.mint,bt)
  for s,c in [(-1,'R'),(1,'L')]:
   l=np.linspace(.006,pi/2,56)[None,:];t=np.linspace(0,1,30)[:,None]
   theta=l*(1-.94*t)+.782*t
   x=s*(90-3*t)*np.sin(theta)
   y=-11-82*np.cos(theta)+t*(13+56*np.cos(theta))
   z=1027+t*(3+87*np.sin(l)**2)
   self.patch(np.stack((x,y,z),-1),self.c(0xf4afc4),bt,wrap=False)
   path=np.stack([x[:,0],y[:,0]-3,z[:,0]],1)
   self.cord(path,3.2,self.rose,bt)
   ribbon=arc(np.linspace(0,1,22),[s*61,-33,1096],[s*63,-17,1149],[s*57,48,1113])
   self.cord(ribbon,6.1,self.rose,'Spine2',10,up=(1,0,0))
  self.bow((0,-65,1049),.85,self.gold,self.ochre,'Spine2',rot(15,7,-3))
  for i,(x,y,z) in enumerate([(93,-79,898),(120,-81,847)]):
   self.bow((x,y,z),1.01+.17*i,self.c(0xffb441,5),self.ochre,'@knot'+str(i),rot(-10,31,32),tails=14,tag="knot"+str(i))

 def shorts(self):
  def twill(u,v):
   x=(u-.5)*tau
   sun=.65+.27*np.sin(4*x+2*v)+.07*np.sin(12*x-6*v)+.037*np.cos(362*v-197*x)
   c=glaze(0x415065,0x96adb6,sun)
   thread=line(np.cos(x),.062,.018)
   c=glaze(c,0x343353,.46*thread)
   c=glaze(c,0xd4c9b4,.67*line(np.abs(np.cos(x))-.058,.009,.008)*fade(np.sin(144*v),-.6,.2))
   return c
  cloth=ink(twill,768,400)
  self.lathe([(702,0,-7,120,76),(719,0,-6,134,89),(766,0,-4,144,101),
      (815,0,-8,128,94),(842,0,-7,112,88)],cloth,'Pelvis',N=64)
  for s,c in [(-1,'R'),(1,'L')]:
   b=c+' Thigh'
   h=[(657,75*s,-11,69,78),(661,75*s,-11,76,80),(666,75*s,-11,77,83),
    (685,75*s,-11,77,84),(691,75*s,-11,76,85),(694,75*s,-11,74,84),
    (698,75*s,-11,74,84),(714,75*s,-8,76,90),(750,73*s,-6,78,96),(784,66*s,-7,75,99),(823,59*s,-8,71,96)]
   def split(a,x,y,z):
    f=fade(z,805,682)
    return x+1.4*np.sin(a*17)*f,y-1.7*np.cos(4*a+z*.054)*f,z+f*s*10*np.sin(a)
   self.lathe(h,asi([self.blue,self.ivory,self.cream,self.ivory,self.blue,cloth,cloth,cloth,cloth,cloth])[:,None],[(b,742),('Pelvis',838)],N=64,warp=split)
   # Star is a flat patch stitched on the denim. The hem passes over it.
   ang=np.linspace(-pi,pi,11)+pi
   r=np.where(np.arange(11)%2==0,30,13)
   tip=np.stack([np.sin(ang)*r,np.cos(ang)*r],axis=-1)
   border=tip[None,:,:]*np.array([.001,.68,.89,1.00])[:,None,None]
   x=border[:,:,0]+s*27;z=border[:,:,1]+727
   y=-9-np.sqrt(1-(x/77)**2)*(95+.12*(z-725))
   self.patch(np.stack([x+s*75,y,z],axis=-1),asi([self.c(0x95a6ac),self.c(0x536878),self.c(0xc3cbcf)])[:,None],b,wrap=True)
   self.ball((99*s,-148,-20),(12,4,9),self.rose,c+' Foot',14)
   for k in range(-2,3):self.ball((98*s+14*k,-149+k*k*1.8,-8),(2,2,2),self.steel,c+' Foot',9,6)
 def braces(self):
  for h,x,y,w,d in [(544,-84,-16,52,55),(602,-81,-15,62,66)]:
   b='R Thigh'
   self.lathe([(h-9,x,y,w,d),(h-7,x,y,w+1,d+1),(h+7,x,y,w+1,d+1),(h+9,x,y,w,d)],
        asi([self.teal,self.c(0x84b6b7),self.teal])[:,None],b,N=64)
   for t in np.linspace(-pi*.52,pi*.52,11):
    self.ball((x+(w+1)*sin(t),y-(d+1)*cos(t),h),(2.85,2.85,2.85),self.steel,b,9,6)
    self.ball((x+(w+3)*sin(t),y-(d+3)*cos(t),h),(1.62,1.62,1.62),self.ink,b,8,6)
  self.cord([(-82,-82,602),(-94,-77,583),(-110,-65,544)],5.7,self.teal,'R Thigh',12)
  self.ball((-134,-62,616),(19,15,34),self.teal,'R Thigh',12)
  badge(self,(-134,-78,619),13,self.ink,self.mint,self.steel,'R Thigh',rot(0,-13,-26),count=4)
  self.bow((145,-21,264),1.03,self.gold,self.ochre,'L Calf',rot(0,-7,63),tails=19)
 def update(self,t,source):
  super().update(t,source)
  self.phase=phase=tau*t/self.period
  u=source*12.5;self.lean=0;self.twist=0
  if self.dance:
   from sunna import DANCE
   now=DANCE(u);before=DANCE((u-.97)%154)
   self.lean=clamp((before[2]-now[2])*166,-12,12)
   self.twist=clamp((before[3]-now[3]+180)%360-180,-69,69)
  for i,(x,y,z) in enumerate([(93,-79,898),(120,-81,847)]):
   self.pin('@knot'+str(i),'Spine' if i==0 else 'Pelvis',(x,y,z),
     rot(4*sin(10*phase-i)+.55*self.lean,1.4*self.lean+6*cos(12*phase-i),.19*self.twist))
  for key in self.a.keys:
   if self.dance:
    if key.name=='Fac_Mth_L_Up':key.value+=.14*peak(u,88,4.36)
    if key.name=='Fac_Mth_Uu':key.value+=.39*peak(u,73.4,1.9)
    if key.name=='Fac_Eye_L_Wink':key.value+=.85*peak(u,34,1.26)
   else:
    if key.name=='Fac_Eye_HalfClose':key.value+=.21*peak(u,57,8.5)
    if key.name=='Fac_Mth_R_Up':key.value+=.32*peak(u,152,4.8)
    if key.name=='Fac_Ebr_L_Up':key.value+=.24*peak(u,118,3.1)
 def adjust(self,v):
  a=self.a;mat=a.matrix(a.key('Pelvis'));inv=mat.inverted()
  r=self.tags['tank'][0][0]
  p=transform(v[r],asf(inv))
  x,y,z=p.T.copy()
  weight=fade(z,.88,.724)
  p[:,2]+=weight*(.001*self.lean+.004*np.sin(13*x+8*self.phase))
  p[:,0]-=weight*.000145*self.twist
  for s,c in [(-1,'R'),(1,'L')]:
   knee=inv@a.loc(a.key(c+' Calf'));root=inv@a.loc(a.key(c+' Thigh'))
   d=unit(knee-root)
   theta=atan2(-d.y,-d.z)
   gust=fade(s*x,-.045,.065)*fade(z,.857,.739)
   leg=step(theta,.08,1.38)*fade(y,-.015,-.091)+step(theta,-.13,-.9)*fade(y,.008,.085)
   p[:,2]+=.076*leg*gust
   p[:,1]-=.026*np.sign(theta)*leg*gust
  # The binding crosses the hip at the back and below the belt in front.
  # Keep clearance through the fast side step, where the pelvis turns before
  # the angles on the chest and the messenger pack.
  side=p[:,0];depth=p[:,1]+.008
  dist=np.hypot(side/.162,depth/.122)
  amount=1+np.maximum(1-np.minimum(1,dist),0)/np.maximum(.03,dist)*fade(p[:,2],.862,.811)
  p[:,0]*=amount;p[:,1]=depth*amount-.008
  if self.dance:
   weight=pulse(u:=self.clock*12.5,2.32,3.94,9.1,10.92)+pulse(u,20.82,22.97,25.8,28.31)
   if weight>0:
    raised=p.copy()
    clear_thighs(a,inv,raised,self.rest[r],.74,.001)
    p+=weight*(raised-p)
  v[r]=transform(p,asf(mat))
  self.refold('tank',v)
  cloth=v[r].reshape(-1,113,3)
  for j,base in enumerate([(93,-79,898),(120,-81,847)]):
   target=(cloth[6,72]*.47+cloth[7,72]*.53 if j==0 else cloth[5,72])
   name='@knot'+str(j)
   d=target-asf(self.matrix(name)@(V(base)*.001))
   for sel,_,_ in self.tags['knot'+str(j)]:v[sel]+=d

