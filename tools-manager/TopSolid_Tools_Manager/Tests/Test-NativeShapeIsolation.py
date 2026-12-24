import importlib.util,tempfile,unittest
from pathlib import Path
from OCP.BRepPrimAPI import BRepPrimAPI_MakeBox
from OCP.gp import gp_Pnt
from OCP.STEPCAFControl import STEPCAFControl_Writer,STEPCAFControl_Reader
from OCP.TDocStd import TDocStd_Document
from OCP.TCollection import TCollection_ExtendedString
from OCP.XCAFDoc import XCAFDoc_DocumentTool,XCAFDoc_ColorSurf
from OCP.Quantity import Quantity_Color,Quantity_TOC_RGB
from OCP.TDF import TDF_LabelSequence
base=Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('extract_native_shape',base/'CadBackend/extract_native_shape.py')
extractor=importlib.util.module_from_spec(spec);spec.loader.exec_module(extractor)
class IsolationTests(unittest.TestCase):
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory(prefix='native-shape-',dir=base/'Tests');self.root=Path(self.tmp.name)
  self.a=BRepPrimAPI_MakeBox(2,3,4).Shape();self.b=BRepPrimAPI_MakeBox(gp_Pnt(10,20,30),5,6,7).Shape()
  self.native=[{'native_key':'DOC#142',**extractor.signature(self.a)},{'native_key':'DOC#144',**extractor.signature(self.b)}]
  doc=TDocStd_Document(TCollection_ExtendedString('MDTV-XCAF'));st=XCAFDoc_DocumentTool.ShapeTool_s(doc.Main());ct=XCAFDoc_DocumentTool.ColorTool_s(doc.Main())
  st.AddShape(self.a,False);label=st.AddShape(self.b,False);ct.SetColor(label,Quantity_Color(.2,.4,.6,Quantity_TOC_RGB),XCAFDoc_ColorSurf)
  writer=STEPCAFControl_Writer();writer.SetColorMode(True);self.assertTrue(writer.Transfer(doc));self.assertEqual(int(writer.Write(str(self.root/'source.stp'))),1)
 def tearDown(self):self.tmp.cleanup()
 def test_exact_solid_and_color_retained(self):
  import base64
  result=extractor.extract(self.root/'source.stp',self.native,'DOC#144');self.assertEqual(result['matched_shapes'],2);self.assertAlmostEqual(result['signature']['volume_mm3'],210)
  (self.root/'out.stp').write_bytes(base64.b64decode(result['step_data']))
  doc=TDocStd_Document(TCollection_ExtendedString('MDTV-XCAF'));reader=STEPCAFControl_Reader();reader.SetColorMode(True);reader.ReadFile(str(self.root/'out.stp'));self.assertTrue(reader.Transfer(doc))
  st=XCAFDoc_DocumentTool.ShapeTool_s(doc.Main());ct=XCAFDoc_DocumentTool.ColorTool_s(doc.Main());roots=TDF_LabelSequence();st.GetFreeShapes(roots);self.assertEqual(roots.Length(),1)
  self.assertAlmostEqual(extractor.signature(st.GetShape_s(roots.Value(1)))['volume_mm3'],210)
  col=Quantity_Color();self.assertTrue(ct.GetColor_s(roots.Value(1),XCAFDoc_ColorSurf,col));self.assertAlmostEqual(col.Red(),.2,places=5)
 def test_explicit_target_can_be_selected_with_unmatched_context(self):
  result=extractor.extract(self.root/'source.stp',self.native[1:],'DOC#144',allow_unmatched=True)
  self.assertEqual(result['status'],'unique_native_target_checked');self.assertEqual(result['unmatched_step_solids'],1)
  self.assertAlmostEqual(result['signature']['volume_mm3'],210)
  bad=[self.native[1],{**self.native[1],'native_key':'DOC#other'}]
  with self.assertRaisesRegex(ValueError,'ambiguous'):extractor.extract(self.root/'source.stp',bad,'DOC#144',allow_unmatched=True)
 def test_mismatch_and_missing_source_are_rejected(self):
  bad=[dict(n)for n in self.native];bad[0]['volume_mm3']=99
  with self.assertRaisesRegex(ValueError,'mismatched'):extractor.extract(self.root/'source.stp',bad,'DOC#142')
  with self.assertRaisesRegex(ValueError,'count'):extractor.extract(self.root/'source.stp',self.native[:1],'DOC#142')
 def test_ambiguous_signature_is_rejected(self):
  bad=[self.native[0],{**self.native[0],'native_key':'DOC#144'}]
  with self.assertRaisesRegex(ValueError,'ambiguous'):extractor.extract(self.root/'source.stp',bad,'DOC#142')
 def test_visible_subset_is_matched_against_all_native_shapes(self):
  doc=TDocStd_Document(TCollection_ExtendedString('MDTV-XCAF'));st=XCAFDoc_DocumentTool.ShapeTool_s(doc.Main());st.AddShape(self.a,False)
  writer=STEPCAFControl_Writer();writer.Transfer(doc);writer.Write(str(self.root/'subset.stp'))
  result=extractor.extract(self.root/'subset.stp',self.native,'DOC#142');self.assertEqual(result['unexported_native_shapes'],['DOC#144'])
  with self.assertRaisesRegex(ValueError,'missing'):extractor.extract(self.root/'subset.stp',self.native,'DOC#144')
if __name__=='__main__':unittest.main()
