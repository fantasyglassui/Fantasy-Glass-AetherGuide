from pathlib import Path
import csv,json,zipfile,math,collections,hashlib
import argparse
ap=argparse.ArgumentParser();ap.add_argument('addon_root',type=Path);ap.add_argument('local_data',type=Path);ap.add_argument('guide_steps',type=Path);ap.add_argument('reference_maps',type=Path);ap.add_argument('report',type=Path);args=ap.parse_args()
p=args.addon_root/'AetherGuide'
with zipfile.ZipFile(args.local_data) as z:
 qraw=z.read('local-data/quests.json');nraw=z.read('local-data/npcs.lua');assert hashlib.sha1(b'blob '+str(len(qraw)).encode()+b'\0'+qraw).hexdigest()=='1fcb6684dd1cecfea439a421f5537f0a0c4de5b9';assert hashlib.sha1(b'blob '+str(len(nraw)).encode()+b'\0'+nraw).hexdigest()=='7940d463751b2e0ecffed4f63a7f75c807140e1e'
 qs={q['id']:q for q in json.loads(qraw)};npc=json.loads(z.read('local-data/npc-candidates.json'))['enemies']
maps=json.loads(args.reference_maps.read_text(encoding='utf-8'))
ns={n['id']:n for n in npc};ends=collections.defaultdict(list)
for n in npc:
 for q in n.get('questEnds') or []:ends[q].append(n)
# Corroborate direct NPC locations with NPC spawn reference. For unique NPC quest-end links
# without a direct endpoint, use only one distinct mapped spawn. Never choose among alternatives.
def endpoint(q,action):
 a=q.get('start' if action=='ACCEPT' else 'end');n=None
 if isinstance(a,dict) and a.get('t')=='npc':
  n=ns.get(a.get('id'));m=maps.get(a.get('z'));x,y=a.get('x'),a.get('y')
  if n and m and isinstance(x,(float,int)) and isinstance(y,(float,int)) and 0<=x<=100 and 0<=y<=100 and any(s.get('zoneMapId')==m and math.hypot(s['x']-x,s['y']-y)<=.3 for s in n.get('spawns',[])):
   return [m,x,y,n['id'],n['name'],'quest endpoint + NPC spawn']
 if action=='TURNIN' and not a:
  matches=ends[q['id']]
  if len(matches)==1:
   n=matches[0];spawns={(s.get('zoneMapId'),s['x'],s['y']) for s in n.get('spawns',[])}
   if len(spawns)==1:
    m,x,y=next(iter(spawns))
    if m and m in maps.values() and 0<=x<=100 and 0<=y<=100:return [m,x,y,n['id'],n['name'],'unique NPC quest-ending association']
 return None
rows=list(csv.DictReader(args.guide_steps.open(encoding='utf-8'),delimiter='\t'));ids={int(s['quest']) for s in rows if s['quest'] and int(s['quest'])>0};points={}
for qid in ids:
 q=qs[qid]
 for action in ('ACCEPT','TURNIN'):
  x=endpoint(q,action)
  if x:points[(qid,action)]=x
# Candidate only if guide faction agrees, and no explicit dungeon / map conflict.
findings=[];counts=collections.Counter()
for s in rows:
 if s['action'] not in ('ACCEPT','TURNIN') or not s['quest'] or int(s['quest'])<=0 or s['dungeon']:continue
 qid=int(s['quest']);pt=points.get((qid,s['action']));q=qs[qid]
 if not pt or (q.get('side') in ('A','H') and s['faction'] in ('Alliance','Horde') and q['side']!=s['faction'][0]):continue
 m,x,y,n,name,ev=pt
 if s['map'] and int(s['map'])!=m:continue
 if s['dynamic']=='1' and not s['x']:
  kind='dynamic_reference_candidate'
 elif s['x'] and s['y'] and s['map'] and name.casefold() in s['note'].casefold() and math.hypot(float(s['x'])-x,float(s['y'])-y)>2:
  kind='coordinate_review_candidate'
 else:continue
 findings.append((s['id'],s['index'],qid,s['action'],kind,s['map'],s['x'],s['y'],m,x,y,n,name,ev));counts[kind]+=1
# Restrict runtime point table to quest-action pairs used by candidates, for compactness.
used={(r[2],r[3]) for r in findings}
# Data string JSON quotes valid Lua for these names (ASCII controls not present).
def q(s):return json.dumps(s,ensure_ascii=False)
lines=['-- Derived from the pinned user-supplied quest and NPC snapshots; map crosswalk from prior shared-source audit.','-- Advisory only; never automatically used for navigation or Hardcore safety.','AetherGuide.GuidePointReference={']
for qid,action in sorted(used):
 m,x,y,n,name,ev=points[(qid,action)];lines.append(f' ["{qid}:{action}"]={{{m},{x},{y},{n},{q(name)},{q(ev)}}},')
lines.append('}\n');(p/'GuidePointReference.lua').write_text('\n'.join(lines))
with args.report.open('w',encoding='utf-8',newline='') as f:
 w=csv.writer(f,delimiter='\t');w.writerow(['guide','step','quest','action','finding','authored_map','authored_x','authored_y','reference_map','reference_x','reference_y','npc_id','npc','evidence']);w.writerows(sorted(findings))
print('points',dict(counts),'distinct guide IDs',len({r[0] for r in findings}),'point records',len(used))
