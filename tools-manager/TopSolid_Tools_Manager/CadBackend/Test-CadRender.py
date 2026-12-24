"""Analytic surface and XCAF assembly regression checks for the portable renderer."""
import json, math, os, sys, tempfile
from pathlib import Path
from OCP.BRepPrimAPI import BRepPrimAPI_MakeBox, BRepPrimAPI_MakeCylinder
from OCP.Quantity import Quantity_Color, Quantity_TOC_RGB
from OCP.STEPCAFControl import STEPCAFControl_Writer
from OCP.STEPControl import STEPControl_AsIs
from OCP.TCollection import TCollection_ExtendedString
from OCP.TDataStd import TDataStd_Name
from OCP.TDocStd import TDocStd_Document
from OCP.TopAbs import TopAbs_FACE
from OCP.TopExp import TopExp
from OCP.TopLoc import TopLoc_Location
from OCP.TopTools import TopTools_IndexedMapOfShape
from OCP.XCAFDoc import XCAFDoc_ColorGen, XCAFDoc_DocumentTool
from OCP.gp import gp_Pnt, gp_Trsf, gp_Vec
sys.path.insert(0,str(Path(__file__).parent))
import step_render_mesh as r

def check(ok,msg):
    if not ok: raise AssertionError(msg)
    print('PASS '+msg,flush=True)
shape=BRepPrimAPI_MakeCylinder(10,30).Shape()
faces=TopTools_IndexedMapOfShape();TopExp.MapShapes_s(shape,TopAbs_FACE,faces)
m=r.mesh_leaf(shape,[None]*faces.Extent(),'#cc4433','cylinder','Cylinder')
check(m['colored']==m['triangles'],'face/solid colour survives meshing')
for j in range(0,len(m['edge_positions']),6):
    a,b=m['edge_positions'][j:j+3],m['edge_positions'][j+3:j+6]
    check_ok=abs(a[2]-b[2])<1e-7
    if not check_ok:raise AssertionError('periodic cylinder seam leaked into outlines')
check(bool(m['edge_positions']),'true circular boundaries retained without cylinder seam')
radial=0
for i in range(0,len(m['v']),3):
    x,y,z=m['v'][i:i+3];nx,ny,nz=m['n'][i:i+3]
    check_ok=abs(math.sqrt(nx*nx+ny*ny+nz*nz)-1)<1e-6
    if not check_ok:raise AssertionError('non-unit surface normal')
    if abs(nz)<.1:
        radial+=1
        if (x*nx+y*ny)/10<.99999:raise AssertionError('cylinder normal is not the analytic radial normal')
check(radial>10,'CAD normals are radial and unit length, independent of tessellation')
with tempfile.TemporaryDirectory(dir=Path(__file__).parent/'work',prefix='render-test-') as td:
    p=Path(td)/'assembly.step'
    # Two instances of one 4x6x8 box definition, each with its own colour (plain OCP XCAF).
    doc=TDocStd_Document(TCollection_ExtendedString('MDTV-XCAF'))
    st=XCAFDoc_DocumentTool.ShapeTool_s(doc.Main());ct=XCAFDoc_DocumentTool.ColorTool_s(doc.Main())
    box=BRepPrimAPI_MakeBox(gp_Pnt(-2,-3,-4),4,6,8).Shape()
    asm=st.NewShape();part=st.AddShape(box,False)
    for name,x,rgb in (('red',20,(1,0,0)),('blue',-20,(0,0,1))):
        t=gp_Trsf();t.SetTranslation(gp_Vec(x,0,0))
        comp=st.AddComponent(asm,part,TopLoc_Location(t))
        TDataStd_Name.Set_s(comp,TCollection_ExtendedString(name))
        ct.SetColor(comp,Quantity_Color(*rgb,Quantity_TOC_RGB),XCAFDoc_ColorGen)
    st.UpdateAssemblies()
    w=STEPCAFControl_Writer();w.SetColorMode(True);w.SetNameMode(True)
    if not w.Transfer(doc,STEPControl_AsIs) or int(w.Write(str(p)))!=1:raise AssertionError('XCAF STEP write failed')
    data=r.read(p,True);parts=data['mesh']['components']
    check(len(parts)==2,'repeated definition instances remain separate XCAF leaves')
    bounds=sorted([c['mesh']['bounds'] for c in parts],key=lambda b:b[0][0])
    check(abs(bounds[0][0][0]+22)<1e-6 and abs(bounds[1][1][0]-22)<1e-6,'occurrence locations applied exactly once')
    cols={x['color'] for c in parts for x in c['mesh']['ranges']}
    check('#ff0000' in cols and '#0000ff' in cols,'per-instance native XCAF colours retained')
print('CAD render regression checks passed',flush=True)
os._exit(0)
