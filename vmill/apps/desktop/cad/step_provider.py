"""Native OCCT STEP snapshot protocol, v1. Input: STEP bytes on stdin. Output: JSON.
Face/edge/vertex IDs scoped to this imported snapshot; tessellation is for display only.
"""
import sys, json, tempfile, pathlib, math, os
if os.environ.get("VMILL_RENDER_BACKEND"):
    sys.path.insert(0,os.environ["VMILL_RENDER_BACKEND"])
import step_render_mesh as partveo
from OCP.STEPControl import STEPControl_Reader
from OCP.IFSelect import IFSelect_RetDone
from OCP.BRepMesh import BRepMesh_IncrementalMesh
from OCP.TopExp import TopExp
from OCP.TopAbs import TopAbs_FACE, TopAbs_EDGE, TopAbs_VERTEX, TopAbs_SOLID, TopAbs_REVERSED
from OCP.TopTools import TopTools_IndexedMapOfShape
from OCP.TopoDS import TopoDS, TopoDS_Compound
from OCP.TopLoc import TopLoc_Location
from OCP.BRep import BRep_Tool, BRep_Builder
from OCP.BRepAdaptor import BRepAdaptor_Surface, BRepAdaptor_Curve
from OCP.BRepGProp import BRepGProp
from OCP.GProp import GProp_GProps
from OCP.GeomAbs import GeomAbs_Plane, GeomAbs_Cylinder, GeomAbs_Line, GeomAbs_Circle

def xyz(p): return [float(p.X()),float(p.Y()),float(p.Z())]
def refs(shape, kind):
    m=TopTools_IndexedMapOfShape(); TopExp.MapShapes_s(shape,kind,m)
    return [m.FindKey(i) for i in range(1,m.Extent()+1)]
def extract(path):
    shape=TopoDS_Compound(); builder=BRep_Builder(); builder.MakeCompound(shape)
    face_data=[];feature_edges=[]
    def collect_leaf(leaf,colors,inherited,render):
        builder.Add(shape,leaf)
        feature_edges.extend([render["edge_positions"][j:j+3] for j in range(0,len(render["edge_positions"]),3)])
        cursor=0
        for index,face in enumerate(refs(leaf,TopAbs_FACE)):
            face=TopoDS.Face_s(face);loc=TopLoc_Location();tri=BRep_Tool.Triangulation_s(face,loc)
            if tri is None:continue
            size=tri.NbNodes()*3
            positions=[xyz(tri.Node(j).Transformed(loc.Transformation())) for j in range(1,tri.NbNodes()+1)]
            flat=[v for point in positions for v in point]
            if len(flat)!=size or any(abs(a-b)>1e-8 for a,b in zip(flat,render['v'][cursor:cursor+size])):
                raise ValueError('CAD normal/face correspondence mismatch')
            normals=[render['n'][j:j+3] for j in range(cursor,cursor+size,3)]
            if len(normals)!=len(positions):raise ValueError('CAD surface normals missing')
            face_data.append((face,normals,colors[index] or inherited))
            cursor+=size
        if cursor!=len(render['v']):raise ValueError('CAD leaf face traversal incomplete')
    partveo.read(path,leaf_observer=collect_leaf)
    faces=[]; edges=[]; vertices=[]; count=0; warnings=[]
    for i,(f,normals,color) in enumerate(face_data,1):
        f=TopoDS.Face_s(f); loc=TopLoc_Location(); mesh=BRep_Tool.Triangulation_s(f,loc)
        if mesh is None or mesh.NbTriangles()==0:
            warnings.append(f'Face F{i} has no display triangulation'); continue
        tr=loc.Transformation(); pos=[xyz(mesh.Node(j).Transformed(tr)) for j in range(1,mesh.NbNodes()+1)]
        indices=[]
        for j in range(1,mesh.NbTriangles()+1):
            a,b,c=mesh.Triangle(j).Get(); indices.extend([a-1,c-1,b-1] if f.Orientation()==TopAbs_REVERSED else [a-1,b-1,c-1])
        count+=len(indices)//3
        if count>350000: raise ValueError('STEP exceeds 350k triangle preview limit')
        ad=BRepAdaptor_Surface(f); kind='surface'; origin=None; direction=None; radius=None
        props=GProp_GProps(); BRepGProp.SurfaceProperties_s(f,props); center=xyz(props.CentreOfMass())
        if ad.GetType()==GeomAbs_Plane:
            p=ad.Plane(); kind='plane'; origin=xyz(p.Location()); direction=xyz(p.Axis().Direction());
            if f.Orientation()==TopAbs_REVERSED: direction=[-v for v in direction]
            origin=center
        elif ad.GetType()==GeomAbs_Cylinder:
            c=ad.Cylinder();kind='cylinder';direction=xyz(c.Axis().Direction());radius=c.Radius();p=xyz(c.Location());
            d=sum((a-b)*v for a,b,v in zip(center,p,direction));origin=[a+d*v for a,v in zip(p,direction)]
        faces.append(dict(id=f'F{i}',kind=kind,center=center,origin=origin,direction=direction,radius=radius,positions=pos,indices=indices,normals=normals,color=color))
    for i,e in enumerate(refs(shape,TopAbs_EDGE),1):
        e=TopoDS.Edge_s(e)
        if BRep_Tool.Degenerated_s(e): continue
        try:
            c=BRepAdaptor_Curve(e); a,b=c.FirstParameter(),c.LastParameter()
            if not math.isfinite(a) or not math.isfinite(b): continue
            n=1 if c.GetType()==GeomAbs_Line else 24
            points=[xyz(c.Value(a+(b-a)*j/n)) for j in range(n+1)]
            kind='curve';origin=None;direction=None
            if c.GetType()==GeomAbs_Line:
                kind='line';origin=points[0];direction=xyz(c.Line().Direction())
            elif c.GetType()==GeomAbs_Circle:
                kind='circle';origin=xyz(c.Circle().Location());direction=xyz(c.Circle().Axis().Direction())
            edges.append(dict(id=f'E{i}',kind=kind,origin=origin,direction=direction,points=points))
        except Exception as ex: warnings.append(f'Edge E{i}: {ex}')
    for i,v in enumerate(refs(shape,TopAbs_VERTEX),1): vertices.append(dict(id=f'V{i}',point=xyz(BRep_Tool.Pnt_s(TopoDS.Vertex_s(v)))))
    if not faces: raise ValueError('No tessellated faces')
    return dict(schema=1,provider='geometry.occt-step.partveo-brep',faces=faces,feature_edges=feature_edges,edges=edges,vertices=vertices,solid_count=len(refs(shape,TopAbs_SOLID)),warnings=warnings)
if __name__=='__main__':
    try:
        data=sys.stdin.buffer.read(20_000_001)
        if not data or len(data)>20_000_000: raise ValueError('STEP input must be 1 byte to 20 MB')
        with tempfile.TemporaryDirectory(prefix='vmill-step-') as tmp:
            path=pathlib.Path(tmp)/'asset.step';path.write_bytes(data)
            result=extract(path)
        print(json.dumps(result,separators=(',',':'),allow_nan=False))
    except Exception as e: print(str(e),file=sys.stderr);sys.exit(1)
