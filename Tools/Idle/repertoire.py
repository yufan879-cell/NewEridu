"""Casting, clocks and registration for non-Sunna entries."""
from stage import *

def layout(clip,pal,k,aa,original=False,outing=False):
 if clip=='spirit':
  from miyabi import spirit
  actor=Actor('Miyabi',pal,['Unagi_PET','Unagi_Weapon02','Unagi_Weapon04'])
  from pleats import Pleats
  actor.deform=Pleats(actor)
  camera=Camera(1072,1280,494,1216,8.6,0,k,aa)
  return 448,50,camera,[actor],lambda t:spirit(actor,t,camera)
 if clip=='bird':
  from yixuan import bird,prepare
  actor=Actor('YixuanCostume',pal,rigged=['YiXuan_YuansySmall'])
  camera=Camera(1072,1152,533,1066,5.9,.108,k,aa)
  actor.gold_jacket=original
  prepare(actor,camera)
  return 708,50,camera,[actor],lambda t:bird(actor,t,camera)
 if clip=='blade':
  from shunguang import attach_case,blade,prepare
  actor=Actor('YeShunguang',pal,['Zhenzhen_Weapon_4'])
  attach_case(actor)
  camera=Camera(1392,1152,585,1064,5.4,.021,k,aa)
  prepare(actor,camera)
  return 1244,50,camera,[actor],lambda t:blade(actor,t,camera)
 if clip=='trio':
  from sunbringer import trio,Flag,Mantle,prepare_small,prepare_standard
  actors=[Actor('Eldreda',pal,['Sunbringer_Weapon']),Actor('Lindverne',pal),Actor('Dracaene',pal)]
  camera=Camera(1600,1272,428,1200,5.1,0,k,aa)
  from sole import Support
  for actor in actors:
   actor.sole=Support(actor)
   actor.outing=outing
  actors[0].deform=Mantle(actors[0])
  prepare_standard(actors[0])
  prepare_small(actors[2],camera)
  flag=Flag(pal)
  return 735,50,camera,actors,lambda t:trio(actors,flag,t,camera)
 if clip=='duet':
  from whisper import duet,prepare
  actors=[Actor('Lindverne',pal,['Lindverne_Weapon']),Actor('Dracaene',pal)]
  from sole import Support
  for actor in actors:
   actor.sole=Support(actor)
   actor.outing=outing
  camera=Camera(1424,1152,555,1074,5.34,.159,k,aa)
  prepare(actors,camera)
  return 698,50,camera,actors,lambda t:duet(actors,t,camera)
 if clip in ('wing','moon'):
  from remielle import remielle,prepare
  moon=clip=='moon'
  actor=Actor('RemielleCostume1' if moon else 'Remielle',pal)
  camera=Camera(1472,1280,552,1188,5.32,0,k,aa)
  prepare(actor,camera,moon)
  return 800,50,camera,[actor],lambda t:remielle(actor,t,camera,moon)
 raise ValueError('unknown clip '+clip)
