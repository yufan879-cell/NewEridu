"""Wind-blown standard sewn to the moving pole, plus star transitions."""
from ornament import *

def smooth(x,a,b):
 z=np.clip((x-a)/(b-a),0,1)
 return z*z*(3-2*z)

# The three stars use physical proportions and the same anchors as their glints.
STARS=((.28,.234,.071,1.),(.405,.127,.039,.72),(.489,.086,.029,.54))
def orbit(x):
 return .485+.087*np.sin((x-.16)*9.35)

def night():
 # A near-black silk field. Keep the centre open for the white constellation.
 ny,nx=640,2048
 v,u=np.mgrid[0:ny,0:nx].astype('f');v/=ny-1;u/=nx-1
 rgb=np.empty((ny,nx,3),dtype='f')
 rgb[:]=[6,11,23]
 def paint(color,alpha):
  nonlocal rgb
  rgb+=np.clip(alpha,0,1)[:,:,None]*(np.array(color,dtype='f')-rgb)
 def brush(offset,width):
  return np.exp(-(offset/width)**2)
 edge=np.minimum(v,1-v)
 nightfall=smooth(u,.39,.91)
 paint((23,36,79),.68*nightfall+.49*brush(edge,.131))
 paint((34,63,155),.73*brush(edge,.062)+nightfall**2*.63)
 paint((83,105,224),.69*brush(edge,.022))
 paint((173,208,255),.92*brush(edge,.006))
 paint((36,47,105),.83*brush(edge-.014,.005))
 paint((121,145,231),.94*brush(edge-.032,.003))
 # Three wide, split, asymmetric points with narrow streamers in between.
 limit=(.776+.193*brush(v-.032,.15)+.119*brush(v-.348,.055)
        +.215*brush(v-.592,.169)+.179*brush(v-.967,.131)
        +.023*np.sin(v*36+2.21)+.008*np.cos(v*53))
 # Broad blue reflections, interwoven with cool and warm threads at the fly.
 row=v+.096*np.sin(8.6*u+v*4.1)+.044*np.cos(13*u-v*5.3)
 for i,(offset,width,shade,opacity) in enumerate([
   (.06,.036,(109,158,238),.92),(.136,.049,(31,28,100),.94),
   (.268,.079,(77,112,221),.87),(.302,.014,(146,239,255),.82),
   (.396,.041,(87,59,156),.96),(.434,.016,(255,155,235),.88),
   (.493,.089,(150,195,255),.79),(.576,.054,(113,160,247),.77),
   (.61,.061,(87,81,200),.78),(.786,.061,(16,31,93),.81),
   (.872,.064,(136,227,250),.75),(.912,.019,(207,216,255),.66)]):
  line=row-offset+.065*np.sin((u-.82)*11+offset*12)
  paint(shade,opacity*brush(line,width)*smooth(u,.43+.039*(i%5),.884))
 paint((97,162,255),.57*brush(v-.50,.183)*smooth(u,.52,.863))
 paint((237,153,246),.73*brush(row-.424,.028)*smooth(u,.513,.874))
 paint((101,228,255),.91*brush(row-.583,.038)*smooth(u,.54,.962))
 paint((164,197,255),.62*smooth(u-limit,-.067,.029))
 paint((219,242,255),.83*brush(u-limit,.007))
 # Faint constellations fade out before the wind-blown edge.
 rng=np.random.default_rng(473)
 for _ in range(91):
  x=rng.uniform(.056,.879);y=rng.uniform(.056,.942)
  j,k=round(y*ny),round(x*nx);s=np.s_[j-10:j+11,k-10:k+11]
  distance=((v[s]-y)**2+10.2*(u[s]-x)**2)**.5
  rgb[s]+=(brush(distance,rng.uniform(.001,.006))*rng.uniform(34,198))[:,:,None]
 trail=orbit(u)
 for x,r,_,_ in STARS:
  y=orbit(x)
  a=abs(u-x)*2.901;b=abs(v-y)
  d=np.sqrt(a*a+b*b)
  paint((49,122,255),.76*brush(d,r*.637))
  star=np.sqrt(a/(1.409*r))+np.sqrt(b/r)
  paint((160,225,255),1-smooth(star,.98,1.085))
  paint((250,255,255),1-smooth(star,.887,.983))
 paint((151,221,255),.67*brush(v-trail,.02)*brush(u-.356,.172))
 paint((251,255,255),smooth(u,.119,.251)*(1-smooth(u,.481,.594))*brush(v-trail,.009))
 pixels=np.empty((ny,nx,4),dtype=np.uint8)
 pixels[:,:,:3]=np.clip(rgb,0,255);opacity=1-smooth(u-limit,-.071,.026)*(.55+.41*nightfall)
 opacity*=1-.42*smooth(u,.732,1.0)
 pixels[:,:,3]=np.rint(255*opacity)
 ident=cpu.fabric(pixels.ctypes.data,nx,ny)
 if ident<0:raise RuntimeError('fabric not loaded')
 return ident


# Manual cue times on the 70 ms clock. The four deep rolls alternate
# with a higher recoil, with less carry as the two guests depart.
#   time, depth of curl, winding, droop at the hoist, lift at the tip
wind=Track([
 (0,.02,.52,.01,.03),(6,.22,.38,.26,.26),(9,.57,.24,.28,.25),
 (13,1,.52,.003,.12),(16,.88,.84,.12,-.02),(21,.26,.79,.29,.21),
 (25,.009,.71,.05,-.01),(30,.47,.87,.012,-.09),(34,.08,.59,.12,.17),
 (38,.51,.25,.19,.22),(41,.81,.44,.094,.14),(46,.04,.35,.066,.11),
 (51,.53,.62,.09,-.11),(55,.4,.51,.093,.12),(58,0,.09,.036,.041),
 (62,.05,.04,.13,.3),(65,.39,.04,.23,.2),(69,1,.51,.017,.1),
 (72,.86,.96,.04,.08),(76,.18,.79,.17,.27),(81,.065,.78,.1,.02),
 (85,.46,.63,.103,-.105),(90,.078,.56,.079,.23),(94,.46,.36,.28,.19),
 (98,.82,.46,.049,.07),(101,.62,.82,.073,.06),(104,.036,.61,.095,.12),
 (109,.47,.84,.041,-.05),(113,.14,.49,.066,.14),(116,0,.08,.034,.07),
 (120,.11,.012,.11,.23),(123,.47,.054,.224,.26),(126,.911,.42,.055,.085),
 (129,.76,.72,.085,.2),(133,.21,.92,.12,.22),(136,.037,.94,.128,.015),
 (141,.46,.65,.066,-.13),(146,.09,.68,.087,.14),(151,.47,.232,.193,.238),
 (155,.854,.38,.115,.07),(158,.41,.62,.14,.22),(161,.012,.34,.042,.12),
 (166,.49,.65,.064,-.025),(170,.13,.49,.052,.16),(173,.017,.04,.048,.09),
 (177,.089,.015,.15,.22),(180,.47,.037,.227,.25),(182,.982,.42,.058,.14),
 (185,.82,.86,.034,.082),(190,.26,.47,.081,.22),(195,0,.56,.083,.18),
 (200,.55,.947,.04,-.11),(205,.05,.61,.048,.15),(210,.02,.52,.01,.03)],loop=210)

class Flag:
 def __init__(self,pal):
  self.dye=pal
  n,m=192,48
  r,c=np.mgrid[0:m+1,0:n+1]
  u=c.astype('f')/n;v=r.astype('f')/m
  self.u=u;self.v=v
  k=(r[:-1,:-1]*(n+1)+c[:-1,:-1]).ravel()
  faces=np.concatenate((np.stack((k,k+1,k+n+1),1),np.stack((k+1,k+n+2,k+n+1),1)))
  uv=np.stack((u,1-v),2).reshape(-1,2)
  temp=np.zeros((uv.shape[0],3))
  self.g=Geometry(temp,temp,np.clip(uv,.0004,.9996),faces,[night()]*len(faces))
 def show(self,point,q,phase,cam):
  u=self.u;v=self.v
  ct=np.cos;st=np.sin
  # Smooth sparse cues on the loop (the source clock resolves 70 ms).
  beat=phase*210/tau
  def wind_at(t):return np.asarray(wind(t%210))
  gust=sum(weight*wind_at(beat+.51*i) for i,weight in zip(range(-4,5),(1,8,28,56,70,56,28,8,1)))/256
  dip,fold,bow,tail=gust
  # Move the gust along the warp. A fold takes about a beat to cross the fly.
  s=u+.033*st(phase*7-.94)*smooth(u,.102,.568)
  drive=phase*7+.54+.41*st(phase-.99)
  wave=drive-7.79*s+.44*st(phase*4-4.21*s)
  hem=phase*14-12.5*s+.53*st(phase*2)+.52*v
  gather=.5+.5*ct(drive-6*s+.63*st(phase*4))
  sweep=smooth(s,.483,.836)
  down=smooth(s,.35,.581)*(1-smooth(s,.568,.873))
  up=smooth(s,.573,.868)
  pitch=.227*st(wave-.19)*u**.45+.148*st(hem)*u
  pitch+=(.51*ct(wave-.39)*u**1.84+.398*st(wave+.45)*sweep)*(1-.72*dip)
  pitch+=dip*(.744*up-.815*down)+.295*tail*up
  bend=.144+.34*ct(wave-.66)*(.33+u)+.103*st(hem)+.33*st(phase*5-4*s)*u**1.81
  bend+=(1.124*fold+1.952*gather**2)*smooth(s,.281,.847)
  bend=1.461*np.tanh(bend/1.507)-(.34*dip+.201*gather)*up
  lean=.948*st(wave+.2)*u**1.41+.192*st(hem+.56)*u+dip*1.067*down
  def integrate(field):
   c=.5*(field[:,1:]+field[:,:-1])
   return np.hstack([np.zeros_like(c[:,:1]),np.cumsum(c,axis=1)*1.971/c.shape[1]])
  x=integrate(ct(bend)*ct(pitch))
  y=integrate(st(bend)*ct(pitch))
  z=integrate(st(pitch))
  y+=.432*smooth(u,0,.548)
  f=(.5-v)*.577*(1-.333*u**2)
  x+=.081-.564*f*st(pitch)*ct(.8*bend)+.011*u*st(12*u-phase*8+4*v)
  y+=f*st(lean)+.024*st(u*31-phase*11+v*3)*u
  z+=f*(.793*ct(lean)+.207)*(.651+.349*ct(pitch))+.034*u*st(19*u-phase*14+5*v)
  # A gust reaches the two corners at different times, opening the cuts
  # between the points rather than stretching the painted constellation.
  z+=.043*smooth(u,.641,1)*st(v*8.+phase*7-u*11.)
  # The pole tips into the group. Let the fly trail independently.
  ex,ey,ez=(q@V(axis) for axis in ((1,0,0),(0,1,0),(0,0,1)))
  z+=.047*smooth(u,0,.354)-.139*u-.083*dip*smooth(u,.392,.608)
  z-=.613*bow*smooth(u,.07,.441)*(1-smooth(u,.449,.925))
  z+=.445*tail*smooth(u,.471,.949)
  z+=smooth(u,0,.5)*(x*(.064-ex.z)-y*(ey.z+.087))
  z+=.038*smooth(u,0,.17)*(1.-smooth(u,.24,.448))
  z-=.144*smooth(u,.432,.973)
  # Ease the highest crest into depth without flattening the rest of the cloth.
  excess=point.z+point.y*.089+x*ex.z+y*(ey.z+.089)+z-2.689
  z-=.5*(excess+np.sqrt(excess**2+.049**2))*smooth(u,.41,.696)
  p=np.stack((x,y,z),2)
  if getattr(cam,'probe',False):
   vworld=transform(p.reshape(-1,3),asf(affine(point,q)))
   cam.standard=vworld.reshape(p.shape)
   xx=cam.width*.5+(vworld[:,0]-cam.cx)*cam.units
   yy=cam.ground-cam.units*(vworld[:,2]*cos(cam.angle)+vworld[:,1]*sin(cam.angle))
   cam.flagbounds=[float(x) for x in (xx.min(),yy.min(),cam.width-xx.max(),cam.height-yy.max())]
  du,dv=np.gradient(p,axis=(1,0))
  n=np.cross(du,dv)
  n/=np.maximum(.000001,np.linalg.norm(n,axis=2)[:,:,None])
  self.g.xyz=asf(p.reshape(-1,3))
  self.g.normals=asf(n.reshape(-1,3))
  self.g.show(affine(point,q))
  # Rings and two short woven ties close the gap to the physical shaft.
  ties=Details(self.dye)
  for height in (-.242,.231):
   ties.box((.056,.002,height),(.093,.019,.027),0x252e54)
   ties.box((.061,-.007,height),(.097,.007,.0058),0xb2bada)
   ties.crystal((.044,-.011,height),(.013,.007,.016),0xf0c978)
   ties.box((.004,0,height),(.032,.032,.04),0x838da7)
  ties.show(affine(point,q))
  for f0,_,r,d in STARS:
   v0=orbit(f0)
   pos=point+q@V(p[round(v0*(p.shape[0]-1)),round(f0*(p.shape[1]-1))])
   cam.light(pos-V((0,.021,0)),r*1.74,.36+.28*sin(phase*7+f0*8),0xa6deff,False)
   cam.light(pos-V((0,.021,0)),r,d*(.64+.32*sin(phase*7+f0*8)),0xf1ffff,True)
  for i in range(25):
   age=(phase/tau*(8+i%3)+.618*i)%1
   stg=sin(pi*age)**2
   v0=round((.5+.48*cos(2.71*i))*(p.shape[0]-1))
   pos=point+q@V(p[v0,round((.67+.189*age)*(p.shape[1]-1))])
   pos+=V((age*.22-.061,-.075,.16*sin(5.72*i)*age))
   fade=1-step(pos.z+pos.y*.089,2.507,2.655)
   fade*=1-step(pos.x,1.684,1.789)
   spark(cam,pos,.012+.013*(i%3==0),stg*.75*fade,0x7ba2ff,0xc3ebff)

def transit(a,camera,u,span,origin,height,down):
 """A moving blue edge, rising flecks and small stars. The wipe is evaluated
 inside the depth test of each triangle, before neighbouring actors render."""
 start,finish,fade,end=span
 a.skip=u<=start or u>=end
 off=u>fade
 k=pulse(u,start,finish,fade,end)
 a.appear=(k,height,(-1 if down else 1)*(-1 if off else 1))
 for m,n,back in ((start,finish,False),(fade,end,True)):
  dur=n-m
  age=(u-m)/dur
  if age<-.49 or age>1.71:continue
  x,y=origin
  sign=(-1 if down else 1)*(-1 if back else 1)
  for j in range(164):
   f=(j*.618033989)%1
   shift=(j*.3831578)%1
   birth=.18+.615*f+((j*.7362)%1-.5)*.57-.15
   local=(age-birth)/(.41+.54*shift)
   if not 0<local<1:continue
   strength=sin(local*pi)**2
   orbit=j*1.75+local*(1.62+.6*shift)
   r=.114+.158*shift+.17*(local if back else 1-local)
   z=height*(f if sign>0 else 1-f)
   z+=.24*local*local+.06*sin(j*3)-.04
   pos=V((x+r*sin(orbit),y+r*cos(orbit),z))
   if pos.z<-.065:continue
   radius=.012+.034*shift**2
   shade=0xf2feff if j%3 else 0xacc4ff
   camera.light(pos,radius*2.48,.45*strength,0x4e7dff,False)
   camera.light(pos,radius,.97*strength,shade,j%4!=0)
   if j%8==0:camera.beam(pos,pos+V((.026*cos(orbit),0,.128)),.0039,.71*strength,0xa9c7ff)
  peak=sin(pi*clamp(age))**1.25
  for j in range(11):
   z=height*((age if sign>0 else 1-age)+.24*cos(j*1.83))
   if -.011<z<height+.11:
    camera.light((x+.18*sin(j*2+4.4*age),y-.06,z),.246,.31*peak,0x4565ff,False)

