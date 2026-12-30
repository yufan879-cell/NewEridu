"""Cyclic motion conditioning. No images are blended. All channels here act on
pose parameters before skin evaluation. Times in this module are seconds.
"""
import numpy as np
from math import pi,tau,exp,sin,cos,sqrt
from mathutils import Quaternion as Q, Vector as V

class Timing:
 def __init__(self,length,rate=100):
  self.count=n=round(rate*length);self.rate=n/length
  self.t=np.arange(n,dtype='d')/self.rate
 def average(self,x,sigma=.034,lag=0):
  """An acyclic filter would ease in and stop at the loop. Work on the
  circle instead. 'lag' denotes the shift of the centre of mass in seconds."""
  half=max(1,int(np.ceil(sigma*self.rate*3.4)))
  mid=round(lag*self.rate)
  j=np.arange(mid-half,mid+half+1)
  h=np.exp(-.5*((j/self.rate-lag)/sigma)**2)
  return sum(float(z)*np.roll(x,int(i),axis=0) for i,z in zip(j,h/h.sum()))
 def spring(self,target,freq=3.3,damping=.6):
  """Closed-form frequency response of a second-order driven oscillator.
  Its steady-state solution is position AND velocity continuous at t=0."""
  w=np.fft.rfftfreq(self.count,d=1/self.rate)/freq
  response=1/(1-w**2+2j*damping*w)
  return np.fft.irfft(np.fft.rfft(target,axis=0)*response.reshape((-1,)+(1,)*(target.ndim-1)),n=self.count,axis=0)
 def derivative(self,x,order=1):
  for _ in range(order):x=(np.roll(x,-1,axis=0)-np.roll(x,1,axis=0))*self.rate*.5
  return x
 def sample(self,f,u):
  n=u*self.rate
  a=int(n//1)
  r=n-a
  return f[a%self.count]*(1-r)+f[(a+1)%self.count]*r

def limit(x):return np.clip(x,0.,1.)
def envelope(u,a,b,c,d):
 def smooth(x):
  v=limit(x)
  return v*v*(3-2*v)
 return smooth((u-a)/(b-a))*(1-smooth((u-c)/(d-c)))
def vel(q):return ((q+180)%360)-180
def filter_rotations(rotations,radius,sigma,lag=0):
 # Use the hemisphere of the rotation at the center of each window.
 # Adjacent rotations always agree on a short path, including at ±180°.
 # Averaging their 4-vectors is the low-angle spherical least-squares fit.
 a=np.array([list(q) for q in rotations],dtype=np.float64)
 b=np.zeros_like(a)
 for delta in range(-radius,radius+1):
  u=np.roll(a,delta,axis=0)
  b+=u*(np.sign((u*a).sum(1))[:,None]*exp(-.5*((delta-lag)/sigma)**2))
 b/=np.maximum(np.linalg.norm(b,axis=1,keepdims=True),.00001)
 return [Q(row) for row in b]


class DanceFlow(Timing):
 def __init__(self,body,steps,arms):
  super().__init__(12.32)
  n=self.count
  u=self.t*12.5
  s=self.average
  pulse=lambda a,b,c,d:envelope(u,a,b,c,d)
  hop=lambda x,w:np.exp(-.5*((u-x)/w)**2)
  sequence=lambda rail:np.array([rail(i) for i in u],dtype='d')
  slope=360.*u/154
  raw=sequence(body)
  raw[:,[3,7,10]]+=slope[:,None] # unwrap the moving reference frame
  # Move the hips first. The shoulders take the next slice of the turn and
  # the head separates from both, spotting the landing on the last pivot.
  x,y,z,yaw,bank,pitch,lean,ch,tilt,roll,look=raw.T
  stance=pulse(102,107,128,131)
  spring=pulse(61,64,101,104)
  first=pulse(.4,3,28,31)
  turn=pulse(129,132,150,153)
  skip=hop(5.65,1.95)-hop(15.9,1.94)+hop(25.46,1.89)
  twist=hop(35.3,1.9)-hop(40.6,1.95)+hop(45.1,1.9)-hop(50,2.1)
  # Cross the support foot a fraction before the double palm accent.
  x+=.011*skip-.012*twist-.012*hop(104,1.8)
  x+=spring*(.31*(x-s(x,.187))+.006*np.sin((u-64)*tau/8.57))
  x+=stance*(.34*(x-s(x,.202)))
  y+=.012*first*np.sin((u+.3)*tau/10.1)+.011*spring*np.sin((u-62)*tau/7.89)-.022*turn
  z+=.0078*first*np.sin((u-3.35)*tau/10.0)
  z+=.0115*spring*np.sin((u-64.35)*tau/8.56)
  z+=.008*stance*np.sin((u-104.3)*tau/5.4)
  # A second, smaller push after the leg has absorbed each landing.
  for contact in (11.6,21.2,30.5,40.4,50.8,59,69.1,81.3,88.9,97.94,106,120.9,129,138.2,144.1,149):
   z-=.009*hop(contact,.71)
   z+=.0054*hop(contact+1.61,.95)
  # Curved arcs between the keyed extremes instead of a stop at each key.
  raw[:,0]=s(x,.041,-.014)
  raw[:,1]=s(y,.049,-.008)
  raw[:,2]=s(z,.036,.002)+.003
  raw[:,3]=s(yaw,.044,-.022)
  raw[:,4]=1.22*s(bank,.055,-.014)-1.19*skip+twist*1.4
  raw[:,5]=s(pitch,.055,.006)*1.16+.16*s(tilt,.081,.032)
  raw[:,6]=s(lean,.054,.019)*1.19+1.27*skip+1.9*twist
  raw[:,7]=s(ch,.047,.007)+2.5*skip+2.65*spring*np.sin((u-63)*tau/8.26)
  # The head has linear and angular inertia. The look leads a turn, with
  # a small undershoot in the neck before it settles.
  raw[:,8]=1.12*s(tilt,.059,.03)-.14*s(pitch,.051,-.025)+.31*self.derivative(s(z,.07))*6
  raw[:,9]=1.18*s(roll,.058,.032)+1.6*skip
  raw[:,10]=s(look,.042,-.023)+3.9*skip-2*twist
  raw[:,10]+=turn*(4.6*hop(137.8,1.48)-7.8*hop(146.2,2.53))
  self.core=raw
  self.feet=[];self.arms=[]
  for num,side in enumerate((-1,1)):
   f=sequence(steps[num])
   tx,ty,fy,h,point,bank=f.T
   kicks=first*(hop(5.86,1.96)+hop(25.8,1.91) if side<0 else hop(16.14,1.92))
   # A rounded, slightly asymmetrical tempo in the airborne heel.
   tx+=side*.018*kicks
   ty+=.017*kicks
   h+=.021*kicks
   if side>0:
    h+=.063*hop(77.54,1.16)
    tx-=.039*hop(77.54,1.27)
    point+=10*hop(77.84,1.75)
   fy+=slope
   for k,spread in enumerate((.031,.032,.038,.032,.042,.041)):
    delayed=(.017,.021,.017,.009,.028,.036)[k]
    mix=limit((h-.004)/.15) if k in (0,1,3) else 1.
    early=s(f[:,k],spread)
    late=s(f[:,k],spread,delayed)
    f[:,k]=late*mix+early*(1-mix)
   fy-=slope
   # Roll about the front of each shoe. Ease off the pin once airborne.
   floor=1-limit(h/.047)
   shift=(.089*np.sin(np.radians(point))+.103*(1.-np.cos(np.radians(point))))*floor
   tx+=np.sin(np.radians(fy))*shift
   ty-=np.cos(np.radians(fy))*shift
   f[:,:2]=s(f[:,:2],.021)
   f[:,3]=s(f[:,3],.019)
   self.feet.append(f)
   ctl=sequence(arms[num])
   # Break symmetry in the open phases while meeting on both clap accents.
   lock=pulse(40,42,61,63)+pulse(107.8,110,115.5,118)+pulse(124,125.8,127.9,129)
   delay=(.021 if side>0 else -.012)
   for k in range(7):
    sig=(.035,.034,.035,.042,.048,.056,.048)[k]
    extra=(.003,.006,.003,.029,.024,-.013,.022)[k]
    ctl[:,k]=lock*s(ctl[:,k],sig,extra)+(1-lock)*s(ctl[:,k],sig,delay+extra)
   vx,vy,vz=ctl[:,:3].T
   # Elbows travel out on recovery. Fingers lift through the upper arc
   # while the chest is still settling from the downbeat.
   drop=-self.derivative(s(vz,.064))
   swing=first+spring*.5+stance*.55
   vx+=swing*(.029+.049*np.tanh(drop*.21))*(1-lock)
   vy+=first*(-.126*limit(-vz-.21)+.049*np.tanh(-drop*.29))
   vy+=spring*.027*np.sin((u-63.8+side*.19)*tau/8.4)
   vz+=.024*spring*np.sin((u-64.48+side*.27)*tau/8.1)
   vx+=pulse(129,131,149.5,152)*(.088+.039*np.cos((u-130.6)*tau/14.2))
   vx+=.107*(hop(.07,1.24)+hop(154.07,1.24))
   vy+=.036*pulse(62,64,78,80)
   # Store the free shoulder's lead and the lag of the palm.
   heave=limit((vz+.33)*.59+np.maximum(0,vx)*.26)
   lift=s(heave,.046,-.038)+.068*np.tanh(-drop*.17)
   self.arms.append(np.column_stack([ctl,lift,np.tanh(drop*.14)]))
  from footwork import set_tracks
  set_tracks(self,u)
  # Accelerations and yaw speed at the attachments drive a separate
  # critically sampled response for each accessory.
  local=self.core.copy()
  local[:,[3,7,10]]-=slope[:,None]
  x,y,z,yaw,bank,pitch,lean,ch,tilt,roll,look=local.T
  def angular(angle,spread=.048):
   return self.derivative(s(angle+slope,spread))-360/12.32
  def accel(x):
   return self.derivative(s(x,.069),2)
  headx=x+.155*np.sin(np.radians(lean))+.05*np.sin(np.radians(roll))
  heady=y-.156*np.sin(np.radians(pitch))
  headz=z+.045*np.cos(np.radians(tilt))
  ax,ay,az=map(accel,(headx,heady,headz))
  # Convert world acceleration into local axes before applying inertia.
  co,si=np.cos(np.radians(look)),np.sin(np.radians(look))
  side=np.tanh((co*ax+si*ay)/4.5)
  pull=np.tanh((co*ay-si*ax)/6.2)
  rot=np.tanh(angular(look)/224.)
  vert=np.tanh(az/7.0)
  tail=np.column_stack([6-tilt*.38+vert*13-pull*7+abs(rot)*6, -roll*.24+side*17-rot*10,
                        -rot*19+side*5])
  ribbon=np.column_stack([-5-10*abs(vert)-6*abs(rot)+pull*4, -.49*lean+11*side+rot*8,-9*rot])
  wing=np.column_stack([-3+6*vert,17*vert-rot*4+7*np.sin(phase(u,15)),rot*10])
  bag=np.column_stack([3*vert-1,3*side,-6*rot])
  self.hair=[self.spring(tail,f,d) for f,d in ((4.4,.64),(3.45,.55),(2.94,.53),(2.55,.48))]
  self.tie=[self.spring(ribbon,f,d) for f,d in ((4.8,.59),(4.12,.54),(3.43,.49),(3.0,.46))]
  self.bag=self.spring(bag,3.66,.57)
  self.feathers=self.spring(wing,3.42,.56)
  self.skirt=self.spring(np.column_stack([side,vert,rot]),4.5,.58)
 def at(self,x,u):return self.sample(x,u/12.5)
 def pose(self,u):
  q=self.at(self.core,u)
  q[[3,7,10]]-=360.*u/154
  return q

def phase(u,n):return u*(tau*n/154.)
