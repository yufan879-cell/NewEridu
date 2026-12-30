"""Travelling footwork and panel motion for the long sword sequence."""
from stage import *
from rig import foot
from pleats import smooth,positive

# A leading left foot, a small right step behind it, and a change
# of weight. Use actual pauses between steps, even under the flare.
RIGHT=Track([
 (0,-.042,-.071,-9,0,0,0),(157.4,-.042,-.071,-9,0,0,0),
 (159.4,-.038,-.074,-6,.003,5,-2),(161,-.024,-.046,-4,.009,8,-3),
 (163,.002,.02,-5,.016,14,-3),(164.8,.064,.072,-6,.025,17,1),
 (166.3,.113,.078,-1,.011,13,3),(168,.136,.061,2,.003,4,1),
 (169,.136,.061,2,0,0,0),(210.95,.136,.061,2,0,0,0),
 (212.24,.124,.058,1,.002,4,-1),(213.34,.062,.033,-4,.014,9,-5),
 (214.5,-.046,-.034,-12,.025,11,-6),(215.63,-.117,-.139,-20,.009,7,-3),
 (217.25,-.145,-.176,-22,0,0,0),(269.6,-.145,-.176,-22,0,0,0),
 (271.7,-.162,-.165,-24,.002,2,2),(273.63,-.281,-.121,-27,.019,10,7),
 (274.97,-.289,-.095,-25,.037,17,9),(276.1,-.238,-.041,-17,.047,25,8),
 (277.41,-.168,-.043,-8,.034,19,2),(278.51,-.088,-.067,-1,.017,16,-1),
 (280,-.058,-.083,1,.003,4,0),(281.72,-.047,-.081,-4,0,0,0),
 (285.5,-.042,-.071,-9,0,0,0),(311,-.042,-.071,-9,0,0,0)],loop=311)
LEFT=Track([
 (0,.076,.091,7,0,0,0),(150.25,.076,.091,7,0,0,0),
 (151.7,.081,.087,9,.002,5,1.2),(152.94,.107,.033,12,.032,12,4),
 (154,.145,-.098,13,.028,7,4),(155.42,.179,-.171,12,.003,-3,1),
 (156.4,.179,-.177,12,0,0,0),(215.8,.179,-.177,12,0,0,0),
 (217.3,.167,-.157,10,.003,5,2),(218.4,.135,-.071,4,.022,13,4),
 (220,.094,.001,-4,.021,13,2),(221.42,.071,.034,-5,.006,7,1),
 (223.8,.065,.04,-5,0,0,0),(226,.065,.04,-5,0,0,0),
 (228.3,.079,.042,-1,.008,11,4),(230.8,.112,.036,4,.011,8,2),
 (233.3,.122,.032,6,0,0,0),(265.7,.122,.032,6,0,0,0),
 (267.4,.107,.037,8,.009,7,2),(269.4,.051,.041,12,.018,16,3),
 (271.37,.015,.108,13,.009,10,1),(273.1,.014,.127,10,0,0,0),
 (282,.014,.127,10,0,0,0),(283.7,.031,.129,13,.019,16,4),
 (285.4,.064,.074,11,.022,12,2),(287.31,.076,.091,7,.001,3,0),
 (288.4,.076,.091,7,0,0,0),(311,.076,.091,7,0,0,0)],loop=311)
# Pelvis centre in stage coordinates, with the change in direction
# anticipated by the hip line. Keep the head free to counter-rotate.
WEIGHT=Track([
 (0,0,0),(149,0,0),(153,.018,-.023),(156.6,.057,-.052),
 (161.2,.111,-.063),(166.9,.141,-.057),(171.5,.153,-.056),
 (176.7,.144,-.057),(195,.14,-.054),(205,.136,-.048),
 (211.4,.129,-.05),(214.7,.048,-.059),(218.2,-.036,-.071),
 (221.7,-.066,-.07),(228,-.041,-.072),(233,-.019,-.069),
 (243,.002,-.072),(253,-.015,-.077),(259,-.034,-.072),(266,-.053,-.073),
 (271.9,-.116,-.068),(274.5,-.094,-.046),(277.24,-.048,-.034),
 (280.2,-.039,-.032),(284.1,-.028,-.013),(288.85,0,0),(311,0,0)],loop=311)

def stance(u):
 return (foot(*RIGHT(u)),foot(*LEFT(u)))

# The leading and trailing hems do not reverse simultaneously. Airflow
# below the knee trails the motion at the hip by a few exposures.
HEM=Track([
 (0,-.014),(14,.038),(31,-.023),(47,.031),(64,-.011),(83,.042),
 (99,-.026),(115,.038),(134,-.017),(149,.001),(154,-.033),
 (157,.012),(161,.061),(163,.102),(166,-.098),(168,-.157),(170,.086),
 (173,.184),(176,.132),(182,.082),(189,.025),(201,.043),(208,.082),
 (212,-.036),(216,.119),(219,.206),(222,.124),(226,-.053),(230,-.199),
 (233,-.131),(236,.046),(240,.097),(243,-.089),(247,.078),
 (250,.027),(254,-.247),(258,-.041),(261,.149),(264,-.066),(268,.138),
 (271,.037),(275,.119),(278,-.099),(282,.031),(286,.068),
 (291,-.051),(296,.025),(304,.01),(311,-.014)],loop=311)

# The narrow front train catches the breeze twice. Trace the centre
# of the hem, the belly of the curve and the returning fold separately.
# At the two reversals the hem is still travelling towards the old side.
SILK=Track([
 (195,.031,.002,.005),(204,.092,.012,.004),(210,.029,.032,.008),
 (212,-.043,.057,-.029),(214,-.014,.128,-.061),(216,.079,.105,-.028),
 (218,.226,.008,.002),(220,.169,-.042,-.013),(222,.106,-.028,-.004),
 (225,-.068,-.006,.006),(228,-.152,.004,.012),(230,-.169,.021,.001),
 (232,-.184,.022,.007),(234,-.143,-.023,.029),(235.8,-.053,-.039,.029),
 (238,-.076,.131,-.069),(239.5,-.155,.066,-.035),(242,-.059,-.021,.019),
 (244,.038,.005,.022),(246,.098,-.007,.012),(250,.028,-.009,.006)])
class Panels:
 """Support both cloth layers over the posed thighs. Re-use the original
 hem pattern, seams and material. Estimate a smooth contact envelope in
 local height slices, preserving the bend on the trailing edge."""
 def __init__(self,a):
  self.a=a
  self.data={}
  for obj in a.mesh:
   if 'Zhenzhen_Body' not in obj.name:continue
   bind=transform(array(obj.data.vertices,'co'),asf(obj.matrix_world))
   group=[g.name for g in obj.vertex_groups]
   patches=[]
   for name,side in [('F',-1),('B',1)]:
    sel=[s.startswith('Skn_'+name+'_') and 'Cheongsam' in s for s in group]
    weights=asf([sum(z.weight for z in v.groups if sel[z.group]) for v in obj.data.vertices])
    idx=np.flatnonzero(weights>.005)
    if not idx.size:continue
    p=bind[idx]
    pin=smooth(weights[idx],.02,.68)*smooth(p[:,2],.953,.846)
    patches.append((side,idx,p,pin))
   if patches:self.data[obj]=bind,patches
 def prepare(self,u,b,flow):
  a=self.a
  self.waist=asf(a.loc(a.key('Pelvis')))
  self.yaw=rad(b.yaw)
  self.walk=flow
  self.u=u
  self.split=peak(u,273.3,5.71,6.24)
  self.phase=tau*u/311
  self.centers={}
  for s in (-1,1):
   times=u+np.linspace(2.6,-1.24,15)-(1.27 if s>0 else 0.)
   self.centers[s]=np.array([HEM(v%311)[0] for v in times])
  self.legs=[]
  for sign,c in ((-1,'R'),(1,'L')):
   joints=[asf(a.loc(a.key(c+' '+n))) for n in ['Thigh','Calf','Foot']]
   self.legs.append(joints)
 def adjust(self,o,points):
  if o not in self.data:return points
  for side,index,b,weight in self.data[o][1]:
   front=side<0
   x,y,z=b.T
   q=points[index]
   h=np.clip((.924-z)/.685,0,1)
   sway=np.interp(h*14,np.arange(15),self.centers[side])
   phase=self.phase*16-4.9*h+1.2*side
   amount=h*(.88+.15*h)
   drift=amount*(sway*(1.0 if front else .88)+.017*np.sin(phase))
   # Retain the embroidered border at the same distance from the seam.
   qz=(self.waist[2]+z-self.a.pos[self.a.key('Pelvis')].z
      +h*(.019+1.45*sway**2+.013*np.cos(phase))+.109*x*np.sin(phase))
   theta=self.yaw*(.78-.31*h)-.61*h*sway+.142*h*np.sin(phase)
   # The S-curve must shorten in projection as its lateral excursion
   # grows. Integrate the vertical part of an inextensible strip; turn
   # the embroidered border with its tangent, not around a fixed axis.
   use=pulse(self.u,197,207,244,249.5)*(1 if front else .55)
   x1=x.copy()
   if use>0:
    tip,belly,fold=SILK(self.u-(.92 if not front else 0.))
    r=np.linspace(0.,1.,65)
    d=(tip+pi*belly*np.cos(pi*r)+tau*fold*np.cos(tau*r))/.696
    d=.878*np.tanh(d/.878)
    def integral(v):
     return np.interp(h,r,np.r_[0,.696/64*np.cumsum(.5*(v[1:]+v[:-1]))])
    run=integral(d)
    fall=integral(1-np.sqrt(1-d*d))
    drift+=(run+.013*h*np.sin(phase)-drift)*use
    shear=np.interp(h,r,d)
    qz+=use*(fall-h*(.012+1.45*sway**2)+x*shear)
    x1*=1-use*(1-np.sqrt(1-shear*shear))
    theta+=use*.11*h*np.sin(phase)
   sn,cs=np.sin(theta),np.cos(theta)
   qx=self.waist[0]-sn*(.098*side)+cs*x1+drift
   qy=self.waist[1]+cs*y+sn*x+side*(.012+.051*h+.021*h*np.cos(phase))
   qy+=side*(.009+.012*h)*np.cos(x*39)+.0038*np.cos(x*109+phase)
   for hip,knee,ankle in self.legs:
    a=np.clip((hip[2]-qz)/(hip[2]-knee[2]),0,1)
    c=np.clip((knee[2]-qz)/(knee[2]-ankle[2]),0,1)
    dx=hip[0]+(knee[0]-hip[0])*a+(ankle[0]-knee[0])*c-qx
    mid=hip[1]+(knee[1]-hip[1])*a+(ankle[1]-knee[1])*c
    radius=.092-.033*smooth(a,.12,.93)+.004*np.sin(c*6.4)
    width=radius+.019+.024*h
    # This smooth maximum bows the panel forwards before a raised
    # thigh can touch it. Avoid hard edges when the legs cross.
    extent=radius-.29*dx*dx/width
    qy+=side*positive(extent+.014+(.032*self.split if side>0 else 0)-(qy-mid)*side,.018)
   target=np.column_stack([qx,qy,qz])
   q+=(target-q)*weight[:,None]
   points[index]=q
  return points
 def __call__(self,o,g):
  if o not in self.data:return
  p=np.zeros_like(self.data[o][0])
  p[g.ids]=transform(g.xyz,asf(o.matrix_world))
  result=self.adjust(o,p)
  g.xyz=asf(transform(result,asf(o.matrix_world.inverted()))[g.ids])

