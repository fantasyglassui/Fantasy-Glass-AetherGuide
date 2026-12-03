"""Reference topology only; no flight or ship timing, faction access or unlock guarantee."""
import math,json,argparse
from pathlib import Path
from .terrain_ref import Terrain

def continent(mid):
    # Classic known maps only. Custom/instance maps remain unmapped rather than guessed.
    if 1411<=mid<=1413 or 1438<=mid<=1452 or mid in (1454,1456,1457):return 1
    if 1416<=mid<=1437 or mid in (1453,1455,1458):return 0
    return None

def load_reference(root,world,terrain):
    root=Path(root);nodes={};paths=[];ships=[]
    for line in (root/'flight-nodes.txt').read_text(encoding='utf-8').splitlines():
        k,name,c,x,y,mask,cls=line.split('|');k=int(k);mask=int(mask);c=int(c)
        if k in nodes or mask not in (1,2,3):raise ValueError('invalid flight node')
        nodes[k]={'id':k,'name':name,'continentId':c,'worldX':float(x),'worldY':float(y),'factionMask':mask,'class':cls or None,'reviewed':False}
    seen=set()
    for line in (root/'flight-paths.txt').read_text(encoding='utf-8').strip().split(';'):
        a,b,length,cost=map(int,line.split(','))
        if a not in nodes or b not in nodes or a==b or length<=0 or cost<0 or (a,b) in seen:raise ValueError('invalid flight leg')
        seen.add((a,b));mask=nodes[a]['factionMask']&nodes[b]['factionMask'];paths.append({'from':a,'to':b,'lengthYards':length,'copper':cost,'factionMask':mask,'reviewed':False,'requiresUnlockCheck':True,'timingSeconds':None,'accessReview':not bool(mask) or nodes[a]['continentId']!=nodes[b]['continentId'] or bool(nodes[a]['class'] or nodes[b]['class'])})
    for line in (root/'transport-legs.txt').read_text(encoding='utf-8').splitlines():
        kind,name,c,x,y,tc,tx,ty=line.split('|');ships.append({'kind':kind,'name':name,'from':[int(c),float(x),float(y)],'to':[int(tc),float(tx),float(ty)],'reviewed':False,'timingSeconds':None,'waitSeconds':None,'factionReviewRequired':True})
    if (len(nodes),len(paths),len(ships))!=(69,290,25):raise ValueError('reference projection count mismatch')
    # Compare flight master NPC positions in world yards on known continents.
    for n in nodes.values():
        candidates=[]
        for s in world['referenceServices']:
            mid=s['zoneMapId']
            if s['kind']!='flight' or continent(mid)!=n['continentId'] or not ({'Alliance':1,'Horde':2,'Both':3}[s['faction']]&n['factionMask']):continue
            z=terrain.zone(mid)
            if not z:continue
            r=z['rect'];wx=r[2]-(r[2]-r[0])*s['y']/100;wy=r[3]-(r[3]-r[1])*s['x']/100;d=math.hypot(wx-n['worldX'],wy-n['worldY'])
            if d<=100:candidates.append({'npcId':s['npcId'],'name':s['name'],'mapId':mid,'x':s['x'],'y':s['y'],'deltaYards':round(d,2)})
        n['npcCandidates']=sorted(candidates,key=lambda s:s['deltaYards'])
    return {'source':'OpenMap client-derived Forever tables, build 1.60.1.70245; projection inspected remotely, not local raw-blob verified','flightSourceBlob':'4562d9fed2eba128c1c9f10467a795cc6339dcf2','placesSourceBlob':'1891d4d7a6ae585625d9c3e9e08040f0175a311b','flightNodes':list(nodes.values()),'flightPaths':paths,'transportLegs':ships,'status':'Reference topology only; no actionable live-reviewed edges. Missing timings, faction restrictions and discovery state require client observations.'}

def main():
    p=argparse.ArgumentParser();p.add_argument('--reference',required=True);p.add_argument('--world',required=True);p.add_argument('--terrain',required=True);p.add_argument('--out',required=True);a=p.parse_args()
    d=load_reference(a.reference,json.loads(Path(a.world).read_bytes()),Terrain(a.terrain))
    with Path(a.out).open('x',encoding='utf-8') as f:json.dump(d,f,indent=2,ensure_ascii=False,allow_nan=False)
    print('Flights',len(d['flightNodes']),len(d['flightPaths']),'NPC candidate matches',sum(bool(n['npcCandidates']) for n in d['flightNodes']),'transport legs',len(d['transportLegs']))
if __name__=='__main__':main()
