#!/usr/bin/env python3
"""Bounded reviewed-data skill model: rank training, purchased deficits, and intermediate reuse.
All inputs are supplied/verified by the operator. Orange one-point gains are a model, not a guarantee.
No game interaction. Beam search is not a proof of global optimality.
"""
import argparse,collections,json,pathlib,hashlib
from crafting_plan import integer

def positive(v):return integer(v,1,2147483647)
def nonnegative(v):return integer(v,0,10**12)
def bag(data):
 if not isinstance(data,dict):raise ValueError('inventory/prices must be mapping')
 result={}
 for k,v in data.items():
  if not str(k).isdigit() or not positive(int(k)) or not nonnegative(v):raise ValueError('invalid item quantity/price')
  result[int(k)]=v
 return result

def plan(data,profession,start=1,target=300,initial_cap=75,beam=64):
 if not integer(start,1,300) or not integer(target,start,300) or not integer(initial_cap,start,300) or not integer(beam,1,256):raise ValueError('invalid start, target, cap or beam')
 if not all(isinstance(data.get(k),str) and data[k].strip() for k in ('source','build','license')):raise ValueError('source/build/license required')
 prices=bag(data.get('prices_copper',{}));stock=bag(data.get('inventory',{}));recipes=[];seen=set();training=[]
 for r in data.get('recipes',[]):
  if r.get('profession')!=profession or r.get('reviewed') is not True or r.get('acquisition_confirmed') is not True:continue
  rid,unlock,orange=r.get('id'),r.get('unlock_skill'),r.get('orange_until')
  if not positive(rid) or rid in seen or not integer(unlock,1,300) or not integer(orange,unlock+1,301):raise ValueError('invalid or duplicate reviewed recipe')
  seen.add(rid);mats=collections.Counter()
  for m in r.get('reagents',[]):
   if not positive(m.get('id')) or not integer(m.get('count'),1,10000):raise ValueError('invalid reagent')
   mats[m['id']]+=m['count']
  if not mats:raise ValueError('recipe without reagents')
  out=r.get('output');output=None
  if out is not None:
   if not positive(out.get('id')) or not integer(out.get('count'),1,10000):raise ValueError('invalid reviewed output')
   output=(out['id'],out['count'])
  recipes.append((rid,unlock,orange,tuple(sorted(mats.items())),output,r.get('name',str(rid))))
 for r in data.get('reviewed_training',[]):
  if r.get('profession')!=profession or r.get('reviewed') is not True or r.get('acquisition_confirmed') is not True:continue
  cap,minimum,fee,prior=r.get('cap'),r.get('min_skill'),r.get('fee_copper'),r.get('requires_cap')
  if not integer(cap,2,300) or not integer(minimum,1,cap-1) or not integer(prior,1,cap-1) or not nonnegative(fee):raise ValueError('invalid reviewed training record')
  training.append((cap,minimum,fee,prior))
 needed={id for r in recipes for id,n in r[3]};priced=bool(recipes) and all(i in prices for i in needed)
 # State: cap, stock used as intermediate inventory, copper outlay, reagent units,
 # material purchases, training fees, event history. Ignore outputs never reused.
 initial=(initial_cap,tuple(sorted((i,n) for i,n in stock.items() if n and i in needed)),0,0,(),0,())
 def score(s):return (s[2]+s[5],s[3],s[6]) if priced else (s[3],s[5],s[6])
 states=[initial];skill=start;why=None
 while skill<target:
  options=[r for r in recipes if r[1]<=skill<r[2]]
  if not options:why='no reviewed acquisition-confirmed orange recipe';break
  successors={};could_train=False
  for state in states:
   # Enumerate forward rank transitions available at this skill. Cap strictly increases.
   reach={state[0]:(0,())}
   for c in range(state[0],301):
    if c not in reach:continue
    fee,hist=reach[c]
    for new,minimum,price,prior in training:
     if c==prior and new>c and skill>=minimum:
      cand=(fee+price,hist+((0,new,price,skill),))
      if new not in reach or cand<reach[new]:reach[new]=cand
   for cap,(fee,rank_events) in reach.items():
    if cap<=skill:continue
    could_train=True
    for rid,_,_,mats,output,_ in options:
     inv=dict(state[1]);buy=dict(state[4]);cost,units=state[2],state[3]
     for i,n in mats:
      take=min(n,inv.get(i,0));inv[i]=inv.get(i,0)-take;deficit=n-take
      if deficit:buy[i]=buy.get(i,0)+deficit;units+=deficit;cost+=deficit*prices.get(i,0)
     if output and output[0] in needed:inv[output[0]]=inv.get(output[0],0)+output[1]
     key=(cap,tuple(sorted((i,n) for i,n in inv.items() if n)))
     nxt=(cap,key[1],cost,units,tuple(sorted(buy.items())),state[5]+fee,state[6]+rank_events+((1,rid,0,skill),))
     if key not in successors or score(nxt)<score(successors[key]):successors[key]=nxt
  if not successors:why='no reviewed available rank training at this skill' if not could_train else 'no modeled continuation';break
  states=sorted(successors.values(),key=score)[:beam];skill+=1
 best=min(states,key=score);names={r[0]:r[5] for r in recipes};events=[]
 for kind,id,fee,at in best[6]:
  if kind==0:events.append({'action':'train_rank','skill':at,'new_cap':id,'fee_copper':fee})
  elif events and events[-1]['action']=='craft' and events[-1]['recipe_id']==id and events[-1]['end_skill']==at:events[-1]['crafts']+=1;events[-1]['end_skill']=at+1
  else:events.append({'action':'craft','recipe_id':id,'name':names[id],'start_skill':at,'end_skill':at+1,'crafts':1})
 return {'source':data['source'],'build':data['build'],'license':data['license'],'profession':profession,'start_skill':start,'target_skill':target,'initial_cap':initial_cap,'modeled_reached':skill,'complete':skill==target,'blocker':why,'beam_width':beam,'objective':'entered reagent and trainer cost' if priced else 'fewest purchased reagent units; training fees secondary (prices incomplete)','purchases':dict(best[4]),'remaining_reusable_inventory':dict(best[1]),'trainer_fees_copper':best[5],'material_cost_copper':best[2] if priced else None,'modeled_total_copper':best[2]+best[5] if priced else None,'events':events,'limitations':'Reviewed records only. Assumes purchasable reagent deficits and one skill point per orange craft; reuses reviewed output; no stochastic skill gains, travel, market availability, crafting failures, or unrecorded acquisition costs. Bounded beam may miss a better plan.'}

def main():
 p=argparse.ArgumentParser();p.add_argument('snapshot',type=pathlib.Path);p.add_argument('profession');p.add_argument('--start',type=int,default=1);p.add_argument('--target',type=int,default=300);p.add_argument('--initial-cap',type=int,required=True);p.add_argument('--beam',type=int,default=64);p.add_argument('--out',type=pathlib.Path,required=True);a=p.parse_args();raw=a.snapshot.read_bytes();result=plan(json.loads(raw),a.profession,a.start,a.target,a.initial_cap,a.beam);result['input_sha256']=hashlib.sha256(raw).hexdigest();a.out.write_text(json.dumps(result,indent=2)+'\n',encoding='utf-8');print('Reached',result['modeled_reached'],'of',a.target,result['blocker'] or 'model complete')
if __name__=='__main__':main()
