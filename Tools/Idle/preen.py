"""A compliant patch of flight feathers near each stroking hand.

Sample the actual skinned fingers and both faces of the wing before the
render. Spread the pressure over the surrounding barbs and taper it to zero
well before the shoulder. The wrist and arm lengths never change. Filtering
is in time, in world units. Each rendered exposure can be sought independently.
"""
from surface import Surface,BVHTree
from stage import *

def patch(pts,contact):
 center,wrist,axis=contact
 r=pts-center
 d=np.maximum(1.e-6,np.linalg.norm(r,axis=1,keepdims=True))
 u=np.clip((.236-d)/.154,0.,1.)
 # A cuff sits behind the heel of the palm. The force can travel along
 # the contacted barbs, but must die away before either loose sleeve.
 # Differentiate both weights so the cel-shading follows the small curl.
 falloff=u*u*(3-2*u)
 slope=(-6/.154)*u*(1-u)*r/d
 ahead=np.clip((((pts-wrist)@axis)[:,None]-.061)/.067,0.,1.)
 mask=ahead*ahead*(3-2*ahead)
 neighbor=(6/.067)*ahead*(1-ahead)*axis
 return falloff*mask,mask*slope+falloff*neighbor

def nearest(hand,tree):
 # Find contact from hand to wing. The fingertips have much denser
 # tessellation than the feathers. Edge crossings are tested separately.
 best=1.;point=hit=None
 for p in hand:
  q,n,i,d=tree.find_nearest(p,best)
  if q is not None and d<best:point=p;hit=q;best=d
 return best,asf(point)-asf(hit)

class Preen:
 def __init__(self,a,pose):
  self.a=a
  self.obj=next(o for o in a.mesh if 'Wings' in o.name)
  self.table={}
  self.flex={}
  hands={c:Surface(a,lambda tag,b,x,y,z:any(c+' '+n in b or c+'_'+n in b for n in ['Hand','Finger']),lambda n:'Body' in n) for c in 'LR'}
  for side,c,spans in [
   ('L','LR',[(199,211,261,275)]),
   ('R','R',[(406,422,483,497),(514,531,589,604)])]:
   wing=Surface(a,lambda t,b,x,y,z:side+'_WingA_' in b and abs(x)>.158,lambda n:'Wings' in n)
   for start,enter,leave,end in spans:
    samples=[]
    for i in range(start,end+1):
     pose(i/50)
     graph=bpy.context.evaluated_depsgraph_get()
     cache={}
     wing.sample(cache,graph,False)
     row=[]
     for h in c:
      hand=hands[h]
      hand.sample(cache,graph,False)
      point=(a.loc(a.key(h+' Finger12'))+a.loc(a.key(h+' Finger32')))*.5
      wrist=a.loc(a.key(h+' Hand'))
      center=(asf(point),asf(wrist),asf(unit(point-wrist)))
      w,_=patch(wing.pts,center)
      gap,dv=nearest(hand.pts,wing.tree)
      row.append((center,w,hand.pts,dv))
     samples.append((i,wing.pts,row))
    # The closest finger can change while the wrist is still moving
    # smoothly. Give the neighboring barbs their own continuous path.
    track=np.array([[u[-1] for u in row] for i,v,row in samples])
    drift=a.flow.average(np.pad(track,((12,12),(0,0),(0,0)),mode='edge'),.052)[12:-12]
    for (i,pts,row),v in zip(samples,drift):
     force=pulse(i,start,enter,leave,end)
     # Bound the deflection at each pin. Apply only the small residual
     # against the curved surface at the current exposure.
     current=pts.copy()
     motions=[]
     for handname,(p,w,hand,dv),sm in zip(c,row,v):
      rest=BVHTree.FromPolygons(current.tolist(),wing.indices,all_triangles=True)
      bones=BVHTree.FromPolygons(hand.tolist(),hands[handname].indices,all_triangles=True)
      d,dx=nearest(hand,rest)
      delta=sm.copy()
      limit=min(.038,max(d-.00085,0.))
      delta*=min(1.,limit/max(.000001,np.linalg.norm(delta)))
      if not rest.overlap(bones) and d>.00085:
       for n in range(6):
        v1=current+w*delta
        check=BVHTree.FromPolygons(v1.tolist(),wing.indices,all_triangles=True)
        if check.overlap(bones):
         delta*=.921
         continue
        gap,direction=nearest(hand,check)
        if gap<=.00101:break
        ray=sm/max(np.linalg.norm(sm),.000001)
        cosdir=ray.dot(direction)/gap
        if cosdir>.36:
         delta+=ray*((gap-.00083)/max(.54,cosdir))
        else:
         delta+=direction*(1-.00083/gap)
        delta*=min(1.,.038/max(1.e-7,np.linalg.norm(delta)))
       # Guard the thin part of a feather between vertex samples.
       for n in range(7):
        final=BVHTree.FromPolygons((current+w*delta*force).tolist(),wing.indices,all_triangles=True)
        if not final.overlap(bones):break
        delta*=.955
       else:delta[:]=0.
      else:delta[:]=0.
      delta*=force
      motion=asf(delta)
      current+=w*motion
      motions.append((p,motion))
      self.flex[i,handname]=motion
     self.table[i]=motions
    # A crossing at the margin of two neighboring primaries must not
    # cause the pressure to jump from one feather to the next. Low-pass
    # the field once more and check the thin crossing edges explicitly.
    relaxed=a.flow.average(np.array([[self.flex[i,h] for h in c] for i,pts,row in samples]),.039)
    for (i,pts,row),smooth in zip(samples,relaxed):
     current=pts.copy()
     for handname,(p,w,hand,dv),sm in zip(c,row,smooth):
      def moved(shift):return BVHTree.FromPolygons((current+w*shift).tolist(),wing.indices,all_triangles=True)
      bones=BVHTree.FromPolygons(hand.tolist(),hands[handname].indices,all_triangles=True)
      blend=pulse(i,start,start+6,end-6,end)
      move=self.flex[i,handname]
      shift=move+(sm-move)*blend
      surface=moved(shift)
      if surface.overlap(bones):
       lo=0.;hi=1.
       for _ in range(7):
        mid=.5*(lo+hi)
        if moved(shift*mid).overlap(bones):hi=mid
        else:lo=mid
       shift*=max(0.,lo-.02)
      # Bias the relaxed arc gently onto the feather. The last 1 mm
      # cannot be resolved at the size of the desktop character. Avoid a
      # hard constraint there to suppress contact noise at each barb.
      g,ray=nearest(hand,moved(shift))
      if g>.00117:
       ease_in=pulse(i,enter-5,enter+1,leave-1,leave+4)
       addition=ray*(ease_in*min(.865,(g-.00104)/g))
       if not moved(shift+addition).overlap(bones):shift+=addition
      move[:]=shift
      current+=w*shift
    # A final constrained fit follows the contact plane, letting the
    # solution travel tangentially. This is particularly important for
    # the two primaries that exchange contact around the wrist.
    field=np.array([[self.flex[i,h] for h in c] for i,pts,row in samples])
    stamp=np.asarray([pulse(i,enter-6,enter,leave,leave+6) for i,_,_ in samples])[:,None,None]
    def lap(v):
     return np.roll(v,1,axis=0)+np.roll(v,-1,axis=0)-2*v
    def dot(x,y):return (x*y).sum(2,keepdims=True)
    rest=field.copy()
    for iteration in range(3):
     normals=[];gaps=[]
     for (i,pts,row),offsets in zip(samples,field):
      f=pts.copy()
      for (_,w,hand,_),delta in zip(row,offsets):f+=w*delta
      tree=BVHTree.FromPolygons(f.tolist(),wing.indices,all_triangles=True)
      normal=[];gap=[]
      for center,w,hand,dv in row:
       d,ray=nearest(hand,tree)
       normal.append(ray/max(1.e-7,d))
       gap.append(d)
      normals.append(normal);gaps.append(gap)
     normal=np.array(normals)
     dist=np.array(gaps)[:,:,None]
     saved=field.copy()
     for j in range(36):
      change=lap(field)
      field+=.034*change-.043*lap(change)+.019*(rest-field)
      out=dist-dot(field-saved,normal)
      pressure=np.maximum(0.,out-.00145)*stamp+np.minimum(0.,out-.00056)
      field+=.51*normal*pressure
      field[[0,-1]]=0.
     for j,((i,pts,row),offsets,old) in enumerate(zip(samples,field,saved)):
      f=pts.copy()
      for h,(_,w,hand,_),delta,original in zip(c,row,offsets,old):
       bones=BVHTree.FromPolygons(hand.tolist(),hands[h].indices,all_triangles=True)
       def contact(m):
        p=f+w*m
        return BVHTree.FromPolygons(p.tolist(),wing.indices,all_triangles=True).overlap(bones)
       if contact(delta):
        lo=0.;hi=1.
        for _ in range(6):
         mid=.5*(lo+hi)
         if contact(original+(delta-original)*mid):hi=mid
         else:lo=mid
        delta[:]=original+(delta-original)*max(0.,lo-.084)
       f+=w*delta
       self.flex[i,h][:]=delta
    # On a change of direction the hand skims the gap between two
    # neighboring primaries. Ease the pressure before touching down on
    # the next row. Keep the thumb and opposing fingers independent.
    for i,pts,row in samples:
     for h in c:
      if side=='R':
       light=.45*peak(i,459,6,7)+.24*peak(i,566,7,6)
      elif h=='L':
       light=.12*peak(i,241,8,7)
      else:
       light=.25*peak(i,250,5,5)
      self.flex[i,h]*=1.-light
    # Distribute any small edge correction over adjacent exposures.
    field=np.array([[self.flex[i,h] for h in c] for i,pts,row in samples])
    smooth=a.flow.average(field,.030)
    for idx,(i,pts,row) in enumerate(samples):
     t=pulse(i,start,start+6,end-6,end)
     current=pts.copy()
     for h,(_,w,hand,_),delta in zip(c,row,smooth[idx]):
      move=self.flex[i,h]
      alt=move+(delta-move)*(.82*t)
      skin=BVHTree.FromPolygons(hand.tolist(),hands[h].indices,all_triangles=True)
      def crosses(v):return BVHTree.FromPolygons((current+w*v).tolist(),wing.indices,all_triangles=True).overlap(skin)
      if not crosses(alt):move[:]=alt
      # Bound the final field as well as its initial guess. A fingertip
      # outside the contact band must not tow the entire primary.
      bounded=move*min(1.,.038/max(.000001,np.linalg.norm(move)))
      if crosses(bounded):
       for gain in (.975,.934,.862,.73,.5,0.):
        if not crosses(bounded*gain):
         bounded*=gain
         break
      move[:]=bounded
      current+=w*move
     # The second pin can move part of a feather that the first hand
     # already supports. Recheck both hands in the final combined field.
     if len(row)>1:
      skins=[BVHTree.FromPolygons(r[2].tolist(),hands[h].indices,all_triangles=True)
             for h,r in zip(c,row)]
      def blocked(scale):
       tree=BVHTree.FromPolygons((pts+scale*(current-pts)).tolist(),wing.indices,all_triangles=True)
       return any(tree.overlap(skin) for skin in skins)
      if blocked(1.):
       lo=0.;hi=1.
       for _ in range(8):
        mid=.5*(lo+hi)
        if blocked(mid):hi=mid
        else:lo=mid
       for h in c:self.flex[i,h]*=max(0.,lo-.012)

 def adjust(self,o,pts,normals=None):
  if o!=self.obj:return pts
  v=pts.copy()
  for center,motion in self.table.get(self.a.filter_frame,[]):
   weight,grad=patch(pts,center)
   v+=weight*motion
   if normals is not None:
    # Inverse transpose of I + motion (x) gradient. Retains seam
    # normals on the two faces, including along the fine feather tips.
    normals-=grad*((normals@motion)/(1+grad@motion))[:,None]
  return v

 def __call__(self,o,g):
  if o!=self.obj or self.a.filter_frame not in self.table:return
  mat=asf(o.matrix_world)
  inv=asf(o.matrix_world.inverted())
  n=asf(g.normals@mat[:3,:3].T)
  p=self.adjust(o,transform(g.xyz,mat),n)
  g.xyz=transform(p,inv)
  g.normals=asf(n@inv[:3,:3].T)

