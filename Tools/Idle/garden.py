"""Miyabi • silver garden. Layer order and registration come from the user's
outfit plate. The sleeve hangs from the elbow while the hand travels."""
from atelier import *
from teatime import seam_coords
from miyabi import TURN

def flower(c,x,y,r,phase,leaf=0xd6ae70):
 rho=np.hypot(x,y)/r;a=np.arctan2(y,x)-phase
 scallop=.81+.19*np.cos(5*a)-.15*np.maximum(0,np.cos(5*a))**28
 v=fade(rho,scallop+.02,scallop-.03)*fade(rho,.14,.20)
 petal=glaze(0x936544,leaf,.46+.5*np.sin(a*7+phase))
 petal=glaze(petal,0xffedbe,.61*line(np.sin(a*5),.041,.03))
 return glaze(glaze(c,petal,v),0xffe4a3,fade(rho,.125,.094))
def emblem(c,x,y,r):
 x=x/r;y=y/r
 a=np.arctan2(y,x);d=np.hypot(x,y)
 c=glaze(c,0xd4b16a,line(d-.91,.048,.023))
 gold=glaze(0x906244,0xffdf93,fade(x-y,-.9,.65))
 petals=fade(.37+.293*np.cos(a*4)-d,-.025,.032)*fade(d,.07,.128)
 c=glaze(c,gold,petals)
 c=glaze(c,0xe9cd87,fade(d,.071,.031))
 return glaze(c,gold,fade(np.maximum(abs(x)+np.abs(np.abs(y)-1.213),0),.148,.091))

class Garden(Atelier):
 def __init__(self,a):
  super().__init__(a)
  self.gold=self.c(0xe7bf73,5);self.darkgold=self.c(0x916340,5)
  self.pale=self.c(0xfbeac7,5);self.snow=self.c(0xfffcfa)
  self.ash=self.c(0xb5bbd0);self.pearl=self.c(0xe6e5f2)
  self.umber=self.c(0x5c4850);self.brown=self.c(0x3d3540)
  self.coal=self.c(0x282633);self.ink=self.c(0x1e1c29)
  self.skin=self.c(0xffe8de,0);self.tint=self.c(0xf8decf,0)
  self.mid=[('Pelvis',868),('Spine',927),('Spine1',1006)]
  self.torso=[('Spine',946),('Spine1',1036),('Spine2',1141)]
  a.garden=True
  self.fit();self.boots();self.top();self.belt();self.hakama()
  self.sleeves();self.flowers();self.finish()
  self.hanging=np.concatenate([np.arange(i.start,i.stop) for i,_,_ in self.tags['skirt']])
 def fit(self):
  a=self.a
  m=Cut(a,'Unagi_Body_1')
  m.keep(0,1,3,4,5,9,10,11,20,22,23,24,25,29,30,32,33)
  # Remove the gauntlet. Reuse the original fingertip and fold topology
  # so that the small glove and the free hand deform on separate rigs.
  m.colors(self.skin,0,5,9,10,11,20,23,29)
  m.colors(self.ink,1,30)
  m.mat[m.select(1)&(m.x-m.z>-422)]=self.skin
  m.mat[m.select(1)&(m.x-m.z>-444)&(m.x-m.z<-421)]=self.gold
  m.colors(self.ink,24,25,32,33)
  m.mat[(m.id==0)&(m.z>705)]=self.coal

  a.raw['Unagi_Body_2'].surfaces[:]=-1
  for i in range(1,5):
   h=Cut(a,'Unagi_Hairpin_'+str(i))
   h.mat[:]=self.gold if i<=2 else self.snow
  # Right hand open, left hand bearing the sword. The two bases are very
  # different in the FBX. Generate patterns along the actual bone vectors.
  for s,c in [(-1,'R'),(1,'L')]:
   upper=c+' UpperArm';arm=c+' Forearm';wrist=c+' Hand'
   self.ball(self.point(upper)+[0,-6,-7],(38,39,41),self.skin,upper,28,18)
   self.limb(upper,arm,[(-10,34,35),(6,39,39),(51,39,38),(106,32,34),
      (151,30,30),(189,27,26),(209,25,24),(224,24,24)],self.skin,[(upper,172),(arm,256)],36)
   self.limb(arm,wrist,[(-29,24,23),(-11,25,25),(7,26,26),(29,30,30),
      (76,27,27),(124,22,21),(183,18,18),(201,18,19),(217,17,18)],
      self.skin,[(upper,-26),(arm,29),(arm,171),(wrist,219)],40)
   if s==1:
    self.limb(upper,arm,[(14,41,41),(18,42,41),(41,43,43),(44,42,42)],
          asi([self.gold,self.brown,self.darkgold])[:,None],upper,48)
    self.limb(arm,wrist,[(75,28,29),(82,31,32),(86,33,34),(91,33,34),(122,29,29),(163,25,25),
       (173,25,25),(175,24,24),(181,19,18),(187,22,22),(207,25,26)],
       asi([self.ash,self.gold,self.pearl,self.snow,self.snow,self.ash,self.gold,self.coal,self.ink,self.coal])[:,None],
       [(arm,158),(wrist,218)],48,warp=lambda a,x,y,z:(x,y,z+fade(z,116,85)*11*np.sin(a+.6)))
    self.ball(self.point(arm)+[44,-25,-75],(5,4,8),self.gold,arm)
   else:
    self.limb(arm,wrist,[(152,23,23),(155,24,24),(168,25,25),(172,22,22)],
       asi([self.ash,self.pearl,self.snow])[:,None],arm,44,warp=lambda a,x,y,z:(x,y,z+3*np.sin(8*a)))
    self.limb(arm,wrist,[(184,20,20),(188,21,21),(192,21,21)],asi([self.darkgold,self.gold])[:,None],arm,32)
 def boots(self):
  a=self.a
  # The same leg surface is also the upper of each shoe in the original.
  m=Cut(a,'Unagi_Body_1')
  def enamel(u,v):
   z=v*275-42;y=u*253-176
   base=glaze(0x1c1727,0x48364a,.38+.34*np.cos(y*.036+z*.058))
   strap=1-fade(np.abs((y+61)*1.33-(z-58)),7,9)
   top=glaze(0xe8d0cd,0xffeee4,.68-.17*np.sin(.04*y))
   top=glaze(top,0x2c2636,strap)
   shoe=glaze(base,top,fade(z+.4*y,0,4))
   shoe=glaze(shoe,0x171522,fade(y,-3,16)*fade(z,62,37))
   return glaze(shoe,0xffdb8a,.9*line(z+.4*y-1,1.8,.63))
  ids=m.select(3,4)
  m.mat[ids]=ink(enamel,512,512)
  seam_coords(m,ids,lambda x,y,z:((y+176)/253,(z+42)/275))
  for s,c in [(-1,'R'),(1,'L')]:
   b=c+' Foot';x=s*124
   def cut(a,x,y,z):return x,y,z-18*np.cos(a)+6*np.sin(a*2)
   self.lathe([(113,x,-8,36,39),(119,x,-8,37,40),(154,x,-7,38,42),(160,x,-7,39,43),(164,x,-7,37,42)],
    asi([self.umber,self.coal,self.gold,self.pale])[:,None],b,48,cut)
   badge(self,(x,-46,126),14,self.darkgold,self.gold,self.snow,b,rot(4,0,-s*7),4)
   self.ball((x,-47,113),(5,4,13),self.ash,b,12)
   self.ball((114*s,-123,30),(19,8,3),self.gold,b,12)
   self.cord([(116*s,-125,29),(127*s,-77,62),(120*s,-48,108)],4.2,self.brown,b)
 def top(self):
  b=self.torso
  def brocade(u,v):
   t=u*tau
   fib=.62+.16*np.cos(10*t+v*2)+.04*np.sin(v*85)
   c=glaze(0xbebfd3,0xfffffa,fib)
   fold=np.abs((t-pi)+.65-1.22*v)
   c=glaze(c,0xaa9a92,.55*line(fold-.19,.009,.004))
   return c
  form=[(945,0,-12,98,78),(998,0,-19,97,76),(1047,0,-22,91,76),(1084,0,-21,87,79),
      (1107,0,-22,88,83),(1136,0,-24,97,90),(1161,0,-22,104,94),(1186,0,-19,106,91),
      (1204,0,-13,102,83),(1233,0,-2,98,69),(1258,0,8,94,60),(1271,0,11,77,52),(1291,0,17,51,44)]
  self.lathe(form,ink(brocade,512,384),b,N=80)
  self.lathe([(1263,0,9,51,46),(1277,0,13,48,46),(1292,0,14,47,45),
   (1308,0,14,41,43),(1313,0,14,39,42)],asi([self.gold,self.snow,self.snow,self.gold])[:,None],'Neck',
   N=64,warp=lambda a,x,y,z:(x,y,z-11*np.cos(a)-8*np.cos(3*a)))
  for s in [-1,1]:
   self.cord([(s*27,-37,1283),(s*42,-26,1301),(s*38,32,1292)],[11,9,9],self.pearl,'Neck',10)
  # Bound ivory and bronze lapel, diagonally across the front.
  arc1=arc(np.linspace(0,1,27),[-51,-11,1291],[38,-114,1236],[94,-70,1127])
  self.cord(arc1,7.2,self.umber,b)
  self.cord(arc1+[-2,-6,-2],2.3,self.gold,b)
  for x,y,z,r in ([22,-63,1244,24],[9,-83,1228,18]):
   badge(self,(x,y,z),r,self.darkgold,self.gold,self.pale,'Spine2',rot(-12,11,-9),4)
  pts=arc(np.linspace(0,1,43),[-62,6,1283],[-108,-124,1198],[-61,-92,1074])
  self.cord(pts,6.2,self.pale,b)
  self.cord(pts-[6,0,0],2.2,self.gold,b)
  for i in range(4,43,4):
   badge(self,pts[i]+[0,-4,0],8,self.gold,self.snow,self.pearl,b,rot(-12,3,-18),4)
  # One wide band with three pale stripes on the open shoulder.
  upper=self.point('R UpperArm')
  self.limb('R UpperArm','R Forearm',[(1,47,51),(6,49,51),(10,52,53),(19,52,54),(23,54,54),
   (30,55,55),(34,56,55),(45,56,55),(50,56,56),(56,56,55)],
   asi([self.snow,self.ash,self.brown,self.gold,self.coal,self.ash,self.coal,self.gold,self.brown])[:,None],
   'R UpperArm',64)
  self.ball(upper+[-29,-57,11],(7,6,8),self.gold,'R UpperArm')

 def belt(self):
  b=self.torso
  self.lathe([(952,0,-18,109,88),(960,0,-17,107,86),(968,0,-20,103,86),
   (997,0,-20,101,87),(1023,0,-24,99,87),(1045,0,-22,99,86),(1053,0,-20,97,84)],
   asi([self.gold,self.brown,self.coal,self.ink,self.brown,self.gold])[:,None],b,72)
  for j in range(3):
   x=np.linspace(-64,64,24)
   self.cord(np.stack([x,-112+x*x*.004,973+(j*21)+x*(j-1)*.31],1),6.2,self.pearl,b,10)
  t=np.linspace(-pi,pi,58)
  for x,z,r in [(-29,998,21),(0,1026,30),(29,998,21)]:
   self.cord(np.stack([x+np.sin(t)*r,t*0-112,z+np.cos(t)*r],1),5,self.gold,b,10)
  # The fan is a movable centrepiece with alternating dark rays and leaf.
  theta=np.linspace(-1.18,1.18,73)[None,:];r=np.linspace(8,47,11)[:,None]
  edge=(1.5*np.cos(theta*16))*(r/47)**2
  fan=np.stack([(r+edge)*np.sin(theta),-121-4*np.cos(21*theta)+r*.013,976+(r+edge)*np.cos(theta)],-1)
  self.patch(fan,self.gold,b,wrap=False)
  for t in np.linspace(-1,1,9):
   self.cord([(0,-126,976),(46*sin(t),-126,976+46*cos(t))],1.5,self.darkgold,b)
  self.ball((0,-126,978),7,self.pale,b)
  for s in (-1,1):
   c='@drop'+str(s)
   self.cord([(s*33,-109,979),(s*35,-115,939),(s*42,-132,896)],[4,5,8.2],self.gold,c,10)
   self.ball((s*36,-116,947),(7,6,9),self.snow,c,10)
   for j in range(4):
    self.cord([(s*36,-119,941),(s*(36+j*3),-134,894+4*sin(j))],1.42,self.pearl,c)
 def hakama(self):
  b=self.mid
  def form(a,t,layer):
   # A straight front falls slightly below the knee. The pleated back is
   # independent of the two pale lining panels and their outside piping.
   interval=np.pi/14
   phase=a*28
   pleat=2/pi*np.arcsin(np.sin(phase))
   weight=fade(t,.04,.49)
   press=weight*(12*pleat if layer==0 else 2.2*np.sin(phase))
   border=0 if layer==0 else 11+5*layer
   x=(103+62*fade(t,0,.38)+21*t*t+press+border)*np.sin(a)
   y=(96+45*fade(t,0,.42)+13*t+press+border)*-np.cos(a)-8+14*t
   z=969-t*(464+9*np.cos(4*a)-22*np.cos(a)**2)
   if layer==0:z+=weight*(6*pleat+12*np.sin(2*a+.3))
   if layer==1:z+=t**6*(9*np.cos(2*a)+28*np.cos(5*a))
   if layer==2:z-=t**5*(16+29*np.cos(4*a))
   return np.stack([x,y,z],-1)
  def night(u,v):
   theta=28*(u*2*pi-pi)
   c=glaze(0x191622,0x544857,.39+.26*np.sin(theta-.56)+.16*fade(v,.49,1))
   c=glaze(c,0x716172,.52*line(v-.98,.003,.002))
   return c
  def floral(u,v):
   c=glaze(0xc2b5c9,0xfffaf5,.66+.27*np.cos(u*pi*6-v))
   for k in range(4):
    x=u-(.27+.33*(k%2));y=(v-.24-.21*k)*4.1
    c=flower(c,x,y,.238,k*.41,0xe2c7a0)
   c=glaze(c,0xb39771,line(u-.9,.009,.004))
   return c
  def apron(u,v):
   x=2*u-1
   c=glaze(0x201e27,0x483744,.4+.24*np.sin((u+.05)*10+v))
   c=glaze(c,0xc49c5d,line(np.abs(x)-.941,.016,.008))
   c=glaze(c,0xb18b56,line(v-.975,.005,.002))
   c=glaze(c,0xbf9142,line(np.abs(x)*.48+v-.412,.008,.005))
   c=glaze(c,0x211a25,fade(np.abs(x)*.48+v,.404,.386))
   return emblem(c,x*1.58,(v-.759)*9.1,1)
  t=np.linspace(0,1,29)[:,None]
  a=np.linspace(-pi,pi,225)[None,:]
  self.patch(form(a,t,0),ink(night,1088,384),b,tag='skirt')
  for s in [-1,1]:
   u=np.linspace(0,1,35)[None,:]
   a=s*(.164+.116*t+u*(.84-.42*t))+.076*t
   p=form(a,t,1)
   self.patch(p,ink(floral,258,653),b,wrap=False,tag='skirt')
   self.cord(p[:,-1],3.2,self.gold,b,tag='skirt',up=(0,1,0))
   self.cord(p[-1],2.2,self.ash,b,tag='skirt',up=(0,0,1))
  a=np.linspace(-1,1,52)[None,:]*(.51-.13*t+.086*t**3)+.079*t
  self.patch(form(a,t,2),ink(apron,294,720),b,wrap=False,tag='skirt')
 def sleeves(self):
  def weave(u,v):
   a=(u-.5)*tau
   light=.26+.15*fade(v,.7,.075)+.155*np.cos(6*a+v*4)
   c=glaze(0x1d1b29,0x655968,light)
   for j,s in enumerate([-1,1]):
    x=(u-(.245+.51*j))*6.7;y=(v-.759)*1.74
    c=flower(c,x,y,.426,.46*s,0xf4cb7d)
    c=flower(c,(u-.5-.134*s)*8.3,(v-.564)*2.3,.31,-.48*s,0xdfbf86)
   # Crescent of ivory below the embroidered fan. The lower hem opens
   # towards the viewer at the point where the wrist starts to turn.
   arc=.318+.035*np.cos(v*7)+.027*np.sin(v*4)
   hem=np.abs(u-.5)-arc
   c=glaze(c,0xc39461,line(hem,.014,.005))
   c=glaze(c,0xfff2da,fade(hem,.008,.023))
   c=glaze(c,0xc39461,line(v-.813,.008,.004))
   c=glaze(c,0xe5dfed,fade(v,.832,.845))
   c=glaze(c,0xc0b4ce,.39*fade(np.sin(u*11+3*v),-.8,.48)*fade(v,.838,.858))
   c=glaze(c,0xf7d690,line(v-.961,.012,.005))
   c=glaze(c,0x654646,line(v-.982,.003,.003))
   c=glaze(c,0xffedca,.9*line(v-.799,.029,.006))
   return c
  # Sleeve cloth is resampled in the shoulder/elbow frame after posing.
  t=np.linspace(0,1,35)[:,None]
  a=np.linspace(-pi,pi,101)[None,:]
  x=-144-314*t+0*a
  y=34+65*np.sin(a)+t*0
  z=1261+66*np.cos(a)+0*t
  self.patch(np.stack([x,y,z],-1),ink(weave,880,624),'R UpperArm',tag='furisode')
  # Rear half of the open sleeve hangs behind the sword shoulder.
  u=np.linspace(-1,1,32)[None,:];v=np.linspace(0,1,32)[:,None]
  x=117+u*(42+49*v)+41*v+11*v*np.sin(v*6)
  y=70+v*145+12*np.cos(u*4.4+v*3)+13*v*u
  z=1217-493*v+v**5*(30*u+8*np.sin(7*u))+.2*u
  p=np.stack([x,y,z],-1)
  chain=[('L UpperArm',1222),('Furisode_B_01',1183),('Furisode_B_02',1065),
     ('Furisode_B_03',961),('Furisode_B_04',858),('Furisode_B_05',751)]
  def silk(u,v):
   c=glaze(0x1a1728,0x403645,.44+.32*np.cos(u*tau*3+v*4))
   c=flower(c,u-.47,(v-.69)*2.81,.383,-.91)
   c=glaze(c,0xf4ece5,fade(v,.803,.818))
   return glaze(c,0xb99267,line(v-.817,.012,.005))
  self.patch(p,ink(silk,350,643),chain,wrap=False)
  for j in (0,-1):
   self.cord(p[:,j],2.9,self.pale,chain)
   tail=p[-1,j];self.cord([tail,tail+[6,21,-73],tail+[3,44,-118]],[5.2,4.3,6.1],self.pearl,'Furisode_B_05')
 def flowers(self):
  for i,(x,y,z,r) in enumerate([(77,-50,1510,14),(91,-41,1484,20),(107,-19,1457,14),(121,6,1437,17)]):
   for j in range(5):
    t=j*tau/5+.64*i
    pt=(x+r*.56*sin(t),y+4*sin(t),z+r*.57*cos(t))
    self.ball(pt,(r*.261,r*.179,r*.45),self.snow if j%2 else self.pearl,'Head',12,8,axes=basis(rot(-11,deg(t),22)))
   self.ball((x,y-4,z),r*.24,self.gold,'Head',10,7)

 def update(self,t,source):
  super().update(t,source)
  self.ahead=source*12.5;self.phase=phase=tau*t/9.84
  self.drag=clamp(TURN((self.ahead-2.3)%112)[3]-TURN(self.ahead)[3],-37,37)
  for s in (-1,1):
   self.pin('@drop'+str(s),'Spine',(s*33,-109,979),rot(-5+3*sin(phase*6+s),.53*self.drag+4*cos(phase*6+s),2*s))
  for key in self.a.keys:
   if key.name=='Eye_半闭':key.value+=.08*peak(self.ahead,63,3.81)
   if key.name=='Mouth_↑_Unagi':key.value+=.097*peak(self.ahead,95,7.1)
 def adjust(self,pts):
  a=self.a;phase=self.phase;spin=self.drag
  sleeve=self.tags['furisode'][0][0]
  P=np.array([asf(a.loc(a.key('R '+k))) for k in ('UpperArm','Forearm','Hand')])
  g=np.linspace(.161,1.73,35)[:,None]
  # The elbow rounds the top seam. Vertical gravity acts more strongly
  # toward the bottom of the sleeve than along the stitched brocade.
  d=.5*(g-1+np.sqrt((g-1)**2+.029))
  mid=P[0]+g*(P[1]-P[0])+d*(P[2]-2*P[1]+P[0])
  axis=unit3(np.gradient(mid,axis=0))
  side=unit3(np.cross((0,0,1),axis))
  up=unit3(np.cross(axis,side))
  u=np.linspace(0,1,35)[:,None];t=np.linspace(-pi,pi,101)[None,:]
  s=np.sin(t);c=np.cos(t)
  spread=(.049+.022*u+.007*np.sin(pi*u))
  fold=np.sin(3*t+3*u-.14*spin)+np.sin(5*t+5*u+phase*4)*.4
  drop=(.5-.5*c)**1.21
  rim=fade(u,.07,.71)*(.194+.094*np.sin(pi*u*.87)+.014*np.sin(4*phase-u))
  sway=(.016*np.sin(5*phase-3*u+t)+.0031*spin)*drop*fade(u,0,.88)
  p=mid[:,None]+side[:,None]*(s*(spread+.009*fold)*(1-.76*fade(u,.33,.94)*fade(drop,.021,.48)))[:,:,None]+up[:,None]*(c*spread)[:,:,None]
  p[:,:,2]-=rim*drop
  p[:,:,0]+=sway;p[:,:,1]+=.037*drop*u+.011*np.sin(phase*5-3*u)*drop
  p-=axis[:,None]*(drop*u*.123)[:,:,None]
  p[:,:,0]-=.020*drop*u
  p[:,:,2]-=.018*drop*u
  p[:,:,1]+=.007*drop*np.cos(6*t+phase*5)
  pts[sleeve]=p.reshape(-1,3)
  self.refold('furisode',pts)
  index=self.hanging
  root=asf(a.loc(a.key('Pelvis')))
  mat=a.matrix(a.key('Pelvis'))
  yaw=math.atan2(mat[1][0],mat[0][0])
  p=pts[index];x,y,z=self.rest[index].T
  wave=fade(z,.959,.486)
  rot=yaw+wave*(rad(spin)*.64+.046*sin(phase*5))
  h=p[:,2]
  legs=[]
  for c in 'RL':
   leg=np.array([asf(a.loc(a.key(c+' '+j))) for j in ['Foot','Calf','Thigh']])
   legs.append(np.array([np.interp(h,leg[:,2],leg[:,k]) for k in (0,1)]))
  cx,cy=.5*(legs[0]+legs[1]);dx,dy=.5*(legs[0]-legs[1])
  # Only bloom the fabric near a crossing knee. Keep the front fan crest
  # and the fine piping in registration as it goes from one side to the other.
  cs=np.cos(rot);sn=np.sin(rot)
  xx=x*cs-y*sn;yy=x*sn+y*cs
  nx=xx/np.hypot(xx,yy);ny=yy/np.hypot(xx,yy)
  radius=.084+np.abs(dx*nx+dy*ny)
  overlap=radius-(xx*nx+yy*ny)
  press=.5*(overlap+np.sqrt(overlap*overlap+.00035))
  targetX=cx+xx+nx*press+wave*.01*np.sin(4*phase)
  targetY=cy+yy+ny*press
  lock=fade(z,.946,.791)
  p[:,0]+=lock*(targetX-p[:,0]);p[:,1]+=lock*(targetY-p[:,1])
  p[:,2]+=wave*(.007*np.cos(5*phase+13*x)+.025*abs(rad(spin)))
  pts[index]=p
  self.refold('skirt',pts)
  # A hanging sleeve does not fall through the pleats in the resting pose.
  # Measure the outside of the moving hakama in the hips' horizontal frame.
  # The broad support from adjacent rows avoids imprinting each sharp pleat
  # onto the white silk. Folds and the looser cuff keep their own motion.
  inv=asf(mat.inverted())
  robe=transform(pts[index],inv)
  silk=transform(pts[sleeve],inv)
  dh=.012
  def height(v):return np.clip(np.rint((v[:,2]-.43)/dh).astype(int),0,58)
  side=np.full(59,.04)
  np.maximum.at(side,height(robe),-robe[:,0])
  side=np.maximum.reduce([np.roll(side,j) for j in range(-3,4)])
  side=np.convolve(np.pad(side,(2,2),mode='edge'),np.array([1,3,5,3,1])/13,'valid')
  x,y,z=silk.T
  edge=np.interp(z,.43+dh*np.arange(59),side)
  duty=fade(z,1.116,1.004)*fade(x,.021,-.062)*fade(np.abs(y+.016),.228,.107)
  distance=x+edge+.016
  extra=.5*(distance+np.sqrt(distance*distance+.0009))*duty
  silk[:,0]-=extra
  silk[:,2]+=.12*extra
  pts[sleeve]=transform(silk,asf(mat))
  self.refold('furisode',pts)
def garden_clock(t):
 u=t*12.5
 if u<11:
  t=u/11
  return (5*t+(.24*11-5)*t*(1-t)**2+(11-5)*(t-1)*t*t)/12.5
 if u>100:
  t=(u-100)/23
  return (94+18*t+(23-18)*t*(1-t)**2+(.24*23-18)*(t-1)*t*t)/12.5
 return (u-6)/12.5
def blossoms(a,t,cam):
 # The little spray over the near shoulder precedes the turn.
 u=t*12.5
 for j in range(7):
  h=j/6
  energy=peak(u,12.96+.68*h,1.39,1.24)
  if energy<.001:continue
  p=a.loc(a.key('R UpperArm'))+V((-.075+h*.273,-.16,.005+.288*h+.03*sin(h*9)))
  cam.light(p,.102,energy*.57,0xffcf75)
  cam.light(p,.074 if j%2 else .105,.96*energy,0xfffbe7,True,-1)

