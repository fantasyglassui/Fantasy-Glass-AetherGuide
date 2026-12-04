import pathlib,re,collections,json,hashlib
import argparse
ap=argparse.ArgumentParser();ap.add_argument('addon_root',type=pathlib.Path);ap.add_argument('report',type=pathlib.Path);args=ap.parse_args()
root=args.addon_root/'AetherGuide'/'Modules'; abc='ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'
def num(n):return abc[n//4096]+abc[(n//64)%64]+abc[n%64]
def compress(raw):
 tokens=[raw[i:i+8] for i in range(0,len(raw),8)]; d=list(dict.fromkeys(tokens)); ix={s:i for i,s in enumerate(d)}; out=[]; i=0
 while i<len(tokens):
  j=i+1
  while j<len(tokens) and tokens[j]==tokens[i] and j-i<262143:j+=1
  if j-i>=3:out.append('~'+num(j-i)+num(ix[tokens[i]]))
  else:out.append(num(ix[tokens[i]])*(j-i))
  i=j
 return ''.join(d),''.join(out)
def decode(d,s):
 out=[];i=0
 def n(s):return abc.index(s[0])*4096+abc.index(s[1])*64+abc.index(s[2])
 while i<len(s):
  count=1
  if s[i]=='~':count=n(s[i+1:i+4]);i+=4
  j=n(s[i:i+3]);i+=3;out.append(d[j*8:j*8+8]*count)
 return ''.join(out)
rows=[]
for p in sorted(root.glob('*Terrain*.lua')):
 def sub(m):
  mid,n,rect,raw=m.groups();raw=raw.lstrip('\n');assert len(raw)==int(n)**2*24
  d,s=compress(raw);assert decode(d,s)==raw
  rows.append(dict(map=int(mid),original=len(raw),compressed=len(d)+len(s),sha256=hashlib.sha256(raw.encode()).hexdigest()))
  return f'RegisterTerrainCompressed({mid},{n},{rect},[[{d}]],[[{s}]])'
 text=p.read_text();text,n=re.subn(r'RegisterTerrain\((\d+),(\d+),(\{[^}]+\}),\[\[(.*?)\]\]\)',sub,text,flags=re.S);assert n;p.write_text(text)
assert len(rows)==47
args.report.write_text(json.dumps(rows,indent=2));print(len(rows),sum(r['original'] for r in rows),sum(r['compressed'] for r in rows))
