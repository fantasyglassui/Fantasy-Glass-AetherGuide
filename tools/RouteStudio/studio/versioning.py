"""Content-addressed database snapshots; no destructive updates."""
import hashlib, json, os, tempfile
from pathlib import Path
from datetime import datetime, timezone
from generate import database, digest
from routeio import write_json

def snapshot(source, store, provenance):
    source=Path(source);db,blob=database(source);raw=source.read_bytes();sha=hashlib.sha256(raw).hexdigest();root=Path(store);root.mkdir(parents=True,exist_ok=True)
    target=root/sha
    if not target.exists():
        temp=Path(tempfile.mkdtemp(prefix='.incoming-',dir=root))
        try:
            (temp/'quests.json').write_bytes(raw)
            write_json(temp/'manifest.json',{'schema':1,'sha256':sha,'gitBlob':blob,'records':len(db),'provenance':provenance,'importedUTC':datetime.now(timezone.utc).isoformat()})
            temp.rename(target)
        finally:
            if temp.exists():
                import shutil;shutil.rmtree(temp)
    verify(target)
    return target

def verify(path):
    p=Path(path);m=json.loads((p/'manifest.json').read_text(encoding='utf-8'));raw=(p/'quests.json').read_bytes();db,blob=database(p/'quests.json')
    if hashlib.sha256(raw).hexdigest()!=m['sha256'] or blob!=m['gitBlob'] or len(db)!=m['records'] or p.name!=m['sha256']:raise ValueError('Snapshot integrity failure')
    return m

def diff(old,new):
    a,_=database(old);b,_=database(new);common=a.keys()&b.keys();changes=[]
    for q in sorted(common):
        fields=sorted(k for k in a[q].keys()|b[q].keys() if a[q].get(k)!=b[q].get(k))
        if fields:changes.append({'questId':q,'fields':fields})
    return {'added':sorted(b.keys()-a.keys()),'removed':sorted(a.keys()-b.keys()),'changed':changes}
