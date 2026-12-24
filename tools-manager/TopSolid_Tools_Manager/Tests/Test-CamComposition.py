"""Regression tests for portable CAM composition; no TopSolid process required."""
import importlib.util, tempfile, unittest
from pathlib import Path
from OCP.BRepPrimAPI import BRepPrimAPI_MakeBox
from OCP.STEPControl import STEPControl_Writer, STEPControl_AsIs

base=Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('compose_cam_tools',base/'CadBackend/compose_cam_tools.py')
composer=importlib.util.module_from_spec(spec);spec.loader.exec_module(composer)
IDENTITY=[1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1]

class CompositionTests(unittest.TestCase):
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory(prefix='cam-composition-',dir=base/'Tests');self.root=Path(self.tmp.name)
  writer=STEPControl_Writer();writer.Transfer(BRepPrimAPI_MakeBox(1,2,3).Shape(),STEPControl_AsIs)
  self.assertEqual(int(writer.Write(str(self.root/'component.stp'))),1)
  self.component={'occurrence_key':'CAM#1','source_document_id':'SOURCE','step':'component.stp','transform':IDENTITY.copy(),'publications':[]}
  self.tool={'asset':'tool-1','cam_asset':'tool-1-cam-mounted','value_mm':None,'components':[self.component]}
 def tearDown(self):self.tmp.cleanup()
 def run_tool(self):return composer.compose([self.tool],self.root,self.root,stream=True)[0]
 def test_null_stickout_keeps_native_geometry_without_dimension(self):
  result=self.run_tool();self.assertTrue(result['step_data']);self.assertEqual(result['points'],[])
  self.assertEqual(result['dimension_status'],'unresolved');self.assertIsNone(result['value_mm'])
 def test_alias_publications_do_not_drop_valid_dimension(self):
  frame=IDENTITY.copy();frame[3]=10
  a={'transform':IDENTITY,'frame':IDENTITY,'publication_name':'CuttingEdgeOrigin','definition':'Side Mill'}
  b={'transform':IDENTITY,'frame':frame,'publication_name':'ToolingSystemFrame','definition':'Tooling Holder'}
  self.component['publications']=[a,b,{**b,'publication_name':'ToolingSystemName'}];self.tool['value_mm']=10
  result=self.run_tool();self.assertEqual(result['dimension_status'],'native_geometry_checked');self.assertEqual(len(result['anchors']),2)
 def test_nonrigid_component_is_rejected(self):
  self.component['transform'][0]=2
  with self.assertRaisesRegex(ValueError,'transform'):self.run_tool()
 def test_unavailable_publication_frame_does_not_drop_geometry(self):
  self.component['publications']=[{'frame':None,'transform':IDENTITY}]
  self.assertTrue(self.run_tool()['step_data'])

if __name__=='__main__':unittest.main()
