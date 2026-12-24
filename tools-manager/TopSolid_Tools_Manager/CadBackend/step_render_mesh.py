"""PartVeo-style B-Rep rendering, with XCAF colours and occurrence identity.
Read-only: does not modify source STEP or map native TS IDs by shape/name.
"""
import array
import base64
import hashlib
import json
import math
from pathlib import Path
import sys
import re
import tempfile
# Pure OCP (no CadQuery/VTK): same calls CadQuery's Edge.positionAt/Length and Shape.Solids/Faces use.
from OCP.BRepAdaptor import BRepAdaptor_Curve
from OCP.GCPnts import GCPnts_AbscissaPoint
from OCP.GeomAbs import GeomAbs_Line
from OCP.TopAbs import TopAbs_SOLID
from OCP.TopTools import TopTools_IndexedMapOfShape


def _unique(shape, kind):
    found = TopTools_IndexedMapOfShape()
    TopExp.MapShapes_s(shape, kind, found)
    return [found.FindKey(i) for i in range(1, found.Extent()+1)]


def _edge_samples(edge):
    curve = BRepAdaptor_Curve(edge)
    length = GCPnts_AbscissaPoint.Length_s(curve)
    count = 1 if curve.GetType() == GeomAbs_Line else max(24, min(320, int(length/.25)))
    first = curve.FirstParameter()
    pts = []
    for k in range(count+1):
        p = curve.Value(GCPnts_AbscissaPoint(curve, length*k/count, first).Parameter())
        pts.append((p.X(), p.Y(), p.Z()))
    return pts
from OCP.BRep import BRep_Tool
from OCP.BRepGProp import BRepGProp_Face
from OCP.BRepMesh import BRepMesh_IncrementalMesh
from OCP.BRepTools import BRepTools
from OCP.GeomAbs import GeomAbs_C0
from OCP.TopAbs import TopAbs_EDGE, TopAbs_FACE, TopAbs_REVERSED
from OCP.TopExp import TopExp, TopExp_Explorer
from OCP.TopLoc import TopLoc_Location
from OCP.TopoDS import TopoDS
from OCP.TopTools import TopTools_IndexedDataMapOfShapeListOfShape
from OCP.gp import gp_Pnt, gp_Vec
from OCP.STEPCAFControl import STEPCAFControl_Reader
from OCP.TDocStd import TDocStd_Document
from OCP.TCollection import TCollection_ExtendedString
from OCP.XCAFDoc import XCAFDoc_DocumentTool, XCAFDoc_ColorGen, XCAFDoc_ColorSurf
from OCP.TDF import TDF_LabelSequence, TDF_Label, TDF_Tool
from OCP.TCollection import TCollection_AsciiString
from OCP.TDataStd import TDataStd_Name
from OCP.Quantity import Quantity_Color

VERSION = 'partveo-brep-normals-edges-1'
_keepers = []  # Keep XCAF ownership alive until CLI process exits.


def encoded(values, kind):
    a = array.array(kind, values)
    if sys.byteorder != 'little':
        a.byteswap()
    return base64.b64encode(a.tobytes()).decode()


def color(tool, label):
    if label.IsNull():
        return None
    c = Quantity_Color()
    for kind in (XCAFDoc_ColorSurf, XCAFDoc_ColorGen):
        if tool.GetColor_s(label, kind, c):
            rgb = [12.92*x if x <= .0031308 else 1.055*x**(1/2.4)-.055
                   for x in (c.Red(), c.Green(), c.Blue())]
            return '#'+''.join(f'{round(255*max(0,min(1,x))):02x}' for x in rgb)
    return None


def mesh_leaf(shape, face_colors, inherited, component, name):
    BRepMesh_IncrementalMesh(shape, .025, False, .15, True)
    v, n, f, ranges, edges = [], [], [], [], []
    ex = TopExp_Explorer(shape, TopAbs_FACE)
    face_index = 0
    while ex.More():
        face = TopoDS.Face_s(ex.Current()); ex.Next()
        col = face_colors[face_index] or inherited
        face_index += 1
        loc = TopLoc_Location()
        tri = BRep_Tool.Triangulation_s(face, loc)
        if tri is None:
            continue
        tr, reverse, gf, base = loc.Transformation(), face.Orientation() == TopAbs_REVERSED, BRepGProp_Face(face), len(v)//3
        for i in range(1, tri.NbNodes()+1):
            p = tri.Node(i).Transformed(tr)
            v.extend((p.X(), p.Y(), p.Z()))
            normal = gp_Vec()
            if tri.HasUVNodes():
                uv = tri.UVNode(i)
                gf.Normal(uv.X(), uv.Y(), gp_Pnt(), normal)
                if normal.Magnitude() < 1e-10:
                    # The normal at a cone/sphere pole is singular. Evaluate on
                    # that same CAD face just inside its parameter bounds.
                    u0, u1, v0, v1 = BRepTools.UVBounds_s(face)
                    du, dv = max(abs(u1-u0)*1e-6, 1e-9), max(abs(v1-v0)*1e-6, 1e-9)
                    gf.Normal(max(u0+du, min(u1-du, uv.X())), max(v0+dv, min(v1-dv, uv.Y())), gp_Pnt(), normal)
            if normal.Magnitude() < 1e-10:
                raise ValueError('CAD surface normal unavailable')
            normal = normal.Transformed(tr).Normalized()
            n.extend((normal.X(), normal.Y(), normal.Z()))
        start = len(f)
        for i in range(1, tri.NbTriangles()+1):
            a, b, c = tri.Triangle(i).Get()
            f.extend((base+a-1, base+c-1, base+b-1) if reverse else (base+a-1, base+b-1, base+c-1))
        if len(f) > start:
            ranges.append(dict(start=start, length=len(f)-start, color=col or '#9a9fa4', native=bool(col), component=component, componentLabel=name))
    emap = TopTools_IndexedDataMapOfShapeListOfShape()
    TopExp.MapShapesAndAncestors_s(shape, TopAbs_EDGE, TopAbs_FACE, emap)
    for i in range(1, emap.Extent()+1):
        edge = TopoDS.Edge_s(emap.FindKey(i))
        faces = list(emap.FindFromIndex(i))
        # Exactly PartVeo's rule: no periodic seam or tangent fillet joins.
        if len(faces) < 2 or BRep_Tool.IsClosed_s(edge, TopoDS.Face_s(faces[0])):
            continue
        if BRep_Tool.Continuity_s(edge, TopoDS.Face_s(faces[0]), TopoDS.Face_s(faces[1])) != GeomAbs_C0:
            continue
        pts = _edge_samples(edge)
        for a, b in zip(pts, pts[1:]):
            edges.extend((*a, *b))
    if not f:
        raise ValueError('Empty CAD leaf tessellation')
    bounds = [[min(v[j::3]) for j in range(3)], [max(v[j::3]) for j in range(3)]]
    return dict(v=v, n=n, f=f, ranges=ranges, bounds=bounds, edge_positions=edges,
                edge_ranges=[dict(start=0, length=len(edges)//3, component=component)] if edges else [],
                triangles=len(f)//3, colored=sum(r['length']//3 for r in ranges if r['native']), render_backend=VERSION)


def pack(m):
    return {**m, 'edge_positions': encoded(m['edge_positions'], 'f'), 'v': encoded(m['v'], 'f'), 'n': encoded(m['n'], 'f'), 'f': encoded(m['f'], 'I')}


def read(path, split=False, leaf_observer=None):
    path = Path(path)
    doc = TDocStd_Document(TCollection_ExtendedString('MDTV-XCAF'))
    reader = STEPCAFControl_Reader(); reader.SetColorMode(True); reader.SetNameMode(True)
    raw = path.read_bytes()
    # Only the known non-geometric Vericut property is shortened in a temporary copy.
    pattern = rb"(DESCRIPTIVE_REPRESENTATION_ITEM\s*\(\s*'(?:[^']|'')*'\s*,\s*)('(?:[^']|'')*')(\s*\)\s*;)"
    def clean(m):
        token = m[2]
        if len(token) > 16000 and b'<?xml' in token and b'<TopSolid.Cam.NC.VerifyExtern.Vericut.AddIn>' in token and b'</TopSolid.Cam.NC.VerifyExtern.Vericut.AddIn>' in token:
            return m[1]+b"'TSM: Vericut metadata retained in original STEP'"+m[3]
        return m[0]
    cleaned = re.sub(pattern, clean, raw, flags=re.I)
    # XCAF uses PRODUCT's second name; TopSolid sometimes writes a numeric
    # alias there. Restore only explicit holder names corroborated by Vericut.
    holder_names = set(re.findall(rb'\$ToolComponent[^<\r\n]*?\tT\d+ - ([^@\t]+)@\d+\t', raw))
    def restore_name(m):
        if m[1] == m[3] and m[1] in holder_names:
            return b"PRODUCT('"+m[1]+b"','"+m[1]+b"','"+m[3]+b"'"
        return m[0]
    cleaned = re.sub(rb"PRODUCT\s*\(\s*'([^'\r\n]+)'\s*,\s*'(\d+)'\s*,\s*'([^'\r\n]+)'", restore_name, cleaned)
    if cleaned != raw:
        with tempfile.TemporaryDirectory() as work:
            temp = Path(work)/'render.stp'; temp.write_bytes(cleaned)
            status = reader.ReadFile(str(temp))
    else:
        status = reader.ReadFile(str(path))
    if int(status) != 1 or not reader.Transfer(doc):
        raise ValueError('STEP XCAF read failed')
    st, ct = XCAFDoc_DocumentTool.ShapeTool_s(doc.Main()), XCAFDoc_DocumentTool.ColorTool_s(doc.Main())
    _keepers.append((doc, reader, st, ct))
    roots = TDF_LabelSequence(); st.GetFreeShapes(roots)
    leaves = []
    def label_name(label):
        attr = TDataStd_Name()
        return attr.Get().ToExtString() if label.FindAttribute(TDataStd_Name.GetID_s(), attr) else ''
    def walk(label, loc, names, path, inherited=None, depth=0):
        if depth > 24 or len(leaves) >= 500:
            raise ValueError('STEP assembly traversal limit')
        name = label_name(label); names = names+[name] if name else names
        col = color(ct, label) or inherited
        if st.IsReference_s(label):
            definition = TDF_Label(); st.GetReferredShape_s(label, definition)
            walk(definition, loc.Multiplied(st.GetLocation_s(label)), names, path, col, depth+1)
        elif st.IsAssembly_s(label):
            seq = TDF_LabelSequence(); st.GetComponents_s(label, seq)
            for i in range(1, seq.Length()+1):
                walk(seq.Value(i), loc, names, path+[i-1], col, depth+1)
        else:
            shape = st.GetShape_s(label)
            if shape.IsNull():
                return
            colors = []
            ex = TopExp_Explorer(shape, TopAbs_FACE)
            while ex.More():
                face = ex.Current(); fl = TDF_Label()
                own = color(ct, fl) if st.FindSubShape(label, face, fl) else None
                if not own:
                    # A product may contain multiple solids with individual styles.
                    for solid in _unique(shape, TopAbs_SOLID):
                        if any(face.IsSame(f) for f in _unique(solid, TopAbs_FACE)):
                            sl = TDF_Label()
                            own = color(ct, sl) if st.FindSubShape(label, solid, sl) else None
                            break
                colors.append(own); ex.Next()
            index = len(leaves); name = names[-1] if names else 'Composant'
            mesh = mesh_leaf(shape.Moved(loc), colors, col, 'cad-'+str(index), name)
            if leaf_observer is not None:
                leaf_observer(shape.Moved(loc), colors, col, mesh)
            leaves.append(dict(name=name, path=path, indices=[index], mesh=mesh, source_names=names))
    for i in range(1, roots.Length()+1):
        walk(roots.Value(i), TopLoc_Location(), [], [i-1])
    if not leaves:
        raise ValueError('STEP contains no renderable leaves')
    full = dict(v=[], n=[], f=[], ranges=[], edge_positions=[], edge_ranges=[], colored=0, render_backend=VERSION)
    for leaf in leaves:
        m = leaf['mesh']; base, start, edge_start = len(full['v'])//3, len(full['f']), len(full['edge_positions'])//3
        full['v'].extend(m['v']); full['n'].extend(m['n']); full['f'].extend(base+i for i in m['f'])
        full['ranges'].extend({**r, 'start': start+r['start']} for r in m['ranges'])
        full['edge_positions'].extend(m['edge_positions']); full['edge_ranges'].extend({**r, 'start': edge_start+r['start']} for r in m['edge_ranges'])
        full['colored'] += m['colored']
    full['bounds'] = [[min(l['mesh']['bounds'][0][i] for l in leaves) for i in range(3)], [max(l['mesh']['bounds'][1][i] for l in leaves) for i in range(3)]]
    full['triangles'] = len(full['f'])//3
    if split and len(leaves) > 1:
        full['components'] = [{**l, 'mesh': pack(l['mesh'])} for l in leaves]
    return {'sha256': hashlib.sha256(path.read_bytes()).hexdigest(), 'units': 'mm', 'backend': VERSION, 'mesh': pack(full)}


if __name__ == '__main__':
    import os
    result = read(sys.argv[1], '--split' in sys.argv[3:])
    Path(sys.argv[2]).write_text(json.dumps(result, ensure_ascii=False, allow_nan=False, separators=(',', ':')), encoding='utf-8')
    sys.stdout.flush(); sys.stderr.flush(); os._exit(0)
