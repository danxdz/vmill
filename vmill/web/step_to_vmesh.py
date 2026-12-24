#!/usr/bin/env python3
"""Convert a STEP file to a centered display-only triangle mesh for VMill v0.5.

Requires: pip install cadquery
Usage: python step_to_vmesh.py model.step model.vmesh.json
This does NOT preserve analytic B-rep or produce machining-safe geometry.
"""
import json,sys
from pathlib import Path
if len(sys.argv)!=3:
    raise SystemExit('Usage: python step_to_vmesh.py input.step output.vmesh.json')
try: import cadquery as cq
except ImportError as e: raise SystemExit('CadQuery required: pip install cadquery') from e
src,dst=map(Path,sys.argv[1:]);shape=cq.importers.importStep(str(src)).val()
if shape.isNull(): raise SystemExit('STEP has no recognizable shape')
vertices,triangles=shape.tessellate(1.2,0.6)
if not vertices or not triangles:raise SystemExit('STEP produced no tessellated faces')
b=shape.BoundingBox();o=((b.xmin+b.xmax)/2,(b.ymin+b.ymax)/2,(b.zmin+b.zmax)/2)
data={'source':src.name,'vertices':[[round(v.x-o[0],5),round(v.y-o[1],5),round(v.z-o[2],5)] for v in vertices],
      'triangles':[[int(i),int(j),int(k)] for i,j,k in triangles],
      'is_solid':len(shape.Solids())>0,'bounds_mm':{'x':[b.xmin,b.xmax],'y':[b.ymin,b.ymax],'z':[b.zmin,b.zmax]}}
dst.write_text(json.dumps(data,separators=(',',':')))
print(f'{src.name}: {len(vertices)} vertices / {len(triangles)} triangles / solid={data["is_solid"]} → {dst}')
