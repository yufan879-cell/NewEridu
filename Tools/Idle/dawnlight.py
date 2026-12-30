"""Touch of Dawnlight. New clothing over the local Ye Shunguang armature.
The short front and the long back share one waist. The near and far edges
of each fabric panel are lit in 3-D, even during the return swing."""
from atelier import *
from teatime import seam_coords
from shunguang import BREEZE,FACING
from turning import HEM

class Dawn(Atelier):
 def __init__(self,a):
  super().__init__(a)
  self.snow=self.c(0xf8f7ff);self.ice=self.c(0xc4d1f2);self.pearl=self.c(0xffeee6)
  self.skin=self.c(0xffe6da,0);self.rose=self.c(0xec6662);self.red=self.c(0xb82f40)
  self.wine=self.c(0x752434);self.shade=self.c(0x4e1b2a)
  self.gold=self.c(0xf7bc62,5);self.silver=self.c(0xbecce5,5);self.steel=self.c(0x65483e,5)
  self.honey=self.c(0xce8057,5)
  self.shoulder=[('Spine',958),('Spine1',1033),('Spine2',1150)]
  self.middle=[('Pelvis',888),('Spine',939),('Spine1',1031)]
  self.dressing();self.choker();self.corset();self.ruching();self.waist();self.bag()
  self.skirt();self.shoes();self.finish()
  self.fall=np.concatenate([np.arange(i.start,i.stop) for i,_,_ in self.tags['drape']])
 def dressing(self):
  a=self.a
  for key in ('Body_T','Piaodai','Fashi_5'):
   a.raw['Zhenzhen_'+key].surfaces[:]=-1
  m=Cut(a,'Zhenzhen_Body')
  m.keep(0,1,6,7,8,27,28)
  m.mat[(m.id==0)&(m.z<1020)&(m.ax<236)]=-1
  # The old chest panel, collar and applique use independent UV islands.
  m.mat[(m.id==0)&(m.z>1013)&(m.ax<128)]=self.skin
  m.mat[(m.id==0)&(m.z<1197)&(m.ax<112)]=self.snow
  m.mat[(m.id==0)&(m.z<1012)&(m.ax<205)]=-1
  m.mat[(m.id==0)&(m.ax>=112)&(m.ax<354)]=self.skin
  m.colors(self.c(0xf6e9dc,5),6,7)
  m.colors(self.red,8)
  m.mat[(m.id==8)&(m.ax<23)]=self.pearl
  m.colors(self.gold,27,28)
  m.mat[(m.id==0)&np.isin(m.raw,[6,7,18,19])]=-1
  # The hair fasteners have a porcelain tip. The two back ties follow the
  # original five independent motion guides rather than a rigid accessory.
  head=Cut(a,'Zhenzhen_Fashi_1')
  head.hide(2,3)
  # Each white tip is part of a short, pleated bow, not a second pair of
  # ears. Twist it from the knot, so just the red fold shows in profile.
  for s,c in ((-1,'R'),(1,'L')):
   k='Ctr_'+c+'_HairAc_02'
   u=np.linspace(0,1,31)[:,None];v=np.linspace(-1,1,15)[None,:]
   for index in (0,1):
    flare=(.50+.5*s)*9
    length=125-13*index+flare
    tip=fade(u,.73,1.)
    x=s*(21+length*u+v*7*u+tip*(13*v*v-9+4*v))
    y=123+14*index+20*u+v*(5+4*u)+4*np.sin(pi*1.63*v-.73*u)
    z=1488+u*(23+1.6*flare-21*index)+10*np.sin(pi*u)+v*(7+13*u)
    p=np.stack([x,y,z],-1)
    fold=u[:-1]-.037*np.cos(3.2*v[:,:-1])
    col=np.where(fold<.58,self.red,np.where(fold<.70,self.rose,np.where(fold<.735,self.gold,self.snow)))
    self.patch(p,col,k,wrap=False)
    self.cord(p[:,-1],1.65,self.wine,k,6)
  ribbons=Cut(a,'Zhenzhen_Fashi_3')
  ribbons.hide(1,2,5,6,10,11)
  # The free ties curve out from the hair. Integrate their tangents instead
  # of linearly moving the ends. This keeps their arc lengths constant.
  def ends(u,v):
   red=glaze(0x941936,0xf97574,.52+.39*np.sin(pi*(u+.11))+.085*np.cos(v*25))
   red=glaze(red,0xeab078,.56*line(v-.765,.004,.002))
   return glaze(red,0xffece1,fade(v-.017*np.cos(u*9),.944,.948))
  silk=ink(ends,64,768)
  for c in 'RL':
   self.patch(np.zeros((67,7,3)),silk,'Head',normal=np.zeros((67,7,3)),wrap=False,tag='tie'+c)
  for s,c in [(-1,'R'),(1,'L')]:
   # A little enamel bell and the fan at each temple.
   P=asf([s*102,-28,1423])
   self.ball(P,(9,8,10),self.gold,'Head',14)
   for i in (-1,1):
    end=P+[s*(8+i*9),2+i*8,-31+5*i]
    self.cord([P,(P+end)/2,end],[2.6,4.2,8.1],self.pearl,'Head',7)

   # Thin metal bracelet and bead accents on the hand away from the sword.
   if c=='L':
    for j,t in enumerate(np.linspace(-pi,pi,14)[:-1]):
     r=self.point('L Hand')
     self.ball(r+asf([15*sin(t),22*cos(t),14*sin(t)]),5.5,self.gold if j%4==0 else self.ice,'L Hand',10,6)
 def choker(self):
  n='Neck'
  self.lathe([(1268,0,13,54,51),(1276,0,15,51,48),(1285,0,17,50,45),(1292,0,18,48,42),(1298,0,19,47,42),(1302,0,19,43,39)],
    asi([self.ice,self.wine,self.ice,self.snow,self.red])[:,None],n,72,
    lambda a,x,y,z:(x,y,z+4*np.cos(a*18)*fade(z,1284,1301)))
  self.lathe([(1220,0,-16,61,50),(1248,0,-2,55,42),(1272,0,9,53,42),(1304,0,18,38,40)],
    self.skin,'Spine2')
  for s in (-1,1):
   self.cord([(.0,-50,1251),(s*21,-37,1267),(s*44,-17,1284)],5,self.red,'Spine2')
  badge(self,(0,-52,1254),18,self.gold,self.steel,self.red,'Spine2',rot(-14,0,0),count=4)
  self.cord([(0,-53,1258),(0,-71,1237),(0,-106,1214)],3.5,self.gold,'Spine2')
  self.ball((0,-108,1214),(6,5,12),self.red,'Spine2',12)
 def corset(self):
  b=self.shoulder
  def thread(u,v):
   t=u*2*pi
   corr=.5+.4*np.cos(t*16+.48*np.cos(v*8))
   c=glaze(0xb6bedd,0xfff6f6,.58+.42*corr)
   c=glaze(c,0x91a2c2,.32*line(np.cos(t*8+.27*np.cos(v*8)),.05,.035))
   return c
  form=[(951,0,-27,94,70),(990,0,-28,88,74),(1014,0,-26,86,73),(1041,0,-24,83,77),
    (1070,0,-23,87,79),(1097,0,-25,94,87),(1110,0,-29,104,102),(1131,0,-33,109,109),
    (1158,0,-33,112,110),(1183,0,-27,108,106),(1196,0,-24,104,101)]
  self.lathe(form,ink(thread,640,256),b,96,lambda a,x,y,z:(x,y,z-17*fade(z,1160,1195)*np.cos(a)))
  for s in (-1,1):
   edge=[(s*37,-129,1191),(s*22,-149,1154),(s*12,-144,1124),(s*4,-128,1109)]
   self.cord(edge,4.5,self.red,'Spine2')
   self.cord([(x+s*4,y-.88,z) for x,y,z in edge],1.5,self.gold,'Spine2')
   for j in range(3):
    self.cord([(s*(25-6*j),[-141,-151,-148][j],1173-18*j),
       (0,[-151,-152,-149][j],1166-18*j),(-s*(23-6*j),[-149,-152,-142][j],1159-18*j)],2.8,self.red,'Spine2')
   # Halter straps meeting the little golden leaves above the flounce.
   p0=[s*25,-28,1279];p1=[s*59,-82,1235];p2=[s*71,-99,1199]
   self.cord(arc(np.linspace(0,1,18),p0,p1,p2),5.3,self.wine,'Spine2',10)
   badge(self,(s*81,-99,1195),13,self.gold,self.pearl,self.snow,
         'Spine2',rot(0,s*19,s*19),4,.46)
 def ruching(self):
  def cotton(u,v):
   tick=np.sin(2*pi*9*u+.53*np.sin(v*3.5))
   c=glaze(0xa8b8df,0xfffaff,.62+.33*tick-.1*np.cos(tick*3))
   c=glaze(c,0x8795b6,line(v-.954,.009,.006)*.6)
   return c
  ruffle=ink(cotton,768,240)
  for s,c in [(-1,'R'),(1,'L')]:
   u=np.linspace(0,1,109)[None,:];v=np.linspace(0,1,19)[:,None]
   a=(.303+2.385*u-.082*v)
   fold=8*np.sin(u*18*pi-.48*v)*(.21+.79*v)
   h=106+21*v+fold
   x=s*h*np.sin(a)
   y=-25-(104+29*v+fold)*np.cos(a)-10*np.sin(pi*v)-9*np.cos(a)
   z=1198+11*np.sin(5.6*u)-15*np.cos(a)**4*np.cos(a)-v*(71+27*np.cos(a)**2)+v*7*np.sin(18*pi*u-1.9)
   p=np.stack([x,y,z],-1)
   self.patch(p,ruffle,'Spine2',wrap=False)
   self.cord(p[0],3.65,self.ice,'Spine2')
   self.cord(p[-1],1.63,self.snow,'Spine2')
   k=c+' UpperArm'
   def folds(a,x,y,z):
    scale=fade(z,50,114)
    dr=(1+.5*scale)*6*np.sin(a*10+.011*z)
    return x+dr*np.sin(a),y-dr*np.cos(a),z+scale*5*np.cos(a*10-.77)
   self.limb(k,c+' Forearm',[(53,33,32),(60,39,39),(67,46,46),(88,55,55),(114,61,61),(116,59,59),
     (109,54,54),(99,36,36)],asi([self.red,self.ice,ruffle,ruffle,self.snow,self.ice,self.ice])[:,None],k,96,warp=folds)
   self.limb(k,c+' Forearm',[(102,34,34),(108,36,36),(120,36,36),(125,33,33)],asi([self.red,self.wine,self.rose])[:,None],k,48)
   self.bow((s*149,-19,1194),.91,self.red,self.gold,k,rot(-9,s*22,11*s),tails=19)
   for j in (-1,1):self.ball((s*(154+j*6),-12,1163-6*j),(6,4,17),self.gold,k,10,7,axes=basis(rot(4,-s*24,0)))

 def waist(self):
  b=self.middle
  def brocade(u,v):
   a=(u-.5)*2*pi
   glint=np.sin(a*12+v*7)
   c=glaze(0x62202e,0xc64349,.49+.4*glint)
   leaf=np.cos(a*9)**2+np.cos(pi*v+.35)**2
   c=glaze(c,0xdd9260,.82*line(leaf-.79,.068,.046))
   c=glaze(c,0x481f2b,.84*line(v-.227,.029,.012))
   c=glaze(c,0xffc878,.84*line(v-.17,.013,.006))
   return c
  self.lathe([(925,0,-16,115,89),(947,0,-19,108,87),(981,0,-24,98,83),
   (1020,0,-24,94,82),(1028,0,-24,90,79)],ink(brocade,768,160),b,96,
   lambda a,x,y,z:(x,y,z+14*np.sin(a-.33)))
  for j in range(3):
   t=np.linspace(-pi,pi,101)
   pts=np.stack([(117-9*j)*np.sin(t),-17-4*j-(89-3*j)*np.cos(t),946+30*j+15*np.sin(t+.2*j)+12*np.cos(2*t+1)],1)
   self.cord(pts,[4,6,3][j],(self.honey,self.wine,self.gold)[j],b,8,up=(0,0,1),closed=True)
  # Two fine chains drape toward the pouch. Leave space for the fingertips.
  for j in range(2):
   t=np.linspace(0,1,37)
   p=arc(t,[2,-114,937-j*2],[69,-132,883-j*26],[110,-78,940-5*j])
   self.cord(p,1.28,self.gold,b,7,up=(0,0,1))
   for k in [10,16,22,28]:
    self.ball(p[k],3.8,self.c(0x94dbec,5),b,10,7)
  self.bow((-32,-155,935),1.93,self.wine,self.red,'@belt',rot(21,-5,-14),tails=55)
  badge(self,(-34,-168,935),12,self.honey,self.wine,self.gold,'@belt',rot(16,-4,-14),count=4)
  # Enamel lozenges, twin pearl drops and the folded ties of the sash.
  for j,(x,y,z,r) in enumerate(((23,-124,981,18),(51,-129,968,21),(77,-123,948,18))):
   badge(self,(x,y,z),r,self.honey,self.shade,self.gold,'Spine1',rot(-5,2,8+7*j),count=4,notch=.56)
   self.ball((x-1,y-5,z+1),(6,4,6),self.c(0xcde7ed,5),'Spine1',12,7)
  for j in range(2):
   t=np.linspace(0,1,13)
   path=arc(t,[47+j*15,-128,963],[64+j*18,-149,936],[44+19*j,-161,908+19*j])
   self.cord(path,1.65,self.steel,'@belt',7)
   self.ball(path[-1],(6,6,8),self.pearl,'@belt',12,7)
  for j in range(4):
   self.ball((-24+11*j,-115,988-3*j),(4,4,4),self.gold,'Spine1',10,8,axes=basis(rot(3,0,0)))
 def bag(self):
  self.section('pouch',self.clutch)
  self.strap()
 def clutch(self):
  b='@case'
  # Local X is the width of the clutch. Superellipses make rounded gussets.
  def box(a,x,y,z):
   return np.sign(x)*np.abs(x/70)**.41*70,np.sign(y)*np.abs(y/25)**.46*25,z
  q=basis(rot(-3,18,39));p=asf([131,-73,883])
  self.lathe([(-57,2,2),(-55,62,19),(-49,68,24),(46,68,24),(52,61,21),(54,1,1)],
     asi([self.wine,self.red,self.shade,self.wine,self.wine])[:,None],b,56,box,origin=p,axes=q)
  self.lathe([(-6,48,21),(-3,68,29),(3,74,31),(46,74,31),(54,69,28),(57,60,25),(58,2,2)],
    asi([self.honey,self.red,self.red,self.red,self.gold,self.wine])[:,None],b,56,box,origin=p+[0,-4,4],axes=q)
  def pt(x,y,z):return p+q@asf((x,y,z))
  self.cord([pt(-60,-32,33),pt(-38,-39,8),pt(0,-38,2),pt(38,-38,8),pt(60,-32,33)],1.9,self.honey,b)
  self.ball(pt(0,-37,0),(15,4,15),self.steel,b,20,12,axes=q)
  badge(self,pt(0,-40,0),12,self.gold,self.gold,self.ice,b,rot(-3,18,39),count=4)
  self.cord([pt(-44,-36,3),pt(-50,-39,-29),pt(-49,-38,-51)],4,self.steel,b)
  self.ball(pt(-49,-40,-54),(14,10,14),self.pearl,b,18,12,axes=q)
  self.ball(pt(-49,-47,-52),(8,6,8),self.honey,b,16,10,axes=q)
 def strap(self):
  # Narrow crossbody strap. It crosses the flounce once on the sword side.
  v=arc(np.linspace(0,1,24),[-69,-43,1268],[-81,-204,1158],[-4,-135,1092])
  v=np.r_[v,arc(np.linspace(.053,1,19),[-4,-135,1092],[18,-108,1003],[126,-96,939])]
  self.cord(v,6.7,self.wine,self.shoulder)
  self.cord(v+[3,-6,0],1.3,self.honey,self.shoulder)
  self.cord(v-[4,6,0],1.2,self.steel,self.shoulder)
 def shoes(self):
  m=Cut(self.a,'Zhenzhen_Leg')
  m.keep(0,1,2)
  m.mat[(m.id==0)&(m.z>781)]=self.wine
  def lace(u,v):
   y=u*228-154;z=v*280-52
   front=fade(y,-15,-64)
   flare=np.cos(y*.31+z*.31)*np.sin(y*.31-z*.31)
   petal=np.exp(-((np.abs(flare)-.55)/.13)**2)
   upper=glaze(0xf5ede5,0xdca287,.32*petal)
   upper=glaze(upper,0x7a2533,.98*line(z-135,7,1.5))
   upper=glaze(upper,0xffdfa2,line(z-127,1.7,1.1))
   heel=glaze(0x271526,0x8b2638,fade(z,-18,22))
   red=glaze(0x72122b,0xe5483a,.49+.28*np.sin(y*.051)+.15*np.cos(z*.13))
   red=glaze(red,0xffba89,line(z-18,.8,.6)*.74*front)
   base=glaze(heel,red,fade(z,-18,-11))
   base=glaze(base,0x3e1725,fade(z,-23,-28))
   top=33+66*fade(y,-46,29)-13*fade(y,-48,-82)*fade(y,-115,-91)
   c=glaze(base,upper,fade(z-top,-.45,.82))
   return glaze(c,0x861d30,.85*line(z-top-1,3.,.64))
  pair=m.select(1,2)
  m.mat[pair]=ink(lace,456,624)
  seam_coords(m,pair,lambda x,y,z:((y+154)/228,(z+52)/280))
  for s,c in [(-1,'R'),(1,'L')]:
   b=c+' Foot';x=117*s
   self.bow((x,-111,27),.75,self.red,self.gold,b,rot(-37,4*s,s*9))
   self.bow((x+24*s,24,132),.94,self.wine,self.gold,b,rot(-8,-9*s,s*125),tails=29)
   self.lathe([(121,x,-11,26,35),(125,x,-11,28,36),(138,x,-11,28,37),(141,x,-11,27,36)],
     asi([self.shade,self.wine,self.gold])[:,None],b,32)
   self.ball((x,-45,126),(4.5,4.5,5),self.gold,b,9,6)
   for i in range(5):
    self.cord([(x,-49,121),(x+(i-2)*6,-52,101+abs(i-2)*2)],[1.9,3.6],self.honey if i%2 else self.gold,b,6)

 def skirt(self):
  # The stepped overskirt opens over the left thigh. The wide insertion
  # behind it is sewn independently, so the wind can expose its folds.
  b=[('Pelvis',887),('Spine',964)]
  edge=asf([.974-pi,-1.715,-1.288,-.839,-.409,.01,.491,.974,1.353,1.675,2.219,2.921,.974+pi])
  edge_z=asf([320,331,354,368,411,489,568,674,484,361,322,315,320])
  def point(angle,z,radial):
   height=(952-z)/711
   r=np.interp(z,[190,290,455,642,784,885,952],[276,252,218,185,160,133,105])
   d=np.interp(z,[190,290,455,642,784,885,952],[253,231,199,169,133,111,89])
   theta=angle-.11*height
   y=-20+43*height**2
   x=(r+radial)*np.sin(theta)
   y=y-(d+radial)*np.cos(theta)
   return np.stack([x,y,z],-1)

  v=np.r_[np.linspace(0,1,23),1.008,1.021,1.028][:,None]
  a=np.linspace(*edge[[0,-1]],221)[None,:]
  q=24*a+1.5*v-.74*np.sin(3*a)
  pleats=np.sin(q)+.24*np.sin(2*q)
  t=fade(v,0,.78)
  hem=np.interp(a,edge,edge_z)+np.interp(a,edge,[-25,-27,-18,5,20,27,33,36,6,-6,-26,-22,-25])
  z=952-v*(952-hem)+t*(5.7*np.cos(q-1.2)+4.7*np.cos(a*9))
  p=point(a,z,10*t*pleats+v*1.7)
  def ivory(u,v):
   r=np.sin(u*48*pi+.7*v)
   c=glaze(0x8a91bc,0xf7e7e3,.57+.29*r)
   c=glaze(c,0xffeff5,.46*fade(v,.82,.84))
   return glaze(c,0xc5a6bd,.43*line(v-.854,.003,.002))
  self.patch(p,ink(ivory,880,512),b,tag='drape')

  def satin(u,v):
   pleat=.122*np.cos((u-.38)*2*pi)+.053*np.sin(u*5*pi+2*v)+.07*np.sin(v*9+.58*u)
   c=glaze(0x7d1937,0xff9b89,.39+pleat+.357*v)
   c=glaze(c,0x91263b,.48*fade(v,.86,1)*fade(u,.57,.98))
   edge=np.abs(u-.5)
   c=glaze(c,0x912637,.38*line(edge-.47,.008,.005))
   c=glaze(c,0xffb590,.46*line(edge-.454,.005,.004))
   return glaze(c,0x972e42,.62*line(v-.958,.006,.004))
  cloth=ink(satin,432,528)
  def silk(u,v):
   rib=np.cos(u*5*pi+.17*v)
   back=glaze(0x9b9fbe,0xffedde,.76+.23*rib)
   return glaze(back,0xfff3ec,.7*fade(v,.87,.98))
  fan=ink(silk,240,272)
  shade=ink(lambda u,v:glaze(0xa43848,0xff9782,.32+.23*np.cos(3.7*u-1)+.17*np.sin(5*v)),224,144)
  # A folded-back lip on each gore reveals the next ivory fan. The fans
  # have their own normals, including where the petals overlap in profile.
  for j,(lo,hi) in enumerate(zip(edge[:-1],edge[1:])):
   first,last=edge_z[j:j+2]
   flip=1 if j<7 else -1
   def panel(u,v,padding=0,extra=0):
    s=u if flip>0 else 1-u
    a=lo+(hi-lo)*u+.201*np.maximum(0.,1-v)**1.6+.021*np.sin(pi*v)
    hem=first+(last-first)*u-(19.+5.1*np.cos(j))*np.sin(pi*u)+14*(s-.42)**2
    roll=fade(s,.77,1.12)*v**4
    hem=hem+roll*24+13*np.cos(5.2*s+.45*j)*fade(s,.71,.96)
    z=952-v*(952-hem)+extra
    crescent=5.8*np.cos((s-.5)*5.36)+2.7*np.sin(9*s-.7*v)
    radius=4+2.6*(j%2)+fade(v,0,.53)*(21+crescent+9.5*roll+10*fade(v,.45,.97)*np.sin(3.31*s+.87*j))+padding
    return point(a,z,radius)
   u=np.linspace(-.074,1.074,25)[None,:];v=np.linspace(0,1,21)[:,None]
   p=panel(u,v)
   self.patch(p,cloth,b,wrap=False,tag='drape')
   self.cord(p[-1],1.8,self.wine,b,6,tag='drape',up=(0,0,1))
   if -1.5<lo<1.6:
    # Fine cords emphasize the stepped diagonals without outlining every
    # valley on the rear of the skirt.
    self.cord(p[-1]+asf([0,-1.4,2.9]),.9,self.rose,b,6,tag='drape',up=(0,0,1))
    t=np.linspace(0,1,15)[:,None]
    r=np.linspace(-1,1,19)[None,:]
    # Give each turned edge a real return. The join runs diagonally
    # across the skirt, while the ivory insert falls nearly vertically.
    flip=1 if j<7 else -1
    if flip==1:
     tip,base={2:(543,392),3:(567,409),4:(662,489),5:(762,574),6:(831,718)}[j]
    else:
     tip,base={7:(727,575),8:(513,434)}[j]
    s=.618-.152*t+(.024+.381*t)*r
    fan_u=s if flip>0 else 1-s
    depth=(952-first-(last-first)*fan_u+(19+5.1*np.cos(j))*np.sin(pi*fan_u)-14*(s-.42)**2)
    zz=(1-t)*tip+base*t+(9*r*r+9*r)*t-9*np.cos(2.3*pi*r)*t
    v=np.minimum(.989,(952-zz)/depth)
    ripple=3.6*t*np.sin(r*2.53*pi)
    p=panel(fan_u,v,10.9+ripple,1.6*t*np.cos(r*2.53*pi))
    self.patch(p,fan,b,wrap=False,tag='drape')
    self.cord(p[-1],1.13,self.ice,b,5,up=(0,0,1),tag='drape')
    if 2<=j<=6:
     # The folded underside emerges beyond the return at each seam.
     # A fine rolled edge casts a curved shadow below the pleated insert.
     kk=np.linspace(0,1,9)[:,None]
     vv=kk**.79
     s=.46+.409*r+.137*vv*(1-r**2)
     v=.003+v[-1:,:]*(1-vv)+vv*(1.014-.083*r-.089*np.abs(r))
     x=panel(s,v,9.2+10.3*np.sin(vv*pi)+2.1*r,2*kk*r)
     top=p[-1:,:,:]
     x=x*fade(kk[:,:,None],0,.34)+top*(1-fade(kk[:,:,None],0,.34))
     self.patch(x,shade,b,wrap=False,tag='drape')
     self.cord(x[-1],1.6,self.rose,b,6,up=(0,0,1),tag='drape')

  # The upper wrap runs from the pouch to a loose bias fold by the bow.
  u=np.linspace(0,1,87)[None,:];v=np.linspace(0,1,19)[:,None]
  a=-1.47+2.33*u-.097*v+.047*np.sin(pi*v)
  depth=69+87*np.sin(pi*u)**.86+119*(1-u)-49*u
  z=956-v*np.maximum(21,depth-37*u*u+24*np.cos(3.6*u+1.3))
  wrap=point(a,z,10+fade(v,0,.73)*(32+5.8*np.cos(a*11+v*4)))
  self.patch(wrap,cloth,b,wrap=False,tag='drape')
  self.cord(wrap[-1],2.27,self.wine,b,6,tag='drape',up=(0,0,1))
  self.cord(wrap[-2]+asf([0,-3.4,0]),.88,self.honey,b,6,tag='drape',up=(0,0,1))
 def update(self,t,source):
  super().update(t,source)
  u=source*12.5;phase=tau*u/311
  shift=HEM(u)[0];w=BREEZE(u)[0]
  headTurn=FACING((u-1.9)%311)[3]-FACING(u)[3]
  self.pin('@case','Pelvis',(120,-69,949),rot(-3+5*sin(8*phase)+7*w,2+46*shift+2*cos(12*phase),.34*headTurn+2*sin(8*phase)))
  self.pin('@belt','Pelvis',(-32,-140,931),rot(-13+5*sin(9*phase),4+11*w,.27*headTurn),offset=(0,-10,0))
  for key in self.a.keys:
   if key.name=='Fac_Eye_LowlidUp':key.value+=.068*peak(u,240,10)+.089*peak(u,298,7)
   if key.name=='Fac_Ebr_R_Up':key.value+=.09*peak(u,156,5.7)+.12*peak(u,272,5)
   if key.name=='Fac_Mth_L_Up':key.value+=.144*peak(u,229,9.2)
 def streamers(self,points):
  u=self.clock*12.5;phase=tau*u/311
  head=self.a.matrix(self.a.key('Head'))
  hold=pulse(u,209,214,219,224)
  for s,c in ((-1,'R'),(1,'L')):
   tag='tie'+c
   strip=self.tags[tag][0][0]
   t=np.linspace(0,1,67,dtype='f')[:,None]
   z=np.linspace(-1,1,7,dtype='f')[None,:]
   anchors=np.linspace(0,1,17)
   b=np.interp(t,anchors,[BREEZE((u-6.7*q-.47*s)%311)[0] for q in anchors])
   a=phase*11-4.81*t+1.4*s
   g=phase*8-6.68*t-.5*s
   root=asf(head@V((s*.051,.136,1.498)))
   n=fade(t,0,.35)
   out=s*(.32+.30*(1-n)+.21*np.cos(a)+.18*np.sin(g))
   x=out+(.64+.71*n)*b*(1-.53*hold)+.64*s*hold*n+.12*np.sin(g-2*t)
   y=.245+.51*(1-n)+.22*np.sin(a-.43)+.25*np.abs(b)
   h=-.914+.23*np.cos(g)+.505*np.abs(b)+.152*hold+.664*fade(t,.78,1)
   h+=.25*np.sin(phase*13-8.6*t+.14*s)*fade(t,.27,.84)
   x-=s*.13*fade(t,.86,.99)
   # The loose tips curl against the direction of the pull, especially
   # during the nearly still first breaths. Let the wind straighten them.
   curl=fade(t,.45,.995)*(1-.78*np.abs(b))
   x+=.72*curl*s*np.cos(phase*8-12*t+.64*s)
   h+=.39*curl*np.sin(phase*11-13*t+.52*s)
   tangent=unit3(np.column_stack((x,y,h)))
   p=root+np.vstack(([0.,0.,0.],np.cumsum(unit3(tangent[1:]+tangent[:-1]),axis=0)*(1.074/66.)))
   e=unit3(np.cross(tangent,asf((0,-1,.06))))
   side=np.cross(e,tangent)
   theta=.86*np.sin(phase*14+7*t-.7*s)-.3*s
   bend=e*np.cos(theta)+side*np.sin(theta)
   normal=np.cross(bend,tangent)
   width=.010+.007*fade(t,.86,.985)+.004*(1-fade(t,.0,.21))
   along=fade(t,.95,1)*(.009*z*z-.004)
   mesh=p[:,None]+bend[:,None]*(width*z)[...,None]+tangent[:,None]*along[...,None]
   mesh+=normal[:,None]*((1-z*z)*.0019)[...,None]
   points[strip]=mesh.reshape(-1,3)
   self.refold(tag,points)
 def adjust(self,points):
  self.streamers(points)
  # Advect the hem in world space. The waist stays locked, and the leading
  # edge rises as the lateral span grows. Resolve thigh and shin contact last.
  a=self.a;u=self.clock*12.5;phase=tau*u/311
  idx=self.fall
  x,y,z=self.rest[idx].T
  pelvis=a.matrix(a.key('Pelvis'))
  root=asf(a.loc(a.key('Pelvis')))
  d=points[idx]-root
  yaw=math.atan2(pelvis[1][0],pelvis[0][0])
  ang=np.arctan2(x,-y)
  h=np.clip((.947-z)/.68,0,1)
  t=fade(h,.017,.88)
  driftTable=np.linspace(0,1,12)
  sway=np.interp(h,driftTable,[HEM((u+.55-2.02*f)%311)[0] for f in driftTable])
  w=np.interp(h,driftTable,[BREEZE((u-.25-2.36*f)%311)[0] for f in driftTable])
  rotation=np.interp(h,driftTable,[(FACING((u-4.3*f)%311)[3]-FACING(u)[3]) for f in driftTable])
  side=t*(.044*np.sin(ang*3+phase*8+5*h)+.29*w+.52*np.tanh(rotation*.026))
  x1=x*np.cos(yaw+side)-y*np.sin(yaw+side)
  y1=x*np.sin(yaw+side)+y*np.cos(yaw+side)
  drag=(.77*sway+.072*w+.016*np.sin(phase*12-6*h))
  s=np.sin(12*phase+3*ang-3*h)
  fan=1+t*(.09*abs(w)+.52*abs(sway)+.031*s)
  x1=fan*x1+t*drag
  y1=fan*y1+t*(.023*s+.07*abs(drag))
  z1=z-.865+t*(.010*s+1.38*drag**2+.021*abs(w)+.45*x1*drag)
  blend=fade(z,.942,.731)
  skirt=d*(1-blend[:,None])+np.stack([x1,y1,z1],1)*blend[:,None]
  # Contact envelope of both legs in horizontal slices. Distance is taken
  # along the surface normal. A soft max keeps the edge moving during a step.
  x0,y0,z0=skirt.T
  cx=np.zeros_like(z);cy=np.zeros_like(z)
  legs=[]
  for c in 'RL':
   limb=np.array([asf(a.loc(a.key(c+' '+b)))-root for b in ('Foot','Calf','Thigh')])
   xx=np.interp(z0,limb[:,2],limb[:,0]);yy=np.interp(z0,limb[:,2],limb[:,1])
   cx+=.5*xx;cy+=.5*yy;legs.append((xx,yy))
  radius=np.interp(z0+root[2],[.19,.27,.338,.379,.411,.46,.497,.61,.76,.86],[.052,.064,.081,.085,.078,.057,.050,.070,.088,.082])
  nx=np.sin(ang+yaw+side);ny=-np.cos(ang+yaw+side)
  r=nx*(x0-cx)+ny*(y0-cy)
  need=radius+abs(nx*(legs[0][0]-cx)+ny*(legs[0][1]-cy))
  distance=need-r
  delta=.5*(distance+np.sqrt(distance*distance+.00032))*fade(z,.909,.809)
  skirt[:,0]+=nx*delta
  skirt[:,1]+=ny*delta
  points[idx]=skirt+root
  self.refold('drape',points)

