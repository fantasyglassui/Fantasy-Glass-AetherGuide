"""Normalize external world inputs; source reference != live review."""
import argparse,csv,json,math,re,copy
from pathlib import Path
from .engine import World,point,coords
from .worldtools import terrain_graph
from routeio import read_json
from generate import digest

def area_map(zones):
    if not isinstance(zones,list):raise ValueError('Expected zones array')
    result={}
    for row in zones:
        a,m=row.get('areaId'),row.get('uiMapId')
        if type(a) is int and a>0 and type(m) is int and m>0:
            if str(a) in result and result[str(a)]!=m:raise ValueError('Conflicting area map')
            result[str(a)]=m
    return result

def merge_world(world,npc_report,transport,review):
    """Promotion requires an explicit reviewed row for each NPC point/transport link.
    Unknown class or faction never inferred. Terrain grid graph must be supplied separately.
    """
    result=copy.deepcopy(world);nodes=result.setdefault('nodes',[]);edges=result.setdefault('edges',[]);enemies={e['id']:e for e in result.get('enemies',[])}
    lookup={point(n):n for n in nodes};ids={n['id'] for n in nodes};source=review.get('provenance')
    if not source:raise ValueError('Review provenance required')
    # Preserve existing reviewed enemy rows, never overwrite with reference-only data.
    for e in npc_report.get('enemies',[]):
        if e['id'] not in enemies:enemies[e['id']]={k:e[k] for k in ('id','name','maxLevel','elite','rare','reviewed','sourceGitBlob')}
    for e in review.get('enemies',[]):
        k=e['id']; old=enemies.get(k)
        if not old or not e.get('evidence') or e.get('reviewed') is not True or type(e.get('maxLevel')) is not int or type(e.get('elite')) is not bool or type(e.get('rare')) is not bool:raise ValueError('Incomplete enemy review')
        enemies[k]={**old,**e,'reviewSource':source}
    candidates={(e['npcId'],e['kind'],point(e)):e for e in npc_report.get('services',[])}
    for e in review.get('services',[]):
        p=point(e); c=candidates.get((e['npcId'],e['kind'],p))
        if not c or e.get('reviewed') is not True or not e.get('evidence'):raise ValueError('Service review must match source candidate and include evidence')
        if e['kind']=='trainer' and not e.get('class'):raise ValueError('Class trainer requires reviewed class')
        if p not in lookup:
            n={'id':f'npc-{e["npcId"]}-{p[0]}-{p[1]}-{p[2]}',**coords(p),'services':[]}
            if n['id'] in ids:raise ValueError('Node ID collision')
            ids.add(n['id']);nodes.append(n);lookup[p]=n
        n=lookup[p];svc={'kind':c['kind'],'name':c['name'],'faction':c['faction'],'reviewed':True,'source':source,'evidence':e['evidence'],'npcId':c['npcId']}
        if 'class' in e:svc['class']=e['class']
        if 'capabilities' in e:svc['capabilities']=e['capabilities']
        if svc not in n.setdefault('services',[]):n['services'].append(svc)
    # Only import explicit observed connections, with exact endpoints and seconds.
    for e in transport:
        if e.get('reviewed') is not True or not e.get('evidence') or e.get('mode') not in ('flight','ship','walk'):raise ValueError('Transport must have reviewed evidence')
        if e['from'] not in ids or e['to'] not in ids:raise ValueError('Transport endpoints must be existing nodes')
        if e not in edges:edges.append(dict(e))
    risk_rows={r['questId']:r for r in result.get('questRisks',[])}
    for r in review.get('questRisks',[]):
        if r.get('reviewed') is not True or not r.get('evidence') or not r.get('enemyIds') or any(eid not in enemies or enemies[eid].get('reviewed') is not True for eid in r['enemyIds']):raise ValueError('Quest risk requires reviewed enemy IDs and evidence')
        if type(r.get('questId')) is not int or r['questId']<=0:raise ValueError('Invalid quest risk ID')
        risk_rows[r['questId']]=dict(r)
    result['questRisks']=sorted(risk_rows.values(),key=lambda r:r['questId'])
    result['enemies']=sorted(enemies.values(),key=lambda e:e['id']);World(result);return result

def terrain_inventory(path):
    raw=Path(path).read_bytes();txt=raw.decode('utf-8-sig');g=re.search(r'SL\.TerrainHiGrid\s*=\s*(\d+)',txt)
    if not g:raise ValueError('Unsupported terrain format')
    rows=[{'zoneMapId':int(m[1]),'encodedLength':len(m[2])} for m in re.finditer(r'^SL\.TerrainHi\[(\d+)\]\s*=\s*"([.PQ0-9A-Za-z+/{}]+)"',txt,re.M)]
    if not rows:raise ValueError('No terrain regions found')
    return {'sourceGitBlob':digest(raw),'grid':int(g[1]),'maps':rows,'status':'Coverage inventory only; compressed region graph has no absolute heights; not a reviewed AetherGuide walking graph'}

def main():
    a=argparse.ArgumentParser(description=__doc__);s=a.add_subparsers(dest='cmd',required=True)
    f=s.add_parser('area-map');f.add_argument('--zones',required=True);f.add_argument('--out',required=True)
    f=s.add_parser('terrain-inventory');f.add_argument('--source',required=True);f.add_argument('--out',required=True)
    f=s.add_parser('merge');
    for n in ('world','npcs','transport','review','out'):f.add_argument('--'+n,required=True)
    p=a.parse_args()
    d=area_map(read_json(p.zones)) if p.cmd=='area-map' else terrain_inventory(p.source) if p.cmd=='terrain-inventory' else merge_world(read_json(p.world),read_json(p.npcs),read_json(p.transport),read_json(p.review))
    with Path(p.out).open('x',encoding='utf-8') as f:json.dump(d,f,indent=2,ensure_ascii=False,allow_nan=False)
if __name__=='__main__':main()
