"""Select an unchanged STEP solid only after a complete, unique native signature match."""
import base64,io,json,math,sys
from OCP.STEPCAFControl import STEPCAFControl_Reader,STEPCAFControl_Writer
from OCP.TDocStd import TDocStd_Document
from OCP.TCollection import TCollection_ExtendedString
from OCP.XCAFDoc import XCAFDoc_DocumentTool,XCAFDoc_ColorSurf,XCAFDoc_ColorGen
from OCP.TDF import TDF_LabelSequence,TDF_Label
from OCP.TopExp import TopExp_Explorer
from OCP.TopAbs import TopAbs_SOLID,TopAbs_FACE
from OCP.BRepGProp import BRepGProp
from OCP.GProp import GProp_GProps
from OCP.Bnd import Bnd_Box
from OCP.BRepBndLib import BRepBndLib
from OCP.Quantity import Quantity_Color

def signature(shape):
 props=GProp_GProps();BRepGProp.VolumeProperties_s(shape,props)
 box=Bnd_Box();BRepBndLib.AddOptimal_s(shape,box,False,False);bounds=box.Get()
 faces=TopExp_Explorer(shape,TopAbs_FACE);count=0
 while faces.More():count+=1;faces.Next()
 return {'volume_mm3':abs(props.Mass()),'face_count':count,'bounds_mm':[list(bounds[:3]),list(bounds[3:])]}

def matches(a,b):
 return (a['face_count']==b['face_count'] and
  abs(a['volume_mm3']-b['volume_mm3'])<=max(.01,abs(b['volume_mm3'])*1e-6) and
  all(abs(x-y)<=.002 for av,bv in zip(a['bounds_mm'],b['bounds_mm']) for x,y in zip(av,bv)))

def extract(path,native,target,allow_unmatched=False):
 if not native or len(native)>200 or len({n['native_key'] for n in native})!=len(native):raise ValueError('Invalid native source signatures')
 for n in native:
  if n['volume_mm3']<=0 or not math.isfinite(n['volume_mm3']) or any(not math.isfinite(x) for v in n['bounds_mm'] for x in v):raise ValueError('Invalid native shape measurement')
 src=TDocStd_Document(TCollection_ExtendedString('MDTV-XCAF'));reader=STEPCAFControl_Reader();reader.SetColorMode(True);reader.SetNameMode(True)
 if int(reader.ReadFile(str(path)))!=1 or not reader.Transfer(src):raise ValueError('Native source STEP read failed')
 st=XCAFDoc_DocumentTool.ShapeTool_s(src.Main());ct=XCAFDoc_DocumentTool.ColorTool_s(src.Main())
 roots=TDF_LabelSequence();st.GetFreeShapes(roots);solids=[]
 for i in range(1,roots.Length()+1):
  shape=st.GetShape_s(roots.Value(i));ex=TopExp_Explorer(shape,TopAbs_SOLID)
  while ex.More():
   solid=ex.Current()
   if not any(solid.IsSame(other) for other in solids):solids.append(solid)
   ex.Next()
 if not solids or (not allow_unmatched and len(solids)>len(native)):raise ValueError('STEP/native solid count differs; cannot isolate a proven part')
 signatures=[signature(s) for s in solids];mapping={};used=set()
 for i,sig in enumerate(signatures):
  hits=[n['native_key'] for n in native if matches(sig,n)]
  if not hits and allow_unmatched:continue
  if len(hits)!=1 or hits[0] in used:raise ValueError('Native source signatures are ambiguous or mismatched')
  mapping[hits[0]]=i;used.add(hits[0])
 if target not in mapping:raise ValueError('Target native shape missing')
 chosen=solids[mapping[target]]
 dst=TDocStd_Document(TCollection_ExtendedString('MDTV-XCAF'));ds=XCAFDoc_DocumentTool.ShapeTool_s(dst.Main());dc=XCAFDoc_DocumentTool.ColorTool_s(dst.Main());label=ds.AddShape(chosen,False)
 def color(shape,destination):
  for kind in (XCAFDoc_ColorSurf,XCAFDoc_ColorGen):
   c=Quantity_Color()
   if ct.GetColor(shape,kind,c):dc.SetColor(destination,c,kind);return
 color(chosen,label)
 faces=TopExp_Explorer(chosen,TopAbs_FACE)
 while faces.More():
  face=faces.Current();sub=ds.AddSubShape(label,face)
  if not sub.IsNull():color(face,sub)
  faces.Next()
 writer=STEPCAFControl_Writer();writer.SetColorMode(True);writer.SetNameMode(True)
 if not writer.Transfer(dst):raise ValueError('Isolated source STEP transfer failed')
 output=io.BytesIO()
 if int(writer.WriteStream(output))!=1:raise ValueError('Isolated source STEP stream failed')
 return {'schema':'tsm-native-solid-signature/1','status':('unique_native_target_checked' if allow_unmatched else 'unique_native_signature_checked'),'unmatched_step_solids':len(solids)-len(mapping),'source_shape_key':target,'signature':signatures[mapping[target]],'source_shape_count':len(native),'matched_shapes':len(mapping),'unexported_native_shapes':[n['native_key'] for n in native if n['native_key'] not in mapping],'step_data':base64.b64encode(output.getvalue()).decode('ascii')}

if __name__=='__main__':
 from pathlib import Path
 request=json.loads(Path(sys.argv[1]).read_text(encoding='utf-8-sig'))
 print('TSM_SHAPE_RESULT:'+json.dumps(extract(sys.argv[2],request['shapes'],request['target']),separators=(',',':')))
