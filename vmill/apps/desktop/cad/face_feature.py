"""Closed-profile extrusion/cut on an existing local solid. Uses bundled OCCT."""
import sys,json,math,tempfile,pathlib
from OCP.gp import gp_Pnt,gp_Vec,gp_Dir,gp_Lin,gp_Trsf
from OCP.BRepPrimAPI import BRepPrimAPI_MakeBox,BRepPrimAPI_MakeCylinder,BRepPrimAPI_MakePrism
from OCP.BRepBuilderAPI import BRepBuilderAPI_MakePolygon,BRepBuilderAPI_MakeFace,BRepBuilderAPI_Transform
from OCP.BRepAlgoAPI import BRepAlgoAPI_Cut,BRepAlgoAPI_Fuse
from OCP.BRepCheck import BRepCheck_Analyzer
from OCP.BRepGProp import BRepGProp
from OCP.GProp import GProp_GProps
from OCP.STEPControl import STEPControl_Reader,STEPControl_Writer,STEPControl_AsIs
from OCP.IFSelect import IFSelect_RetDone
from OCP.TopExp import TopExp_Explorer
from OCP.TopAbs import TopAbs_SOLID
from OCP.IntCurvesFace import IntCurvesFace_ShapeIntersector

def volume(s):
 p=GProp_GProps();BRepGProp.VolumeProperties_s(s,p);return p.Mass()
def solids(s):
 e=TopExp_Explorer(s,TopAbs_SOLID);count=0
 while e.More():count+=1;e.Next()
 return count
def prism(points,vector):
 wire=BRepBuilderAPI_MakePolygon()
 for p in points:wire.Add(gp_Pnt(*p))
 wire.Close();return BRepPrimAPI_MakePrism(BRepBuilderAPI_MakeFace(wire.Wire()).Face(),gp_Vec(*vector)).Shape()
def rotation(angles):
 x,y,z=[math.radians(v) for v in angles];cx,sx,cy,sy,cz,sz=math.cos(x),math.sin(x),math.cos(y),math.sin(y),math.cos(z),math.sin(z)
 return [[cz*cy,cz*sy*sx-sz*cx,cz*sy*cx+sz*sx],[sz*cy,sz*sy*sx+cz*cx,sz*sy*cx-cz*sx],[-sy,cy*sx,cy*cx]]
def transform(s,position,angles):
 r=rotation(angles);t=gp_Trsf();t.SetValues(*[v for i in range(3) for v in [*r[i],position[i]]]);return BRepBuilderAPI_Transform(s,t,True).Shape()
def boolean(a,b,cut):
 op=BRepAlgoAPI_Cut(a,b) if cut else BRepAlgoAPI_Fuse(a,b);op.Build()
 if not op.IsDone():raise ValueError('OCCT boolean failed')
 s=op.Shape()
 if s.IsNull() or not BRepCheck_Analyzer(s).IsValid() or volume(s)<=1e-8:raise ValueError('Feature would produce an invalid/empty solid')
 return s
def body_shape(b,pockets):
 sx,sy,sz=b['size'];kind=b['kind']
 if kind=='box':s=BRepPrimAPI_MakeBox(gp_Pnt(-sx/2,-sy/2,-sz/2),sx,sy,sz).Shape()
 elif kind=='cylinder':s=BRepPrimAPI_MakeCylinder(sx/2,sz).Shape();s=transform(s,[0,0,-sz/2],[0,0,0])
 else:
  if kind=='turret':
   l=b['layout'];count=4 if b['count']==2 else max(3,b['count']);sz=l['body_depth'];radius=l['body_radius']/math.cos(math.pi/count);phase=math.radians(l['phase_deg'])+math.pi/2-math.pi/count
   xy=[[radius*math.cos(phase+2*math.pi*i/count),radius*math.sin(phase+2*math.pi*i/count)] for i in range(count)]
  else:xy=[[p[0]*sx,p[1]*sy] for p in b['profile']]
  s=prism([[x,y,-sz/2] for x,y in xy],[0,0,sz])
 s=transform(s,b['center'],b['rotation_deg'])
 if kind=='turret' and b['layout'].get('pocket_cut'):
  for f in pockets:
   r=rotation(f['rotation_deg']);n=[r[i][2] for i in range(3)];start=[f['position'][i]+n[i]*10000 for i in range(3)]
   ray=IntCurvesFace_ShapeIntersector();ray.Load(s,1e-7);ray.Perform(gp_Lin(gp_Pnt(*start),gp_Dir(*[-v for v in n])),0,20000)
   if not ray.NbPnt():continue
   k=min(range(1,ray.NbPnt()+1),key=ray.WParameter);hit=ray.Pnt(k);depth=b['layout'].get('pocket_depth',70);diam=b['layout'].get('pocket_diameter',30)
   base=[v-depth*d for v,d in zip([hit.X(),hit.Y(),hit.Z()],n)]
   tool=transform(BRepPrimAPI_MakeCylinder(diam/2,depth+.02).Shape(),base,f['rotation_deg']);s=boolean(s,tool,True)
 return s
def run(req):
 with tempfile.TemporaryDirectory(prefix='vmill-feature-') as tmp:
  path=pathlib.Path(tmp)/'shape.step'
  if req.get('body'):s=body_shape(req['body'],req.get('pockets',[]))
  else:
   path.write_text(req['step'],encoding='utf-8');reader=STEPControl_Reader()
   if reader.ReadFile(str(path))!=IFSelect_RetDone:raise ValueError('Cannot read source STEP')
   reader.TransferRoots();s=reader.OneShape()
  before=volume(s);feature=req['feature'];o,u,v=feature['origin'],feature['u'],feature['v'];normal=[u[1]*v[2]-u[2]*v[1],u[2]*v[0]-u[0]*v[2],u[0]*v[1]-u[1]*v[0]]
  points=[[o[i]+u[i]*x+v[i]*y for i in range(3)] for x,y in feature['profile']]
  cut=feature['operation']=='cut';depth=feature['depth']*(-1 if cut else 1);tool=prism(points,[n*depth for n in normal]);result=boolean(s,tool,cut);after=volume(result)
  if cut and before-after<1e-6:raise ValueError('Cut does not remove material; check profile, direction and depth')
  if not cut and after-before<1e-6:raise ValueError('Extrusion adds no material')
  if not cut and solids(result)>solids(s):raise ValueError('Extrusion must connect to the selected solid')
  writer=STEPControl_Writer();writer.Transfer(result,STEPControl_AsIs)
  if writer.Write(str(path))!=IFSelect_RetDone:raise ValueError('STEP feature export failed')
  return {'step':path.read_text(encoding='utf-8'),'before':before,'after':after}
if __name__=='__main__':
 try:print('VMILL_FEATURE_RESULT:'+json.dumps(run(json.loads(sys.stdin.read(25000000))),separators=(',',':')))
 except Exception as e:print(str(e),file=sys.stderr);sys.exit(1)
