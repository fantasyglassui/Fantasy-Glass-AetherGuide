#!/usr/bin/env python3
"""Extract exact reference rectangle dimensions from the original uncompressed terrain packs."""
import pathlib,re,argparse
p=argparse.ArgumentParser();p.add_argument('original',type=pathlib.Path);p.add_argument('output',type=pathlib.Path);a=p.parse_args();data={}
for f in (a.original/'AetherGuide'/'Modules').glob('*Terrain*.lua'):
 for m in re.finditer(r'RegisterTerrain\((\d+),\d+,\{([^}]+)\}',f.read_text()):
  n=int(m[1]);x,y,X,Y=map(float,m[2].split(','));assert n not in data and X>x and Y>y;data[n]=(Y-y,X-x)
assert len(data)==47
a.output.write_text('-- Reference map rectangle dimensions from original terrain packs; yards.\nAetherGuide.GuideMapDimensions={\n'+''.join(f' [{i}]={{{w:.3f},{h:.3f}}},\n' for i,(w,h) in sorted(data.items()))+'}\n',encoding='utf-8')
