"""Query integrated source-only risk/service/flight data. No review promotion."""
import argparse,json,heapq,math,collections
from pathlib import Path
from studio.terrain_ref import Terrain
from studio.engine import World,point

def flights(transport,start,end,faction,known,cls=None):
    mask={'Alliance':1,'Horde':2}[faction];nodes={n['id']:n for n in transport['flightNodes']};known=set(known)
    def available(k):
        n=nodes.get(k);return n and k in known and n['factionMask']&mask and (not n.get('class') or n['class']==cls)
    if not available(start) or not available(end):return None
    adj=collections.defaultdict(list)
    for e in transport['flightPaths']:
        if not e['accessReview'] and e['factionMask']&mask and available(e['from']) and available(e['to']):adj[e['from']].append(e)
    best={start:0};queue=[(0,start,[])];serial=0
    # Path uses source length only; price, server routing, and actual time may differ.
    while queue:
        d,n,path=heapq.heappop(queue)
        if d!=best[n]:continue
        if n==end:return {'legs':path,'referenceYards':d,'referenceCopper':sum(e['copper'] for e in path),'reviewed':False,'status':'Reference topology; not verified travel guidance'}
        for e in adj[n]:
            j=e['to'];v=d+e['lengthYards']
            if v<best.get(j,math.inf):best[j]=v;heapq.heappush(queue,(v,j,path+[e]))
    return None

def nearby(world,terrain,loc,kind,faction,cls=None,limit=3):
    options=[]
    for s in world.reference_service_candidates(loc,kind,faction,cls):
        if s.get('terrainNode') is None:continue
        d,status=terrain.distance(loc,point(s))
        if d is not None:options.append({**s,'referenceYards':round(d,2),'terrainStatus':status})
    return sorted(options,key=lambda s:(s['referenceYards'],s['npcId']))[:limit]

def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--world',required=True);p.add_argument('--terrain',required=True);p.add_argument('--quest',type=int);p.add_argument('--map',type=int);p.add_argument('--x',type=float);p.add_argument('--y',type=float);p.add_argument('--faction',choices=['Alliance','Horde'],default='Alliance');p.add_argument('--class',dest='cls');p.add_argument('--kind',choices=['vendor','trainer','inn','flight'],default='vendor');p.add_argument('--flight-from',type=int);p.add_argument('--flight-to',type=int);p.add_argument('--known',type=int,nargs='*',default=[]);a=p.parse_args();w=World(json.loads(Path(a.world).read_bytes()));t=Terrain(a.terrain)
    result={'status':'reference only; not live reviewed'}
    if a.quest:result['risk']=w.reference_risk(a.quest)
    if a.map is not None:result['services']=nearby(w,t,point({'zoneMapId':a.map,'x':a.x,'y':a.y}),a.kind,a.faction,a.cls)
    if a.flight_from is not None:result['flightCandidate']=flights(w.reference_transport,a.flight_from,a.flight_to,a.faction,a.known,a.cls)
    print(json.dumps(result,indent=2,ensure_ascii=False))
if __name__=='__main__':main()
