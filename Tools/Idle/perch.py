"""Perching mechanics for the ink bird.

The feet of the supplied rig are siblings of its spine. Leave the feet
on the palm when nodding, use the spine for a bow and give the tail its
own counter movement. Distances are measured on the skinned glove, not
from the wrist origin.
"""
from stage import *
from mathutils.bvhtree import BVHTree

class Perch:
 def __init__(self,actor):
  self.a=actor
  self.obj=next(o for o in actor.mesh if 'Body_1' in o.name)
  self.bird=next(o for o in actor.mesh if 'Yuansy' in o.name)
  def groups(o,test):
   include=[test(g.name) for g in o.vertex_groups]
   return np.asarray([sum(g.weight for g in v.groups if include[g.group])>.4 for v in o.data.vertices])
  hand=groups(self.obj,lambda s:'L Finger' in s or 'L Hand' in s)
  faces=array(self.obj.data.loop_triangles,'vertices',3,np.int32)
  self.indices=faces[np.all(hand[faces],axis=1)]
  self.map=np.unique(self.indices)
  self.faces=np.searchsorted(self.map,self.indices).tolist()
  v=transform(array(self.bird.data.vertices,'co'),asf(self.bird.matrix_world))
  self.claws={}
  self.faces2={}
  triangles=array(self.bird.data.loop_triangles,'vertices',3,np.int32)
  for side in 'LR':
   sel=groups(self.bird,lambda s:('Toe_'+side in s or 'Foot_'+side in s))
   self.claws[side]=np.flatnonzero(sel)
   self.faces2[side]=np.searchsorted(self.claws[side],triangles[np.all(sel[triangles],axis=1)]).tolist()
   assert len(self.claws[side])>0
 def fit(self,normal,home,orientation,size,mix_in,extend=0.,rise=0.):
  a=self.a
  def points(o):
   d=o.evaluated_get(graph)
   return transform(array(d.data.vertices,'co'),asf(d.matrix_world))
  graph=bpy.context.evaluated_depsgraph_get()
  if hasattr(getattr(a,'outfit',None),'landing'):
   skin,triangles=a.outfit.landing()
  else:skin,triangles=points(self.obj)[self.map],self.faces
  surface=BVHTree.FromPolygons(skin.tolist(),triangles,all_triangles=True)
  foot=points(self.bird)
  correction={}
  for side,idx in self.claws.items():
   offsets=[]
   for p in foot[idx]:
    hit,_,_,dist=surface.ray_cast(V(p)+.044*normal,-normal,.083)
    if hit is not None:offsets.append(.044-dist)
   amount=max(offsets,default=0.)
   # Edges of the curved toes can contact the skin between two ray
   # samples. Refine the last millimetre against the real triangles.
   direction=asf(normal)
   def overlaps(shift):
    v=foot[idx]+shift*direction
    return bool(surface.overlap(BVHTree.FromPolygons(v.tolist(),self.faces2[side],all_triangles=True)))
   if overlaps(amount+.00012):
    lo,hi=amount,amount+.007
    for _ in range(5):
     mid=(lo+hi)*.5
     if overlaps(mid):lo=mid
     else:hi=mid
    amount=hi
   correction[side]=clamp(amount+.00024,-.024,.024)*mix_in
  # Extend the leg between the tail and the thumb at touchdown. Both
  # feet remain planted until the first upstroke lifts the whole bird.
  travel=.5*sum(correction.values())+extend
  home=home+normal*(travel+rise)
  a.mount('Bird_Bone_Root',home,orientation,size)
  # Settle each ankle independently on the rounded knuckle. The joints
  # of the toes continue to articulate below the shifted foot.
  for c in 'LR':
   k='Skn_Bird_Foot_'+c
   q=a.changes[k].to_quaternion()
   off=a.matrix(a.parent[k]).to_3x3().inverted()@(normal*clamp(correction[c]-travel,-.013,.013))
   a.place(k,q,offset=off)
  return home

