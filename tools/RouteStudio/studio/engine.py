"""Deterministic, data-driven leveling simulation and route optimization.
No game control. All timings are estimates; only reviewed paths are emitted.
"""
from dataclasses import dataclass, field
import math, heapq, collections, sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'tools'))
from generate import plan_route, validate, CATEGORIES
XP=(0,400,900,1400,2100,2800,3600,4500,5400,6500,7600,8800,10100,11400,12900,14400,16000,17700,19400,21300,23200,25200,27300,29400,31700,34000,36400,38900,41400,44300,47400,50800,54500,58600,62800,67100,71600,76100,80800,85700,90700,95800,101000,106300,111800,117500,123200,129100,135100,141200,147500,153900,160400,167100,173900,180800,187900,195000,202300,209800,0)

def number(v, name, low=0):
    if type(v) not in (int,float) or not math.isfinite(v) or v<low: raise ValueError('Invalid '+name)
    return v

def point(s):
    if not all(k in s for k in ('zoneMapId','x','y')):return None
    m,x,y=s['zoneMapId'],s['x'],s['y']; scale=100 if s.get('coordUnit')=='normalized' else 1
    if type(m) is not int or m<=0 or not 0<=number(x,'x')*scale<=100 or not 0<=number(y,'y')*scale<=100:raise ValueError('Invalid map point')
    return (m,round(x*scale,5),round(y*scale,5))
def coords(p):return dict(zoneMapId=p[0],x=p[1],y=p[2],coordUnit='percent')
def distance(a,b):return math.hypot(a[1]-b[1],a[2]-b[2]) if a and b and a[0]==b[0] else math.inf

def segment_distance(a,b,p):
    dx=b[1]-a[1];dy=b[2]-a[2];den=dx*dx+dy*dy
    t=max(0,min(1,((p[1]-a[1])*dx+(p[2]-a[2])*dy)/den)) if den else 0
    return math.hypot(p[1]-a[1]-t*dx,p[2]-a[2]-t*dy)

@dataclass
class Player:
    level:int=1; xp:float=0; rested:float=0; seconds:float=0; gained:float=0
    history:list=field(default_factory=list)
    def __post_init__(self):
        if type(self.level) is not int or not 1<=self.level<=60 or not 0<=number(self.xp,'xp')<(XP[self.level] or 1):raise ValueError('Invalid starting level/XP')
        number(self.rested,'rested XP')
    def award(self,base,kind='quest',multiplier=1):
        base=number(base,'XP award');total=base*number(multiplier,'XP multiplier')
        if kind=='kill':bonus=min(self.rested,base); self.rested-=bonus;total+=bonus
        earned=0
        while self.level<60 and total>0:
            used=min(total,XP[self.level]-self.xp);total-=used;self.xp+=used;earned+=used
            if self.xp>=XP[self.level]:self.level+=1;self.xp=0;self.history.append({'level':self.level,'seconds':round(self.seconds,2)})
        self.gained+=earned;return earned
    def remaining(self,target=60):return max(0,sum(XP[self.level:target])-self.xp) if self.level<target else 0

class World:
    """Explicit directed graph. Walk edges can carry grade, surface, risk and hazards.
    No implicit connector to a road: endpoints must match supplied graph nodes.
    """
    def __init__(self,data):
        self.data=data;self.reference_risks={r['questId']:r for r in data.get('referenceQuestRisks',[])};self.reference_services=tuple(data.get('referenceServices',[]));self.reference_transport=data.get('referenceTransport',{});self.nodes={};self.by_point={};self.adj=collections.defaultdict(list);self.hazards=[];self.services=[];self.risks={};self.enemies={}
        for n in data.get('nodes',[]):
            k=n['id'];p=point(n)
            if not isinstance(k,str) or not k or k in self.nodes or not p or p in self.by_point:raise ValueError('Invalid/duplicate world node')
            self.nodes[k]=p;self.by_point[p]=k
            for s in n.get('services',[]):
                if s['kind'] not in ('vendor','trainer','inn','flight'):raise ValueError('Invalid service kind')
                self.services.append((k,s))
        for h in data.get('hazards',[]):
            p=point(h);r=number(h['radius'],'hazard radius',0.00001)
            if not p:raise ValueError('Hazard needs point')
            self.hazards.append((p,r,h))
        for enemy in data.get('enemies',[]):
            eid=enemy['id']
            if type(eid) is not int or eid<=0 or eid in self.enemies or type(enemy.get('maxLevel')) is not int or enemy['maxLevel']<1:raise ValueError('Invalid enemy record')
            self.enemies[eid]=enemy
        for r in data.get('questRisks',[]):
            if r['questId'] in self.risks:raise ValueError('Duplicate quest risk')
            self.risks[r['questId']]=r
        for e in data.get('edges',[]):
            a,b=e['from'],e['to'];mode=e.get('mode','walk')
            if a not in self.nodes or b not in self.nodes or a==b or mode not in ('walk','flight','ship'):raise ValueError('Invalid edge')
            number(e['seconds'],'edge seconds',0.01);number(e.get('risk',0),'edge risk');number(e.get('grade',0),'grade');number(e.get('surfaceFactor',1),'surface',1);number(e.get('waitSeconds',0),'wait');number(e.get('minLevel',1),'edge min level',1)
            if mode=='walk' and self.nodes[a][0]!=self.nodes[b][0] and e.get('reviewed') is not True:raise ValueError('Cross-map walk must be explicitly reviewed')
            self.adj[a].append(dict(e,mode=mode))
            if e.get('both'):self.adj[b].append({**e,'mode':mode,'from':b,'to':a})
    def reference_risk(self,qid):
        """Source associations are advisory only, never substitute for safe_quest."""
        return self.reference_risks.get(qid)
    def reference_service_candidates(self,location,kind,faction,cls=None):
        """Same-map, faction-compatible candidates; no implied passability or availability."""
        if not location:return []
        return [s for s in self.reference_services if s.get('kind')==kind and s.get('zoneMapId')==location[0] and s.get('faction') in ('Both',faction) and (kind!='trainer' or cls and s.get('classCandidate')==cls.upper())]
    def safe_quest(self,qid,level,margin):
        r=self.risks.get(qid,{})
        if not (r.get('reviewed') is True and r.get('risk')=='low' and r.get('elite') is False and r.get('group') is False and type(r.get('maxEnemyLevel')) is int and 0<r['maxEnemyLevel']<=level-margin):return False
        for eid in r.get('enemyIds',[]):
            e=self.enemies.get(eid,{})
            if e.get('reviewed') is not True or e.get('elite') is not False or e.get('rare') is not False or e['maxLevel']>level-margin:return False
        return True
    def path(self,a,b,level=1,faction='Alliance',known=(),hardcore=False,home=None,hearth_ready=False,risk_weight=1):
        if a==b and a:
            if hardcore and (a not in self.by_point or any(h[0]==a[0] and distance(a,h)<=r for h,r,_ in self.hazards)):return None
            return (0,[],False)
        src=self.by_point.get(a); dst=self.by_point.get(b)
        if not src or not dst:return None
        if hardcore and any((h[0]==a[0] and distance(a,h)<=r) or (h[0]==b[0] and distance(b,h)<=r) for h,r,_ in self.hazards):return None
        # State includes hearth usage so it cannot be reused within a path.
        heap=[(0.,0,0.,src,False,[])];best={(src,False):0.};seq=0
        while heap:
            cost,_,elapsed,n,used,route=heapq.heappop(heap)
            if n==dst:return elapsed,route,used
            if cost>best[(n,used)]:continue
            edges=list(self.adj[n]);
            if hearth_ready and not used and home in self.nodes and home!=n and not hardcore:edges.append({'from':n,'to':home,'mode':'hearth','seconds':10,'reviewed':True})
            for e in edges:
                m=e['mode'];t=e['to'];p,q=self.nodes[n],self.nodes[t];risk=e.get('risk',0)
                if e.get('minLevel',1)>level or e.get('faction') not in (None,'Both',faction):continue
                if m=='flight' and not {n,t}<=set(known):continue
                if e.get('reviewed') is not True or (hardcore and (risk>0 or m=='hearth')):continue
                if m=='walk' and p[0]==q[0] and any(h[0]==p[0] and segment_distance(p,q,h)<=r for h,r,_ in self.hazards):continue
                if hardcore and any(h[0]==q[0] and distance(q,h)<=r for h,r,_ in self.hazards):continue
                sec=e['seconds']*(1+e.get('grade',0))*e.get('surfaceFactor',1)+e.get('waitSeconds',0);nu=used or m=='hearth';nc=cost+sec+risk_weight*risk
                if nc>=best.get((t,nu),math.inf):continue
                best[(t,nu)]=nc;seq+=1;heapq.heappush(heap,(nc,seq,elapsed+sec,t,nu,route+[e]))
        return None

class Studio:
    def __init__(self,db,plan,maps,world):
        self.db=db;self.p=plan;self.maps=maps;self.world=world
        self.hc=plan.get('family')=='hardcore'; self.target=plan.get('targetLevel',60)
        if type(self.target) is not int or type(plan.get('startLevel',1)) is not int or not 1<=plan.get('startLevel',1)<=self.target<=60:raise ValueError('Invalid level range')
        self.cap=plan.get('questLogCap',15)
        if type(self.cap) is not int or not 1<=self.cap<=25:raise ValueError('Invalid quest log capacity')
        self.overrides=plan.get('overrides',{});self.pool={};self.rejected={};self.issues=[]
        self.initial_done=set(plan.get('completedQuestIds',[])); self.known=set(plan.get('knownFlightNodes',[])); self.home=plan.get('homeNode')
        if self.home and self.home not in world.nodes:raise ValueError('Unknown home node')
        for k in ('questMultiplier','killMultiplier','questSeconds','unknownTravelSeconds','mapPointsPerSecond','riskWeight','vendorEverySeconds','trainingEveryLevels','serviceDetourSeconds','hearthCooldownSeconds'):
            if k in plan:number(plan[k],k,0.00001 if k in ('questSeconds','mapPointsPerSecond','unknownTravelSeconds','hearthCooldownSeconds') else 0)
        candidates=plan.get('questIds',list(db));zones=plan.get('zones',[])
        for qid in sorted(set(candidates)-set(plan.get('excludeQuestIds',[]))-self.initial_done):
            q=db.get(qid);o=self.overrides.get(str(qid),{})
            if not q or (zones and q.get('z') not in zones):self.rejected[qid]='Missing quest or zone not selected';continue
            # Build each candidate using v1 schema and authored restrictions; dependency is enforced dynamically.
            pre=o.get('pre',(o.get('steps') or [{}])[0].get('pre',q.get('pre',[])));need=o.get('preNeed',(o.get('steps') or [{}])[0].get('preNeed',len(pre)))
            if qid in pre:self.rejected[qid]='Self prerequisite';continue
            if self.hc and not (o.get('riskReviewed') and o.get('risk')=='low' and o.get('steps')):self.rejected[qid]='Missing authored Hardcore quest review';continue
            pp={**plan,'minLevel':1,'maxLevel':60,'zones':[q.get('z') or 'Other'],'questIds':[qid],'completedQuestIds':list(set(pre)|self.initial_done),'id':'candidate_'+str(qid),'overrides':{str(qid):o}}
            try:g,issues=plan_route(db,pp,maps)
            except (ValueError,TypeError,KeyError) as e:self.rejected[qid]=str(e);continue
            if not g:self.rejected[qid]='; '.join(i['detail'] for i in issues);continue
            self.issues.extend(issues)
            self.pool[qid]=(g['steps'],set(pre),need,set(g['steps'][0].get('excl',[])))
        # Stable, distance-based pickup clusters, not grid-boundary buckets.
        self.hubs={};self.hub_members=collections.defaultdict(list);seeds=[];radius=number(plan.get('hubRadius',10),'hub radius',.01)
        for qid in sorted(self.pool,key=lambda q:(point(self.pool[q][0][0]) or (0,0,0),q)):
            pt=point(self.pool[qid][0][0]);nearest=min(((distance(pt,sp),i) for i,sp in enumerate(seeds)),default=(math.inf,-1))
            if nearest[0]>radius:seeds.append(pt);h=len(seeds)-1
            else:h=nearest[1]
            self.hubs[qid]=h;self.hub_members[h].append(qid)
    def run(self,strategy='xp'):
        if strategy not in ('xp','nearest','hub','level','beam'):raise ValueError('Unknown strategy')
        p=self.p; player=Player(p.get('startLevel',1),p.get('startXP',0),p.get('restedXP',0));pos=point(p.get('start',{}));done=set(self.initial_done);exclusions=set();steps=[];events=[];blocked={};unverified=0;last_vendor=0;last_train=player.level;known=set(self.known);home=self.home;hearth_at=0;active_hub=None; total_travel=0
        def travel(a,b,at,allow_estimate=True):
            result=self.world.path(a,b,player.level,p['faction'],known,self.hc,home,at>=hearth_at,p.get('riskWeight',1))
            if result:return (*result,False)
            if self.hc or not allow_estimate:return None
            d=distance(a,b);return (max(1,d/p.get('mapPointsPerSecond',.08)) if math.isfinite(d) else p.get('unknownTravelSeconds',300),[],False,True)
        def move(b,t):
            nonlocal pos,hearth_at,unverified,total_travel
            sec,path,used,unknown=t;player.seconds+=sec;total_travel+=sec
            if unknown:unverified+=1;events.append({'kind':'unverified_travel_estimate','from':pos,'to':b,'seconds':sec})
            for e in path:
                mode=e['mode']; dest=self.world.nodes[e['to']];origin=self.world.nodes[e['from']]
                # Transport guidance is at boarding point; follow with arrival checkpoint.
                if mode!='walk':steps.append(dict(action='HEARTH' if mode=='hearth' else 'FLY' if mode=='flight' else 'TRAVEL',**coords(dest if mode=='hearth' else origin),note=f'{mode.title()} to {e["to"]} (reviewed connection).'))
                steps.append(dict(action='TRAVEL',**coords(dest),note=f'Follow reviewed {mode} connection to {e["to"]}.'))
            if used:hearth_at=player.seconds+p.get('hearthCooldownSeconds',3600)
            pos=b
        def service(kind):
            nonlocal last_vendor,last_train,home
            # Only reviewed eligible service points with a known path, never fabricate NPCs.
            options=[]
            for n,s in self.world.services:
                if s['kind']!=kind or s.get('reviewed') is not True or s.get('faction') not in (None,'Both',p['faction']) or (kind=='trainer' and (not p.get('class') or str(s.get('class','')).upper()!=str(p.get('class','')).upper())):continue
                t=travel(pos,self.world.nodes[n],player.seconds,False)
                if t and t[0]<=p.get('serviceDetourSeconds',180):options.append((t[0],n,s,t))
            if not options:return False
            _,n,s,t=min(options,key=lambda a:(a[0],a[1]));move(self.world.nodes[n],t)
            step=dict(action='TRAIN' if kind=='trainer' else 'TRAVEL',**coords(pos),note=f'{kind.title()}: {s.get("name",n)} — '+('train available skills.' if kind=='trainer' else 'sell junk, repair and restock as needed.'))
            if kind=='trainer':step['class']=p['class'].upper()
            if kind=='vendor' and isinstance(s.get('capabilities'),dict) and s['capabilities']:step['vendor']=dict(s['capabilities'])
            steps.append(step)
            player.seconds+=number(s.get('seconds',60),'service time');events.append({'kind':kind,'node':n,'level':player.level})
            if kind=='trainer':last_train=player.level
            else:last_vendor=player.seconds
            return True
        def unlock_services():
            nonlocal home
            node=self.world.by_point.get(pos)
            for n,s in self.world.services:
                if n!=node or s.get('reviewed') is not True or s.get('faction') not in (None,'Both',p['faction']):continue
                if s['kind']=='flight' and p.get('learnFlightPaths') and n not in known:
                    steps.append(dict(action='FLY',**coords(pos),note=f'Talk to {s.get("name",n)} to learn this flight path.'));known.add(n);player.seconds+=number(s.get('seconds',15),'flight training time');events.append({'kind':'flight_unlock','node':n})
                if s['kind']=='inn' and n in p.get('bindAtInns',[]) and home!=n:
                    steps.append(dict(action='HEARTH',hearth='SET',**coords(pos),note=f'Bind Hearthstone at {s.get("name",n)}.'));home=n;player.seconds+=number(s.get('seconds',15),'bind time');events.append({'kind':'hearth_bind','node':n})
        unlock_services()
        remaining=set(self.pool);stop='no eligible reachable quests'
        while player.level<self.target:
            # Score complete quest bundles, keeping accept/complete/turn-in together; log use = one.
            ready=[]
            for qid in sorted(remaining):
                q=self.db[qid];ss,pre,need,excl=self.pool[qid];o=self.overrides.get(str(qid),{})
                if qid in exclusions or excl&done:blocked[qid]='exclusive quest';continue
                if len(pre&done)<need:blocked[qid]='prerequisites not satisfied';continue
                if ss[0].get('minLevel',1)>player.level:blocked[qid]='minimum level';continue
                if self.hc and not self.world.safe_quest(qid,player.level,p.get('hardcoreLevelMargin',2)):blocked[qid]='unreviewed/elite/group/high-level enemy risk';continue
                prev=pos;at=player.seconds;pathlist=[];tt=0;local_hearth=hearth_at
                for s in ss:
                    dest=point(s)
                    # Reserve at most one hearth per bundle; further legs use normal network.
                    r=self.world.path(prev,dest,player.level,p['faction'],known,self.hc,home,at>=local_hearth,p.get('riskWeight',1))
                    if r:t=(*r,False)
                    elif self.hc:t=None
                    else:
                        d=distance(prev,dest);t=(max(1,d/p.get('mapPointsPerSecond',.08)) if math.isfinite(d) else p.get('unknownTravelSeconds',300),[],False,True)
                    if not t:break
                    tt+=t[0];at+=t[0];pathlist.append((dest,t));prev=dest
                    if t[2]:local_hearth=at+p.get('hearthCooldownSeconds',3600)
                if len(pathlist)!=len(ss):blocked[qid]='no reviewed travel path';continue
                # Missing reward = 0, not a fabricated reward. Explicit kill XP only.
                reward=number(o.get('questXP',q.get('xp') or 0),'quest XP');reward*=number(o.get('questXPFactor',1),'quest XP factor');kill=number(o.get('killXP',0),'kill XP');dur=number(o.get('seconds',p.get('questSeconds',180)),'quest seconds',1)
                estimate=reward*p.get('questMultiplier',1)+kill*p.get('killMultiplier',1)+min(kill,player.rested)
                hub=self.hubs[qid];affinity=0 if hub==active_hub else 1
                score={'xp':(-estimate/(tt+dur),tt),'nearest':(tt,-estimate),'hub':(affinity,tt,-estimate),'level':(q.get('lv') or 0,tt),'beam':(-estimate/(tt+dur),tt)}[strategy]
                ready.append((score,qid,pathlist,reward,kill,dur,hub))
            if not ready:
                # Explicit grind budget: optional model only, never invent safe combat or a grind location.
                grind=p.get('grind')
                if not self.hc and grind and grind.get('reviewed') is True and number(grind.get('xpPerHour',0),'grind XP/h')>0 and player.remaining(self.target)>0 and point(grind) is not None and (gt:=travel(pos,point(grind),player.seconds,False)) is not None:
                    move(point(grind),gt)
                    next_level=min(player.level+1,self.target);need=player.remaining(next_level);seconds=need/grind['xpPerHour']*3600
                    player.seconds+=seconds;player.award(need);steps.append(dict(action='GRIND',**coords(pos),level=next_level,note='Grind at the supplied reviewed location until the specified level; XP rate is an estimate.'));events.append({'kind':'grind_estimate','xp':need,'seconds':seconds});continue
                break
            batch=[]
            if strategy=='beam' and not self.hc:
                from .batching import choose
                def search_leg(a,b):
                    r=self.world.path(a,b,player.level,p['faction'],known,False,None,False,p.get('riskWeight',1))
                    if r:return (*r,False)
                    d=distance(a,b);return (max(1,d/p.get('mapPointsPerSecond',.08)) if math.isfinite(d) else p.get('unknownTravelSeconds',300),[],False,True)
                batch=choose(ready,self.pool,pos,search_leg,player,p,self.cap)
            if batch:
                started={};peak=0
                for entry,k,dest,t in batch:
                    _,qid,_,reward,kill,dur,active_hub=entry;ss,_,_,excl=self.pool[qid]
                    if k==0:started[qid]=(player.seconds,player.level);peak=max(peak,len(started))
                    move(dest,t);steps.append(dict(ss[k]))
                    if k==len(ss)-1:
                        player.seconds+=dur;earned=player.award(kill,'kill',p.get('killMultiplier',1))+player.award(reward,'quest',p.get('questMultiplier',1));done.add(qid);exclusions.update(excl);remaining.remove(qid);blocked.pop(qid,None)
                        started_at,before=started.pop(qid)
                        events.append({'kind':'quest','questId':qid,'xp':earned,'seconds':round(player.seconds-started_at,2),'fromLevel':before,'level':player.level,'hub':str(active_hub),'batched':True})
                events.append({'kind':'batch','quests':len({x[0][1] for x in batch}),'peakQuestLog':peak})
            else:
                _,qid,paths,reward,kill,dur,active_hub=min(ready,key=lambda r:(r[0],r[1]));ss,_,_,excl=self.pool[qid];blocked.pop(qid,None);start_time=player.seconds;before=player.level
                for s,(dest,t) in zip(ss,paths):move(dest,t);steps.append(dict(s))
                player.seconds+=dur;earned=player.award(kill,'kill',p.get('killMultiplier',1))+player.award(reward,'quest',p.get('questMultiplier',1));done.add(qid);exclusions.update(excl);remaining.remove(qid)
                events.append({'kind':'quest','questId':qid,'xp':earned,'seconds':round(player.seconds-start_time,2),'fromLevel':before,'level':player.level,'hub':str(active_hub)})
            if player.level>=self.target:break
            unlock_services()
            if p.get('vendorEverySeconds',1800)>0 and player.seconds-last_vendor>=p.get('vendorEverySeconds',1800):
                if not service('vendor'):events.append({'kind':'service_unavailable','service':'vendor','level':player.level})
            if p.get('trainingEveryLevels',2)>0 and player.level-last_train>=p.get('trainingEveryLevels',2):
                if not service('trainer'):events.append({'kind':'service_unavailable','service':'trainer','level':player.level})
        if player.level>=self.target:stop='target reached'
        elif not remaining:stop='quest pool exhausted'
        # Fill remaining XP only if explicitly requested; no fictitious grind for Hardcore.
        for i,s in enumerate(steps,1):s.setdefault('stepId',f'studio-travel-{i}')
        guide=None
        if steps:
            guide={'id':p.get('id','studio_draft')+'_'+strategy,'title':'[DRAFT] '+p.get('title','Route Studio')+' — '+strategy,'category':CATEGORIES[p.get('family','campaign')],'faction':p['faction'],'minLevel':p.get('startLevel',1),'maxLevel':self.target,'steps':steps};validate(guide)
        return {'strategy':strategy,'level':player.level,'xpInLevel':player.xp,'xpEarned':player.gained,'remainingXP':player.remaining(self.target),'seconds':round(player.seconds,2),'xpPerHour':round(player.gained*3600/player.seconds,2) if player.seconds else 0,'travelSeconds':round(total_travel,2),'unverifiedTravelLegs':unverified,'completedQuestIds':sorted(done-self.initial_done),'levelMilestones':player.history,'events':events,'blocked':{k:blocked.get(k,'not selected before target') for k in sorted(remaining)},'excluded':self.rejected,'referenceIssues':self.issues,'questHubs':[{'id':h,'questIds':qs} for h,qs in sorted(self.hub_members.items())],'assumptions':{'questMultiplier':p.get('questMultiplier',1),'killMultiplier':p.get('killMultiplier',1),'defaultQuestSeconds':p.get('questSeconds',180),'defaultUnknownTravelSeconds':p.get('unknownTravelSeconds',300),'mapPointsPerSecond':p.get('mapPointsPerSecond',.08),'questLogPolicy':'bounded multi-quest beam search (non-Hardcore), no global optimality guarantee' if strategy=='beam' and not self.hc else 'one quest at a time; conservative','xpModel':'reference quest XP with explicit override and kill XP; no implicit quest level discount; verify server values'},'stopReason':stop,'guide':guide,'status':'DRAFT; estimates, not gameplay validation'}
    @staticmethod
    def hub(s,radius):
        p=point(s);radius=number(radius,'hub radius',.01)
        return (p[0],int(p[1]/radius),int(p[2]/radius)) if p else None
    def compare(self):
        results=[self.run(s) for s in (('xp','nearest','hub','level','beam') if self.p.get('compareBeam') else ('xp','nearest','hub','level'))]
        return sorted(results,key=lambda r:(r['remainingXP'],r['seconds'] if r['remainingXP']==0 else -r['xpPerHour'],r['unverifiedTravelLegs'],r['strategy']))
