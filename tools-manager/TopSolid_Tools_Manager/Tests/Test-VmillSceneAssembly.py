import sys,tempfile,unittest
from pathlib import Path
base=Path(__file__).resolve().parents[1];sys.path.insert(0,str(base/'CadBackend'))
from assemble_vmill_scene import same_solid,joint_pose,close,assemble,solids,signature,IDENTITY
from OCP.BRepPrimAPI import BRepPrimAPI_MakeBox
from OCP.gp import gp_Pnt
from OCP.STEPCAFControl import STEPCAFControl_Writer
from OCP.TDocStd import TDocStd_Document
from OCP.TCollection import TCollection_ExtendedString
from OCP.XCAFDoc import XCAFDoc_DocumentTool
class SceneTests(unittest.TestCase):
 def test_equal_breps_and_tiny_shift_not_confused(self):
  a=BRepPrimAPI_MakeBox(10,20,30).Shape();b=BRepPrimAPI_MakeBox(10,20,30).Shape()
  shifted=BRepPrimAPI_MakeBox(gp_Pnt(.001,0,0),10,20,30).Shape()
  self.assertTrue(same_solid(a,b));self.assertFalse(same_solid(a,shifted))
 def test_opposite_spindle_directions_at_zero_have_same_pose(self):
  a=dict(kind='Revolute',direction=[0,0,1],pivot_mm=[0,0,0],initial=0)
  b={**a,'direction':[0,0,-1]};self.assertTrue(close(joint_pose(a),joint_pose(b)))
  b['initial']=10;self.assertFalse(close(joint_pose(a),joint_pose(b)))
 def test_linear_pose_changes_are_rejected(self):
  a=dict(kind='Prismatic',direction=[1,0,0],initial=372)
  self.assertFalse(close(joint_pose(a),joint_pose({**a,'initial':373})))

CAM='CAM&1'
def step(*shapes):
 doc=TDocStd_Document(TCollection_ExtendedString('MDTV-XCAF'));st=XCAFDoc_DocumentTool.ShapeTool_s(doc.Main())
 for shape in shapes:st.AddShape(shape,False)
 with tempfile.TemporaryDirectory() as tmp:
  path=Path(tmp)/'a.stp';w=STEPCAFControl_Writer();w.Transfer(doc);w.Write(str(path));return path.read_text(encoding='utf-8')
def box(x,y,z,at=(0,0,0)):return BRepPrimAPI_MakeBox(gp_Pnt(*at),x,y,z).Shape()
def package(environment,source,shapes=()):
 """One X slide, a part fixed to the table, and a vise that is not linked to the machine."""
 key=lambda n:CAM+'#'+str(n)
 joint=lambda k,kind,a,b,status='native_read':dict(key=key(k),name='J'+str(k),kind=kind,groups=[key(a),key(b)],status=status,direction=[1,0,0],pivot_mm=[0,0,0],initial=0)
 group=lambda k,definition=None,entities=():dict(key=key(k),name='G'+str(k),definitions=[dict(definition_key=definition,source_document_id='M')] if definition else [],entities=[key(e) for e in entities])
 return dict(cam_document_id=CAM,tools=[],
  machine=dict(machines=[dict(key='M',name='Mill',ground='M#1',groups=[dict(key='M#1',name='Base',members=[]),dict(key='M#2',name='X',members=[])],joints=[dict(kind='Prismatic',groups=['M#1','M#2'],direction=[1,0,0],pivot_mm=[0,0,0],initial=0)])]),
  mounting=dict(occurrences=[dict(definition_key='M#9',definition_transform=IDENTITY)]),
  native_setup=dict(parts=[dict(native_key=key(50),name='Part',finish_shape_key=key(60))]),
  assets=[dict(id='environment-001',step=environment),dict(id='finished',step=source)],
  geometry=[dict(id='finished',finished_part_evidence=dict(part_key=key(50),finish_shape_key=key(60),cam_document_id=CAM,status='native_source_checked'))],
  evidence=dict(cam_assembly=dict(schema='vmill-cam-assembly/1',cam_document_id=CAM,errors=[],ground=key(1),shapes=list(shapes),
   groups=[group(1,'M#1'),group(2,'M#2'),group(3,entities=[50]),group(10),group(11),group(12)],
   joints=[joint(20,'Prismatic',1,2),joint(21,'Rigid',2,3),joint(22,'Prismatic',10,11),joint(23,'Unclassified',11,12,'unsupported')])))
class AssemblyTests(unittest.TestCase):
 def run_scene(self,pack):
  with tempfile.TemporaryDirectory() as tmp:return assemble(pack,Path(tmp))
 def test_part_without_native_measurement_is_found_from_its_checked_source(self):
  # TopSolid returned no measurement (a part with more faces than the reader accepted).
  pack=package(step(box(200,100,20,(0,0,-20)),box(30,20,10,(5,6,0))),step(box(30,20,10)));report=self.run_scene(pack)
  self.assertEqual(len(report['parts']),1);self.assertEqual(report['unplaced_parts'],[])
  chosen=[g for g in pack['geometry'] if g['id'].startswith('placed-part:')][0]['native_shape_selection']['signature']
  for got,want in zip(chosen['bounds_mm'][0],[5,6,0]):self.assertAlmostEqual(got,want,places=4) # placed position, not the source position
 def test_two_identical_solids_are_not_guessed(self):
  pack=package(step(box(30,20,10,(5,6,0)),box(30,20,10,(90,6,0))),step(box(30,20,10)));report=self.run_scene(pack)
  self.assertEqual(report['parts'],[]);self.assertEqual(len(report['unplaced_parts']),1)
  self.assertEqual([len(g['members']) for g in pack['machine']['machines'][0]['groups']],[0,0,0])
 def test_same_volume_but_other_shape_is_not_the_part(self):
  report=self.run_scene(package(step(box(60,10,10)),step(box(30,20,10))));self.assertEqual(report['parts'],[])
 def test_wrong_native_measurement_still_stops(self):
  other=dict(native_key=CAM+'#60',volume_mm3=1.,face_count=6,bounds_mm=[[0,0,0],[1,1,1]])
  with self.assertRaisesRegex(ValueError,'Target native shape missing'):self.run_scene(package(step(box(30,20,10)),step(box(30,20,10)),[other]))
 def test_loose_vise_joints_do_not_reach_the_machine(self):
  pack=package(step(box(30,20,10)),step(box(30,20,10)));report=self.run_scene(pack);machine=pack['machine']['machines'][0]
  keys={g['key'] for g in machine['groups']};self.assertEqual([j['name'] for j in machine['joints']],['J20','J21'])
  self.assertTrue(all(g in keys for j in machine['joints'] for g in j['groups']))
  self.assertEqual([j['name'] for j in report['excluded_joints']],['J22','J23']);self.assertEqual(len(pack['evidence']['cam_assembly']['joints']),4)
class SetupTests(unittest.TestCase):
 """A table, a part held by a two-piece vise, and a second setup that the CAM hides."""
 part=(30,20,10,(5,6,40));base=(100,60,30,(0,0,0));jaw=(100,10,20,(0,0,30));other=(80,80,25)
 def scene(self,shown=None,table=(200,100,20,(-10,-10,-20)),references=None):
  shown=[self.base,self.jaw,self.part] if shown is None else shown
  pack=package(step(*(box(*b) for b in shown)),step(box(30,20,10)))
  pack['assets'].append(dict(id='table',step=step(box(*table))))
  pack['machine']['machines'][0]['groups'][1]['members']=[dict(key='M#5',asset='table',transform=IDENTITY,status='native_read')]
  # The library copies stand anywhere: only the CAM has the real place.
  for i,shapes in enumerate(references or [[(100,60,30),(100,10,20,(0,300,0))],[self.other]],3):
   pack['assets'].append(dict(id='reference-%03d'%i,step=step(*(box(*b) for b in shapes))))
   pack['geometry'].append(dict(id='reference-%03d'%i,group='References',label='Setup %d'%i,source_document_id='S%d'%i))
  with tempfile.TemporaryDirectory() as tmp:return pack,assemble(pack,Path(tmp))
 def members(self,pack):return [m['key'] for g in pack['machine']['machines'][0]['groups'] for m in g['members']]
 def test_displayed_setup_moves_with_the_part(self):
  pack,report=self.scene();self.assertEqual(report['unplaced_setups'],[]);[setup]=report['setups']
  self.assertEqual((setup['source'],setup['group']),('reference-003',report['parts'][0]['group']))
  self.assertIn('mounted:setup',self.members(pack));asset=next(a for a in pack['assets'] if a['id']=='placed-setup');self.assertEqual(asset['label'],'Setup 3')
  with tempfile.TemporaryDirectory() as tmp:bounds=sorted(signature(s)['bounds_mm'][0] for s in solids(asset,IDENTITY,Path(tmp)))
  for got,want in zip(bounds,[[0,0,0],[0,0,30]]):
   for a,b in zip(got,want):self.assertAlmostEqual(a,b,places=4)
 def test_only_a_complete_match_counts(self):
  for shown,references in [([self.base,self.part],None),([self.base,self.jaw,(7,7,7,(150,0,0)),self.part],None),(None,[[(100,60,30),(100,10,20)],[(100,10,20),(100,60,30)]])]:
   pack,report=self.scene(shown,references=references);self.assertEqual(report['setups'],[]);self.assertEqual(len(report['unplaced_setups']),1);self.assertNotIn('mounted:setup',self.members(pack))
 def test_a_setup_that_floats_is_not_attached(self):
  pack,report=self.scene(table=(200,100,20,(-10,-10,-20.5)));self.assertEqual(report['setups'],[]);self.assertIn('does not rest',report['unplaced_setups'][0]['reason'])
 def test_nothing_is_said_when_the_cam_shows_no_setup(self):
  pack,report=self.scene([self.part]);self.assertEqual((report['setups'],report['unplaced_setups']),([],[]))
if __name__=='__main__':unittest.main()
