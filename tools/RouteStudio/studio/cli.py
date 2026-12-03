"""Route Studio command line: compare, generate, data snapshots, editor."""
import argparse, json, sys, hashlib, urllib.request, base64
from pathlib import Path
from .engine import Studio,World
from .versioning import snapshot,verify,diff
from .worldtools import terrain_graph,extract_candidates,import_enemies_csv
from generate import database, compile_recipes, inventory, digest
from routeio import read_json, write_json

def build(dbpath,planpath,mapspath,worldpath,out,strategies=None):
    db,blob=database(dbpath);p=read_json(planpath);world=World(read_json(worldpath));studio=Studio(db,p,read_json(mapspath),world)
    results=studio.compare() if not strategies else [studio.run(s) for s in strategies];out=Path(out);out.mkdir(parents=True,exist_ok=False)
    for r in results:
        folder=out/r['strategy'];folder.mkdir();g=r.pop('guide');write_json(folder/'simulation.json',r)
        if g:
            recipes={'Generated.lua':[g]};write_json(folder/'recipe.json',{'schema':1,'files':recipes});compile_recipes(recipes,folder/'lua');inventory(recipes,folder/'steps.tsv')
    summary=[{k:r[k] for k in ('strategy','level','xpInLevel','remainingXP','seconds','xpPerHour','travelSeconds','unverifiedTravelLegs','stopReason')} for r in results]
    write_json(out/'comparison.json',summary);write_json(out/'inputs.json',{'sourceGitBlob':blob,'sha256':{k:hashlib.sha256(Path(v).read_bytes()).hexdigest() for k,v in [('db',dbpath),('plan',planpath),('maps',mapspath),('world',worldpath)]},'status':'draft; estimated results, no live verification'})
    return summary

def main():
    a=argparse.ArgumentParser(description=__doc__);s=a.add_subparsers(dest='cmd',required=True)
    for cmd in ('compare','generate'):
        b=s.add_parser(cmd)
        for f in ('db','plan','maps','world','out'):b.add_argument('--'+f,required=True)
        if cmd=='generate':b.add_argument('--strategy',choices=['xp','nearest','hub','level','beam'],default='xp')
    b=s.add_parser('regenerate');b.add_argument('--snapshot',required=True);b.add_argument('--previous-snapshot');
    for f in ('plan','maps','world','out'):b.add_argument('--'+f,required=True)
    b=s.add_parser('snapshot');b.add_argument('--db',required=True);b.add_argument('--store',required=True);b.add_argument('--provenance',required=True)
    b=s.add_parser('fetch');b.add_argument('--blob',required=True);b.add_argument('--store',required=True)
    b=s.add_parser('diff');b.add_argument('--old',required=True);b.add_argument('--new',required=True);b.add_argument('--out',required=True)
    b=s.add_parser('verify');b.add_argument('snapshot');s.add_parser('editor')
    b=s.add_parser('import-enemies');b.add_argument('--csv',required=True);b.add_argument('--world',required=True);b.add_argument('--provenance',required=True);b.add_argument('--out',required=True)
    for cmd,flag in [('terrain','grid'),('extract-world','recipes')]:
        b=s.add_parser(cmd);b.add_argument('--'+flag,required=True);b.add_argument('--out',required=True)
    p=a.parse_args()
    if p.cmd in ('compare','generate'):print(json.dumps(build(p.db,p.plan,p.maps,p.world,p.out,[p.strategy] if p.cmd=='generate' else None),indent=2))
    elif p.cmd=='regenerate':
        manifest=verify(p.snapshot);dbpath=Path(p.snapshot)/'quests.json';changes=None
        if p.previous_snapshot:
            verify(p.previous_snapshot);changes=diff(Path(p.previous_snapshot)/'quests.json',dbpath)
        summary=build(dbpath,p.plan,p.maps,p.world,p.out);write_json(Path(p.out)/'snapshot-manifest.json',manifest)
        if changes is not None:write_json(Path(p.out)/'database-changes.json',changes)
        print(json.dumps(summary,indent=2))
    elif p.cmd=='snapshot':print(snapshot(p.db,p.store,p.provenance))
    elif p.cmd=='verify':print(json.dumps(verify(p.snapshot),indent=2))
    elif p.cmd=='diff':
        with Path(p.out).open('x',encoding='utf-8') as f:json.dump(diff(p.old,p.new),f,indent=2)
    elif p.cmd=='import-enemies':
        data=import_enemies_csv(p.csv,read_json(p.world),p.provenance)
        with Path(p.out).open('x',encoding='utf-8') as f:json.dump(data,f,indent=2,ensure_ascii=False,allow_nan=False)
    elif p.cmd in ('terrain','extract-world'):
        data=terrain_graph(read_json(p.grid)) if p.cmd=='terrain' else extract_candidates(read_json(p.recipes))
        with Path(p.out).open('x',encoding='utf-8') as f:json.dump(data,f,indent=2,ensure_ascii=False,allow_nan=False)
    elif p.cmd=='fetch':
        import re,tempfile
        if not re.fullmatch('[a-f0-9]{40}',p.blob):raise ValueError('Require exact Git blob SHA')
        url='https://api.github.com/repos/Jweyant/forever-xp/git/blobs/'+p.blob
        with urllib.request.urlopen(urllib.request.Request(url,headers={'User-Agent':'AetherGuide-RouteStudio'}),timeout=60) as r:raw=base64.b64decode(json.load(r)['content'])
        if digest(raw)!=p.blob:raise ValueError('Blob checksum mismatch')
        with tempfile.TemporaryDirectory() as temp:
            q=Path(temp)/'quests.json';q.write_bytes(raw);print(snapshot(q,p.store,url))
    elif p.cmd=='editor':
        from .editor import launch
        launch()
if __name__=='__main__':
    try:main()
    except (ValueError,OSError,KeyError,TypeError) as e:sys.exit('ERROR: '+str(e))
