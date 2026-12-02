"""Bounded beam search over dependency-preserving multi-quest stage orders.
Optimizes complete batches, not a proof of global optimality. No unsafe paths promoted.
"""
from itertools import combinations
from math import isfinite

def choose(ready,pool,position,travel,player,plan,cap):
    width=plan.get('beamWidth',24); limit=plan.get('batchCandidates',6); size=plan.get('batchSize',3)
    if any(type(v) is not int or not 1<=v<=m for v,m in ((width,128),(limit,12),(size,5))):raise ValueError('Invalid beam settings')
    # ready bundles are already eligible, no intra-batch dependency assumptions.
    ranked=sorted(ready,key=lambda r:(r[0],r[1]))[:limit]
    if not ranked:return []
    best=None; memo={}
    def leg(a,b):
        key=(a,b)
        if key not in memo:memo[key]=travel(a,b)
        return memo[key]
    for count in range(1,min(size,cap,len(ranked))+1):
      # Bounded subset search: top singleton plus candidate combinations; cap work.
      for group in list(combinations(ranked,count))[:32]:
        ids=[r[1] for r in group]; ss=[pool[q][0] for q in ids]
        if any(set(ids)&pool[q][3] for q in ids):continue
        if any(any(s.get('choice') or s.get('optional') or s.get('gameWaypoint') for s in steps) for steps in ss):continue
        if any(any(s.get('minLevel',1)>player.level for s in steps) for steps in ss):continue
        from .engine import point
        pts=[[point(s) for s in steps] for steps in ss]
        # For search disable hearth: it changes state and cooldown. Execution uses exactly these legs.
        # State = accumulated cost, stage counts, location, ordered transitions.
        states=[(0.,tuple(0 for _ in group),position,[])]
        for _ in range(sum(map(len,ss))):
            nxt={}
            for cost,progress,pos,path in states:
                active=sum(0<k<len(ss[i]) for i,k in enumerate(progress))
                for i,k in enumerate(progress):
                    if k==len(ss[i]) or (k==0 and active>=cap):continue
                    dest=pts[i][k]; t=leg(pos,dest)
                    if t is None:continue
                    stage=list(progress);stage[i]+=1;stage=tuple(stage)
                    cost2=cost+t[0]+(group[i][5] if stage[i]==len(ss[i]) else 0)
                    key=(stage,dest); candidate=(cost2,stage,dest,path+[(group[i],k,dest,t)])
                    if key not in nxt or cost2<nxt[key][0]:nxt[key]=candidate
            states=sorted(nxt.values(),key=lambda x:(x[0],x[1],str(x[2])))[:width]
            if not states:break
        if not states:continue
        cost,_,_,path=states[0]
        reward=sum(r[3]*plan.get('questMultiplier',1)+r[4]*plan.get('killMultiplier',1) for r in group)+min(player.rested,sum(r[4] for r in group))
        if count>1 and reward>player.remaining(plan.get('targetLevel',60)):continue # avoid overfilling a target batch
        score=(-reward/max(cost,.01),cost,tuple(ids))
        if best is None or score<best[0]:best=(score,path)
    return best[1] if best else []
