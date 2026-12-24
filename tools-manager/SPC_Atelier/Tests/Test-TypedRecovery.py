import sys, unittest, tempfile
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import SPC_Standalone as a
from PDF_Recovery import propose_pdf
c=a.control
class TypedRecovery(unittest.TestCase):
    def audit(self,cell,item):
        return {'schema':'tsm-drafting-dimensions-audit/1','read_only':True,'status':'read-completed-review-required','documents':[{'name':'TEST','revision':'rev','dirty_before':False,'dirty_after':False,'dirty_unchanged':True,'page_count':1,'dimensions':[item],'tables':[{'id':'10','native_type':'TopSolid.Cad.Drafting.DB.DimensionsTable.DimensionsTableEntity','rows':1,'columns':6,'cells':[dict(row=0,column=i,text=t,status='read',**(cell if i==1 else {})) for i,t in enumerate(['1','','','','1','A1'])]}]}]}
    def test_exact_half_part_link(self):
        item={'id':'20','key':'rev|20','native_type':'TopSolid.Cad.Drafting.DB.Dimensions.HalfPartDimensionEntity','status':'raw-read','data':{'outDisplayedText':'25','outPrefix':'Ø','outSuffix':'','outValue':.025,'outUnitSymbol':'mm','outUnitType':'Length'}}
        r=c.rows_from(self.audit({'linked_element_id':'20','value_type':'Element'},item))[0]
        self.assertEqual((r['nominal'],r['type'],r['linked_native_key']),('25','diameter','rev|20'))
        r=c.rows_from(self.audit({'item_owner_id':'20','value_type':'ElementItem'},item))[0]
        self.assertIsNone(r['nominal'])
        item['data']['outPrefix']='';r=c.rows_from(self.audit({'linked_element_id':'20','value_type':'Element'},item))[0];self.assertIsNone(r['nominal'])
    def test_nan_no_value(self):
        item={'id':'20','key':'rev|20','native_type':'TopSolid.Cad.Drafting.DB.Dimensions.CircleDimensionEntity','status':'dimension-read-unavailable','data':{'outDisplayedText':'','outValue':float('nan'),'outUnitSymbol':'','outUnitType':'None'}}
        r=c.rows_from(self.audit({'linked_element_id':'20','value_type':'Element'},item))[0]
        self.assertIsNone(r['nominal']);self.assertFalse(a.eligible(r))
    def test_pdf_matching(self):
        try:import pymupdf as m
        except ImportError:self.skipTest('PyMuPDF optional')
        with tempfile.TemporaryDirectory() as d:
            folder=Path(d);csv=folder/'a.csv';pdf=folder/'a.pdf'
            csv.write_text('Repère;Valeur;Tolérance;Commentaire;Page;Zone\n1;17,4;;;1;F4\n14;;;;1;G1\n18;;;;1;D2\n',encoding='utf-8-sig');raw=c.read_source(csv)
            def write(zone='D2',tol='',duplicate=False):
                doc=m.open()
                for _ in range(2 if duplicate else 1):
                    p=doc.new_page();rows=[['Repère','Valeur','Tolérance','Commentaire','Page','Zone'],['1','17,4','','','1','F4'],['14','1,3 x 45°','','','1','G1'],['18','0,55 x 45°',tol,'','1',zone]]
                    xs=[25,90,200,300,415,465,525];ys=[40+i*28 for i in range(len(rows)+1)]
                    for x in xs:p.draw_line((x,ys[0]),(x,ys[-1]))
                    for y in ys:p.draw_line((xs[0],y),(xs[-1],y))
                    for i,row in enumerate(rows):
                        for j,t in enumerate(row):p.insert_text((xs[j]+4,ys[i]+18),t,fontsize=10)
                doc.save(pdf);doc.close()
            write();proposals=propose_pdf(pdf,raw,c);self.assertEqual([x['marker'] for x in proposals],['14','18']);self.assertEqual(proposals[1]['text'],'0,55 x 45°')
            edits={x['key']:dict(text=x['text'],tolerance='',confirmed=True,pdf_sha256=x['pdf_sha256'],pdf_page=x['pdf_page']) for x in proposals};r=c.recover_source_rows(raw,edits);self.assertEqual(len(r),5);self.assertEqual(r[-1]['source_recovery_method'],'pdf-text-confirmed');self.assertEqual(r[-1]['source_column_6'],'D2')
            write(zone='Z9');self.assertRaises(ValueError,propose_pdf,pdf,raw,c)
            write(tol='+0,05');self.assertEqual(len(propose_pdf(pdf,raw,c)),1)
            write(duplicate=True);self.assertRaises(ValueError,propose_pdf,pdf,raw,c)
if __name__=='__main__':unittest.main(verbosity=2)
