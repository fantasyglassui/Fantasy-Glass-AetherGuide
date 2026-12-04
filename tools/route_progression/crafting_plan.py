#!/usr/bin/env python3
"""Offline skill-route model for a licensed, reviewed recipe snapshot.
Never infers unlock levels, trainer availability, or skill gains. Uses supplied
orange intervals only; one skill point per craft is a model, not a guarantee.
Stop at the first gap rather than inventing recipes. No game automation.
"""
import argparse, json, pathlib, collections, hashlib

def integer(v,lo,hi):return type(v) is int and lo<=v<=hi

def plan(data, profession, start, target):
    if not integer(start,1,300) or not integer(target,start,300):raise ValueError('invalid skill interval')
    if not all(isinstance(data.get(k),str) and data[k].strip() for k in ('source','build','license')):raise ValueError('source, build and license required')
    if not isinstance(data.get('recipes'),list):raise ValueError('recipes must be a list')
    caps=data.get('reviewed_skill_caps',{}).get(profession,[])
    if not isinstance(caps,list) or any(not integer(x,1,300) for x in caps):raise ValueError('invalid reviewed caps')
    cap=max(caps,default=0);prices=data.get('prices_copper',{});valid=[];seen=set()
    for r in data['recipes']:
        if not isinstance(r,dict) or r.get('profession')!=profession:continue
        if r.get('reviewed') is not True or r.get('acquisition_confirmed') is not True:continue
        if not integer(r.get('id'),1,2147483647) or not integer(r.get('unlock_skill'),1,300) or not integer(r.get('orange_until'),2,301) or r['orange_until']<=r['unlock_skill']:raise ValueError('invalid reviewed recipe thresholds')
        if r['id'] in seen:raise ValueError('duplicate recipe ID')
        seen.add(r['id']); mats=collections.Counter()
        if not isinstance(r.get('reagents'),list) or not r['reagents']:raise ValueError('reviewed recipe has no reagents')
        for v in r['reagents']:
            if not integer(v.get('id'),1,2147483647) or not integer(v.get('count'),1,10000):raise ValueError('invalid reagent')
            mats[v['id']]+=v['count']
        price=0
        for id,n in mats.items():
            p=prices.get(str(id))
            if not integer(p,0,10**12):price=None;break
            price+=p*n
        valid.append((r,mats,price))
    # Use comparable cost only if every reviewed recipe has complete prices.
    by_price=bool(valid) and all(x[2] is not None for x in valid)
    stages=[];requirements=collections.Counter();skill=start;why=None
    while skill<target:
        if skill>=cap:why='reviewed trainer cap unavailable';break
        options=[x for x in valid if x[0]['unlock_skill']<=skill<x[0]['orange_until']]
        if not options:why='no reviewed, acquisition-confirmed orange recipe for this skill';break
        r,mats,cost=min(options,key=lambda x:(x[2] if by_price else sum(x[1].values()),x[0]['id']))
        if stages and stages[-1]['recipe_id']==r['id']:stages[-1]['crafts']+=1;stages[-1]['end_skill']=skill+1
        else:stages.append(dict(recipe_id=r['id'],name=r.get('name',str(r['id'])),start_skill=skill,end_skill=skill+1,crafts=1))
        requirements.update(mats);skill+=1
    return dict(source=data['source'],build=data['build'],license=data['license'],profession=profession,start=start,target=target,modeled_reached=skill,complete=skill==target,blocker=why,objective='lowest entered reagent cost per modeled point' if by_price else 'fewest reagent units per modeled point (prices incomplete)',stages=stages,reagents=dict(sorted(requirements.items())),limitations='One point per orange craft modeled; no stochastic skill gains, crafting outputs reuse, recipe unlocks beyond supplied reviewed records, trainer fees, or actual travel. Not a live-verified route.')

def main():
    ap=argparse.ArgumentParser();ap.add_argument('snapshot',type=pathlib.Path);ap.add_argument('profession');ap.add_argument('--start',type=int,default=1);ap.add_argument('--target',type=int,default=300);ap.add_argument('--out',type=pathlib.Path,required=True);a=ap.parse_args();raw=a.snapshot.read_bytes();result=plan(json.loads(raw),a.profession,a.start,a.target);result['input_sha256']=hashlib.sha256(raw).hexdigest();a.out.write_text(json.dumps(result,indent=2)+'\n',encoding='utf-8');print('Modeled reached:',result['modeled_reached'],'of',a.target,'—',result['blocker'] or 'model complete')
if __name__=='__main__':main()
