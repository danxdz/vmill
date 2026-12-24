import json,math,io,base64
from pathlib import Path
from OCP.STEPCAFControl import STEPCAFControl_Reader,STEPCAFControl_Writer
from OCP.TDocStd import TDocStd_Document
from OCP.TCollection import TCollection_ExtendedString
from OCP.XCAFDoc import XCAFDoc_DocumentTool,XCAFDoc_ColorSurf,XCAFDoc_ColorGen
from OCP.TDF import TDF_LabelSequence,TDF_Label
from OCP.TDataStd import TDataStd_Name
from OCP.TopLoc import TopLoc_Location
from OCP.gp import gp_Trsf
from OCP.TopExp import TopExp_Explorer
from OCP.TopAbs import TopAbs_FACE
from OCP.Quantity import Quantity_Color


def valid_matrix(m):
 if not isinstance(m,list) or len(m)!=16 or any(isinstance(v,bool) or not isinstance(v,(int,float)) or not math.isfinite(v) for v in m):return False
 if any(abs(a-b)>1e-8 for a,b in zip(m[12:],[0,0,0,1])):return False
 r=[m[i*4:i*4+3] for i in range(3)]
 if any(abs(sum(r[i][k]*r[j][k] for k in range(3))-(1 if i==j else 0))>1e-6 for i in range(3) for j in range(3)):return False
 det=sum(r[0][i]*(r[1][(i+1)%3]*r[2][(i+2)%3]-r[1][(i+2)%3]*r[2][(i+1)%3]) for i in range(3))
 return abs(det-1)<1e-6

def point(r):
 m,f=r['transform'],r['frame'];p=[f[3],f[7],f[11]]
 return [sum(m[4*i+j]*p[j] for j in range(3))+m[4*i+3] for i in range(3)]
def location(m):
 t=gp_Trsf();t.SetValues(*[m[4*i+j] for i in range(3) for j in range(4)]);return TopLoc_Location(t)
def compose(capture,source_root,out_root,stream=False):
 out_root=Path(out_root);result=[]
 if not stream:(out_root/'geometry').mkdir(parents=True,exist_ok=True)
 for tool in capture:
  pubs=[p for c in tool['components'] for p in c['publications'] if valid_matrix(p.get('transform')) and valid_matrix(p.get('frame'))];pairs=[]
  value=tool.get('value_mm');has_value=isinstance(value,(int,float)) and not isinstance(value,bool) and math.isfinite(value) and value>0
  if not tool.get('components'):raise ValueError('CAM tool has no native components')
  for c in tool['components']:
   if not valid_matrix(c.get('transform')):raise ValueError('Invalid native CAM component transform: '+c.get('occurrence_key',''))
  for a in pubs if has_value else []:
   if a['publication_name']!='CuttingEdgeOrigin':continue
   for b in pubs:
    if b['definition'] not in ['Cylindrical Tooling Holder','Tooling Holder']:continue
    if b['publication_name'] not in ['ToolingSystemFrame','ToolingSystemName']:continue
    pts=[point(a),point(b)]
    if abs(math.dist(*pts)-tool['value_mm'])<.001:pairs.append((a,b,pts))
  # Aliased publications at the same native endpoints describe one dimension.
  unique={tuple(round(x,6) for p in pair[2] for x in p):pair for pair in pairs}
  pairs=list(unique.values())
  anchors=[];pts=[]
  if len(pairs)==1:
   a,b,pts=pairs[0];anchors=[a,b]
  else:
   print(f"{tool['asset']}: stickout endpoints unresolved; native component geometry retained",file=__import__("sys").stderr)
  doc=TDocStd_Document(TCollection_ExtendedString('MDTV-XCAF'));st=XCAFDoc_DocumentTool.ShapeTool_s(doc.Main());ct=XCAFDoc_DocumentTool.ColorTool_s(doc.Main());keepers=[]
  for c in tool['components']:
   src=TDocStd_Document(TCollection_ExtendedString('MDTV-XCAF'));reader=STEPCAFControl_Reader();reader.SetColorMode(True);reader.SetNameMode(True)
   if int(reader.ReadFile(str(Path(source_root)/c['step'])))!=1 or not reader.Transfer(src):raise ValueError('Component STEP read failed')
   ss=XCAFDoc_DocumentTool.ShapeTool_s(src.Main());sc=XCAFDoc_DocumentTool.ColorTool_s(src.Main());keepers.append((src,reader,ss,sc));roots=TDF_LabelSequence();ss.GetFreeShapes(roots)
   def copy(label,loc,inherited=None):
    own=inherited
    for kind in (XCAFDoc_ColorSurf,XCAFDoc_ColorGen):
     col=Quantity_Color()
     if sc.GetColor_s(label,kind,col):own=col;break
    if ss.IsReference_s(label):
     target=TDF_Label();ss.GetReferredShape_s(label,target);copy(target,loc.Multiplied(ss.GetLocation_s(label)),own)
    elif ss.IsAssembly_s(label):
     seq=TDF_LabelSequence();ss.GetComponents_s(label,seq)
     for i in range(1,seq.Length()+1):copy(seq.Value(i),loc,own)
    else:
     shape=ss.GetShape_s(label)
     if shape.IsNull():return
     moved=shape.Moved(loc);dst=st.AddShape(moved,False);TDataStd_Name.Set_s(dst,TCollection_ExtendedString(c['occurrence_key']))
     if own is not None:ct.SetColor(dst,own,XCAFDoc_ColorSurf)
     color_dst=dst
     if st.IsReference_s(dst):
      color_dst=TDF_Label();st.GetReferredShape_s(dst,color_dst)
     ex=TopExp_Explorer(shape,TopAbs_FACE);mx=TopExp_Explorer(st.GetShape_s(color_dst),TopAbs_FACE)
     while ex.More():
      face=ex.Current();fl=TDF_Label()
      if ss.FindSubShape(label,face,fl):
       for kind in (XCAFDoc_ColorSurf,XCAFDoc_ColorGen):
        col=Quantity_Color()
        if sc.GetColor_s(fl,kind,col):
         sub=st.AddSubShape(color_dst,mx.Current())
         if sub.IsNull():raise ValueError("Moved face not found in component")
         ct.SetColor(sub,col,XCAFDoc_ColorSurf);break
      ex.Next();mx.Next()
   for i in range(1,roots.Length()+1):copy(roots.Value(i),location(c['transform']))
  target=out_root/'geometry'/(tool['cam_asset']+'.stp');writer=STEPCAFControl_Writer();writer.SetColorMode(True);writer.SetNameMode(True)
  if not writer.Transfer(doc):raise ValueError('CAM STEP transfer failed')
  buffer=io.BytesIO()
  if int(writer.WriteStream(buffer))!=1:raise ValueError('CAM STEP stream failed')
  raw=buffer.getvalue()
  if not stream:target.write_bytes(raw)
  result.append({**tool,'points':pts,'anchors':anchors,'dimension_status':'native_geometry_checked' if anchors else 'unresolved','geometry_frame':'CAM document absolute frame','step':'geometry/'+target.name,'status':'native_cam_geometry_checked','schema':'tsm-native-cam-stickout/1','units':'mm',**({'step_data':base64.b64encode(raw).decode('ascii')} if stream else {})})
 return result
if __name__=='__main__':
 import sys
 cap=json.loads(Path(sys.argv[1]).read_text(encoding='utf-8-sig'));stream='--stream' in sys.argv[4:]
 out=compose(cap,sys.argv[2],sys.argv[3],stream)
 if stream:print('TSM_CAM_RESULT:'+json.dumps(out,ensure_ascii=True,separators=(',',':')))
 else:
  Path(sys.argv[3],'cam-stickout.json').write_text(json.dumps(out,ensure_ascii=False),encoding='utf-8')
  print('Verified and composed '+str(len(out))+' native CAM tool assemblies')
