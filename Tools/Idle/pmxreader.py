"""PMX 2.0 geometry, skin weights, skeleton and expression reader.
Only data sections of the local Yixuan model are used, no plugin scripts.
All PMX indices and texture references remain local to that one model."""
from pathlib import Path
import struct
import numpy as np
class PMX:
 def __init__(self,path):
  self.path=Path(path)
  root=self.path.parent.resolve()
  src=self.path.read_bytes();self.cursor=0
  def raw(n):
   i=self.cursor;self.cursor+=n
   if n<0 or self.cursor>len(src):raise ValueError('truncated model')
   return src[i:self.cursor]
  def un(fmt):return struct.unpack('<'+fmt,raw(struct.calcsize('<'+fmt)))
  def b():return un('B')[0]
  def count():
   n=un('i')[0]
   if not 0<=n<60_000_000:raise ValueError(('size',n))
   return n
  assert raw(4)==b'PMX ' and abs(un('f')[0]-2)<.001
  utf,aux,vi,ti,mi,bi,xi,ri=raw(b())[:8]
  def s():return raw(count()).decode('utf-8' if utf else 'utf-16-le')
  def idx(nb):return un({1:'b',2:'h',4:'i'}[nb])[0]
  def vtx():return un({1:'B',2:'H',4:'I'}[vi])[0]
  self.title,self.en,self.description,self.info=[s() for _ in range(4)]
  n=count()
  vertices=np.zeros((n,8),'f')
  bone=np.zeros((n,4),'i');weights=np.zeros((n,4),'f')
  for i in range(n):
   vertices[i]=un('8f')
   raw(16*aux)
   kind=b()
   if kind==0:bone[i,0]=idx(bi);weights[i,0]=1.
   elif kind in (1,3):
    bone[i,:2]=idx(bi),idx(bi)
    a=un('f')[0];weights[i,:2]=a,1-a
    if kind==3:raw(36)
   elif kind in (2,4):
    bone[i]=[idx(bi) for _ in range(4)]
    weights[i]=un('4f')
   else:raise ValueError(('blend',kind))
   raw(4)
  self.xyz=vertices[:,:3];self.normal=vertices[:,3:6]
  self.uv=vertices[:,6:8];self.bone=bone;self.weight=weights
  self.faces=np.frombuffer(raw(count()*vi),np.dtype('<u'+str(vi))).reshape(-1,3).astype('i')
  self.maps=[]
  for _ in range(count()):
   n=s().replace('\\','/')
   path=(root/n).resolve()
   if not path.is_relative_to(root):raise ValueError('invalid texture')
   self.maps.append(path)
  self.mat=[];start=0
  self.groups=np.zeros(len(self.faces),'i')
  for j in range(count()):
   name=s();eng=s()
   rgba=un('4f');raw(28);flags=b();raw(20)
   tex=idx(ti);env=idx(ti);mode=b()
   raw(1 if b() else ti)
   memo=s();N=count()//3
   desc=dict(name=name,en=eng,rgba=rgba,flags=flags,base=tex,first=start,count=N)
   self.mat.append(desc)
   self.groups[start:start+N]=j;start+=N
  assert start==len(self.faces)
  self.names=[];self.alt=[];self.origin=[];self.parent=[]
  for i in range(count()):
   self.names.append(s());self.alt.append(s())
   self.origin.append(un('3f'));self.parent.append(idx(bi))
   raw(4);flags=un('H')[0]
   raw(bi if flags&1 else 12)
   if flags&0x300:raw(bi+4)
   if flags&0x400:raw(12)
   if flags&0x800:raw(24)
   if flags&0x2000:raw(4)
   if flags&0x20:
    raw(bi+8)
    for _ in range(count()):
     raw(bi)
     if b():raw(24)
  self.origin=np.array(self.origin,dtype='f')
  self.morph=[];self.vertex={};self.combo={}
  for i in range(count()):
   name=s();eng=s();panel=b();kind=b();n=count()
   self.morph.append(name)
   if kind==0:self.combo[i]=[(idx(xi),un('f')[0]) for _ in range(n)]
   elif kind==1:
    a=np.frombuffer(raw((vi+12)*n),dtype=[('id','<u'+str(vi)),('p','<f4',3)])
    self.vertex[i]=(a['id'].astype('i'),a['p'].copy())
   elif kind==2:raw((bi+28)*n)
   elif 3<=kind<=7:raw((vi+16)*n)
   elif kind==8:raw((mi+113)*n)
   else:raise ValueError('unsupported morph')
  if self.faces.max()>=len(self.xyz):raise ValueError('triangle')
  if not np.isfinite(vertices).all():raise ValueError('vertices')
  valid=(self.bone>=0)&(self.bone<len(self.names))
  self.weight[~valid]=0;self.bone[~valid]=0
  self.weight/=np.maximum(self.weight.sum(1)[:,None],.00001)
if __name__=='__main__':
 d=PMX(next(Path('..').glob('仪玄/*/Yixuan.pmx')))
 print(d.title,len(d.xyz),len(d.faces),len(d.names),len(d.morph))
 for j,m in enumerate(d.mat):
  print(j,m['name'],m['count'],m['rgba'][-1],m['flags'],d.maps[m['base']].name if m['base']>=0 else '-')
 for i,k in enumerate(d.names):
  print(i,k,' '.join(map(str,d.origin[i].round(3))),d.parent[i])
 print('morphs',*d.morph)

