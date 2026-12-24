"""Assemble VMill from exact native CAM group identities and unchanged STEP solids."""
import base64,copy,json,math,sys,tempfile
from pathlib import Path
from extract_native_shape import extract,signature,matches
from OCP.STEPControl import STEPControl_Reader
from OCP.TopExp import TopExp_Explorer
from OCP.TopAbs import TopAbs_SOLID
from OCP.gp import gp_Trsf
from OCP.BRepBuilderAPI import BRepBuilderAPI_Transform
from OCP.BRepAlgoAPI import BRepAlgoAPI_Cut

IDENTITY=[1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1]

def close(a,b,tol=1e-6):
 return len(a)==len(b) and all(math.isfinite(x) and math.isfinite(y) and abs(x-y)<=tol for x,y in zip(a,b))

def joint_pose(j):
 from OCP.gp import gp_Ax1,gp_Pnt,gp_Dir,gp_Vec
 t=gp_Trsf();u=j['direction'];n=math.sqrt(sum(v*v for v in u));u=[v/n for v in u]
 if j['kind']=='Prismatic':t.SetTranslation(gp_Vec(*(v*j['initial'] for v in u)))
 else:t.SetRotation(gp_Ax1(gp_Pnt(*j['pivot_mm']),gp_Dir(*u)),math.radians(j['initial']))
 return [t.Value(i,k) for i in range(1,4) for k in range(1,5)]

def solids(asset,transform,directory):
 path=directory/'source.stp';path.write_text(asset['step'],encoding='utf-8')
 reader=STEPControl_Reader()
 if int(reader.ReadFile(str(path)))!=1:raise ValueError('Machine STEP read failed')
 reader.TransferRoots();tr=gp_Trsf();tr.SetValues(*transform[:12]);shape=BRepBuilderAPI_Transform(reader.OneShape(),tr,True).Shape()
 ex=TopExp_Explorer(shape,TopAbs_SOLID);out=[]
 while ex.More():out.append(ex.Current());ex.Next()
 return out

def same_solid(a,b,sa=None,sb=None):
 sa=signature(a) if sa is None else sa
 sb=signature(b) if sb is None else sb
 if not matches(sa,sb):return False
 # Bounds/volume are only a candidate filter. Both BRep differences must be empty
 # (within 1e-9 relative volume), so similar bounding boxes cannot hide real parts.
 for left,right in [(a,b),(b,a)]:
  cut=BRepAlgoAPI_Cut(left,right)
  if not cut.IsDone():return False
  shape=cut.Shape()
  if shape.IsNull():continue
  from OCP.GProp import GProp_GProps
  from OCP.BRepGProp import BRepGProp
  props=GProp_GProps();BRepGProp.VolumeProperties_s(shape,props)
  if abs(props.Mass())>max(1e-5,sa['volume_mm3']*1e-9):return False
 return True

def suppress_assemblies(machine,assets,directory):
 leaves=[];assemblies=[];report=[]
 for group in machine['groups']:
  for member in group['members']:
   if not member.get('asset') or member.get('native_type') not in ['TopSolid.Cad.Design.DB.AssemblyEntity','TopSolid.Cad.Design.DB.PartEntity']:continue
   # Each transformed solid is measured once, rather than once per candidate pair.
   # Signatures only reject candidates; both Boolean proofs below remain required.
   shapes=solids(assets[member['asset']],member['transform'],directory)
   item=(member,[(shape,signature(shape)) for shape in shapes])
   if member.get('native_type')=='TopSolid.Cad.Design.DB.AssemblyEntity':assemblies.append(item)
   else:leaves.append(item)
 for member,shapes in assemblies:
  covers=[]
  for shape,sig in shapes:
   hits=[leaf['key'] for leaf,ls in leaves if any(same_solid(shape,s,sig,ss) for s,ss in ls)]
   if len(hits)!=1:break
   covers.append(hits[0])
  if shapes and len(covers)==len(shapes):
   report.append({'member':member['key'],'asset':member['asset'],'solid_count':len(shapes),'covered_by':covers,'method':'native assembly member; coincident leaf BReps; bidirectional Boolean difference'})
   member['suppressed_asset']=member['asset'];member['asset']='';member['status']='non_geometry'
 return report

def assemble(pack,directory):
 evidence=pack['evidence'].get('cam_assembly',{})
 if evidence.get('schema')!='vmill-cam-assembly/1' or evidence.get('cam_document_id')!=pack['cam_document_id']:raise ValueError('CAM assembly identity missing/mismatched')
 if evidence.get('errors'):raise ValueError('Incomplete native CAM assembly')
 machine=copy.deepcopy(pack['machine']['machines'][0]);source_groups={g['key']:g for g in machine['groups']}
 # Source machine geometry may be reused only at this exact native initial pose.
 mapping={};groups={g['key']:dict(key=g['key'],name=g['name'],members=[]) for g in evidence['groups']}
 for cg in evidence['groups']:
  for d in cg['definitions']:
   key=d['definition_key']
   if key in source_groups:
    if key in mapping:raise ValueError('Ambiguous machine rigid-group occurrence')
    mapping[key]=cg['key'];groups[cg['key']]['members'].extend(copy.deepcopy(source_groups[key]['members']))
 if set(mapping)!=set(source_groups):raise ValueError('CAM does not uniquely expose every machine rigid group')
 # A native geometric occurrence from the machine establishes its document frame.
 frames=[o['definition_transform'] for o in pack['mounting']['occurrences'] if o['definition_key'].startswith(machine['key']+'#')]
 if not frames or any(not close(f,IDENTITY) for f in frames):raise ValueError('Machine-to-CAM document frame needs explicit placement support')
 for j in machine['joints']:
  candidates=[c for c in evidence['joints'] if c['groups']==[mapping[g] for g in j['groups']] and c['kind']==j['kind']]
  if len(candidates)!=1:raise ValueError('CAM/source machine joint correspondence is ambiguous')
  c=candidates[0]
  if j['kind']!='Rigid' and not close(joint_pose(j),joint_pose(c)):raise ValueError('CAM pose differs from source geometry; placed machine geometry required')
 assets={a['id']:a for a in pack['assets']};report={'schema':'vmill-assembled-scene/1','cam_document_id':pack['cam_document_id'],'tools':[],'parts':[]}
 for tool in pack['tools']:
  source=assets[tool['asset']].get('source_document_id');placed=tool.get('cam_geometry_asset')
  if not placed or placed not in assets:continue
  geometry=next((g for g in pack['geometry'] if g['id']==placed),{})
  trace=geometry.get('native_cam_stickout',{})
  if trace.get('cam_document_id')!=pack['cam_document_id'] or trace.get('geometry_frame')!='CAM document absolute frame':raise ValueError('Tool geometry is not in this CAM document frame')
  hits=[g['key'] for g in evidence['groups'] if any(d['source_document_id']==source for d in g['definitions'])]
  if len(hits)!=1:raise ValueError('Tool assembly rigid-group association is ambiguous')
  key=trace['tool_key'];groups[hits[0]]['members'].append(dict(key='mounted:'+key,asset=placed,transform=IDENTITY,status='native_occurrence_read'))
  report['tools'].append({'tool_key':key,'asset':placed,'group':hits[0],'method':'exact native source revision and CAM rigid-group occurrence'})
 env=assets.get('environment-001')
 for part in pack.get('native_setup',{}).get('parts',[]):
  target=part.get('finish_shape_key');hits=[g['key'] for g in evidence['groups'] if part['native_key'] in g['entities']]
  if not env or not target or len(hits)!=1:continue
  path=directory/'cam.stp';path.write_text(env['step'],encoding='utf-8')
  isolated=extract(path,evidence['shapes'],target,allow_unmatched=True);aid='placed-part:'+part['native_key']
  step=base64.b64decode(isolated.pop('step_data')).decode('utf-8')
  asset=dict(id=aid,name='finished-part-cam.stp',step=step,group='FinishedPart',label=part['name'],source_document_id=pack['cam_document_id'])
  pack['assets'].append(asset);assets[aid]=asset
  pack['geometry'].append(dict(id=aid,group='FinishedPart',label=part['name'],finished_part_evidence={'part_key':part['native_key'],'finish_shape_key':target,'status':'native_cam_shape_checked'},native_shape_selection=isolated))
  groups[hits[0]]['members'].append(dict(key='mounted:'+part['native_key'],asset=aid,transform=IDENTITY,status='native_occurrence_read'))
  report['parts'].append({'part_key':part['native_key'],'asset':aid,'group':hits[0],'shape_key':target,'method':'unique native CAM solid signature; unchanged BRep'})
 report['suppressed_assemblies']=suppress_assemblies({'groups':list(groups.values())},assets,directory)
 # Preserve connected native graph; an unused empty native group need not be a root.
 seen={evidence['ground']}
 while True:
  more={g for j in evidence['joints'] if any(g in seen for g in j['groups']) for g in j['groups']}
  if more<=seen:break
  seen|=more
 if any(g['members'] for k,g in groups.items() if k not in seen):raise ValueError('Placed geometry disconnected from native ground')
 machine.update(key=pack['cam_document_id'],ground=evidence['ground'],groups=[g for k,g in groups.items() if k in seen],joints=evidence['joints'],errors=[])
 pack['evidence']['source_machine']=pack['machine'];pack['machine']={**pack['machine'],'machines':[machine]}
 pack['evidence']['assembled_scene']=report
 return report

def main(path):
 path=Path(path);pack=json.loads(path.read_text(encoding='utf-8-sig'))
 with tempfile.TemporaryDirectory(dir=path.parent) as tmp:report=assemble(pack,Path(tmp))
 pending=path.with_suffix('.scene.part');pending.write_text(json.dumps(pack,ensure_ascii=False,separators=(',',':')),encoding='utf-8');pending.replace(path)
 print('VMILL_SCENE_RESULT:'+json.dumps(report,separators=(',',':')))
if __name__=='__main__':main(sys.argv[1])
