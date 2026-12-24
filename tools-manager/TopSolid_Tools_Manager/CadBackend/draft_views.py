"""Read-only STEP drafting truth for the workshop editor (millimetres).

HLR edges and section faces come from OpenCascade. Picks retain their CAD
coordinates; SVG pixels are never used as measurement units.
"""
import base64
import io
from OCP.STEPControl import STEPControl_Reader
import hashlib
import math
from collections import OrderedDict
from pathlib import Path
# Pure OCP (no CadQuery/VTK): each helper is the exact OCP call CadQuery 2.8 makes.
from OCP.BRep import BRep_Tool
from OCP.BRepAdaptor import BRepAdaptor_CompCurve
from OCP.BRepAlgoAPI import BRepAlgoAPI_Common, BRepAlgoAPI_Cut
from OCP.BRepBndLib import BRepBndLib
from OCP.BRepBuilderAPI import BRepBuilderAPI_MakeFace, BRepBuilderAPI_Transform
from OCP.BRepGProp import BRepGProp
from OCP.BRepPrimAPI import BRepPrimAPI_MakeBox
from OCP.BRepTools import BRepTools
from OCP.Bnd import Bnd_Box
from OCP.GCPnts import GCPnts_AbscissaPoint, GCPnts_QuasiUniformDeflection
from OCP.GProp import GProp_GProps
from OCP.GeomAbs import GeomAbs_Line
from OCP.ShapeAnalysis import ShapeAnalysis
from OCP.TopAbs import TopAbs_EDGE, TopAbs_FACE, TopAbs_SOLID, TopAbs_VERTEX, TopAbs_WIRE
from OCP.TopExp import TopExp
from OCP.TopTools import TopTools_IndexedMapOfShape, TopTools_ListOfShape
from OCP.TopoDS import TopoDS, TopoDS_Builder, TopoDS_Compound, TopoDS_Vertex
from OCP.gp import gp_Ax3, gp_Pln, gp_Trsf

_CURVE_NAMES = {0: 'LINE', 1: 'CIRCLE', 2: 'ELLIPSE', 3: 'HYPERBOLA', 4: 'PARABOLA', 5: 'BEZIER', 6: 'BSPLINE', 7: 'OFFSET', 8: 'OTHER'}


def _unique(shape, kind):
    found = TopTools_IndexedMapOfShape()
    TopExp.MapShapes_s(shape, kind, found)
    return [found.FindKey(i) for i in range(1, found.Extent()+1)]


def _edges(shape):
    return [TopoDS.Edge_s(e) for e in _unique(shape, TopAbs_EDGE) if not BRep_Tool.Degenerated_s(TopoDS.Edge_s(e))]


def _bounds(shape):
    box = Bnd_Box(); BRepBndLib.AddOptimal_s(shape, box)
    xmin, ymin, zmin, xmax, ymax, zmax = box.Get()
    return [xmin, ymin, zmin], [xmax, ymax, zmax], box.SquareExtent()**0.5


def _bool(op, arg, tool):
    a, t = TopTools_ListOfShape(), TopTools_ListOfShape()
    a.Append(arg); t.Append(tool)
    op.SetArguments(a); op.SetTools(t); op.SetRunParallel(True); op.Build()
    return op.Shape()


def _area(shape):
    props = GProp_GProps(); BRepGProp.SurfaceProperties_s(shape, props)
    return props.Mass()


def _compound(shapes):
    comp = TopoDS_Compound(); builder = TopoDS_Builder(); builder.MakeCompound(comp)
    for x in shapes:
        builder.Add(comp, x)
    return comp


def _curve_name(edge):
    return _CURVE_NAMES.get(int(BRepAdaptor_Curve(edge).GetType()), 'OTHER')


def _vec(p):
    return (p.X(), p.Y(), p.Z())


def _sub(a, b): return tuple(x-y for x, y in zip(a, b))
def _dot(a, b): return sum(x*y for x, y in zip(a, b))
def _cross(a, b): return (a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0])


def _wire_sample(wire, deflection):
    crv = BRepAdaptor_CompCurve(wire)
    pts = GCPnts_QuasiUniformDeflection(crv, deflection)
    n = pts.NbPoints()
    return [_vec(crv.Value(pts.Parameter(i))) for i in range(1, n if crv.IsClosed() else n+1)]


def _face_wires(face):
    outer = BRepTools.OuterWire_s(face)
    return outer, [TopoDS.Wire_s(w) for w in _unique(face, TopAbs_WIRE) if not w.IsSame(outer)]
from OCP.BRepAdaptor import BRepAdaptor_Curve
from OCP.BRepLib import BRepLib
from OCP.GeomAbs import GeomAbs_Circle
from OCP.HLRAlgo import HLRAlgo_Projector
from OCP.HLRBRep import HLRBRep_Algo, HLRBRep_HLRToShape
from OCP.gp import gp_Ax2, gp_Dir, gp_Pnt

FRAMES = {'X': ((1, 0, 0), (0, 1, 0)),
          'Y': ((0, 1, 0), (1, 0, 0)),
          'Z': ((0, 0, 1), (1, 0, 0))}


_SHAPES = OrderedDict()
_STATS = {'imports': 0}
def imported_shape(path, raw):
    digest = hashlib.sha256(raw).hexdigest()
    if digest in _SHAPES:
        _SHAPES.move_to_end(digest)
        return _SHAPES[digest], digest
    reader = STEPControl_Reader()
    if int(reader.ReadStream('source.step', io.BytesIO(raw))) != 1:
        raise ValueError('STEP stream read failed')
    reader.TransferRoots()
    shape = reader.OneShape()
    _STATS['imports'] += 1
    _SHAPES[digest] = shape
    while len(_SHAPES) > 2:
        _SHAPES.popitem(last=False)
    return shape, digest


def poly(edge):
    if _curve_name(edge) == 'LINE':
        v1, v2 = TopoDS_Vertex(), TopoDS_Vertex()
        ShapeAnalysis.FindBounds_s(edge, v1, v2)
        return [_vec(BRep_Tool.Pnt_s(v1))[:2], _vec(BRep_Tool.Pnt_s(v2))[:2]]
    curve = BRepAdaptor_Curve(edge)
    first, last = curve.FirstParameter(), curve.LastParameter()
    count = max(24, min(320, int(GCPnts_AbscissaPoint.Length_s(curve) / .15)))
    return [(p.X(), p.Y()) for p in
            (curve.Value(first + (last-first)*i/count) for i in range(count+1))]


def draft(path, axis='Z', kind='projection', position_mm=None, positive=True, hidden=False, context=False):
    if axis not in FRAMES or kind not in ('projection', 'section'):
        raise ValueError('Choose an X, Y or Z projection/section')
    raw = path if isinstance(path, bytes) else Path(path).read_bytes()
    shape, digest = imported_shape(path, raw)
    solids = [TopoDS.Solid_s(x) for x in _unique(shape, TopAbs_SOLID)]
    if not solids:
        raise ValueError('STEP contains no solids')
    normal, right = FRAMES[axis]
    if not positive:
        normal = tuple(-x for x in normal)
    up = _cross(normal, right)
    lo, hi, diagonal = _bounds(shape)
    ai = 'XYZ'.index(axis)
    depth = (lo[ai]+hi[ai])/2 if position_mm is None else float(position_mm)
    if not math.isfinite(depth) or (kind == 'section' and not lo[ai] < depth < hi[ai]):
        raise ValueError('Section must lie inside STEP bounds')
    origin = tuple(depth if i == ai and kind == 'section' else 0 for i in range(3))
    loops, faces = [], []
    if kind == 'section':
        size = max(diagonal*3, 10)
        cutter = None
        if context:
            corner = tuple(o - size*r - size*u for o, r, u in zip(origin, right, up))
            cutter = BRepPrimAPI_MakeBox(gp_Ax2(gp_Pnt(*corner), gp_Dir(*normal), gp_Dir(*right)), size*2, size*2, size).Shape()
        halves = []
        plane_face = BRepBuilderAPI_MakeFace(gp_Pln(gp_Pnt(*origin), gp_Dir(*normal))).Face()
        for solid in solids:
            slo, shi, _ = _bounds(solid)
            low, high = slo[ai], shi[ai]
            if context:
                kept = high <= depth if positive else low >= depth
                removed = low > depth if positive else high < depth
                if kept:
                    halves.append(solid)
                elif not removed:
                    cut = _bool(BRepAlgoAPI_Cut(), solid, cutter)
                    if _unique(cut, TopAbs_SOLID):
                        halves.append(cut)
            if high < depth or low > depth:
                continue
            for f in (TopoDS.Face_s(x) for x in _unique(_bool(BRepAlgoAPI_Common(), solid, plane_face), TopAbs_FACE)):
                if _area(f) < 1e-8:
                    continue
                faces.append(f)
                rings = []
                outer, inner = _face_wires(f)
                for wire in [outer, *inner]:
                    pts = _wire_sample(wire, .02)
                    rings.append([(_dot(_sub(p, origin), right), _dot(_sub(p, origin), up)) for p in pts])
                loops.append(rings)
        if not faces:
            raise ValueError('Section plane intersects no material')
        shape = _compound(halves)
    edges = []
    compounds = []
    if kind == 'section' and not context:
        local = gp_Trsf(); local.SetTransformation(gp_Ax3(), gp_Ax3(gp_Pnt(*origin), gp_Dir(*normal), gp_Dir(*right)))
        compounds = [(BRepBuilderAPI_Transform(f, local).Shape(), False) for f in faces]
    else:
        algo = HLRBRep_Algo()
        algo.Add(shape)
        algo.Projector(HLRAlgo_Projector(gp_Ax2(gp_Pnt(*origin), gp_Dir(*normal), gp_Dir(*right))))
        algo.Update()
        algo.Hide()
        output = HLRBRep_HLRToShape(algo)
        for name in ['VCompound', 'OutLineVCompound', *(['HCompound'] if hidden else [])]:
            comp = getattr(output, name)()
            if not comp.IsNull():
                BRepLib.BuildCurves3d_s(comp, 1e-7)
                compounds.append((comp, name == 'HCompound'))
    for comp, is_hidden in compounds:
        for edge in _edges(comp):
            points = poly(edge)
            row = {'id': 'e'+str(len(edges)), 'kind': _curve_name(edge),
                   'points': points, 'hidden': is_hidden}
            curve = BRepAdaptor_Curve(edge)
            if curve.GetType() == GeomAbs_Circle:
                c = curve.Circle()
                row.update(center=[c.Location().X(), c.Location().Y()], radius=c.Radius())
            edges.append(row)
    if not edges:
        raise ValueError('No projected edges')
    points = [p for e in edges for p in e['points']]
    xmin, xmax = min(p[0] for p in points), max(p[0] for p in points)
    ymin, ymax = min(p[1] for p in points), max(p[1] for p in points)
    scale = min(800/max(xmax-xmin, 1e-8), 470/max(ymax-ymin, 1e-8))
    ox, oy = 500-(xmin+xmax)/2*scale, 325+(ymin+ymax)/2*scale
    def project(p): return ox+p[0]*scale, oy-p[1]*scale
    def path(points, close=False):
        return 'M '+' L '.join(f'{x:.5f} {y:.5f}' for x, y in map(project, points))+(' Z' if close else '')
    paths = []
    for rings in loops:
        paths.append('<path d="'+' '.join(path(r, True) for r in rings)+'" fill="url(#hatch)" fill-rule="evenodd"/>')
    for edge in edges:
        paths.append('<path d="'+path(edge['points'])+'" fill="none" stroke="'+('#9aa7ad' if edge['hidden'] else '#233f50')+'" stroke-width="1.2"'+(' stroke-dasharray="5 4"' if edge['hidden'] else '')+'/>')
    label = ('Coupe ' if kind == 'section' else 'Plan ')+axis+(f' · {depth:.3f} mm' if kind == 'section' else '')
    svg = '<svg xmlns="http://www.w3.org/2000/svg" width="1000" height="650" viewBox="0 0 1000 650"><defs><pattern id="hatch" width="9" height="9" patternUnits="userSpaceOnUse" patternTransform="rotate(45)"><path d="M0 0V9" stroke="#889ba6" stroke-width="1"/></pattern></defs><rect width="1000" height="650" fill="white"/><text x="24" y="28" font-family="Arial" font-size="17">'+label+'</text>'+''.join(paths)+'</svg>'
    vertices = []
    seen = set()
    for e in edges:
        if e['hidden']:
            continue
        for p in [e['points'][0], e['points'][-1], *([e['center']] if 'center' in e else [])]:
            key = tuple(round(v, 7) for v in p)
            if key not in seen:
                seen.add(key)
                vertices.append({'id': 'p'+str(len(vertices)), 'xy': p})
    return {'sha256': digest, 'units': 'mm', 'bounds_mm': [lo, hi],
            'vertices_3d': [list(_vec(BRep_Tool.Pnt_s(TopoDS.Vertex_s(v)))) for s in solids for v in _unique(s, TopAbs_VERTEX)],
            'solids': [], 'view': {'label': label, 'kind': kind, 'axis': axis, 'positive': positive,
            'position_mm': depth, 'context': bool(context), 'face_count': len(faces), 'inner_loops': sum(len(_face_wires(f)[1]) for f in faces),
            'area_mm2': sum(_area(f) for f in faces),
            'image': 'data:image/svg+xml;base64,'+base64.b64encode(svg.encode()).decode(),
            'drawing': {'width': 1000, 'height': 650, 'scale': scale, 'origin': [ox, oy],
                        'points': vertices, 'edges': edges}}}
