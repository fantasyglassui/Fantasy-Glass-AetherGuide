"""Offline reference repair, risk integration and terrain-scored draft optimization."""
import argparse,json,collections,csv,copy,math,itertools,hashlib,re,statistics,shutil
from pathlib import Path
from studio.terrain_ref import Terrain,convert
from studio.engine import point,World
from studio.intake import npcs
from routeio import write_json
from generate import database,compile_recipes,inventory

def read(p):return json.loads(Path(p).read_bytes())
def norm(s):return re.sub('[^a-z0-9]','',str(s or '').lower())
def tsv(path,rows,fields):
    with Path(path).open('w',encoding='utf-8',newline='') as f:
        w=csv.DictWriter(f,fields,delimiter='\t',extrasaction='ignore');w.writeheader();w.writerows(rows)

def correct(recipes,db,maps,report,findings):
    result=copy.deepcopy(recipes);gs={g['id']:g for gg in result['files'].values() for g in gg};changes=[];pending=[];npc={e['id']:e for e in report['enemies']}
    for f in findings:
        g=gs[f['guide_id']];s=g['steps'][int(f['step'])-1];qid=int(f['quest_id']);q=db[qid];status=f['status'];before=copy.deepcopy(s);reason=None
        if s.get('questId')!=qid:raise ValueError('audit identity mismatch')
        faction_ok=not q.get('side') or g.get('faction','Both')[0]==q['side']
        if status=='LEVEL_BELOW_REFERENCE' and s['action']=='ACCEPT' and faction_ok and type(q.get('req')) is int and 0<s.get('minLevel',0)<q['req']<=60:
            s['minLevel']=q['req'];reason='raise minimum to reference requirement'
        if status=='REFERENCE_COORDINATE_REVIEW' and s['action'] in ('ACCEPT','TURNIN') and not s.get('gameWaypoint') and faction_ok:
            p=q.get('start' if s['action']=='ACCEPT' else 'end') or {};mid=maps.get(p.get('z'));e=npc.get(p.get('id'),{});xy=(p.get('x'),p.get('y'))
            if mid==s.get('zoneMapId') and p.get('t')=='npc' and p.get('n') and norm(p['n']) in norm(s.get('note')) and all(type(v) in (int,float) and 0<=v<=100 for v in xy) and norm(e.get('name'))==norm(p['n']):
                ds=[math.hypot(loc['x']-xy[0],loc['y']-xy[1]) for loc in e.get('spawns',[]) if loc['zoneMapId']==mid]
                if ds and min(ds)<=.15 and max(ds)<=1:s['x'],s['y']=xy;s['coordUnit']='percent';reason='explicit endpoint, matching instruction name, NPC ID, map and spawn'
        if reason and before!=s:changes.append({**f,'reason':reason,'before':json.dumps(before,ensure_ascii=False),'after':json.dumps(s,ensure_ascii=False)})
        else:pending.append(f)
    return result,changes,pending

def reference_world(db,maps,npc,terrain):
    names=collections.defaultdict(list)
    for e in npc['enemies']:names[norm(e['name'])].append(e)
    risks=[];services=[];nodes={};enemies=[]
    for e in npc['enemies']:enemies.append({k:e[k] for k in ('id','name','maxLevel','elite','rare','reviewed','sourceGitBlob')})
    for s in npc['services']:
        p=point(s);candidate={**s,'terrainNode':terrain.locate(p),'referenceOnly':True};m=re.fullmatch(r'(Warrior|Paladin|Hunter|Rogue|Priest|Shaman|Mage|Warlock|Druid) Trainer',s.get('subName') or '',re.I)
        if s['kind']=='trainer' and m:candidate['classCandidate']=m[1].upper()
        services.append(candidate)
        if p not in nodes:nodes[p]={'id':f'ref-service-{len(nodes)+1}','zoneMapId':p[0],'x':p[1],'y':p[2],'coordUnit':'percent','services':[]}
        nodes[p]['services'].append({k:candidate[k] for k in ('kind','name','faction','reviewed','npcId','sourceGitBlob')})
    for q in db.values():
        matches=[];unresolved=[]
        for o in q.get('objs') or []:
            mid=maps.get(o.get('z'));opts=o.get('a') or []
            if o.get('t')!='npc' or not mid or not opts:unresolved.append(o.get('n'));continue
            ms=[]
            for e in names.get(norm(o.get('n')),[]):
                if any(s['zoneMapId']==mid and any(math.hypot(s['x']-a[0],s['y']-a[1])<=1.5 for a in opts if isinstance(a,list) and len(a)>=2) for s in e['spawns']):ms.append(e)
            if not ms:unresolved.append(o.get('n'));continue
            matches.extend(ms)
        if matches or unresolved:
            risks.append({'questId':q['id'],'enemyIds':sorted({e['id'] for e in matches}),'maxEnemyLevel':max((e['maxLevel'] for e in matches),default=None),'eliteCandidate':any(e['elite'] for e in matches),'rareCandidate':any(e['rare'] for e in matches),'unresolvedObjectives':unresolved,'reviewed':False,'risk':'unknown','evidence':'name + map + spawn proximity; not exhaustive objective linkage'})
    result={'nodes':list(nodes.values()),'edges':[],'enemies':enemies,'questRisks':[],'referenceQuestRisks':risks,'referenceServices':services,'status':'Reference-only data; only reviewed services, edges and risks are actionable.'};World(result);return result

def resolve_draft_endpoints(steps,db,npc,faction):
    """Propose only uniquely recorded NPC turn-ins, never infer an objective or a path."""
    byq=collections.defaultdict(list)
    for e in npc['enemies']:
        for q in e['questEnds']:byq[q].append(e)
    edits=[];out=copy.deepcopy(steps)
    for i,s in enumerate(out,1):
        if s['action']!='TURNIN' or not s.get('gameWaypoint') or point(s) is not None:continue
        q=db[s['questId']];explicit=q.get('end') or {};opts=byq[q['id']]
        if len(opts)!=1:continue
        e=opts[0]
        if explicit and (explicit.get('t')!='npc' or explicit.get('id')!=e['id']):continue
        if faction[0] not in (e.get('friendlyToFaction') or ''):continue
        loc=e.get('spawns') or []
        if not loc or len({p['zoneMapId'] for p in loc})!=1:continue
        first=loc[0]
        if any(math.hypot(p['x']-first['x'],p['y']-first['y'])>.25 for p in loc):continue
        if explicit.get('x') is not None and explicit.get('y') is not None and math.hypot(first['x']-explicit['x'],first['y']-explicit['y'])>.15:continue
        s.pop('gameWaypoint');s.update({k:first[k] for k in ('zoneMapId','x','y','coordUnit')});s['note']=f'Turn in {q["n"]} to {e["name"]} (reference candidate; verify in client).'
        edits.append({'step':i,'questId':q['id'],'npcId':e['id'],'npc':e['name'],'mapId':first['zoneMapId'],'x':first['x'],'y':first['y'],'evidence':'unique NPC questEnds association, faction-compatible, one mapped spawn cluster; not live verified'})
    return out,edits

def score_route(steps,terrain,start=None,speed=7.,unknown=300.,quest_seconds=180.,observed=None):
    counts=collections.Counter();seconds=0.;yards=0.;legs=[];prev=start;measure=observed or {}
    for i,s in enumerate(steps,1):
        dest=point(s);d,status=terrain.distance(prev,dest);key=(prev,dest)
        if key in measure:sec=measure[key];status='observed_leg'
        elif d is None:sec=unknown
        else:sec=d/speed;yards+=d
        seconds+=sec;counts[status]+=1;legs.append({'step':i,'from':prev,'to':dest,'status':status,'referenceYards':d,'seconds':round(sec,2)});prev=dest
    quests=sum(s['action']=='TURNIN' for s in steps)
    return {'travelSeconds':round(seconds,2),'referenceYards':round(yards,2),'questSeconds':quest_seconds*quests,'totalSeconds':round(seconds+quest_seconds*quests,2),'legCounts':dict(counts),'quests':quests,'status':'Modeled timings; unknown legs use explicit placeholder.'},legs

def interleave(a,b):
    for inds in itertools.combinations(range(len(a)+len(b)),len(a)):
        inds=set(inds);ia=iter(a);ib=iter(b);yield [next(ia) if i in inds else next(ib) for i in range(len(a)+len(b))]

def optimize(steps,terrain,db,levels,start=None):
    # XP strategy only: adjacent complete bundles. Preserve turn-in order, IDs, quest selection.
    res=[];edits=[];i=0
    def bundle(i):
        if i>=len(steps) or steps[i]['action']!='ACCEPT':return None
        qid=steps[i].get('questId');j=i+1
        while j<len(steps) and steps[j].get('questId')==qid and steps[j]['action']=='COMPLETE':j+=1
        if j>=len(steps) or steps[j].get('questId')!=qid or steps[j]['action']!='TURNIN':return None
        return steps[i:j+1],j+1
    def safe(g):return all(point(s) and not any(s.get(k) for k in ('choice','optional','gameWaypoint','dungeon','groupSize','excl','rep','class','race')) for s in g) and len(g)<=4
    while i<len(steps):
        one=bundle(i);two=bundle(one[1]) if one else None
        if not one or not two:res.append(steps[i]);i+=1;continue
        a,j=one;b,k=two;qa,qb=a[0]['questId'],b[0]['questId'];level=levels.get(qa,0)
        if not safe(a) or not safe(b) or not level or max(s.get('minLevel',1) for s in a+b)>level or max(db[qa].get('req') or 0,db[qb].get('req') or 0)>level or qa in set(db[qb].get('pre') or [])|set(b[0].get('pre') or []) or qb in set(db[qa].get('pre') or [])|set(a[0].get('pre') or []):res.append(steps[i]);i+=1;continue
        prev=point(res[-1]) if res else start;end=point(steps[k]) if k<len(steps) else None;pts=[prev]+[point(s) for s in a+b]+([end] if end else [])
        if None in pts or len({p[0] for p in pts})!=1:res.append(steps[i]);i+=1;continue
        def cost(seq):
            pp=[prev]+[point(s) for s in seq]+([end] if end else []);ds=[terrain.distance(x,y)[0] for x,y in zip(pp,pp[1:])];return sum(ds) if all(x is not None for x in ds) else math.inf
        old=cost(a+b);best=a+b;bc=old
        if math.isfinite(old):
            for seq in interleave(a,b):
                if seq[-1] is not b[-1]:continue
                v=cost(seq)
                if v+1<bc:best=seq;bc=v
        if bc<old:edits.append({'firstQuest':qa,'secondQuest':qb,'originalYards':round(old,2),'optimizedYards':round(bc,2),'savedYards':round(old-bc,2)});res.extend(best);i=k
        else:res.append(steps[i]);i+=1
    return res,edits

def observations(path,client_build=None):
    samples=collections.defaultdict(list)
    rows=read(path) if path else []
    if rows and not client_build:raise ValueError('Specify --client-build for measured travel data')
    modes={}
    for row in rows:
        if str(row.get('build'))!=str(client_build):continue
        if row.get('mode') not in ('walk','flight','ship','zeppelin','airship'):raise ValueError('Invalid observation mode')
        if not row.get('evidence') or not row.get('build') or type(row.get('seconds')) not in (int,float) or not math.isfinite(row['seconds']) or row['seconds']<=0:raise ValueError('invalid measurement')
        def pt(x):
            if not isinstance(x,list) or len(x)!=3:raise ValueError('invalid observation point')
            return point({'zoneMapId':x[0],'x':x[1],'y':x[2],'coordUnit':'percent'})
        key=(pt(row['from']),pt(row['to']))
        modes.setdefault(key,set()).add(row['mode']);samples[key].append(row['seconds'])
    return {k:statistics.median(v) for k,v in samples.items() if len(modes[k])==1}

def main():
    p=argparse.ArgumentParser(description=__doc__)
    for k in ('data','audit','recipes','out'):p.add_argument('--'+k,required=True)
    p.add_argument('--graph-cache');p.add_argument('--walk-yards-per-second',type=float,default=7.);p.add_argument('--unknown-seconds',type=float,default=300.);p.add_argument('--quest-seconds',type=float,default=180.);p.add_argument('--observations');p.add_argument('--client-build')
    a=p.parse_args();data=Path(a.data);audit=Path(a.audit);out=Path(a.out);out.mkdir(parents=True,exist_ok=False)
    if not all(math.isfinite(v) and v>0 for v in (a.walk_yards_per_second,a.unknown_seconds,a.quest_seconds)):raise ValueError('positive finite timing assumptions required')
    for name,meta in read(audit/'source-integrity.json').items():
        if hashlib.sha256((data/name).read_bytes()).hexdigest()!=meta['sha256']:raise ValueError('input hash mismatch: '+name)
    db,_=database(data/'quests.json');maps=read(audit/'reference-maps.json');npc=npcs(data/'npcs.lua',read(data/'area-map.json'))
    if a.graph_cache:
        shutil.copytree(a.graph_cache,out/'terrain');terrain_report=read(out/'terrain'/'manifest.json');assert terrain_report['sourceGitBlob']==read(audit/'source-integrity.json')['terrain.lua']['gitBlob']
    else:terrain_report=convert(data/'terrain.lua',out/'terrain')
    terrain=Terrain(out/'terrain');print('Terrain maps',len(terrain_report['maps']),flush=True)
    world=reference_world(db,maps,npc,terrain)
    from studio.transport_ref import load_reference
    world['referenceTransport']=load_reference(Path(__file__).resolve().parent/'reference-data',world,terrain);write_json(out/'transport-reference.json',world['referenceTransport']);write_json(out/'reference-world.json',world);print('NPCs, services, quest risks',len(world['enemies']),len(world['referenceServices']),len(world['referenceQuestRisks']),flush=True)
    with (audit/'priority-review.tsv').open(encoding='utf-8-sig',newline='') as f:findings=list(csv.DictReader(f,delimiter='\t'))
    orig=read(a.recipes);corr,changes,pending=correct(orig,db,maps,npc,findings);write_json(out/'corrected-recipes-DRAFT.json',corr);fields=['priority','guide_id','step','quest_id','status','detail'];tsv(out/'corrections.tsv',changes,fields+['reason','before','after']);tsv(out/'pending-review.tsv',pending,fields);inventory(corr['files'],out/'corrected-inventory.tsv');compile_recipes(corr['files'],out/'corrected-lua-DRAFT');print('Proposed corrections',len(changes),flush=True)
    measured=observations(a.observations,a.client_build);results=[];drafts={}
    for side in ('alliance','horde'):
        plan=read(audit/f'{side}-plan.json');start=point(plan['start'])
        for strategy in ('xp','beam'):
            base=audit/f'{side}-build'/strategy;g=next(iter(read(base/'recipe.json')['files'].values()))[0];sim=read(base/'simulation.json');steps=g['steps'];levels={e['questId']:e['fromLevel'] for e in sim.get('events',[]) if e['kind']=='quest'}
            before,legs=score_route(steps,terrain,start,a.walk_yards_per_second,a.unknown_seconds,a.quest_seconds,measured)
            resolved,endpoint_edits=resolve_draft_endpoints(steps,db,npc,g['faction'])
            resolved_score,_=score_route(resolved,terrain,start,a.walk_yards_per_second,a.unknown_seconds,a.quest_seconds,measured)
            new,edits=optimize(resolved,terrain,db,levels,start) if strategy=='xp' else (resolved,[])
            after,newlegs=score_route(new,terrain,start,a.walk_yards_per_second,a.unknown_seconds,a.quest_seconds,measured)
            if after['totalSeconds']>resolved_score['totalSeconds']:new,edits=resolved,[];after,newlegs=score_route(new,terrain,start,a.walk_yards_per_second,a.unknown_seconds,a.quest_seconds,measured)
            g=copy.deepcopy(g);g['steps']=new;g['id']+='_terrain_v4';g['title']+=' — terrain reference v4';drafts[f'{side}-{strategy}.lua']=[g];folder=out/f'{side}-{strategy}';folder.mkdir();write_json(folder/'legs.json',newlegs);write_json(folder/'batch-edits.json',edits);write_json(folder/'endpoint-edits.json',endpoint_edits)
            r={'faction':side,'strategy':strategy,'before':before,'after':after,'localBatches':len(edits),'referenceEndpointsResolved':len(endpoint_edits),'afterEndpointResolution':resolved_score,'originalSimLevel':sim['level'],'originalSimXP':sim['xpEarned'],'modeledXPPerHour':round(sim['xpEarned']*3600/after['totalSeconds'],2)};results.append(r);print(side,strategy,'legs',after['legCounts'],'batches',len(edits),flush=True)
    write_json(out/'optimized-drafts.json',{'schema':1,'files':drafts});compile_recipes(drafts,out/'optimized-lua-DRAFT');write_json(out/'comparison.json',results)
    summary={'maps':len(terrain_report['maps']),'nodes':sum(x['nodes'] for x in terrain_report['maps']),'directedEdges':sum(x['directedEdges'] for x in terrain_report['maps']),'gatePairs':len(terrain_report['gates']),'npcRecords':len(world['enemies']),'services':len(world['referenceServices']),'terrainAttachedServices':sum(s['terrainNode'] is not None for s in world['referenceServices']),'riskCandidates':len(world['referenceQuestRisks']),'riskLinked':sum(bool(r['enemyIds']) for r in world['referenceQuestRisks']),'corrections':dict(collections.Counter(x['status'] for x in changes)),'pendingFindings':len(pending),'measuredLegs':len(measured),'timingAssumptions':{'walkYardsPerSecond':a.walk_yards_per_second,'unknownSeconds':a.unknown_seconds,'questSeconds':a.quest_seconds},'status':'Reference-only drafts; live verification required.'};write_json(out/'summary.json',summary);print(json.dumps(summary,indent=2))
if __name__=='__main__':main()
