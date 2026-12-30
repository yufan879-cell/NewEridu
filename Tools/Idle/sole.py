"""Foot support measured from the boot mesh at bind time.
Roll about the ball of the foot and leave the intended sole on the stage.
"""
from stage import *

class Support:
 def __init__(self,a):
  self.corners={}
  self.toe={}
  self.base=0
  cloud={}
  for o in a.mesh:
   if 'Body' not in o.name:continue
   vertices=transform(array(o.data.vertices,'co'),asf(o.matrix_world))
   for side in 'RL':
    origin=a.pos[a.key(side+' Foot')]
    groups=[(side+' Foot' in g.name or side+' Toe' in g.name or
             side+'_Foot_' in g.name) for g in o.vertex_groups]
    v=np.asarray([max((g.weight for g in vert.groups if groups[g.group]),default=0) for vert in o.data.vertices])
    points=vertices[(v>.24)&(vertices[:,2]<origin.z-.035)]
    if points.size:cloud.setdefault(side,[]).append(points)
  for side in 'RL':
   origin=asf(a.pos[a.key(side+' Foot')])
   points=np.vstack(cloud[side])
   self.base=max(self.base,-float(np.min(points[:,2])))
   self.corners[side]=points-origin
   bottom=points[points[:,2]<np.min(points[:,2])+.011]
   tip=bottom[bottom[:,1]<np.min(bottom[:,1])+.012]
   self.toe[side]=V((0,np.mean(tip[:,1])-origin[1],np.mean(tip[:,2])-origin[2]))
 def solve(self,side,f,q):
  tx,ty,yaw,lift,pitch,roll=f
  # Support height of the actual shoe for its instantaneous orientation.
  pts=self.corners[side]
  u=q.to_matrix()[2]
  h=-float((pts[:,0]*u[0]+pts[:,1]*u[1]+pts[:,2]*u[2]).min())
  anchor=self.toe[side]
  # Fade the horizontal pivot correction while the foot is in free flight.
  swing=rot(0,0,yaw)@anchor-q@anchor
  weight=(1-step(lift,.014,.122))*step(pitch,-3,.85)
  return V((tx+weight*swing.x,ty+weight*swing.y,h+lift))
