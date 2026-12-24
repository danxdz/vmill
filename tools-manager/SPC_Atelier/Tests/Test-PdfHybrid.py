import sys,unittest,tempfile
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import SPC_Standalone as a
from PDF_Recovery import propose_pdf
c=a.control
class PdfHybrid(unittest.TestCase):
    def test_four_column_table_and_zero_angle(self):
        try:import pymupdf as m
        except ImportError:self.skipTest('PyMuPDF optional')
        with tempfile.TemporaryDirectory() as d:
            path=Path(d)/'source.csv';pdf=path.with_suffix('.pdf')
            path.write_text('Repère;Valeur;Tolérance;Commentaire\n1;3;[0, 0,1];\n2;;;\n3;;;\n4;9,8;[0,28, 0,316];\n',encoding='utf-8-sig')
            raw=c.read_source(path)
            # CSV tolerance syntax with semicolon inside quoted cells mirrors API output.
            raw[0]['tolerance_raw']='[0; 0,1]';raw[3]['tolerance_raw']='[0,28; 0,316]'
            doc=m.open();p=doc.new_page();xs=[50,100,200,300,400];ys=[40,70,100,130,160]
            for i,row in enumerate([['4','9,8','+0,316\n+0,28',''],['3','14,1 x 0°','',''],['2','7,8 x 45°','',''],['1','3','+0,1\n0','']]):
                for j,t in enumerate(row):
                    for y in (ys[i],ys[i+1]):p.draw_line((xs[j],y),(xs[j+1],y))
                    p.draw_line((xs[j],ys[i]),(xs[j],ys[i+1]));p.draw_line((xs[j+1],ys[i]),(xs[j+1],ys[i+1]))
                    p.insert_text((xs[j]+4,ys[i]+10),t,fontsize=8)
            p.draw_line((150,20),(150,180));doc.save(pdf);doc.close()
            props=propose_pdf(pdf,raw,c);self.assertEqual([x['marker'] for x in props],['2','3'])
            rows=c.prepared_rows(c.recover_source_rows(raw,{x['key']:dict(x,confirmed=True) for x in props}),'m')
            zero=next(r for r in rows if r['marker']==3);self.assertEqual(zero['nominal'],'14.1');self.assertFalse(a.eligible(zero));self.assertEqual(zero['compound_angle_deg'],'0')
            self.assertEqual(rows[0]['label'],raw[0]['label'])
            self.assertEqual(rows[-1]['label'],raw[-1]['label'])
if __name__=='__main__':unittest.main(verbosity=2)
