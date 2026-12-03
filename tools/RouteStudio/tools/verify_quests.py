#!/usr/bin/env python3
"""Compare the AetherGuide step inventory against an explicit local Forever XP snapshot.
Non-destructive. Reference matches are not live verification. Requires Python 3.9+.
"""
import argparse, base64, collections, csv, hashlib, json, math, pathlib, re, urllib.request
SHA='1fcb6684dd1cecfea439a421f5537f0a0c4de5b9'
URL='https://api.github.com/repos/Jweyant/forever-xp/git/blobs/'+SHA

def git_sha(raw): return hashlib.sha1(f'blob {len(raw)}\0'.encode()+raw).hexdigest()
def download(target):
    req=urllib.request.Request(URL,headers={'Accept':'application/vnd.github+json','User-Agent':'AetherGuide-dev-verifier'})
    with urllib.request.urlopen(req,timeout=60) as response: data=json.load(response)
    raw=base64.b64decode(data['content']); assert git_sha(raw)==SHA,'Pinned blob checksum mismatch'
    pathlib.Path(target).write_bytes(raw)

def read_tsv(path):
    with open(path,encoding='utf-8-sig',newline='') as f: return list(csv.DictReader(f,delimiter='\t'))
def norm(s): return re.sub(r'[^a-z0-9]','',str(s or '').lower())
def num(v):
    try: n=float(v); return n if math.isfinite(n) else None
    except (ValueError,TypeError): return None

def candidates(q,r):
    action=r['action']
    if action=='ACCEPT': return [(q['start'], 'start')] if q.get('start') else []
    if action=='TURNIN':
        if q.get('end'): return [(q['end'],'end')]
        # Export omits an end that shares a name/zone with start, and may omit an unknown end.
        return [(q['start'],'end inferred from start (not confirmed)')] if q.get('start') else []
    if action=='COMPLETE':
        name=norm(r.get('objective'))
        if not name: return []
        return [(dict(n=o.get('n'),z=o.get('z'),x=xy[0],y=xy[1]),'objective spawn') for o in q.get('objs',[]) if norm(o.get('n'))==name for xy in o.get('a',[]) if isinstance(xy,list) and len(xy)>=2]
    return []

def assess(r,q,maps,observations,tolerance):
    issues=[]; add=lambda status,detail: issues.append((status,detail))
    if q is None: return [('QUEST_ID_NOT_FOUND','Absent from reference; may be missing upstream')]
    add('QUEST_ID_REFERENCE_MATCH','Quest ID exists in reference')
    req=num(q.get('req')); minimum=num(r.get('min_level'))
    if r['action']=='ACCEPT':
        if req is not None and req>0:
            if minimum is None: add('LEVEL_UNSPECIFIED',f'Reference minimum {req:g}; route has no explicit minimum')
            elif minimum<req: add('LEVEL_BELOW_REFERENCE',f'Route {minimum:g}; reference {req:g}')
            elif minimum>req: add('LEVEL_CONSERVATIVE',f'Route {minimum:g}; reference {req:g} (may be deliberate)')
        if q.get('side') in ('A','H') and r['faction'] in ('Alliance','Horde') and r['faction'][0]!=q['side']: add('FACTION_REVIEW','Reference faction differs from guide')
        ref={int(v) for v in q.get('pre',[]) if isinstance(v,int)}; route={int(v) for v in r.get('pre','').split(',') if v.isdigit()}
        if ref-route: add('PREREQUISITE_REFERENCE_REVIEW',f'Reference candidates not explicitly listed: {sorted(ref-route)}; flattened/truncated reference cannot establish AND/OR semantics')
        if route-ref: add('PREREQUISITE_ROUTE_ONLY',f'Route candidates not listed in reference: {sorted(route-ref)}; may be intentional or reference incomplete')
    if r.get('game_waypoint')=='yes':
        live=observations.get((r['guide_id'],r['step']))
        if live and live.get('questId')==r['quest_id'] and live.get('mapId') and num(live.get('x')) is not None and num(live.get('y')) is not None and 0<=num(live.get('x'))<=100 and 0<=num(live.get('y'))<=100:
            add('SERVER_WAYPOINT_OBSERVED',f"Client {live.get('build')}: map {live['mapId']} {live['x']},{live['y']}; not proof of stage or terrain")
        else: add('SERVER_WAYPOINT_PENDING','Client returned no recorded waypoint; use /ag verifyquest at the relevant stage')
        return issues
    x,y=num(r.get('x')),num(r.get('y'))
    if r.get('unit')=='normalized' and x is not None and y is not None: x,y=x*100,y*100
    if x is None or y is None or not 0<=x<=100 or not 0<=y<=100: return issues+[('STATIC_COORDINATE_INVALID','Missing/out-of-range percent coordinates')]
    zone=maps.get(r.get('map_id'))
    if not zone: return issues+[('MAP_CROSSWALK_REQUIRED','No verified map ID/name mapping for '+r.get('map_id',''))]
    cs=candidates(q,r)
    if not cs: return issues+[('REFERENCE_LOCATION_UNAVAILABLE','No applicable endpoint or named objective spawn in reference')]
    same=[(p,k) for p,k in cs if norm(p.get('z'))==norm(zone) and num(p.get('x')) is not None and num(p.get('y')) is not None]
    if not same: return issues+[('REFERENCE_ZONE_OR_COORDINATE_REVIEW','No comparable named-zone coordinate; zone naming, alternate spawns or incomplete data may explain')]
    d,p,k=min(((math.hypot(x-float(p['x']),y-float(p['y'])),p,k) for p,k in same),key=lambda t:t[0])
    status='REFERENCE_COORDINATE_NEAR' if d<=tolerance else 'REFERENCE_COORDINATE_REVIEW'
    if 'inferred' in k and d<=tolerance: status='REFERENCE_END_INFERRED_NEAR'
    add(status,f'{k}; {p.get("n","")} at {p["x"]},{p["y"]}; delta {d:.2f} percentage points; not a live path check')
    return issues

def main():
    ap=argparse.ArgumentParser(description=__doc__); ap.add_argument('--steps',required=True); ap.add_argument('--db',required=True); ap.add_argument('--download',action='store_true',help='Fetch pinned public blob into --db (requires Internet)'); ap.add_argument('--map-export',action='append',default=[],help='TSV exported by /ag verifyquest export; repeatable');ap.add_argument('--maps',help='Optional JSON object mapping map IDs to confirmed English map names');ap.add_argument('--out',required=True);ap.add_argument('--tolerance',type=float,default=2.0)
    a=ap.parse_args(); assert 0<=a.tolerance<=20 and math.isfinite(a.tolerance),'Invalid tolerance'
    if a.download: download(a.db)
    raw=pathlib.Path(a.db).read_bytes(); data=json.loads(raw); assert isinstance(data,list),'Expected Forever XP quest array'
    qdb={q['id']:q for q in data if isinstance(q,dict) and isinstance(q.get('id'),int)}; maps=json.loads(pathlib.Path(a.maps).read_text(encoding="utf-8-sig")) if a.maps else {}; maps={str(v):k for k,v in maps.items()} if maps and all(type(v) is int for v in maps.values()) else maps; obs={}
    for path in a.map_export:
        for r in read_tsv(path):
            if r.get('mapName') and r.get('mapId'): maps[r['mapId']]=r['mapName']
            if r.get('kind')=='OBS': obs[r['guideId'],r['step']]=r
    rows=read_tsv(a.steps); counts=collections.Counter(); ids=set()
    with open(a.out,'w',encoding='utf-8',newline='') as f:
        w=csv.writer(f,delimiter='\t');w.writerow(['guide_id','step','quest_id','status','detail'])
        for r in rows:
            q=int(r['quest_id'] or 0)
            if q<=0: continue
            ids.add(q)
            for status,detail in assess(r,qdb.get(q),maps,obs,a.tolerance): counts[status]+=1;w.writerow([r['guide_id'],r['step'],q,status,detail])
    result={'source_git_blob_sha':git_sha(raw),'pinned_snapshot':git_sha(raw)==SHA,'source_record_count':len(qdb),'unique_route_quest_ids':len(ids),'reference_id_matches':len(ids & qdb.keys()),'missing_ids':sorted(ids-qdb.keys()),'map_ids_with_names':len(maps),'statuses':dict(counts),'scope':'Reference checks and explicit recorded client observations; no automatic edits or route optimization.'}
    pathlib.Path(a.out+'.summary.json').write_text(json.dumps(result,indent=2)+'\n',encoding='utf-8');print(json.dumps(result,indent=2))
if __name__=='__main__': main()
