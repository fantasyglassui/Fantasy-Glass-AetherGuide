"""Audit a guide TSV produced by tests/run_adventure.py against the user's pinned quest snapshot."""
import csv,json,zipfile,sys,collections,hashlib,pathlib
source=pathlib.Path(sys.argv[1]); tsv=pathlib.Path(sys.argv[2]); out=pathlib.Path(sys.argv[3]);out.mkdir(parents=True,exist_ok=True)
with zipfile.ZipFile(source) as z: raw=z.read('local-data/quests.json')
quests={q['id']:q for q in json.loads(raw)}; findings=[];counts=collections.Counter();ids=set()
for row in csv.reader(tsv.open(encoding='utf-8'),delimiter='\t'):
 g,i,faction,action,q,level,dynamic,pre=row;q=int(q);ids.add(q);counts['quest_steps']+=1;counts['dynamic_waypoints']+=int(dynamic);ref=quests.get(q)
 if not ref: findings.append((g,i,q,'missing_quest','not in snapshot'));counts['missing_steps']+=1;continue
 if ref.get('side') in ('A','H') and faction in ('Alliance','Horde') and faction[0]!=ref['side']:
  counts['broad_faction_mismatch']+=1;findings.append((g,i,q,'faction_review',f'guide {faction}; reference {ref["side"]}'))
 if level and int(level)<(ref.get('req') or 0):counts['below_minimum']+=1;findings.append((g,i,q,'min_level',f'route {level}; reference {ref["req"]}'))
 for key in filter(None,pre.split(',')):
  if int(key) not in quests:counts['missing_prerequisite_refs']+=1;findings.append((g,i,q,'prerequisite_review',f'{key} not found in snapshot'))
 if pre and ref.get('pre') and set(map(int,pre.split(',')))!=set(ref['pre']):counts['different_prerequisite_sets']+=1;findings.append((g,i,q,'prerequisite_review',f'route {pre}; reference {ref["pre"]}; semantics may differ'))
 if dynamic=='1':findings.append((g,i,q,'live_waypoint_review','client waypoint not verified'))
with (out/'quest-review.tsv').open('w',encoding='utf-8',newline='') as f:
 w=csv.writer(f,delimiter='\t');w.writerow(['guide','step','quest','finding','detail']);w.writerows(sorted(findings))
summary={'source_git_blob_sha1':hashlib.sha1(b'blob '+str(len(raw)).encode()+b'\0'+raw).hexdigest(),'reference_records':len(quests),'unique_quest_ids':len(ids),'missing_unique_quest_ids':len(ids-set(quests)),'quest_steps':counts['quest_steps'],'dynamic_waypoints':counts['dynamic_waypoints'],'broad_faction_mismatch':counts['broad_faction_mismatch'],'below_minimum':counts['below_minimum'],'missing_prerequisite_refs':counts['missing_prerequisite_refs'],'different_prerequisite_sets':counts['different_prerequisite_sets'],'review_findings':len(findings),'note':'Broad comparisons only; faction and prerequisite differences are review candidates, not confirmed errors. No live waypoint verification.'}
(out/'quest-summary.json').write_text(json.dumps(summary,indent=2)+'\n');print(json.dumps(summary,indent=2))
