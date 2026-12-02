"""Inspect a same-map reference region path. No movement commands or safety guarantee."""
import argparse,json
from studio.terrain_ref import Terrain
from studio.engine import point
p=argparse.ArgumentParser(description=__doc__);p.add_argument('--terrain',required=True);p.add_argument('--map',type=int,required=True);p.add_argument('--from',dest='origin',nargs=2,type=float,required=True);p.add_argument('--to',nargs=2,type=float,required=True);a=p.parse_args()
def pt(x):return point({'zoneMapId':a.map,'x':x[0],'y':x[1]})
r=Terrain(a.terrain).route(pt(a.origin),pt(a.to));print(json.dumps(r or {'status':'No unambiguous connected dry-region chain found'},indent=2))
