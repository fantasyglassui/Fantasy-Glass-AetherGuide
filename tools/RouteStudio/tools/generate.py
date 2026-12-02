#!/usr/bin/env python3
"""Standalone, non-destructive AetherGuide route compiler and draft planner."""
import argparse, csv, hashlib, json, math, re, sys, urllib.request, base64
from pathlib import Path
from routeio import extract, render, read_guides, read_json, write_json, safe_path
SHA='1fcb6684dd1cecfea439a421f5537f0a0c4de5b9'
URL='https://api.github.com/repos/Jweyant/forever-xp/git/blobs/'+SHA
CATEGORIES={'campaign':'Complete Campaign (12-60)','speed':'Speed route (12-60)','alt':'Alt route (12-60)','hardcore':'Hardcore-safe route (12-60)','dungeon':'Dungeon quests','starter':'Starter Zones (Free)'}
ACTIONS={'ACCEPT','COMPLETE','TURNIN','TRAVEL','HEARTH','GRIND','BUY','TRAIN','FLY','CHECKLIST','ACQUIRE','EQUIP','REPUTATION','ATTUNE','INSTANCE','BOSS','ENCHANT'}
def digest(raw):return hashlib.sha1(f'blob {len(raw)}\0'.encode()+raw).hexdigest()
def database(path):
    raw=Path(path).read_bytes(); data=json.loads(raw); db={}
    if not isinstance(data,list):raise ValueError('Expected Forever XP JSON quest array')
    for q in data:
        if not isinstance(q,dict) or type(q.get('id')) is not int or q['id']<=0 or q['id'] in db:raise ValueError('Invalid or duplicate quest ID')
        db[q['id']]=q
    return db,digest(raw)
def download(path):
    req=urllib.request.Request(URL,headers={'User-Agent':'AetherGuide-RouteGenerator','Accept':'application/vnd.github+json'})
    with urllib.request.urlopen(req,timeout=60) as r:raw=base64.b64decode(json.load(r)['content'],validate=False)
    if digest(raw)!=SHA:raise ValueError('Pinned database hash mismatch')
    with Path(path).open('xb') as f:f.write(raw)
def validate(g):
    if not isinstance(g.get('id'),str) or not g['id'] or len(g['id'])>200 or not g.get('title') or not g.get('steps') or len(g['steps'])>20000:raise ValueError('Invalid guide metadata')
    if g.get('faction','Both') not in ('Alliance','Horde','Both'):raise ValueError('Invalid faction')
    if not 1<=g.get('minLevel',1)<=g.get('maxLevel',60)<=255:raise ValueError('Invalid level band')
    ids=set(); opts={o['id'] for c in g.get('choices',[]) for o in c['options']}
    for i,s in enumerate(g['steps'],1):
        def fail(m):raise ValueError(f"{g['id']} step {i}: {m}")
        if s.get('action') not in ACTIONS:fail('invalid action')
        if s['action'] in ('ACCEPT','COMPLETE','TURNIN') and (type(s.get('questId')) is not int or s['questId']<=0):fail('invalid quest ID')
        if s.get('stepId'):
            if s['stepId'] in ids:fail('duplicate stable ID')
            ids.add(s['stepId'])
        coords=[s.get(k) for k in ('zoneMapId','x','y')]; unit=s.get('coordUnit','percent')
        if unit not in ('percent','normalized'):fail('invalid coordinate unit')
        if not (s.get('gameWaypoint') is True and s.get('questId',0)>0 and all(v is None for v in coords)):
            if type(coords[0]) is not int or coords[0]<=0 or coords[0]==1600 or not all(type(v) in (int,float) and math.isfinite(v) and 0<=v<=(1 if unit=='normalized' else 100) for v in coords[1:]):fail('invalid coordinates')
        if s.get('choice') and not set(s['choice'] if isinstance(s['choice'],list) else [s['choice']])<=opts:fail('unknown choice')
        if 'preNeed' in s and not 0<=s['preNeed']<=len(s.get('pre',[])):fail('invalid prerequisite count')
        if s['action']=='GRIND' and not s.get('level'):fail('missing grind level')
        if s['action'] in ('BUY','ACQUIRE','EQUIP') and not s.get('itemId'):fail('missing item ID')
        if s['action']=='REPUTATION' and (type(s.get('factionId')) is not int or s['factionId']<=0 or not 1<=s.get('standing',7)<=8):fail('invalid reputation target')
        if s['action']=='ATTUNE' and (type(s.get('questId')) is not int or s['questId']<=0):fail('invalid attunement quest')
    return g

def compile_recipes(files,out):
    # Never overwrite a source or prior generation. Validate before creating output.
    seen=set(); prepared={}
    for name,guides in files.items():
        p=safe_path(name)
        if p.suffix!='.lua':raise ValueError('Expected .lua output')
        for g in guides:
            validate(g)
            if g['id'] in seen:raise ValueError('Duplicate guide ID '+g['id'])
            seen.add(g['id'])
        data=render(guides)
        if read_guides(data)!=guides:raise ValueError('Serialization mismatch: '+name)
        prepared[p]=data
    out=Path(out);out.mkdir(parents=True,exist_ok=False)
    for p,data in prepared.items():
        target=out/p;target.parent.mkdir(parents=True,exist_ok=True);target.write_text(data,encoding='utf-8')
    links=[{'guide':g['id'],'next':g['nextGuideId']} for gs in files.values() for g in gs if g.get('nextGuideId') and g['nextGuideId'] not in seen]
    report={'guides':len(seen),'steps':sum(len(g['steps']) for gs in files.values() for g in gs),'files':len(files),'external_guide_links':links,'status':'data round-trip checked; not live gameplay verification'}
    write_json(out/'build-report.json',report);return report

def eligible(q,p):
    if q.get('side') not in (None,'',p['faction'][0]):return False
    lv=q.get('lv'); req=q.get('req')
    if type(lv) is not int or not p['minLevel']<=lv<=p['maxLevel'] or type(req) is not int or req>p['maxLevel']:return False
    if q.get('rep') and not p.get('includeRepeatable'):return False
    if q.get('cls') and (not p.get('class') or p['class'].upper() not in [c.upper() for c in q['cls']]):return False
    return True

def discover(db,p):
    if p.get('faction') not in ('Alliance','Horde') or not 1<=p['minLevel']<=p['maxLevel']<=60 or not p.get('zones'):raise ValueError('Invalid discovery plan')
    zones=set(p['zones']);return [q['id'] for q in sorted(db.values(),key=lambda q:(q.get('lv') or 0,q['id'])) if q.get('z') in zones and eligible(q,p)]

def position(place,maps):
    if not isinstance(place,dict):return None
    m=maps.get(place.get('z')); x,y=place.get('x'),place.get('y')
    if type(m) is int and m>0 and all(type(v) in (int,float) and math.isfinite(v) and 0<=v<=100 for v in (x,y)):return {'zoneMapId':m,'x':x,'y':y,'coordUnit':'percent'}
    return None

def objective_point(q,maps):
    objs=q.get('objs') or []
    if len(objs)!=1:return None # cannot infer objective slots or order from flattened export
    o=objs[0]; points=[v for v in o.get('a',[]) if isinstance(v,list) and len(v)==2 and position({'z':o.get('z'),'x':v[0],'y':v[1]},maps)]
    if not points:return None
    # Actual recorded spawn closest to the centroid, not an invented average coordinate.
    center=[sum(v[i] for v in points)/len(points) for i in (0,1)]
    x,y=min(points,key=lambda v:(sum((v[i]-center[i])**2 for i in (0,1)),v))
    return position({'z':o.get('z'),'x':x,'y':y},maps)

def plan_route(db,p,maps):
    family=p.get('family','campaign'); faction=p['faction']; startlevel=p['minLevel']; maxlevel=p['maxLevel']
    if faction not in ('Alliance','Horde') or family not in CATEGORIES or not 1<=startlevel<=maxlevel<=60:raise ValueError('Invalid faction, family, level band')
    if not isinstance(p.get('zones'),list) or not p['zones'] or any(not isinstance(z,str) or not z for z in p['zones']):raise ValueError('Specify zone names')
    if 'start' in p and not position({'z':'start','x':p['start'].get('x'),'y':p['start'].get('y')},{'start':p['start'].get('zoneMapId')}):raise ValueError('Invalid start position')
    cap=p.get('questLogCap',15)
    if type(cap) is not int or not 1<=cap<=25:raise ValueError('questLogCap must be 1–25')
    overrides=p.get('overrides',{}); external=set(p.get('completedQuestIds',[])); excluded=set(p.get('excludeQuestIds',[])); candidates=p['questIds'] if 'questIds' in p else discover(db,p); pool={}; report=[]
    def issue(q,status,detail):report.append({'questId':q,'status':status,'detail':detail})
    for qid in dict.fromkeys(candidates):
        if qid in excluded or qid in external:continue
        q=db.get(qid);o=overrides.get(str(qid),{})
        if not q or not eligible(q,p):issue(qid,'EXCLUDED','Missing reference or faction/class/level/repeatable filter');continue
        if o.get('exclude'):issue(qid,'EXCLUDED','Manifest exclusion');continue
        if family=='hardcore' and (o.get('riskReviewed') is not True or o.get('risk')!='low' or not o.get('steps')):issue(qid,'EXCLUDED','Hardcore requires explicitly reviewed low-risk quest and authored steps');continue
        if family=='dungeon' and not o.get('steps'):issue(qid,'EXCLUDED','Dungeon requires authored steps and reviewed entrance/objectives');continue
        if o.get('race') and p.get('race') not in (o['race'] if isinstance(o['race'],list) else [o['race']]):issue(qid,'EXCLUDED','Race constraint');continue
        authored=(o.get('steps') or [{}])[0]
        pre=o.get('pre',authored.get('pre',q.get('pre',[])));need=o.get('preNeed',authored.get('preNeed',len(pre)))
        if not isinstance(pre,list) or any(type(i) is not int or i<=0 for i in pre) or len(set(pre))!=len(pre) or type(need) is not int or not 0<=need<=len(pre):raise ValueError(f'Invalid prerequisites for {qid}')
        if 'pre' not in o and 'pre' not in authored and pre:issue(qid,'REVIEW_PREREQUISITES','Flattened reference: treating all listed prerequisites as required until reviewed')
        if not o.get('restrictionsReviewed'):issue(qid,'REVIEW_RESTRICTIONS','Reference may omit race, reputation, exclusive chain, item-start or faction constraints')
        name=q.get('n') or f'Quest {qid}'; steps=[]
        req=max(1,q.get('req') or 1,o.get('minLevel',1));
        if req>maxlevel:issue(qid,'EXCLUDED','Reviewed minimum exceeds level band');continue
        if o.get('steps'):
            steps=[dict(s) for s in o['steps']]
            if any(s.get('questId',qid)!=qid for s in steps):raise ValueError(f'Authored steps for {qid} reference another quest')
            if steps[0].get('action')!='ACCEPT' or steps[-1].get('action')!='TURNIN' or any(s.get('action')!='COMPLETE' for s in steps[1:-1]):raise ValueError(f'Authored steps must be ACCEPT, zero or more COMPLETE, TURNIN: {qid}')
        else:
            a=position(q.get('start'),maps);b=position(q.get('end'),maps);c=objective_point(q,maps)
            if not a:issue(qid,'EXCLUDED','No mapped quest pickup; provide authored start');continue
            if (q.get('start') or {}).get('t') not in ('npc','object'):issue(qid,'EXCLUDED','Unknown or item-start pickup; author manually');continue
            steps.append(dict(action='ACCEPT',**a,note=f'Accept {name} from {q["start"].get("n","quest giver")}.'))
            # A missing objective list is NOT proof of a delivery quest.
            if q.get('objs') and o.get('deliveryConfirmed'):raise ValueError(f'Delivery override conflicts with recorded objectives: {qid}')
            if not o.get('deliveryConfirmed'):
                note=f'{name}: {q.get("obj") or "Complete all quest objectives using the quest log."}'
                steps.append(dict(action='COMPLETE',**(c or {'gameWaypoint':True}),note=note))
                if not c:issue(qid,'REVIEW_OBJECTIVE','Dynamic waypoint; objective slots or coordinates unavailable or ambiguous')
            if not b:issue(qid,'REVIEW_TURNIN','End missing or unmapped; use game waypoint, do not infer start equals end')
            steps.append(dict(action='TURNIN',**(b or {'gameWaypoint':True}),note=f'Turn in {name}'+(f' to {q["end"].get("n","quest giver")}' if b else ' at the quest-log destination')+'.'))
        def applies(s):
            for k,player in [('class',p.get('class')),('race',p.get('race')),('faction',faction)]:
                v=o.get(k,s.get(k))
                if v is not None and (not player or str(player).upper() not in [str(t).upper() for t in (v if isinstance(v,list) else [v])]):return False
            return not s.get('optional')
        if not all(applies(s) for s in steps):issue(qid,'EXCLUDED','Authored stage restriction or optional stage not compatible with selected character');continue
        for i,s in enumerate(steps):
            s['questId']=qid;s.setdefault('stepId',f'q{qid}:{s["action"].lower()}:{i+1}' if s['action']=='COMPLETE' else f'q{qid}:{s["action"].lower()}')
            if q.get('cls'):s.setdefault('class',[c.upper() for c in q['cls']])
            for k in ('race','class','excl','rep'):
                if k in o:s[k]=o[k]
            if 'class' in s:s['class']=[c.upper() for c in s['class']] if isinstance(s['class'],list) else s['class'].upper()
            if s['action']=='ACCEPT':
                s['minLevel']=max(req,s.get('minLevel',1))
                s.pop('pre',None);s.pop('preNeed',None)
                if pre:s.update(pre=pre,preNeed=need)
            if family=='hardcore':s.setdefault('warn','Hardcore: use only reviewed travel corridors; risk can change.')
        pool[qid]={'q':q,'steps':steps,'pre':set(pre),'need':need,'index':0,'excl':set(steps[0].get('excl',[]))}
    done=set(external);active=set();out=[];pos=p.get('start'); zone_order={z:i for i,z in enumerate(p['zones'])}; start=pos if isinstance(pos,dict) else None;pos=start
    chosen_exclusions=set()
    while pool:
        for qid in list(pool):
            v=pool[qid]
            if v['index']==0 and (qid in chosen_exclusions or v['excl'] & (done|active)):
                issue(qid,'EXCLUDED','Exclusive quest conflicts with completed or accepted quest');del pool[qid]
        if not pool:break
        ready=[]
        for qid,v in pool.items():
            if v['index']==0 and (len(active)>=cap or len(v['pre']&done)<v['need']):continue
            s=v['steps'][v['index']];q=v['q']; m=s.get('zoneMapId'); same=pos and m and m==pos.get('zoneMapId') and 'x' in pos
            dist=math.hypot(s['x']-pos['x'],s['y']-pos['y']) if same else 120 if m else 180
            # Map percentage geometry is only an ordering heuristic, never a travel path.
            priority=dist+(0 if qid in active else 4)+(0 if s['action']=='TURNIN' else 2)
            if family=='speed':priority-=min(20,max(0,q.get('xp') or 0)/500)
            elif family=='alt':priority+=3 if q.get('new') else 0
            elif family=='hardcore':priority=0 if qid in active else 1
            ready.append((priority,zone_order.get(q.get('z'),999),q.get('lv') or 0,qid))
        if not ready:
            for qid,v in sorted(pool.items()):issue(qid,'BLOCKED_PREREQUISITES',f'Need {v["need"]}; unresolved {sorted(v["pre"]-done)} (missing external quest or cycle)')
            break
        _,_,_,qid=min(ready);v=pool[qid];s=v['steps'][v['index']];out.append(s)
        if 'zoneMapId' in s:pos=s
        if s['action']=='ACCEPT':active.add(qid);chosen_exclusions.update(v['excl'])
        v['index']+=1
        if v['index']==len(v['steps']):active.discard(qid);done.add(qid);del pool[qid]
    if not out:return None,report
    gid=p.get('id') or 'generated_'+family+'_'+faction.lower()+'_'+str(startlevel)+'_'+str(maxlevel)
    if not re.fullmatch(r'[A-Za-z0-9_-]{1,160}',gid):raise ValueError('Invalid guide ID')
    # No TOC is produced, and title explicitly marks the result as a draft.
    g={'id':gid,'title':'[DRAFT] '+p.get('title',family.title()+' '+', '.join(p['zones'])),'category':CATEGORIES[family],'faction':faction,'minLevel':startlevel,'maxLevel':maxlevel,'steps':out}
    if family=='dungeon':g['kind']='dungeon_quests'
    if p.get('nextGuideId'):g['nextGuideId']=p['nextGuideId']
    validate(g);return g,report

def inventory(files,path):
    fields=['guide_id','step','faction','action','quest_id','map_id','x','y','unit','game_waypoint','min_level','pre','pre_need','objective','objective_slot','note','class']
    def joined(v):return ','.join(map(str,v)) if isinstance(v,list) else v or ''
    with Path(path).open('x',encoding='utf-8',newline='') as f:
        w=csv.writer(f,delimiter='\t');w.writerow(fields)
        for gs in files.values():
            for g in gs:
                validate(g)
                for i,s in enumerate(g['steps'],1):
                    w.writerow([g['id'],i,g.get('faction','Both'),s['action'],s.get('questId',''),s.get('zoneMapId',''),s.get('x',''),s.get('y',''),s.get('coordUnit','percent'),'yes' if s.get('gameWaypoint') else '',s.get('minLevel',''),joined(s.get('pre')),s.get('preNeed',''),s.get('objective',''),s.get('objectiveSlot',''),s.get('note',''),joined(s.get('class'))])

def maps_from_capture(paths,out):
    maps={}
    for path in paths:
        with open(path,encoding='utf-8-sig',newline='') as f:
            for r in csv.DictReader(f,delimiter='\t'):
                name=r.get('mapName');mid=r.get('mapId')
                if name and mid:
                    mid=int(mid)
                    if mid<=0:continue
                    if name in maps and maps[name]!=mid:raise ValueError(f'Ambiguous map name {name}: review duplicate IDs manually')
                    maps[name]=mid
    if not maps:raise ValueError('No map records found')
    with Path(out).open('x',encoding='utf-8') as f:json.dump(maps,f,indent=2,ensure_ascii=False)
    print(f'Collected {len(maps)} map names; review client locale and duplicate zone names')

def main():
    ap=argparse.ArgumentParser(description=__doc__);sub=ap.add_subparsers(dest='cmd',required=True)
    s=sub.add_parser('download-db');s.add_argument('--out',required=True)
    s=sub.add_parser('extract');s.add_argument('--archives',nargs='+',required=True);s.add_argument('--out',required=True)
    for cmd in ('compile','inventory'):
        s=sub.add_parser(cmd);s.add_argument('--recipes',required=True);s.add_argument('--out',required=True)
    s=sub.add_parser('maps');s.add_argument('--captures',nargs='+',required=True);s.add_argument('--out',required=True)
    for cmd in ('discover','generate'):
        s=sub.add_parser(cmd);s.add_argument('--db',required=True);s.add_argument('--plan',required=True);s.add_argument('--out',required=True)
        if cmd=='generate':s.add_argument('--maps',required=True)
    a=ap.parse_args()
    if a.cmd=='download-db':download(a.out);print('Downloaded and verified pinned quest snapshot');return
    if a.cmd=='extract':
        files=extract(a.archives)
        if not files:raise ValueError('No literal guides found')
        ids=[g['id'] for gs in files.values() for g in gs]
        if len(ids)!=len(set(ids)):raise ValueError('Duplicate guide IDs: use core + DEV3 OR core + original Campaign, not both Campaign layouts')
        with Path(a.out).open('x',encoding='utf-8') as f:json.dump({'schema':1,'files':files},f,ensure_ascii=False,indent=2,allow_nan=False)
        print(f'Extracted {sum(map(len,files.values()))} guides');return
    if a.cmd=='compile':print(json.dumps(compile_recipes(read_json(a.recipes)['files'],a.out),indent=2));return
    if a.cmd=='inventory':inventory(read_json(a.recipes)['files'],a.out);return
    if a.cmd=='maps':maps_from_capture(a.captures,a.out);return
    db,sha=database(a.db);p=read_json(a.plan)
    if a.cmd=='discover':
        with Path(a.out).open('x',encoding='utf-8') as f:json.dump({'sourceGitBlob':sha,'questIds':discover(db,p)},f,indent=2)
        return
    g,issues=plan_route(db,p,read_json(a.maps));out=Path(a.out);out.mkdir(parents=True,exist_ok=False)
    if g:
        (out/'Generated.lua').write_text(render([g]),encoding='utf-8');write_json(out/'recipe.json',{'schema':1,'files':{'Generated.lua':[g]}});inventory({'Generated.lua':[g]},out/'steps.tsv')
    report={'sourceGitBlob':sha,'sourceRecords':len(db),'guideId':g['id'] if g else None,'quests':len({s['questId'] for s in g['steps']}) if g else 0,'steps':len(g['steps']) if g else 0,'issues':issues,'status':'DRAFT: not validated in game; no TOC or automatic installation'}
    write_json(out/'review.json',report);print(json.dumps({k:v for k,v in report.items() if k!='issues'},indent=2))
    if not g:sys.exit(2)
if __name__=='__main__':
    try:main()
    except (ValueError,OSError,KeyError,TypeError) as e:sys.exit('ERROR: '+str(e))
