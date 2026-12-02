"""MacQuest TerrainHi data-only decoder and conservative region-graph distance estimator.
Not a safe walking path or absolute elevation model.
"""
import re,math,heapq,gzip,json,hashlib
from functools import lru_cache
from pathlib import Path
B64='ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'
DIRS=((0,-1),(1,-1),(1,0),(1,1),(0,1),(-1,1),(-1,0),(-1,-1))
def b64(s):
    if len(s)!=3 or any(c not in B64 for c in s):raise ValueError('invalid encoding')
    v=0
    for c in s:v=v*64+B64.index(c)
    if v>65535:raise ValueError('overflow')
    return v

def decode(s,n):
    cells=[];i=0
    while i<len(s):
        c=s[i];i+=1
        if c in '.PQ':
            j=i
            while i<len(s) and s[i].isdigit():i+=1
            k=int(s[j:i] or '1')
            if not 1<=k<=n*n-len(cells):raise ValueError('invalid run')
            cells.extend([[] if c=='.' else [(65535,None,c=='Q')]]*k)
        elif c=='{':
            if i>=len(s) or s[i] not in '123':raise ValueError('invalid region count')
            k=int(s[i]);i+=1;rs=[]
            for _ in range(k):
                mask=b64(s[i:i+3]);conn=b64(s[i+3:i+6]);wet=s[i+6:i+7];i+=7
                if not mask or wet not in ('0','1'):raise ValueError('invalid region')
                rs.append((mask,conn,wet=='1'))
            if s[i:i+1]!='}':raise ValueError('missing delimiter')
            i+=1;cells.append(rs)
        else:raise ValueError('invalid token')
        if len(cells)>n*n:raise ValueError('too many cells')
    if len(cells)!=n*n:raise ValueError('wrong cell count')
    return cells

def compile_zone(cells,n,rect):
    nodes={};dangling=0
    for c,rs in enumerate(cells):
        for r,(mask,conn,wet) in enumerate(rs):
            key=4*c+r+1;x=c%n;y=c//n
            bits=[(i%4,i//4) for i in range(16) if mask>>i&1];mx=sum(a for a,b in bits)/len(bits);my=sum(b for a,b in bits)/len(bits)
            sx,sy=min(bits,key=lambda p:((p[0]-mx)**2+(p[1]-my)**2,p));links=[]
            for d,(dx,dy) in enumerate(DIRS):
                xx,yy=x+dx,y+dy
                if not (0<=xx<n and 0<=yy<n):
                    if conn is not None and (conn>>(2*d))&3:dangling+=1
                    continue
                dest=yy*n+xx;v=(1 if cells[dest] else 0) if conn is None else (conn>>(2*d))&3
                if not v:continue
                if v>len(cells[dest]):dangling+=1;continue
                links.append(4*dest+v)
            nodes[key]=[mask,int(wet),round((x+(sx+.5)/4)*100/n,6),round((y+(sy+.5)/4)*100/n,6),links]
    clean={k:[j for j in v[4] if k in nodes[j][4]] for k,v in nodes.items()};dropped=sum(len(v[4])-len(clean[k]) for k,v in nodes.items())
    for k,v in nodes.items():v[4]=clean[k]
    return {'rect':rect,'nodes':nodes,'danglingLinks':dangling,'nonreciprocalDropped':dropped}

def convert(source,out):
    raw=Path(source).read_bytes();t=raw.decode('utf-8-sig');n=int(re.search(r'SL\.TerrainHiGrid\s*=\s*(\d+)',t)[1]);assert 1<=n<=256
    rects={int(m[1]):[float(x) for x in m[2].split(',')] for m in re.finditer(r'^SL\.ZoneRect\[(\d+)\]\s*=\s*\{([^}]+)\}',t,re.M)}
    out=Path(out);out.mkdir(parents=True,exist_ok=False);summary=[];gates=[]
    for m in re.finditer(r'^SL\.TerrainHi\[(\d+)\]\s*=\s*"([.PQ0-9A-Za-z+/{}]+)"',t,re.M):
        mid=int(m[1]);rect=rects[mid];assert len(rect)==4 and rect[2]>rect[0] and rect[3]>rect[1]
        z=compile_zone(decode(m[2],n),n,rect);z.update(grid=n,mapId=mid,status='reference_only; not live reviewed')
        if (out/f'{mid}.json.gz').exists():raise ValueError('duplicate map')
        with gzip.open(out/f'{mid}.json.gz','wt',encoding='utf-8',compresslevel=5) as f:json.dump(z,f,separators=(',',':'))
        summary.append({'mapId':mid,'nodes':len(z['nodes']),'directedEdges':sum(len(v[4]) for v in z['nodes'].values()),'waterNodes':sum(v[1] for v in z['nodes'].values()),'danglingLinks':z['danglingLinks'],'nonreciprocalDropped':z['nonreciprocalDropped']})
    for m in re.finditer(r'^SL\.TerrainGates\[(\d+)\]\s*=\s*\{([^}]+)\}',t,re.M):
        for g in re.finditer(r'\[(\d+)\]="([A-Za-z0-9+/]+)"',m[2]):
            if len(g[2])%3:raise ValueError('invalid gate sequence')
            gates.append({'fromMap':int(m[1]),'toMap':int(g[1]),'sourceNodes':[b64(g[2][i:i+3]) for i in range(0,len(g[2]),3)],'reviewed':False})
    report={'sourceGitBlob':hashlib.sha1(f'blob {len(raw)}\0'.encode()+raw).hexdigest(),'grid':n,'maps':summary,'gates':gates,'status':'Reference regions and reciprocal links; no absolute heights or verified cross-map links.'}
    (out/'manifest.json').write_text(json.dumps(report,indent=2),encoding='utf-8');return report

class Terrain:
    def __init__(self,root):self.root=Path(root);self.index={x['mapId'] for x in json.loads((self.root/'manifest.json').read_bytes())['maps']}
    @lru_cache(maxsize=12)
    def zone(self,mid):
        if mid not in self.index:return None
        with gzip.open(self.root/f'{mid}.json.gz','rt',encoding='utf-8') as f:z=json.load(f)
        z['nodes']={int(k):v for k,v in z['nodes'].items()};return z
    def locate(self,p):
        if p is None:return None
        z=self.zone(p[0]);
        if z is None or not all(0<=v<=100 for v in p[1:]):return None
        n=z['grid'];xx=min(n-1e-8,p[1]*n/100);yy=min(n-1e-8,p[2]*n/100);x,y=int(xx),int(yy);bit=int((yy-y)*4)*4+int((xx-x)*4);cell=y*n+x
        cs=[k for k in range(cell*4+1,cell*4+4) if (v:=z['nodes'].get(k)) and not v[1] and (v[0]>>bit)&1];return cs[0] if len(cs)==1 else None
    @staticmethod
    def yd(z,a,b):
        r=z['rect'];return math.hypot((a[0]-b[0])*(r[3]-r[1])/100,(a[1]-b[1])*(r[2]-r[0])/100)
    @lru_cache(maxsize=12)
    def sparse(self,mid):
        try:from scipy.sparse import csr_matrix
        except ImportError:return None
        z=self.zone(mid);nodes=z['nodes'];ks=sorted(k for k,v in nodes.items() if not v[1]);ix={k:i for i,k in enumerate(ks)};rows=[];cols=[];vals=[]
        for k in ks:
            for j in nodes[k][4]:
                if j in ix:rows.append(ix[k]);cols.append(ix[j]);vals.append(max(.01,self.yd(z,nodes[k][2:4],nodes[j][2:4])))
        return ix,csr_matrix((vals,(rows,cols)),shape=(len(ks),len(ks)))
    @lru_cache(maxsize=192)
    def distances(self,mid,start):
        from scipy.sparse.csgraph import dijkstra
        ix,g=self.sparse(mid);return dijkstra(g,directed=True,indices=ix[start])
    @lru_cache(maxsize=50000)
    def node_distance(self,mid,start,end):
        if start==end:return 0.
        s=self.sparse(mid)
        if s is not None:return float(self.distances(mid,start)[s[0][end]])
        z=self.zone(mid);ns=z['nodes'];goal=ns[end][2:4];best={start:0.};heap=[(self.yd(z,ns[start][2:4],goal),0.,start)]
        while heap:
            _,cost,k=heapq.heappop(heap)
            if cost!=best[k]:continue
            if k==end:return cost
            for j in ns[k][4]:
                if ns[j][1]:continue
                v=cost+max(.01,self.yd(z,ns[k][2:4],ns[j][2:4]))
                if v<best.get(j,math.inf):best[j]=v;heapq.heappush(heap,(v+self.yd(z,ns[j][2:4],goal),v,j))
        return math.inf
    def distance(self,a,b):
        if a is None or b is None:return None,'dynamic_waypoint'
        if a==b:return 0.,'same_point'
        if a[0]!=b[0]:return None,'cross_map_unverified'
        z=self.zone(a[0]);
        if not z:return None,'map_unavailable'
        p,q=self.locate(a),self.locate(b)
        if p is None or q is None:return None,'endpoint_unresolved'
        d=self.node_distance(a[0],p,q)
        if not math.isfinite(d):return None,'disconnected_or_water'
        if p==q:return self.yd(z,a[1:],b[1:]),'terrain_reference'
        return d+self.yd(z,a[1:],z['nodes'][p][2:4])+self.yd(z,b[1:],z['nodes'][q][2:4]),'terrain_reference'
    def route(self,a,b):
        """Return a reference-only region chain for inspection, not in-game safe waypoints."""
        if a is None or b is None or a[0]!=b[0]:return None
        z=self.zone(a[0]);p,q=self.locate(a),self.locate(b)
        if z is None or p is None or q is None:return None
        ns=z['nodes'];goal=ns[q][2:4];cost={p:0.};prev={};heap=[(self.yd(z,ns[p][2:4],goal),0.,p)]
        while heap:
            _,g,k=heapq.heappop(heap)
            if g!=cost[k]:continue
            if k==q:
                path=[q]
                while path[-1]!=p:path.append(prev[path[-1]])
                path.reverse();return {'mapId':a[0],'referenceYards':self.distance(a,b)[0],'regionIds':path,'regionRepresentativePoints':[ns[j][2:4] for j in path],'reviewed':False,'status':'Coarse terrain region sequence for review; not collision-checked player waypoints or a Hardcore-safe route.'}
            for j in ns[k][4]:
                if ns[j][1]:continue
                v=g+max(.01,self.yd(z,ns[k][2:4],ns[j][2:4]))
                if v<cost.get(j,math.inf):cost[j]=v;prev[j]=k;heapq.heappush(heap,(v+self.yd(z,ns[j][2:4],goal),v,j))
        return None
