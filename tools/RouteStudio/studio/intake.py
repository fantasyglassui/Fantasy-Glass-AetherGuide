"""Read QuestieDB's exported literal NPC table without executing Lua.
Source data remains external; all imported locations are review candidates.
"""
import argparse, re, hashlib, json, collections, math, sys, urllib.request, base64
from pathlib import Path
from .engine import XP, World, point, coords
from routeio import Reader,read_json
from generate import digest,database
NPC_BLOB='7940d463751b2e0ecffed4f63a7f75c807140e1e'
QUEST_BLOB='1fcb6684dd1cecfea439a421f5537f0a0c4de5b9'
MAP_BLOB='9e782fee2816cd9f7979e3f260f629a4d068c0ee'
class LiteralReader(Reader):
    def value(self):
        if self.t=='nil':self.take();return None
        return super().value()
    def table(self):
        self.take('{');a=[];d={}
        while self.t!='}':
            if self.t=='[':
                self.take('[');k=self.value();self.take(']');self.take('=');v=self.value()
                if type(k) not in (str,int) or k in d:raise ValueError('Invalid/duplicate table key')
                d[k]=v
            else:a.append(self.value())
            if self.t in (',',';'):self.take()
            elif self.t!='}':raise ValueError('Expected table separator')
        self.take('}')
        if a and d:raise ValueError('Mixed table unsupported')
        return d if d else a

def npcs(source,area_map):
    raw=Path(source).read_bytes();blob=digest(raw);text=raw.decode('utf-8-sig')
    m=re.search(r'QuestieDB\.npcData\s*=\s*\[\[return\s*\{(.*?)\}\]\]',text,re.S)
    if not m:raise ValueError('Unsupported Questie NPC table')
    # parse one record at a time, fail on unexpected content instead of executing source.
    rows=[];seen=set();ranks=collections.Counter();services=[];unmapped=set();issues=[]
    for line in m[1].splitlines():
        line=line.strip()
        if not line or line.startswith('--'):continue
        rec=re.fullmatch(r'\[(\d+)\]\s*=\s*(\{.*\})\s*,?',line)
        if not rec:raise ValueError('Unrecognized NPC record: '+line[:80])
        eid=int(rec[1]);r=LiteralReader(rec[2],0);v=r.value()
        if r.t is not None or eid in seen or type(v) is not list or len(v)!=15:raise ValueError(f'Invalid NPC row {eid}')
        seen.add(eid);name,_,_,lo,hi,rank,spawns,_,_,starts,ends,_,faction,sub,flags=v
        if type(rank) is not int or rank not in range(5) or type(hi) is not int or hi<1 or type(lo) is not int or lo<1 or lo>hi:
            issues.append({'id':eid,'reason':'unsupported rank or level','minLevel':lo,'maxLevel':hi,'rank':rank});continue
        ranks[rank]+=1;locations=[]
        for area,points in (spawns or {}).items() if isinstance(spawns,dict) else []:
            mid=area_map.get(str(area))
            if type(mid) is not int or mid<=0:unmapped.add(area);continue
            for p in points:
                if len(p)!=2 or any(type(x) not in (int,float) or not math.isfinite(x) or not 0<=x<=100 for x in p):continue
                locations.append({'areaId':area,'zoneMapId':mid,'x':p[0],'y':p[1],'coordUnit':'percent'})
        e={'id':eid,'name':name,'minLevel':lo,'maxLevel':hi,'rank':rank,'elite':rank in (1,2,3),'rare':rank in (2,4),'reviewed':False,'friendlyToFaction':faction,'npcFlags':flags,'subName':sub,'spawns':locations,'questStarts':starts or [],'questEnds':ends or [],'sourceGitBlob':blob}
        rows.append(e)
        if type(flags) is int and isinstance(faction,str) and faction in ('A','H','AH','HA'):
            for kind,mask in [('vendor',4),('flight',8),('trainer',16),('inn',128)]:
                if flags&mask:
                    for loc in locations:services.append({'npcId':eid,'name':name,'kind':kind,'faction':{'A':'Alliance','H':'Horde','AH':'Both','HA':'Both'}[faction],'reviewed':False,**loc,'subName':sub,'sourceGitBlob':blob})
    return {'sourceGitBlob':blob,'status':'unreviewed reference data; NPC ranks and service flags do not prove live availability','parsedRows':len(seen),'ranks':dict(ranks),'enemies':rows,'services':services,'unmappedAreaIds':sorted(unmapped),'rejected':issues}

def feasibility(db):
    out={}
    for side in ('A','H'):
        qs=[q for q in db.values() if q.get('side') in (None,'',side) and not q.get('cls') and not q.get('rep') and (q.get('xp') or 0)>0 and (q.get('start') or {}).get('x') is not None and (q.get('start') or {}).get('y') is not None and q.get('req') is not None and 0<(q.get('lv') or 0)<=60]
        qs.sort(key=lambda q:(-q['xp'],q['id']));done=set();level=1;xp=0;earned=0;seq=[]
        while level<60:
            q=next((q for q in qs if q['id'] not in done and q['req']<=level and q['lv']<=level+3 and set(q.get('pre') or [])<=done),None)
            if not q:break
            done.add(q['id']);before=level;earned+=q['xp'];xp+=q['xp']
            while level<60 and xp>=XP[level]:xp-=XP[level];level+=1
            seq.append({'questId':q['id'],'fromLevel':before,'toLevel':level,'rawXP':q['xp']})
        h=2166136261
        for row in seq:h=((h^row['questId'])*16777619)&0xffffffff
        out[side]={'questSequenceFNV32':h,'eligible':len(qs),'totalQuestXP':sum(q['xp'] for q in qs),'level':level,'xpInLevel':xp if level<60 else 0,'overflowXP':xp if level==60 else 0,'earnedRawXP':earned,'remainingXP':max(0,sum(XP[level:60])-xp),'quests':len(seq),'sequence':seq}
    return {'status':'XP feasibility only, NOT a playable route: no travel, quest exclusivity, race restrictions or level XP discount; all prerequisites treated as AND; no kill XP','results':out}

def fetch(repo,blob,out):
    if not re.fullmatch(r'[\w.-]+/[\w.-]+',repo) or not re.fullmatch('[a-f0-9]{40}',blob):raise ValueError('Invalid repository or blob')
    url=f'https://api.github.com/repos/{repo}/git/blobs/{blob}'
    with urllib.request.urlopen(urllib.request.Request(url,headers={'User-Agent':'AetherGuide-RouteStudio'}),timeout=120) as r:raw=base64.b64decode(json.load(r)['content'])
    if digest(raw)!=blob:raise ValueError('Git blob mismatch')
    with Path(out).open('xb') as f:f.write(raw)

def main():
    a=argparse.ArgumentParser(description=__doc__);s=a.add_subparsers(dest='cmd',required=True)
    f=s.add_parser('fetch');f.add_argument('--repo',required=True);f.add_argument('--blob',required=True);f.add_argument('--out',required=True)
    f=s.add_parser('npcs');f.add_argument('--source',required=True);f.add_argument('--area-map',required=True);f.add_argument('--out',required=True)
    f=s.add_parser('feasibility');f.add_argument('--db',required=True);f.add_argument('--out',required=True)
    p=a.parse_args()
    if p.cmd=='fetch':fetch(p.repo,p.blob,p.out);return
    data=npcs(p.source,read_json(p.area_map)) if p.cmd=='npcs' else feasibility(database(p.db)[0])
    with Path(p.out).open('x',encoding='utf-8') as f:json.dump(data,f,indent=2,ensure_ascii=False,allow_nan=False)
if __name__=='__main__':main()
