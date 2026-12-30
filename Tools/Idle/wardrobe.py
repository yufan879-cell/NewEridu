"""Bind looks before the first frame. Clocks are independent of redraw rate."""
from stage import *
SUITS={
 'teaDance':('dance',616),'teaPhone':('phone',772),
 'pinkDance':('dance',616),'pinkPhone':('phone',780),
 'garden':('spirit',492),'cloud':('bird',708),'dawn':('blade',1244),
 'treasure':('treasure',600),'parade':('trio',775),'secrets':('duet',708),'tide':('wing',800)
}
def cast(clip,k,aa,base):
 source,n=SUITS[clip]
 if clip=='tide':
  from tide import layout
  return layout(k,aa)
 if clip=='treasure':
  from treasure import layout
  return layout(k,aa)
 if clip=='cloud':
  from repertoire import layout
  m,fps,cam,actors,pose=layout(source,loadScene(),k,aa,original=True)
 else:m,fps,cam,actors,pose=base(source,k,aa,look=clip)
 a=actors[0];duration=n/fps
 clock=lambda t:t*m/n
 if clip.startswith('tea'):
  from teatime import Cafe
  Cafe(a,source=='dance')
 elif clip.startswith('pink'):
  from sundress import Street
  Street(a,source=='dance')
 elif clip=='garden':
  from garden import Garden,garden_clock
  Garden(a);clock=garden_clock
 elif clip=='cloud':
  from cloud import Cloud
  Cloud(a);clock=lambda t:(t-.16)%duration
 elif clip in ('parade','secrets'):
  from outing import costume
  for artist in actors:costume(artist,duration)
  # Align to actual appearances, rather than scaling the entire gesture.
  if clip=='parade':
   def clock(t):
    i=t*fps
    return ((i-43+3*step(i,115,642))%m)/fps
  else:
   def clock(t):
    i=t*fps
    return ((i+34-10*step(i,557,695))%m)/fps
 elif clip=='dawn':
  from dawnlight import Dawn
  Dawn(a)
 else:raise ValueError(clip)
 def perf(t):
  u=clock(t)
  pose(u)
  if clip=='garden':
   from garden import blossoms
   blossoms(a,t,cam)
  for x in actors:
   if hasattr(x,'outfit'):x.outfit.update(t,u)
 return n,fps,cam,actors,perf

