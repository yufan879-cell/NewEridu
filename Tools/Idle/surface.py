"""Triangle subsets, evaluated after skinning in world coordinates."""
from stage import *
from mathutils.bvhtree import BVHTree

class Surface:
 def __init__(self,a,predicate,which=None):
  self.entries=[]
  self.a=a
  faces=[]
  count=0
  for o in a.mesh:
   if which and not which(o.name):continue
   pts=transform(array(o.data.vertices,'co'),asf(o.matrix_world))
   group=[g.name for g in o.vertex_groups]
   mask=np.zeros(len(pts),dtype=bool)
   for v in o.data.vertices:
    lead=max(v.groups,key=lambda g:g.weight,default=None)
    if not lead:continue
    mask[v.index]=predicate(o.name,group[lead.group],*pts[v.index])
   if not mask.any():continue
   triangles=array(o.data.loop_triangles,'vertices',3,np.int32)
   enabled=np.all(mask[triangles],axis=1)
   if getattr(a,'seashade',False) or getattr(a,'visible_checks',False):
    enabled&=a.raw[o.name.split('.')[0]].surfaces>=0
   tri=triangles[enabled]
   if not len(tri):continue
   idx=np.unique(tri)
   faces.append(count+np.searchsorted(idx,tri))
   count+=len(idx)
   self.entries.append((o,idx))
  if not faces:raise ValueError('empty group')
  self.faces=np.vstack(faces)
  self.indices=self.faces.tolist()

 def sample(self,cache,graph,correct):
  groups=[]
  for o,idx in self.entries:
   if o.name not in cache:
    obj=o.evaluated_get(graph)
    xyz=transform(array(obj.data.vertices,'co'),asf(obj.matrix_world))
    if correct and hasattr(self.a,'deform'):
     xyz=self.a.deform.adjust(o,xyz)
    cache[o.name]=xyz
   groups.append(cache[o.name][idx])
  self.pts=np.vstack(groups)
  self.tree=BVHTree.FromPolygons(self.pts.tolist(),self.indices,all_triangles=True)
 def test(self,other):
  pairs=self.tree.overlap(other.tree)
  if not pairs:return None
  points=self.pts[self.faces[np.array([i for i,_ in pairs])].ravel()]
  return {'pairs':len(pairs),'center':points.mean(axis=0).round(5).tolist(),'low':round(float(points[:,2].min()),5),'high':round(float(points[:,2].max()),5)}

class Prop(Surface):
 def __init__(self,a,name):
  self.a=a
  self.name=name
  g=a.props[name]
  self.faces=g.faces
  self.indices=self.faces.tolist()
  self.geometry=g
 def sample(self,cache,graph,correct):
  tag=self.name
  m=next((mx for label,mx in self.a.offsets if label==tag),None)
  if m is None:
   self.pts=np.array([[0.,0.,-20.],[.01,0.,-20.],[0.,.01,-20.]])
   self.tree=BVHTree.FromPolygons(self.pts.tolist(),[[0,1,2]],all_triangles=True)
  else:
   self.pts=transform(self.geometry.xyz,asf(m@self.geometry.matrix))
   self.tree=BVHTree.FromPolygons(self.pts.tolist(),self.indices,all_triangles=True)

class Garment(Surface):
 """A sewn detail. Sample the same weighted and post-adjusted geometry
 used in the renderer rather than measuring a hidden FBX sleeve."""
 def __init__(self,a,region,select=None):
  self.a=a;out=a.outfit
  ids=np.zeros(len(out.rest),'bool')
  for name in region:
   for span,shape,wrap in out.tags[name]:ids[span]=True
  if select is not None:ids&=select(out.rest.T)
  f=out.g.faces
  f=f[np.all(ids[f],axis=1)]
  assert len(f)>0,region
  self.selected=np.unique(f)
  self.faces=np.searchsorted(self.selected,f)
  self.indices=self.faces.tolist()
 def sample(self,cache,graph,correct):
  key=id(self.a.outfit)
  if key not in cache:
   suit=self.a.outfit
   old=getattr(suit,'visible',True);suit.visible=False
   try:suit.show()
   finally:suit.visible=old
   cache[key]=suit.g.xyz.copy()
  self.pts=cache[key][self.selected]
  self.tree=BVHTree.FromPolygons(self.pts.tolist(),self.indices,all_triangles=True)

