#!/usr/bin/env python3
"""Offline exact cyclic ordering of authored gathering stops on the original dry reciprocal terrain graph.
Optional dependencies numpy and scipy are offline only. Does not rewrite routes or infer yield/safety.
"""
import argparse,csv,pathlib,re,math,json,collections,functools
import numpy as np
from scipy.sparse import csr_matrix
from scipy.sparse.csgraph import dijkstra
ABC='ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'
V={c:i for i,c in enumerate(ABC)}
DIR=((0,-1),(1,-1),(1,0),(1,1),(0,1),(-1,1),(-1,0),(-1,-1))
def field(s):return V[s[0]]*4096+V[s[1]]*64+V[s[2]]
class Terrain:
 def __init__(self,n,rect,raw):
  assert len(raw)==n*n*24;self.n=n;self.w=rect[3]-rect[1];self.h=rect[2]-rect[0];self.nodes={};self.cell={}
  for c in range(n*n):
   for r in range(3):
    s=raw[(c*3+r)*8:(c*3+r+1)*8];mask=field(s[:3])
    if not mask or s[6]=='1':continue
    p=V[s[7]];k=c*4+r+1;xy=((c%n+(p%4+.5)/4)/n,(c//n+(p//4+.5)/4)/n);self.nodes[k]=(mask,field(s[3:6]),xy)
  self.ids={k:i for i,k in enumerate(self.nodes)};a=[];b=[];w=[]
  for k,(_,conn,xy) in self.nodes.items():
   c=(k-1)//4;r=(k-1)%4+1
   for d,(dx,dy) in enumerate(DIR):
    nr=(conn//4**d)%4;xx,yy=c%n+dx,c//n+dy
    if not nr or not (0<=xx<n and 0<=yy<n):continue
    j=(yy*n+xx)*4+nr;other=self.nodes.get(j)
    if other and (other[1]//4**((d+4)%8))%4==r:
     a.append(self.ids[k]);b.append(self.ids[j]);w.append(max(.01,self.dist(xy,other[2])))
  self.graph=csr_matrix((w,(a,b)),shape=(len(self.ids),len(self.ids)))
 def dist(self,a,b):return math.hypot((a[0]-b[0])*self.w,(a[1]-b[1])*self.h)
 def locate(self,p):
  x,y=p;n=self.n;xx=min(n-1e-8,x*n);yy=min(n-1e-8,y*n);i,j=int(xx),int(yy);bit=int((yy-j)*4)*4+int((xx-i)*4);ids=[]
  for r in range(1,4):
   k=(j*n+i)*4+r;v=self.nodes.get(k)
   if v and (v[0]>>bit)&1:ids.append(k)
  return ids[0] if len(ids)==1 else None
 def matrix(self,points):
  ids=[self.locate(p) for p in points]
  if None in ids:return None,'endpoint outside unambiguous dry region'
  unique=list(dict.fromkeys(ids));idx={v:i for i,v in enumerate(unique)};d=dijkstra(self.graph,directed=True,indices=[self.ids[k] for k in unique]);n=len(ids);m=[[0.]*n for _ in ids]
  for i in range(n):
   for j in range(n):
    a,b=ids[i],ids[j]
    if points[i]==points[j]:continue
    if a==b:m[i][j]=self.dist(points[i],points[j]);continue
    value=d[idx[a],self.ids[b]]
    if not math.isfinite(value):return None,'no connected dry region'
    m[i][j]=float(value)+self.dist(points[i],self.nodes[a][2])+self.dist(points[j],self.nodes[b][2])
  return m,None

def cycle(matrix):
 n=len(matrix)
 if not 2<=n<=12:raise ValueError('cycle requires 2..12 stops')
 full=(1<<(n-1))-1
 @functools.lru_cache(None)
 def solve(mask,last):
  if mask==full:return matrix[last][0],()
  return min((matrix[last][j]+tail[0],(j,)+tail[1]) for j in range(1,n) if not mask&(1<<(j-1)) for tail in [solve(mask|(1<<(j-1)),j)])
 baseline=sum(matrix[i][(i+1)%n] for i in range(n));best,order=solve(0,0)
 if best>=baseline-1e-6:return baseline,baseline,list(range(1,n+1))
 return baseline,best,[1]+[j+1 for j in order]

def main():
 ap=argparse.ArgumentParser();ap.add_argument('original',type=pathlib.Path);ap.add_argument('steps',type=pathlib.Path);ap.add_argument('root',type=pathlib.Path);ap.add_argument('report',type=pathlib.Path);a=ap.parse_args()
 src={}
 for p in (a.original/'AetherGuide'/'Modules').glob('*Terrain*.lua'):
  for mid,n,rect,raw in re.findall(r'RegisterTerrain\((\d+),(\d+),\{([^}]+)\},\[\[(.*?)\]\]\)',p.read_text(),re.S):src[int(mid)]=(int(n),list(map(float,rect.split(','))),raw.lstrip('\n'))
 assert len(src)==47
 groups=collections.defaultdict(list)
 with a.steps.open(encoding='utf-8') as f:
  for r in csv.DictReader(f,delimiter='\t'):
   if r['guide'].startswith('professions_route_'):groups[r['guide']].append(r)
 assert len(groups)==26;by_map=collections.defaultdict(list);report=[];valid={}
 for gid,rows in groups.items():
  maps={r['map'] for r in rows};row={'guide':gid,'stops':len(rows),'map':next(iter(maps)) if len(maps)==1 else '', 'status':'','baseline_yards':'','candidate_yards':'','saving_yards':'','order':''};report.append(row)
  if len(maps)!=1 or not all(r['action']=='TRAVEL' and r['dynamic']=='0' and r['x'] and r['y'] and not r['quest'] for r in rows):row['status']='not static single-map loop';continue
  mid=int(row['map']);by_map[mid].append((gid,rows,row))
 for mid,items in by_map.items():
  if mid not in src:
   for _,_,r in items:r['status']='no terrain reference'
   continue
  t=Terrain(*src[mid])
  for gid,rows,row in items:
   points=[(float(r['x']),float(r['y'])) for r in rows];matrix,why=t.matrix(points)
   if matrix is None:row['status']=why;continue
   base,best,order=cycle(matrix);saving=base-best
   row.update(status='terrain_reference_candidate' if saving>=50 else 'no_material_terrain_gain',baseline_yards=f'{base:.3f}',candidate_yards=f'{best:.3f}',saving_yards=f'{saving:.3f}',order=','.join(map(str,order)))
   if saving>=50:valid[gid]=(base,best,saving,order)
 with a.report.open('w',encoding='utf-8',newline='') as f:w=csv.DictWriter(f,list(report[0]),delimiter='\t');w.writeheader();w.writerows(sorted(report,key=lambda r:r['guide']))
 out=['-- Generated gathering loop candidates: coarse dry-region distance only; no spawn/yield or respawn model.','AetherGuide.GuideGatheringMetrics={']
 for gid,(base,best,saving,order) in sorted(valid.items()):out.append(f' [{json.dumps(gid)}]={{{base:.3f},{best:.3f},{saving:.3f},{{{",".join(map(str,order))}}}}},')
 out.append('}');(a.root/'AetherGuide'/'GuideGatheringMetrics.lua').write_text('\n'.join(out)+'\n')
 print('Gathering loops',len(report),'terrain candidates',len(valid),'total modeled yard reduction per one lap across alternative guides',sum(v[2] for v in valid.values()),dict(collections.Counter(r['status'] for r in report)))
if __name__=='__main__':main()
