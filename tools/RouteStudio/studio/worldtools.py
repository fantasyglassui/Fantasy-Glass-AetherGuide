"""Build a conservative terrain graph and extract existing data review candidates."""
from .engine import point,coords,number,World
from collections import defaultdict
import math,hashlib

def terrain_graph(data):
    """Grid inputs use map-percent cell centers and elevation in yards.
    Explicit passability, reviewed flag, cost multiplier; four-neighbour routing avoids corner cutting.
    A caller must review and supply actual terrain and map scale; no game assets are distributed.
    """
    nodes=[];edges=[];seen={}
    for grid in data.get('grids',[]):
        mid=grid['zoneMapId'];cells=grid['cells'];scale=number(grid['yardsPerMapPoint'],'map scale',.001);step=number(grid['spacing'],'spacing',.001);speed=number(grid.get('yardsPerSecond',7),'walk speed',.001);max_grade=number(grid.get('maxGrade',.5),'max grade');origin=grid.get('origin',[0,0]);local={}
        for row,arr in enumerate(cells):
            for col,c in enumerate(arr):
                if not isinstance(c,dict) or c.get('passable') is not True or c.get('reviewed') is not True:continue
                p=point({'zoneMapId':mid,'x':origin[0]+col*step,'y':origin[1]+row*step});k=f'grid-{mid}-{row}-{col}';elevation=c.get('elevation')
                if type(elevation) not in (int,float) or not math.isfinite(elevation):raise ValueError('Missing elevation in reviewed cell')
                if p in seen:raise ValueError('Overlapping grids')
                seen[p]=k;local[row,col]=(k,c,p);nodes.append({'id':k,**coords(p)})
        for (r,c),(a,cell,p) in local.items():
            for key in ((r+1,c),(r,c+1)):
                if key not in local:continue
                b,nxt,q=local[key];grade=abs(nxt['elevation']-cell['elevation'])/(step*scale)
                if grade>max_grade:continue
                risk=max(number(cell.get('risk',0),'cell risk'),number(nxt.get('risk',0),'cell risk'));surface=max(number(cell.get('surfaceFactor',1),'surface',1),number(nxt.get('surfaceFactor',1),'surface',1))
                edges.append({'from':a,'to':b,'mode':'walk','seconds':step*scale/speed,'reviewed':True,'both':True,'grade':grade,'surfaceFactor':surface,'risk':risk})
    result={'provenance':data.get('provenance','User-supplied reviewed grid'),'nodes':nodes,'edges':edges,'hazards':data.get('hazards',[]),'enemies':data.get('enemies',[]),'questRisks':data.get('questRisks',[])}
    World(result);return result

def extract_candidates(recipes):
    records={};risks={}
    for filename,gs in recipes['files'].items():
        for g in gs:
            for s in g['steps']:
                p=point(s);q=s.get('questId');kinds=[]
                if s.get('vendor'):kinds.append('vendor')
                if s['action']=='TRAIN':kinds.append('trainer')
                if s['action']=='FLY':kinds.append('flight')
                if s['action']=='HEARTH' and s.get('hearth')=='SET':kinds.append('inn')
                if s['action']=='TRAVEL':kinds.append('travel')
                if p:
                    for k in kinds:
                        key=(k,p,str(s.get('class','')),g.get('faction','Both'),s.get('note',''))
                        if key not in records:records[key]={'kind':k,**coords(p),'faction':g.get('faction','Both'),'class':s.get('class',''),'note':s.get('note',''),'reviewed':False,'sources':[]}
                        records[key]['sources'].append({'guideId':g['id'],'file':filename})
                if q and s.get('warn'):
                    record=risks.setdefault(q,{'questId':q,'reviewed':False,'risk':'unknown','warnings':[]})
                    if s['warn'] not in record['warnings']:record['warnings'].append(s['warn'])
    return {'status':'Review candidates only. No edges or enemy levels inferred; do not mark safe without verification.','serviceAndTravelCandidates':list(records.values()),'questRiskCandidates':list(risks.values())}

def import_enemies_csv(path,world,provenance):
    """Normalize independently sourced NPC observations, defaulting to NOT reviewed.
    CSV columns: id,name,maxLevel,elite,rare (optional reviewed, source).
    The reviewed flag is deliberately discarded on import; review in world JSON.
    """
    import csv,copy
    result=copy.deepcopy(world);entries={e['id']:e for e in result.get('enemies',[])}
    def boolean(s):
        v=str(s).strip().casefold()
        if v in ('true','1','yes'):return True
        if v in ('false','0','no'):return False
        raise ValueError('Unknown elite/rare classification; resolve source before importing')
    with open(path,encoding='utf-8-sig',newline='') as f:
        rows=csv.DictReader(f)
        if not {'id','name','maxLevel','elite','rare'}<=set(rows.fieldnames or []):raise ValueError('Required NPC CSV columns: id,name,maxLevel,elite,rare')
        seen=set()
        for r in rows:
            eid=int(r['id']);lvl=int(r['maxLevel'])
            if eid<=0 or not 1<=lvl<=255 or eid in seen:raise ValueError('Invalid or duplicate imported NPC')
            seen.add(eid)
            entries[eid]={'id':eid,'name':r['name'],'maxLevel':lvl,'elite':boolean(r['elite']),'rare':boolean(r['rare']),'reviewed':False,'source':r.get('source') or provenance}
    result['enemies']=sorted(entries.values(),key=lambda e:e['id']);World(result);return result
