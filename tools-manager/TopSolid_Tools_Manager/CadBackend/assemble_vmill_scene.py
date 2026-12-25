"""Assemble VMill from exact native CAM group identities and unchanged STEP solids."""
import base64,copy,json,math,sys,tempfile
from pathlib import Path
from extract_native_shape import extract,signature,matches
from OCP.STEPControl import STEPControl_Reader,STEPControl_Writer,STEPControl_AsIs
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

def invariants(shape):
 # Placement-independent measures: volume, area, face count and principal moments.
 from OCP.GProp import GProp_GProps
 from OCP.BRepGProp import BRepGProp
 volume=GProp_GProps();BRepGProp.VolumeProperties_s(shape,volume);area=GProp_GProps();BRepGProp.SurfaceProperties_s(shape,area)
 return signature(shape)['face_count'],[abs(volume.Mass()),area.Mass(),*sorted(abs(v) for v in volume.PrincipalProperties().Moments())]

def congruent(a,b,tol=1e-6):
 return a[0]==b[0] and all(math.isfinite(x) and math.isfinite(y) and abs(x-y)<=tol*max(abs(x),abs(y),1e-9) for x,y in zip(a[1],b[1]))

def finished_part_in_cam(pack,assets,part,env,directory):
 # Used only when TopSolid returned no face measurement for the finished shape. The
 # exporter already proved which source solid it is; that solid must occur once in the CAM STEP.
 rows=[g for g in pack['geometry'] if (g.get('finished_part_evidence') or {}).get('part_key')==part['native_key']]
 if len(rows)!=1 or rows[0]['id'] not in assets:return None
 proof=rows[0]['finished_part_evidence']
 if proof.get('status')!='native_source_checked' or proof.get('cam_document_id')!=pack['cam_document_id'] or proof.get('finish_shape_key')!=part['finish_shape_key']:return None
 source=solids(assets[rows[0]['id']],IDENTITY,directory)
 if len(source)!=1:return None
 wanted=invariants(source[0]);hits=[s for s in solids(env,IDENTITY,directory) if signature(s)['face_count']==wanted[0] and congruent(invariants(s),wanted)]
 return {'native_key':part['finish_shape_key'],**signature(hits[0])} if len(hits)==1 else None

def compound(shapes):
 from OCP.TopoDS import TopoDS_Compound
 from OCP.BRep import BRep_Builder
 out=TopoDS_Compound();b=BRep_Builder();b.MakeCompound(out)
 for shape in shapes:b.Add(out,shape)
 return out

def pair_all(shapes,wanted):
 # One-to-one: every solid on one side has its own solid on the other side.
 left=list(wanted)
 for shape in shapes:
  hit=next((i for i,w in enumerate(left) if congruent(shape,w)),None)
  if hit is None:return False
  left.pop(hit)
 return not left

def setup_in_cam(pack,assets,evidence,groups,env,part,part_group,directory):
 """The fixture that the CAM shows, at its own place, on the table that carries the part.

 TopSolid keeps a vise as loose rigid groups, and a CAM can hold hidden setups too. The CAM
 STEP holds only what is displayed: all its solids except the part must be all the solids of
 one referenced document, and they must rest on the machine group that carries the part."""
 if not part:return None,'' # Without the part, nothing shows which table carries the setup.
 shown=[(s,invariants(s)) for s in solids(env,IDENTITY,directory)]
 known=[invariants(s) for s in solids(assets[part['asset']],IDENTITY,directory)]
 rest=[v for v in shown if not any(congruent(v[1],k) for k in known)]
 if not rest:return None,''
 machine_id=pack['machine']['machines'][0]['key'];names=[]
 for g in pack['geometry']:
  if g.get('group')!='References' or g['id'] not in assets or g.get('source_document_id')==machine_id:continue
  if pair_all([v[1] for v in rest],[invariants(s) for s in solids(assets[g['id']],IDENTITY,directory)]):names.append(g)
 if len(names)!=1:return None,'the displayed solids are not exactly one referenced setup' if not names else 'more than one referenced setup has these solids'
 rigid={part_group}
 while True:
  more={g for j in evidence['joints'] if j['kind']=='Rigid' and any(g in rigid for g in j['groups']) for g in j['groups']}
  if more<=rigid:break
  rigid|=more
 from OCP.BRepExtrema import BRepExtrema_DistShapeShape
 body=compound(v[0] for v in rest);carriers=[m for k in rigid for m in groups[k]['members'] if m.get('asset') and not m['key'].startswith('mounted:')]
 gap=min((BRepExtrema_DistShapeShape(body,s).Value() for m in carriers for s in solids(assets[m['asset']],m['transform'],directory)),default=math.inf)
 if gap>.01:return None,'the displayed setup does not rest on the table that carries the part'
 path=directory/'setup.stp';writer=STEPControl_Writer()
 if int(writer.Transfer(body,STEPControl_AsIs))!=1 or int(writer.Write(str(path)))!=1:raise ValueError('Setup STEP write failed')
 aid='placed-setup';label=names[0].get('label') or 'Setup'
 asset=dict(id=aid,name='setup-cam.stp',step=path.read_text(encoding='utf-8'),group='Setup',label=label,source_document_id=pack['cam_document_id'])
 if not pair_all([invariants(s) for s in solids(asset,IDENTITY,directory)],[v[1] for v in rest]):raise ValueError('Setup STEP changed its solids')
 return asset,names[0]['id']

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
 assets={a['id']:a for a in pack['assets']};report={'schema':'vmill-assembled-scene/1','cam_document_id':pack['cam_document_id'],'tools':[],'parts':[],'unplaced_parts':[],'setups':[],'unplaced_setups':[],'excluded_joints':[]}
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
  measured=list(evidence['shapes']);method='unique native CAM solid signature; unchanged BRep'
  if not any(s['native_key']==target for s in measured):
   found=finished_part_in_cam(pack,assets,part,env,directory)
   if not found:
    # A part that cannot be proven stays out. The machine and tools are still usable.
    report['unplaced_parts'].append({'part_key':part['native_key'],'shape_key':target,'reason':'no native measurement and no unique finished-part solid in the CAM STEP'});continue
   measured.append(found);method='finished-part source solid found once in the CAM STEP (volume, area, principal moments, face count); unchanged BRep'
  path=directory/'cam.stp';path.write_text(env['step'],encoding='utf-8')
  isolated=extract(path,measured,target,allow_unmatched=True);aid='placed-part:'+part['native_key']
  step=base64.b64decode(isolated.pop('step_data')).decode('utf-8')
  asset=dict(id=aid,name='finished-part-cam.stp',step=step,group='FinishedPart',label=part['name'],source_document_id=pack['cam_document_id'])
  pack['assets'].append(asset);assets[aid]=asset
  pack['geometry'].append(dict(id=aid,group='FinishedPart',label=part['name'],finished_part_evidence={'part_key':part['native_key'],'finish_shape_key':target,'status':'native_cam_shape_checked'},native_shape_selection=isolated))
  groups[hits[0]]['members'].append(dict(key='mounted:'+part['native_key'],asset=aid,transform=IDENTITY,status='native_occurrence_read'))
  report['parts'].append({'part_key':part['native_key'],'asset':aid,'group':hits[0],'shape_key':target,'method':method})
 if env and len({v['group'] for v in report['parts']})==1:
  part=report['parts'][0];setup,note=setup_in_cam(pack,assets,evidence,groups,env,part,part['group'],directory)
  if setup:
   pack['assets'].append(setup);assets[setup['id']]=setup
   pack['geometry'].append(dict(id=setup['id'],group='Setup',label=setup['label'],status='native_cam_shape_checked',scope='Setup displayed in the CAM; STEP solids unchanged, at their CAM place'))
   groups[part['group']]['members'].append(dict(key='mounted:setup',asset=setup['id'],transform=IDENTITY,status='native_occurrence_read'))
   report['setups'].append({'asset':setup['id'],'group':part['group'],'source':note,'method':'every displayed CAM solid except the part is this referenced setup; it rests on the table that carries the part'})
  elif note:report['unplaced_setups'].append({'reason':note})
 report['suppressed_assemblies']=suppress_assemblies({'groups':list(groups.values())},assets,directory)
 # Preserve connected native graph; an unused empty native group need not be a root.
 seen={evidence['ground']}
 while True:
  more={g for j in evidence['joints'] if any(g in seen for g in j['groups']) for g in j['groups']}
  if more<=seen:break
  seen|=more
 if any(g['members'] for k,g in groups.items() if k not in seen):raise ValueError('Placed geometry disconnected from native ground')
 # Joints inside a vise or fixture that is not linked to the machine have no group left here.
 # Keep them in the evidence only: a joint without its two groups makes VMill refuse the file.
 kept=[j for j in evidence['joints'] if all(g in seen for g in j['groups'])]
 report['excluded_joints']=[{'key':j.get('key',''),'name':j.get('name',''),'kind':j.get('kind','')} for j in evidence['joints'] if j not in kept]
 machine.update(key=pack['cam_document_id'],ground=evidence['ground'],groups=[g for k,g in groups.items() if k in seen],joints=kept,errors=[])
 pack['evidence']['source_machine']=pack['machine'];pack['machine']={**pack['machine'],'machines':[machine]}
 pack['evidence']['assembled_scene']=report
 return report

def main(path):
 path=Path(path);pack=json.loads(path.read_text(encoding='utf-8-sig'))
 with tempfile.TemporaryDirectory(dir=path.parent) as tmp:report=assemble(pack,Path(tmp))
 pending=path.with_suffix('.scene.part');pending.write_text(json.dumps(pack,ensure_ascii=False,separators=(',',':')),encoding='utf-8');pending.replace(path)
 print('VMILL_SCENE_RESULT:'+json.dumps(report,separators=(',',':')))
if __name__=='__main__':main(sys.argv[1])
