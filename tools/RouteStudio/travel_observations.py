"""Convert manually marked calibration sessions to directed travel measurements.
Use /agcal mark travel-start walk|flight|ship, then /agcal mark travel-end same_mode.
No automated game input. Coordinates are player observations, not NPC locations.
"""
import argparse,re,json,math
from pathlib import Path
from studio.intake import LiteralReader
from studio.calibration import array,analyze

def export(db):
    valid=analyze(db);allowed={r['session'] for r in valid['sessions']};measurements=[];rejected=[]
    def pt(s):
        if type(s.get('map')) is not int or s['map']<=0 or any(type(s.get(k)) not in (int,float) or not math.isfinite(s[k]) or not 0<=s[k]<=1 for k in ('x','y')):raise ValueError('invalid player position')
        return [s['map'],round(s['x']*100,5),round(s['y']*100,5)]
    for i,session in enumerate(array(db['sessions']),1):
        if i not in allowed:continue
        pending=None
        for s in array(session['samples']):
            if s.get('kind')!='mark':continue
            m=re.fullmatch(r'travel-(start|end) (walk|flight|ship|zeppelin|airship)',s.get('note') or '')
            if not m:continue
            action,mode=m.groups()
            if action=='start':
                if pending:rejected.append({'session':i,'reason':'nested start discarded'})
                pending=(mode,s);continue
            if not pending or pending[0]!=mode:
                rejected.append({'session':i,'reason':'missing or mismatched travel start'});pending=None;continue
            try:
                a=pt(pending[1]);b=pt(s);seconds=s['t']-pending[1]['t']
                if seconds<=0 or not math.isfinite(seconds) or a==b or not session.get('build'):raise ValueError('invalid travel interval')
                measurements.append({'from':a,'to':b,'seconds':seconds,'mode':mode,'build':str(session['build']),'evidence':f'manual travel marks in completed calibration session {i}'})
            except (ValueError,TypeError,KeyError) as e:rejected.append({'session':i,'reason':str(e)})
            pending=None
        if pending:rejected.append({'session':i,'reason':'unfinished travel mark'})
    return measurements,{'xpCalibration':valid,'rejectedTravelIntervals':rejected,'measurements':len(measurements),'status':'User-marked elapsed travel; may include waiting, detours or pauses.'}

def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--savedvariables',required=True);p.add_argument('--out',required=True);a=p.parse_args();s=Path(a.savedvariables).read_text(encoding='utf-8-sig');m=re.search(r'\bAetherGuideCalibrationDB\s*=\s*(\{)',s)
    if not m:raise ValueError('Calibration variable not found')
    d=LiteralReader(s,m.start(1)).value();rows,report=export(d)
    out=Path(a.out);out.mkdir(parents=True,exist_ok=False)
    for name,data in [('travel-observations.json',rows),('calibration-report.json',report)]:
        (out/name).write_text(json.dumps(data,indent=2,ensure_ascii=False,allow_nan=False),encoding='utf-8')
    print('Exported',len(rows),'travel observations')
if __name__=='__main__':main()
