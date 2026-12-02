"""Regenerate DEV5 native data in a staging tree, not the live WoW installation.
Input: extracted Combined DEV4 root and local-data/npc-candidates.json.
After generation apply runtime-overlay to staging AddOns. No external source is executed.
"""
from pathlib import Path
import json,gzip,shutil,math,argparse,collections
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('--root',required=True,type=Path,help='Extracted Combined DEV4 staging root')
parser.add_argument('--npc-candidates',required=True,type=Path)
args=parser.parse_args();root=args.root.resolve();A=root/'AddOns';V=root/'Development/AetherGuide-RouteStudio/v4-results'
assert (A/'AetherGuide/AetherGuide.toc').is_file() and (V/'reference-world.json').is_file(), 'Invalid DEV4 staging root'
assert not (A/'AetherGuide_Terrain01').exists(), 'Use a fresh DEV4 staging copy; data pack already exists'
raw_npcs=json.loads(args.npc_candidates.read_text(encoding='utf-8-sig'))
assert raw_npcs['sourceGitBlob']=='7940d463751b2e0ecffed4f63a7f75c807140e1e' and len(raw_npcs['enemies'])==10119
B='ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'
def b64(v):
 assert 0<=v<65536
 return B[v>>12]+B[(v>>6)&63]+B[v&63]
def lua(x):
 if x is None:return 'nil'
 if isinstance(x,bool):return str(x).lower()
 if isinstance(x,(int,float)):return str(x)
 if isinstance(x,str):return json.dumps(x,ensure_ascii=False).replace('\\u0000','\\000')
 if isinstance(x,list):return '{'+','.join(map(lua,x))+'}'
 return '{'+','.join('['+lua(k)+']='+lua(v) for k,v in x.items() if v is not None)+'}'
def pack(suffix, files,desc):
 name='AetherGuide_'+suffix; d=A/name;d.mkdir(exist_ok=True)
 (d/(name+'.toc')).write_text('## Interface: 16001\n## Title: AetherGuide - '+desc+'\n## Notes: DEV5 reference data; loaded only when requested.\n## Version: 2.0.0-dev5\n## Dependencies: AetherGuide\n## LoadOnDemand: 1\n## X-AetherGuide-Data: 1\n\n'+'\n'.join(files)+'\n',encoding='utf-8')
 return d
maps={}; dirs=[(0,-1),(1,-1),(1,0),(1,1),(0,1),(-1,1),(-1,0),(-1,-1)]
for i,f in enumerate(sorted((V/'terrain').glob('*.json.gz'))):
 z=json.load(gzip.open(f,'rt')); mid=z['mapId']; n=z['grid']; name='Terrain%02d'%(i//6+1); maps[mid]='AetherGuide_'+name; d=A/maps[mid];d.mkdir(exist_ok=True)
 rows=['AAAAAAAA']*(n*n*3)
 for k,v in z['nodes'].items():
  k=int(k); mask,wet,x,y,links=v;cell=(k-1)//4;region=(k-1)%4+1;cx=cell%n;cy=cell//n
  sx=round((x*n/100-cx)*4-.5);sy=round((y*n/100-cy)*4-.5); assert 0<=sx<4 and 0<=sy<4
  conn=0
  for j in links:
   dest=(j-1)//4;dr=(j-1)%4+1;dx=dest%n-cx;dy=dest//n-cy; conn|=dr<<(2*dirs.index((dx,dy)))
  rows[cell*3+region-1]=b64(mask)+b64(conn)+str(wet)+B[sy*4+sx]
 text='-- Derived reference graph, not live-reviewed; see DATA-SOURCES.md.\nAetherGuide.ReferenceWorld:RegisterTerrain('+str(mid)+','+str(n)+','+lua(z['rect'])+',[[\n'+''.join(rows)+']])\n'
 (d/f'Map{mid}.lua').write_text(text,encoding='utf-8')
for name in sorted(set(maps.values())):
 pack(name.removeprefix('AetherGuide_'),[f'Map{mid}.lua' for mid in maps if maps[mid]==name],name.removeprefix('AetherGuide_')+' reference maps')
world=json.load(open(V/'reference-world.json')); transport=json.load(open(V/'transport-reference.json'))
services={}; risks={}; enemies={}
for s in world['referenceServices']:
 if s.get('zoneMapId') is not None: services.setdefault(s['zoneMapId'],[]).append([s['npcId'],s['name'],s['kind'],s.get('faction') or '',s['x'],s['y'],s.get('subName') or ''])
for r in world['referenceQuestRisks']:risks[r['questId']]={'ids':r['enemyIds'],'maxLevel':r['maxEnemyLevel'],'elite':r['eliteCandidate'],'rare':r['rareCandidate'],'unknown':len(r['unresolvedObjectives']),'reviewed':False}
for e in raw_npcs['enemies']:
 row={k:e[k] for k in ['name','minLevel','maxLevel','rank','elite','rare','reviewed','friendlyToFaction','npcFlags','subName','questStarts','questEnds']};row['spawns']=';'.join(f"{p['zoneMapId']},{p['x']},{p['y']}" for p in e['spawns']);enemies[e['id']]=row
for name,field,data in [('Services','services',services),('Risk','risks',risks),('NPC','npcs',enemies),('Transport','transport',transport)]:
 d=pack(name,['Data.lua'],name+' reference database');
 # split table into entries, no oversized Lua expression compilation
 if name!='Transport':
  s='local R=AetherGuide.ReferenceWorld\nR.'+field+'={}\n';s+='\n'.join('R.'+field+'['+lua(k)+']='+lua(v) for k,v in data.items())+'\n'
 else:s='AetherGuide.ReferenceWorld.transport='+lua(data)+'\n'
 (d/'Data.lua').write_text('-- Reference-only records; see DATA-SOURCES.md.\n'+s,encoding='utf-8')
# Candidate border groups are advisory; no cross-map edge is approved.
groups=collections.defaultdict(list)
for g in json.loads((V/'terrain/manifest.json').read_text(encoding='utf-8'))['gates']:groups[maps[g['fromMap']]].append(g)
for name,gs in groups.items():
 d=A/name;lines=['-- Candidate zone boundaries only; not reviewed cross-zone walking edges.','local R=AetherGuide.ReferenceWorld']
 for g in gs:lines.append('R:RegisterGates(%s,%s,{%s})'%(g['fromMap'],g['toMap'],','.join(map(str,g['sourceNodes']))))
 (d/'Gates.lua').write_text('\n'.join(lines)+'\n',encoding='utf-8');toc=d/(d.name+'.toc');toc.write_text(toc.read_text()+'Gates.lua\n',encoding='utf-8')
# Experimental guides only load via explicit user setting / command
files=[]; ids=[]
import re
for f in sorted((V/'optimized-lua-DRAFT').glob('*.lua')):
 t=f.read_text(encoding='utf-8');ids.append(re.search(r'\["id"\] = "([^"]+)"',t)[1]); t=t.replace('["category"] = "Complete Campaign (12-60)",','["category"] = "Experimental 1-60 drafts",\n    ["kind"] = "experimental",\n    ["experimental"] = true,',1); files.append(f.name)
 d=A/'AetherGuide_Experimental';d.mkdir(exist_ok=True);(d/f.name).write_text(t,encoding='utf-8')
pack('Experimental',files,'Experimental leveling drafts')
(A/'AetherGuide'/'ReferenceManifest.lua').write_text('local E=AetherGuide\nE.ReferenceMapPacks='+lua(maps)+'\nE.ExperimentalGuideIDs='+lua({k:True for k in ids})+'\n',encoding='utf-8')
# Apply approved-for-test route overlay
for f in (V/'manual-merge-overlay-DRAFT').rglob('*.lua'):
 dest=A/f.relative_to(V/'manual-merge-overlay-DRAFT');assert dest.is_file();shutil.copyfile(f,dest)
print('maps',len(maps),'service records',sum(map(len,services.values())),'risk',len(risks),'NPC',len(enemies),'experimental',ids)
