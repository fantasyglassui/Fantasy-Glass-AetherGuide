"""Analyze explicitly recorded, complete gameplay sessions. No game automation."""
import json,sys,re,statistics,math
from pathlib import Path
from .intake import LiteralReader
from .engine import XP

def array(v):
    if isinstance(v,list):return v
    if isinstance(v,dict) and all(type(k) is int for k in v):return [v[k] for k in sorted(v)]
    raise ValueError('Not an array')
def total(s):
    level=s.get('level');xp=s.get('xp');maxxp=s.get('xpMax')
    if type(level) is not int or not 1<=level<=60 or type(xp) is not int or not 0<=xp<(XP[level] or 1) or (level<60 and maxxp!=XP[level]):raise ValueError('XP curve mismatch or invalid observation')
    return sum(XP[1:level])+xp

def analyze(d):
    if d.get('schema')!=1:raise ValueError('Unknown calibration schema')
    results=[];reject=[];npc=[]
    for i,s in enumerate(array(d['sessions']),1):
        try:
            a=array(s['samples'])
            if not s.get('complete') or len(a)<2 or a[0]['kind']!='start' or a[-1]['kind']!='stop':raise ValueError('Incomplete session')
            times=[x['t'] for x in a]
            if any(type(t) not in (int,float) or not math.isfinite(t) or t<0 for t in times) or times!=sorted(times):raise ValueError('Invalid timestamps')
            vals=[total(x) for x in a]
            if vals!=sorted(vals):raise ValueError('XP decreased; invalid session')
            seconds=times[-1]-times[0]
            if seconds<60:raise ValueError('Session shorter than 60 seconds')
            gain=vals[-1]-vals[0];results.append({'session':i,'build':s.get('build'),'seconds':seconds,'xp':gain,'xpPerHour':gain*3600/seconds,'startLevel':a[0]['level'],'endLevel':a[-1]['level']})
            npc.extend({'session':i,**x,'locationType':'player observation only'} for x in a if x.get('kind')=='npc' and x.get('npcId'))
        except (KeyError,ValueError,TypeError) as e:reject.append({'session':i,'reason':str(e)})
    total_seconds=sum(x['seconds'] for x in results)
    return {'sessions':results,'rejected':reject,'weightedXPPerHour':sum(x['xp'] for x in results)*3600/total_seconds if total_seconds else None,'medianSessionXPPerHour':statistics.median(x['xpPerHour'] for x in results) if results else None,'npcObservations':npc,'status':'Observed sessions only; not a prediction, not reviewed NPC spawn positions'}

def main():
    import argparse
    a=argparse.ArgumentParser();a.add_argument('--savedvariables',required=True);a.add_argument('--out',required=True);p=a.parse_args()
    text=Path(p.savedvariables).read_text(encoding='utf-8-sig');m=re.search(r'\bAetherGuideCalibrationDB\s*=\s*(\{)',text)
    if not m:raise ValueError('Calibration variable not found')
    # isolate the assignment from unrelated SavedVariables by reading through its closing brace
    r=LiteralReader(text,m.start(1));d=r.value()
    with Path(p.out).open('x',encoding='utf-8') as f:json.dump(analyze(d),f,indent=2,allow_nan=False)
if __name__=='__main__':main()
