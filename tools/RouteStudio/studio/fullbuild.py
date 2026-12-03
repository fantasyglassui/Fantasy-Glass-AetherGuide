"""Create a full-range candidate plan from the external quest DB and baseline recipes.
Source restrictions/waypoints are preserved. No claim that drafts are complete or safe.
"""
import argparse,collections,copy,json
from pathlib import Path
from .engine import point
from generate import database
from routeio import read_json
from .cli import build

def authored(recipes,faction,race,cls):
    variants=collections.defaultdict(list)
    for file,gs in recipes['files'].items():
        for g in gs:
            if g.get('faction') not in (faction,'Both') or not g.get('category','').startswith(('Starter','Complete Campaign')):continue
            # Exclude other races' starter files; race-specific guide names and categories are not machine-readable rules.
            if g.get('category','').startswith('Starter'):continue
            by=collections.defaultdict(list)
            for s in g['steps']:
                q=s.get('questId');a=s.get('action')
                if q and a in ('ACCEPT','COMPLETE','TURNIN'):by[q].append(s)
            for q,ss in by.items():
                # Branch/optional/conditional data cannot be guessed. Retain only simple unambiguous stages.
                if ss[0]['action']!='ACCEPT' or ss[-1]['action']!='TURNIN' or any(s['action']!='COMPLETE' for s in ss[1:-1]):continue
                if any(s.get('choice') or s.get('optional') or s.get('dungeon') or s.get('groupSize') or s.get('rep') for s in ss):continue
                def applies(s):
                    for k,p in [('race',race),('class',cls)]:
                        v=s.get(k)
                        if v is not None and str(p).upper() not in [str(x).upper() for x in (v if isinstance(v,list) else [v])]:return False
                    return True
                if not all(applies(s) for s in ss):continue
                variants[q].append((g['id'],ss))
    out={}
    for q,vs in variants.items():
        # No selection among conflicting variants.
        if any(ss!=vs[0][1] for _,ss in vs[1:]):continue
        out[str(q)]={'steps':copy.deepcopy(vs[0][1]),'restrictionsReviewed':False,'sourceGuideIds':[g for g,_ in vs]}
    return out

def main():
    a=argparse.ArgumentParser(description=__doc__)
    for k in ('db','maps','world','recipes','plan','out'):a.add_argument('--'+k,required=True)
    p=a.parse_args();plan=read_json(p.plan);db,_=database(p.db)
    if plan.get('family')=='hardcore':raise ValueError('Fullbuild requires separately authored Hardcore plan and reviewed world')
    if plan.get('startLevel',1)!=1 or plan.get('targetLevel',60)!=60:raise ValueError('Fullbuild plan must span 1-60')
    plan['overrides']={**authored(read_json(p.recipes),plan['faction'],plan.get('race'),plan.get('class')),**plan.get('overrides',{})}
    plan['questIds']=plan.get('questIds',sorted(db));plan['compareBeam']=True
    out=Path(p.out);plan_path=out.with_name(out.name+'-plan.json')
    with plan_path.open('x',encoding='utf-8') as f:json.dump(plan,f,indent=2,allow_nan=False)
    print(json.dumps(build(p.db,plan_path,p.maps,p.world,out,['xp','beam']),indent=2))
if __name__=='__main__':main()
