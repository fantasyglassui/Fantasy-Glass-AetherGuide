from pathlib import Path
import zipfile,json,csv,hashlib,collections
import argparse
ap=argparse.ArgumentParser();ap.add_argument('addon_root',type=Path);ap.add_argument('local_data',type=Path);ap.add_argument('guide_audit',type=Path);args=ap.parse_args()
p=args.addon_root/'AetherGuide';raw=zipfile.ZipFile(args.local_data).read('local-data/quests.json');assert hashlib.sha1(b'blob '+str(len(raw)).encode()+b'\0'+raw).hexdigest()=='1fcb6684dd1cecfea439a421f5537f0a0c4de5b9'
qs={q['id']:q for q in json.loads(raw)}
ids={int(r[4]) for r in csv.reader(args.guide_audit.open(encoding='utf-8'),delimiter='\t')};assert len(ids)==3957
# Compact per-quest reference strings; no live or gating claims. Keep quest records in shared metadata.
def quote(s):return json.dumps(s,ensure_ascii=False)
lines=['-- Derived from user-provided Forever XP reference snapshot; Git blob 1fcb6684dd1cecfea439a421f5537f0a0c4de5b9.','-- Advisory only: no reference flags override authored branch or live client state.','AetherGuide.GuideQuestReference = {']
for qid in sorted(ids):
 q=qs[qid];pre=','.join(str(i) for i in q.get('pre',[]));side=q.get('side','');side=side if side in ('A','H') else ''
 lines.append(f' [{qid}]={quote(str(q.get("req") or 0)+"|"+side+"|"+pre)},')
lines.append('}\n');(p/'GuideReference.lua').write_text('\n'.join(lines))
# Extend existing lazy reward module, retaining original 65-entry API for compatibility.
reward=[];count=0
for qid in sorted(ids):
 q=qs[qid];r=sorted({i['id'] for i in q.get('rew',[]) if isinstance(i,dict) and isinstance(i.get('id'),int) and i['id']>0})
 if r:reward.append(f' [{qid}]={{{",".join(map(str,r))}}},');count+=len(r)
f=p/'Modules/AetherGuide_Rewards.lua';s=f.read_text();assert 'GuideRewardIndex.lua' not in s,'Use the unexpanded Rewards module';s+='\nE:AddModuleChunk("AetherGuide_Rewards", "GuideRewardIndex.lua", [=[\n-- Same reference snapshot; item candidates, not verified drops or guaranteed reward choices.\nAetherGuide.GuideRewardIndex={\n'+'\n'.join(reward)+'\n}\n]=])\n';f.write_text(s);print('Reference quests',len(ids),'reward quests',len(reward),'associations',count)
