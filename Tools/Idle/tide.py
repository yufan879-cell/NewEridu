"""Seashade Pas Seul. Patterned on the supplied white-wing skeleton.
The upper wing, its surface contacts and the fingers remain articulated.
A second row of smaller feathers follows the belt in the opposite phase.
"""
from atelier import *
from teatime import seam_coords
from outing import SIDES,shells
def drop(t):
 return .071-.04*pulse(t,1.59,3.54,6.12,7.47)-.049*pulse(t,6.76,7.97,12.48,13.89)+.0045*sin(t*tau/16*6)

def pearl(u,v):
 # Pearlescent jacquard, with narrow cool piping along the bound edges.
 a=1.25*np.abs(u-.5)+.5*v
 c=glaze(0xc8c8ed,0xfffaf6,.55+.26*np.cos(a*17)+.085*np.cos(tau*79*u))
 return glaze(c,0xf1c6e8,.24*line(np.sin(3.24*tau*v+u*tau*6),.23,.04))
def ombre(u,v):
 distance=np.abs(np.sin(u*tau*8))
 c=glaze(0xc1a3e8,0xfae5fd,.24+.53*v+.13*np.cos((u*15+v*.09)*tau))
 c=glaze(c,0xd8edff,.54*fade(v,.68,1))
 return glaze(c,0xfff6ff,.45*line(distance,.03,.015))
def jewel(a,p,r,bone,q=None):
 R=basis(q or Q())
 a.ball(p,(r,r*.41,r*1.18),a.rim,bone,12,8,R)
 a.ball(asf(p)+R@asf([0,-.36*r,0]),(r*.69,r*.25,r*.85),a.blue,bone,12,8,R)
 a.ball(asf(p)+R@asf([-r*.17,-.61*r,r*.38]),r*.13,a.white,bone,9,6)

def plume(a,p,m,tip,w,mat,bone,tag):
 t=np.linspace(0,1,19)[:,None]
 path=arc(t[:,0],p,m,tip)
 a0=np.linspace(-pi,pi,19)[None,:]
 side=unit3(np.cross(unit3(np.gradient(path,axis=0)),asf([0,1,0])))
 front=unit3(np.cross(side,np.gradient(path,axis=0)))
 h=(.096*(1-t)+np.sin(t*pi)**.69)*(1.1-.33*t)
 notch=1-.12*np.exp(-((t-.61)*22)**2)*(np.sin(a0)>0)
 v=path[:,None]+(w*h*np.sin(a0)*notch)[:,:,None]*side[:,None]
 v+=w*(.28*h*np.cos(a0)+.092*np.abs(np.sin(a0)))[:,:,None]*front[:,None]
 a.patch(v,mat,bone,tag=tag)
 a.cord(path+front*(.2*w*h),1.29,a.gray,bone,6,tag=tag)
class Tide(Atelier):
 def __init__(self,a):
  super().__init__(a);a.seashade=True
  self.period=16
  self.white=self.c(0xfffffb);self.gray=self.c(0xc1c8de)
  self.pearl=self.c(0xe7ecfd);self.rim=self.c(0xbac9de,5)
  self.sky=self.c(0xa6e5f3,5);self.blue=self.c(0x4d9bc9,5)
  self.pink=self.c(0xd49ae6);self.lilac=self.c(0xe9c6fa)
  self.skin=self.c(0xffdfd3,0);self.satin=ink(pearl,768,768)
  self.mauve=self.c(0xa98dc8);self.sheer=ink(ombre,1152,768)
  self.fit();self.gloves();self.halter();self.layers();self.pair();self.sandals();self.finish()
  self.panels=np.concatenate([np.arange(i.start,i.stop)
   for tag in ('flounce','binding') for i,_,_ in self.tags[tag]])
 def fit(self):
  a=self.a
  top=Cut(a,'Remielle_Origin_Body_1')
  top.keep(0,1,2)
  # Keep the original facial/neck weld, shoulders, hand topology and
  # the fitted foundation. Replace the sleeves, tails and high collar.
  ids=[7,8,17,18,20,21,25,26,27,28,29,30,37,38,48,49,51,52,53,54,57,58,59,60,67,68,79,81,83,84,95,96]
  visible=(top.id==0)&np.isin(top.raw,ids)
  top.mat[(top.id==0)&~visible]=-1
  top.mat[visible&(top.z<1403)]=self.skin
  top.mat[visible&(top.z<1285)&(top.ax<114)]=self.white
  top.mat[visible&np.isin(top.raw,[7,8])]=self.satin
  seam_coords(top,visible&np.isin(top.raw,[7,8]),lambda x,y,z:(.5+x/273,.2+(z-1160)/160))
  body=Cut(a,'Remielle_Origin_Body_2')
  body.keep(0,3,4,5,10,11)
  body.mat[body.id==0]=self.skin
  body.mat[np.isin(body.raw,[12,13,22,23,50,51,57,58])&(body.id==0)]=self.rim
  body.mat[(body.id==0)&(body.z<58)&(body.y>22)]=self.pearl
  body.mat[(body.id==0)&(body.z>797)]=self.lilac
  body.colors(self.satin,3,4,5,10,11)
  body.colors(self.rim,10,11)
  self.armtop=top
 def gloves(self):
  for s,c in SIDES:
   u=c+' UpperArm';f=c+' Forearm';w=c+' Hand'
   p=self.point(u)
   e=self.point(f);r=self.point(w)
   # A single continuous surface at the elbow. Stitch the two centre
   # rings with shared elbow helpers and follow the wrist roll below it.
   bend=(e-p)/np.linalg.norm(e-p)
   axis=frame(e-p,(0,-1,0))
   tip=frame(r-e,(0,-1,0))
   angles=np.linspace(-pi,pi,41,dtype='f')[None,:]
   guide=asf([-8,9,26,47,64,81,101,121,151,178,192,205,215,221,228,235,245,258,285,313,343,376,397,414,427,434,442,450,459])
   radii=asf([30,37,38,36,34,33,32,31,30,29,28,26,26,26,26,27,27,28,29,28,25,21,19,18,18,18,18,19,19])
   elbow=np.linalg.norm(e-p)
   path=p+np.minimum(guide,elbow)[:,None]*bend+np.maximum(guide-elbow,0)[:,None]*tip[:,2]
   basis3=axis+(tip-axis)*fade(guide,185,263)[:,None,None]
   xyz=path[:,None]+(basis3[:,None,:,0]*np.sin(angles)[:,:,None]-basis3[:,None,:,1]*np.cos(angles)[:,:,None])*radii[:,None,None]
   bones=[(u,183),('Skn_'+c+'_Elbow01',208),('Skn_'+c+'_Elbow02',229),(f,252),('Skn_'+c+'_ForeArm_Twist02',303),('Skn_'+c+'_ForeArm_Twist03',391),(w,443)]
   bones=[(k,j) for k,j in bones if self.bind(k) in self.a.pos]
   self.patch(xyz,self.skin,bones,guide=guide[:,None],tag='arm'+c)
   self.ball(p+[s*6,-1,-8],(38,38,35),self.skin,u,24,15,axis)
   if s==1:
    self.limb(u,f,[(40,37,38),(44,38,39),(55,38,39),(61,38,38),(69,37,37),(73,36,35)],shells([self.rim,self.satin,self.blue,self.satin,self.rim]),N=44)
    jewel(self,p+axis@asf([0,38,58]),11,u)
    self.bow(p+axis@asf([28,19,50]),.67,self.lilac,self.blue,u,rot(4,-16,52),tails=68)
   for j in range(3):
    at=191-8*j;rad=23+2.1*j
    self.limb(f,w,[(at-2,rad,rad),(at,rad+.9,rad+.9),(at+3,rad,rad)],self.rim if j!=1 else self.sky,
      [('Skn_'+c+'_ForeArm_Twist03',153),(w,221)] if 'Skn_'+c+'_ForeArm_Twist03' in self.a.pos else f,N=32)
   jewel(self,r+tip@asf([0,21,-23]),6.3,w)
 def halter(self):
  b='Spine2';pin=[('Pelvis',945),('Spine',993),('Spine1',1065),('Spine2',1158)]
  # Tailored waist and bodice are opaque. The outer drape spirals around
  # a higher inner panel, overlapping at the crystal on the left hip.
  rows=[(914,0,19,162,118),(951,0,14,151,122),(979,0,10,141,108),(1011,0,8,123,99),(1043,0,4,102,86),(1074,0,4,92,83),(1110,0,4,88,82),(1132,0,4,92,86),(1159,0,4,99,92),(1182,0,3,102,96),(1235,0,5,101,91),(1260,0,11,100,88),(1296,0,23,89,81),(1322,0,32,81,62),(1356,0,33,33,35)]
  self.lathe(rows,self.satin,pin,N=76,warp=lambda a,x,y,z:(x,y-(15+6*np.cos(a*4))*fade(z,1140,1222)*fade(z,1347,1282)*np.clip(np.cos(a),0,1)**3,z),tag='gown')
  self.lathe([(1080,0,3,96,87),(1089,0,3,97,89),(1108,0,3,94,87),(1114,0,4,94,88),(1130,0,4,97,90)],shells([self.rim,self.satin,self.sky,self.rim]),pin,N=52)
  self.lathe([(1333,0,32,46,48),(1338,0,32,47,48),(1346,0,35,48,45),(1351,0,35,47,44)],shells([self.rim,self.white,self.sky]),b)
  for s in (-1,1):
   edge=asf([(s*19,-28,1345),(s*45,-64,1316),(s*74,-95,1283),(s*98,-103,1253),(s*102,-103,1205),(s*80,-116,1176),(s*43,-106,1153),(0,-90,1110)])
   self.cord(edge,4.7,self.lilac,b,9)
   self.cord(edge+asf([3*s,-2,0]),1.8,self.rim,b,8)
   edge2=asf([(s*4,-32,1335),(s*17,-62,1302),(s*28,-100,1272),(s*30,-128,1234),(s*23,-131,1210),(s*17,-119,1184),(0,-99,1150)])
   self.cord(edge2,4.2,self.white,b)
   self.cord(edge2+asf([4*s,-3,0]),1.8,self.pink,b)
   jewel(self,edge[2],10,b)
   self.cord([(s*14,-82,1107),(s*64,-56,1081),(s*99,-23,1049),(s*109,3,1025)],5.2,self.sky,pin)
   self.cord([(s*18,-90,1108),(s*42,-79,1044),(s*81,-68,987),(s*130,-54,928)],6.6,self.gray,pin)
   self.cord([(s*24,-92,1108),(s*48,-78,1044),(s*87,-68,987),(s*139,-54,928)],4,self.lilac,pin)
  self.bow((0,-37,1332),.87,self.white,self.blue,b,rot(0,0,0),tails=21)
  jewel(self,(0,-42,1331),11,b)
  badge(self,(0,-100,1112),26,self.rim,self.lilac,self.sky,b,count=4)
  jewel(self,(0,-106,1113),11,b)
  # Pearl hair clasp and two long separate tails.
  self.bow((0,168,1497),2.37,self.pearl,self.sky,'Head',rot(0,-8,180),tails=77)
  jewel(self,(0,182,1503),22,'Head',rot(0,0,180))

 def layers(self):
  pin=[('@flare',799),('Pelvis',918),('Spine',989)]
  def scallop(a,x,y,z):
   edge=fade(z,950,777)
   r=1+edge*(.059*np.sin(a*8)+.021*np.cos(a*16))
   return x*r,y*r,z+edge*(31*np.sin(a-.31)+11*np.sin(a*8+.61))
  self.lathe([(737,0,6,194,166),(745,0,8,196,166),(766,0,10,194,166),(825,0,14,189,154),(883,0,14,178,138),(919,0,15,173,132),(947,0,15,165,127)],shells([self.lilac,self.sheer,self.sheer,self.sheer,self.sheer,self.sheer]),pin,104,scallop,tag='flounce')
  def petal(a,x,y,z):
   edge=fade(z,922,805)
   r=1+edge*(.046*np.sin(a*7)+.019*np.cos(a*14))
   return x*r,y*r,z+edge*(42*np.sin(a-.48)+11*np.sin(a*7-.6)+14*np.cos(a*2))
  self.lathe([(799,0,12,210,171),(805,0,12,211,172),(843,0,12,201,165),(893,0,13,191,152),(919,0,14,178,135),(942,0,14,169,130),(952,0,14,154,121)],shells([self.gray,self.sheer,self.sheer,self.sheer,self.satin,self.rim]),pin,104,petal,tag='flounce')
  # The left overlap is a separate asymmetric scallop. The blue piping
  # travels around the outer edge, below the chain of pearls.
  u=np.linspace(-1.93,2.1,82)[None,:];v=np.linspace(0,1,12)[:,None]
  drift=.21*(1-v)**1.4
  r=1+(1-v)*(.051*np.sin(7*u+drift)+.024*np.cos(14*u))
  x=(216-44*v)*r*np.sin(u+drift);y=10-(179-45*v)*r*np.cos(u+drift)
  z=942-(1-v)*(72-36*np.sin(u+.057)-14*np.cos(6*u)+8*np.sin(2*u))
  o=asf(np.stack((x,y,z),axis=-1))
  self.patch(o,self.sheer,pin,wrap=False,tag='flounce')
  self.cord(o[0],2.8,self.pearl,pin,7,up=(0,0,1),tag='binding')
  self.sash(pin)
  # The long skirt tails may pass behind the secondaries. Their tips
  # swing in opposite directions after a change of foot.
  for s,l in SIDES:
   t=np.linspace(0,1,35)[:,None]
   a=np.linspace(-1,1,9)[None,:]
   v=118+283*t**1.35+41*np.sin(9*t+.23*s)
   w=(1-t**2.32)*(86+16*np.sin(6*t))
   twist=.65+4.51*t+.14*s
   path=np.stack([s*(v+w*np.cos(twist)*a),104+173*t+w*np.sin(twist)*a-8*np.cos(a*3),925-625*t+13*np.sin(a*3)+26*a*np.cos(t*9)],2)
   self.patch(path,self.sheer,[('Pelvis',.01),('@train'+l,.35),('@tip'+l,.91)],wrap=False,guide=t,tag='chiffon')
   self.cord(path[:,0,:],2.7,self.lilac,[('Pelvis',904),('@train'+l,714),('@tip'+l,361)],tag='edge')
 def sash(self,pin):
  # Strand follows the bias seam at the hips. The offset of the knot is
  # measured along its local normal so the left loop clears the overlap.
  t=np.linspace(-1.65,1.64,37)
  settle=fade(abs(t),.49,1.62)
  strand=np.stack(((186-23*settle)*np.sin(t),12-(148-14*settle)*np.cos(t),942-19*np.cos(t-.64)-3*settle),axis=-1)
  self.cord(strand,2.25,self.mauve,pin,8,tag='sash',up=(0,0,1))
  for j,(p,a) in enumerate(zip(strand,t)):
   axis=basis(rot(0,0,a*180/pi))
   self.ball(p,7.5,self.rim if j%5 else self.gray,pin,10,7,axis,tag='sash')
   self.ball(p+axis@asf([-1,-3.2,1.4]),5.9,self.white if j%5 else self.pearl,pin,10,6,axis,tag='sash')
  p=asf((92,-131,918))
  knot=rot(-6,11,24)
  R=basis(knot)
  silk=self.c(0xb0a2e7)
  self.bow(p,2.03,silk,self.gray,'Pelvis',knot,tag='sash')
  # Split tails bend over the top fold. The two hems separate on the
  # return and move on the flounce rig with a slightly different weight.
  u=np.linspace(0,1,13)[:,None];v=np.linspace(-1,1,13)[None,:]
  for s in (-1,1):
   x=s*(4+24*u+7*u**2)+(13+9*u)*v
   z=-6-(84-12*s)*u+u**5*(8-11*v**2+s*5*v)
   y=-4-19*np.sin(u*2.21)-11*u-3.7*np.sin(v*4.5+1.7*u)
   ribbon=p+np.stack((x,y,z),axis=-1)@R.T
   self.patch(ribbon,silk if s>0 else self.sheer,pin,wrap=False,tag='binding')
   for edge in [ribbon[-1],ribbon[:,0],ribbon[:,-1]]:
    self.cord(edge,1.42,self.pearl,pin,6,tag='binding')
  for k in range(6):
   a=k*tau/6;dx,dz=sin(a),cos(a)
   self.ball(p+R@asf([11*dx,-14,11*dz]),(5.1,4.2,9.8),self.satin,'Pelvis',11,8,R@basis(rot(0,a*180/pi,0)),tag='sash')
  self.ball(p+R@asf([0,-17,0]),(9,7,10),self.sky,'Pelvis',14,9,R,tag='sash')
  self.ball(p+R@asf([-2,-23,3]),2.9,self.white,'Pelvis',8,5,R,tag='sash')
 def pair(self):
  for s,l in SIDES:
   bone='@lower'+l
   for j in range(6):
    k=j/5
    base=(s*(66+150*k),109+15*k,993-42*k)
    end=(s*(123+435*k),242+117*k,800+62*k-58*sin(2.7*k))
    mid=(s*(121+249*k),155+93*k,897-9*k)
    plume(self,base,mid,end,28+13*k,self.satin if j%2 else self.pearl,bone,'winglets')
   for j in range(5):
    k=j/4
    plume(self,(s*(84+110*k),109,989-24*k),(s*(126+188*k),129,929-32*k),
     (s*(204+225*k),217,896-74*k),27+6*k,self.white,bone,'winglets')
   plume(self,(s*47,137,999),(s*279,159,932),(s*460,331,904),30,self.satin,bone,'winglets')
 def sandals(self):
  for s,c in SIDES:
   f=c+' Foot';b=c+' Calf'
   # Keep the foot and toe bearing points of the imported rig. The shoe
   # consists of a thin metallic sole, straps, a crystal and a tapered heel.
   self.lathe([(-46,112*s,-36,32,50),(-40,112*s,-35,36,58),(-33,112*s,-35,37,58),(-28,112*s,-34,35,57)],shells([self.rim,self.white,self.sky]),f,N=40)
   self.lathe([(-46,113*s,79,6,11),(-39,113*s,79,7,12),(12,113*s,69,13,18),(42,113*s,60,25,31)],shells([self.rim,self.pearl,self.gray]),f,N=36)
   for g in (-1,1):
    self.cord([(s*112+g*30,-49,-25),(s*112+g*26,-39,1),(s*112,-14,24),(s*112-g*26,6,48),(s*112-g*32,36,73)],4.35,self.rim,f)
    self.cord([(s*112+g*33,34,61),(s*112+g*27,17,97),(s*112,1,128),(s*112-g*28,29,157),(s*112-g*24,55,172)],4.37,self.pearl,[(f,81),(b,141)])
   self.lathe([(126,113*s,39,35,41),(131,113*s,39,36,42),(137,113*s,40,34,40)],shells([self.rim,self.lilac]),b)
   self.bow((112*s,-56,-7),1.02,self.sky,self.white,f,rot(-27,0,3))
   jewel(self,(112*s,-60,-7),9,f)
   jewel(self,(112*s,-1,130),6.3,b)
 def update(self,t,source):
  super().update(t,source)
  phase=t*tau/16
  spin,nod,push,heave,gust,cant=self.a.follow[self.a.filter_frame] if getattr(self.a,'flow',None) is not None else [0]*6
  self.pin('@flare','Pelvis',(0,0,931),rot(2.5+heave*.2+1.9*sin(phase*7),2.41*cos(phase*6)+.36*push,.42*gust))
  for s,l in SIDES:
   self.pin('@lower'+l,'Pelvis',(s*69,119,979),rot(4.2*sin(phase*6+s)+6.2*peak(t,6.39,.54,.54)+3.9,
     s*(11+.36*heave+7.8*cos(phase*6+.5*s)+4.64*peak(t,12.48,.7,.7)),s*(.49*gust+4.3*sin(phase*7+s))))
   self.pin('@train'+l,'Pelvis',(s*129,111,928),rot(7+heave*.62+4.73*cos(phase*7-.41*s),3.44*sin(phase*7-.82*s)+.55*push,.51*gust))
   self.pin('@tip'+l,'@train'+l,(s*210,177,673),rot(2.6+5.7*sin(phase*6-.79*s),.56*push+4.66*cos(phase*7-.59*s),.71*gust))
 def adjust(self,v):
  # Carry all three layers and the bound overlap over the moving thigh.
  # The upper seam remains attached to the waist when the hips turn.
  root=self.a.matrix(self.a.key('Pelvis'))
  inv=root.inverted()
  q=transform(v[self.panels],asf(inv))
  clear_thighs(self.a,inv,q,self.rest[self.panels],.760,.010,.936)
  v[self.panels]=transform(q,asf(root))
  for k in ('armL','armR','chiffon','flounce','binding'):self.refold(k,v)
def layout(k,aa):
 from remielle import prepare,remielle
 a=Actor('Remielle',loadScene())
 camera=Camera(1472,1280,552,1188,5.32,0,k,aa)
 suit=Tide(a)
 prepare(a,camera,False)
 def pose(t):
  remielle(a,t,camera,False)
  suit.update(t,t)
 return 800,50,camera,[a],pose

