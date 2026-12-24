"""Drafting-only boundary: old model evidence must never supply drawing values."""
import importlib.util, pathlib, unittest
ROOT=pathlib.Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('draft_only',ROOT/'Build-DraftingControl.py')
c=importlib.util.module_from_spec(spec);spec.loader.exec_module(c)
class DraftingOnly(unittest.TestCase):
    def test_legacy_geometry_ignored(self):
        d=dict(name='TEST',revision='R',page_count=1,dimensions=[],chamfer_candidates=[dict(id='202',native_type='TopSolid.Cad.Drafting.DB.Detailing.Chamfers.ChamferTextEntity')])
        before=c.native_rows(d)
        d['model_geometry']={'status':'read','faces':[{'key':'face','surface':'Cone','edges':[{'curve':'Circle','circle':{'origin':[0,0,0],'normal':[0,0,1],'radius':.009}},{'curve':'Circle','circle':{'origin':[0,0,.001],'normal':[0,0,1],'radius':.01}}]}]}
        self.assertEqual(c.native_rows(d),before)
        self.assertIsNone(before[0]['nominal']);self.assertEqual(before[0]['status'],'nominal-missing')
    def test_no_model_reader_in_package(self):
        self.assertFalse((ROOT/'Modules/Drafting-ModelChamfers.ps1').exists())
        for p in (ROOT/'Read-DraftingDimensions.ps1', ROOT/'Modules/Drafting-Dimensions.ps1'):
            s=p.read_text(encoding='utf-8-sig')
            self.assertNotIn('IShapes',s);self.assertNotIn('Read-TsmModelChamferEvidence',s)
if __name__=='__main__':unittest.main(verbosity=2)
