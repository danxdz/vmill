"""Synthetic recovery fixtures; no connection to TopSolid or SPC."""
import sys, pathlib, unittest, tempfile, math, json, copy
from unittest.mock import patch
from decimal import Decimal as D
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parents[1]))
import SPC_Standalone as a
c=a.control
HEADER='Repère;Valeur;Tolérance;Commentaire;Page;Zone\n'
BODY='1;17,4;[0, 0,05];;1;F4\n2;30°;;;1;F3\n3;;;;1;G1\n4;R0,5;;;1;E4\n5;;;;1;D2\n'
def native(i,label,kind='Chamfer',value=None,unit='mm',status='raw-read'):
    data=dict(outDisplayedText=label,outValue=value,outUnitType='Angle' if kind=='Angular' else 'Length',outUnitSymbol=unit,outPrefix='',outSuffix='') if status=='raw-read' else None
    return dict(id=str(i),key='r|'+str(i),status=status,native_type='TopSolid.Cad.Drafting.DB.Dimensions.'+kind+'DimensionEntity',view_ids=['4'],data=data)
def audit(items, values=None):
    d=dict(name='FICTIF',revision='r',dirty_before=False,dirty_after=False,dirty_unchanged=True,dimensions=items,page_count=1,tables=[])
    if values is not None:d['tables']=[dict(id='55',native_type='TopSolid.Cad.Drafting.DB.DimensionsTable.DimensionsTableEntity',rows=len(values),columns=6,cells=[dict(row=i,column=j,status='read',text=v) for i,row in enumerate(values) for j,v in enumerate(row)])]
    return dict(schema='tsm-drafting-dimensions-audit/1',read_only=True,status='read-completed-review-required',documents=[d])
class Recovery(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup);self.p=pathlib.Path(self.tmp.name)
        self.src=self.p/'test.csv';self.src.write_text(HEADER+BODY,encoding='utf-8-sig');self.raw=c.read_source(self.src)
    def test_restore_compound_and_preserve_zones(self):
        old=copy.deepcopy(self.raw);edits={c.row_key(self.raw[2]):dict(text='1,3 x 45°',tolerance='',confirmed=True),c.row_key(self.raw[4]):dict(text='0,55 × 45°',tolerance='',confirmed=True)}
        p=self.p/'corrections.json';c.write_edits(p,edits);rows=c.prepared_rows(c.recover_source_rows(self.raw,c.read_edits(p)),'m');self.assertEqual(self.raw,old);self.assertEqual(len(rows),7)
        by={str(r['marker']):r for r in rows}
        self.assertEqual((by['3']['minimum'],by['3']['maximum'],by['3.A']['nominal'],by['3.A']['source_column_6']),('1.1','1.5','45','G1'))
        self.assertEqual((by['5']['minimum'],by['5']['maximum'],by['5.A']['source_column_6']),('0.35','0.75','D2'))
        self.assertIsNone(by['3.A']['upper']);self.assertEqual(by['3']['original_label'],'');self.assertTrue(by['3']['source_recovery']);self.assertIn('Transcription',by['3']['tolerance_origin'])
        eligible=[r for r in rows if a.eligible(r)];self.assertEqual(len(eligible),3)
        doc=a.export.spc.parse_cap_text(a.export.cap_payload(eligible,'PTEST',True).decode('utf-16'));self.assertEqual(a.export.spc.verify_cap_document(doc)[1:],(0,0));self.assertIn('Zone G1',doc.records[1].fields[1]);self.assertIn('angle séparé',doc.records[1].fields[1])
        self.assertEqual(len(c.recover_source_rows([dict(self.raw[2],revision='new')],edits)),1)
    def test_unconfirmed_or_overwrite_blocked(self):
        raw=self.raw[2];self.assertRaises(ValueError,c.recover_source_rows,[raw],{c.row_key(raw):dict(text='1 × 45°',confirmed=False)})
        for text in ('','unknown','1 × 45°;bad'):
            self.assertRaises(ValueError,c.recover_source_row,raw,text,'')
        self.assertRaises(ValueError,c.recover_source_row,self.raw[0],'17,4','')
        raw=dict(raw,tolerance_raw='H7');self.assertRaises(ValueError,c.recover_source_row,raw,'25','')
    def test_native_link_uses_id_not_position(self):
        data=audit([native(5,'1,3 x 45°',value=.0013),native(6,'0,55 x 45°',value=.00055)],[['1','','','','1','G1'],['2','','','','1','D2'],['3','','','','1','A1']])
        cells=data['documents'][0]['tables'][0]['cells'];cells[1]['linked_element_id']='6';cells[7]['linked_element_id']='5';cells[13]['linked_element_id']='7'
        rows=c.rows_from(data);self.assertEqual([x['marker'] for x in rows],[1,'1.A',2,'2.A',3]);self.assertEqual(rows[0]['nominal'],'0.55');self.assertEqual(rows[2]['nominal'],'1.3');self.assertEqual(rows[0]['source_column_6'],'G1');self.assertIsNone(rows[-1]['nominal'])
        self.assertEqual(rows[0]['linked_native_key'],'r|6');self.assertEqual(rows[0]['raw_cells'][1],'')
    def test_unread_tolerance_not_treated_as_missing(self):
        data=audit([],[['1','17,4','','','1','F4']]);data['documents'][0]['tables'][0]['cells'][2].update(status='unread',split_values=['+0,05','0'])
        row=c.prepared_rows(c.rows_from(data),'m')[0];self.assertIsNone(row['maximum']);self.assertEqual(row['status'],'native-table-unread');self.assertEqual(row['table_cell_evidence'][2]['split_values'],['+0,05','0'])
    def test_failed_native_read_retained(self):
        row=c.rows_from(audit([native(8,'',status='dimension-read-unavailable')]))[0];self.assertEqual(row['native_read_status'],'dimension-read-unavailable');self.assertEqual(row['type'],'chamfer');self.assertIsNone(row['nominal']);self.assertFalse(a.eligible(row))
    def test_native_chamfer_annotation_retained_without_table(self):
        a0=audit([native(1,'10','Linear',.01)])
        d=a0['documents'][0]
        ch=dict(id='202',native_type='TopSolid.Cad.Drafting.DB.Detailing.Chamfers.ChamferTextEntity',annotation_type='Unclassified',friendly_name='Cote de chanfrein 1')
        d['chamfer_candidates']=[ch,ch,dict(ch,id='203',native_type='TopSolid.Cad.Drafting.DB.Detailing.Chamfers.CellContentChamferTextEntity'),dict(ch,id='204',native_type='TopSolid.Cad.Drafting.DB.Detailing.Chamfers.Styles.ChamferTextStyleEntity')]
        rows=c.prepared_rows(c.rows_from(a0),'m');self.assertEqual(len(rows),2)
        r=next(r for r in rows if r['marker']=='202');self.assertEqual(r['type'],'chamfer');self.assertEqual(r['element_key'],'r|202');self.assertIsNone(r['nominal']);self.assertFalse(a.eligible(r))
        self.assertEqual(len(c.recover_source_row(r,'1 x 45°','')),2)
        d['tables']=audit([], [['1','','','','1','A1']])['documents'][0]['tables']
        self.assertEqual(len(c.rows_from(a0)),1)

    def test_native_angular_value_review_only(self):
        row=c.rows_from(audit([native(7,'','Angular',math.pi/6,'°')]))[0]
        self.assertEqual(row['native_angle_deg'],'30.0');self.assertIsNone(row['nominal']);self.assertEqual(row['status'],'native-angle-review');self.assertFalse(a.eligible(row))
        fixed=c.recover_source_row(row,'30°','±30′')[0];self.assertEqual(fixed['maximum'],'30.5');self.assertEqual(a.export.spc.parse_cap_text(a.export.cap_payload([fixed],'PTEST',True,True).decode('utf-16')).records[0].fields[14],'°')
    def test_angle_dms_and_radius_classification(self):
        self.assertEqual(c.angular_value('30° 15′ 30″'),D('30.25833333333333333333333333'));self.assertEqual(c.angular_bounds('[-0°30′; +1°]'),(D('-.5'),D('1')));self.assertIsNone(c.angular_value('30° 60′'))
        edit=dict(confirmed=True,mode='angle-iso',type='angle',unit='°',nominal='30',iso_class='m',shorter_side='20')
        row=c.edited_row(self.raw[1],edit);self.assertEqual(row['upper'],'0.5');self.assertFalse(a.eligible(row));self.assertTrue(a.eligible(row,True))
        base=self.raw[3];edit=dict(confirmed=True,mode='radius-iso',type='radius',unit='mm',nominal='0.5',iso_class='m')
        self.assertEqual(c.edited_row(base,edit)['upper'],'0.1');self.assertEqual(c.edited_row(base,dict(edit,mode='edge-iso'))['upper'],'0.2')
    def test_annotation_fallback_classifies_circle_safely(self):
        def annotated(i,kind,label,value,unit='mm'):
            item=native(i,label,'Angular' if kind=='AngularDimension' else 'Linear',value,unit);item['native_type']='TopSolid.Cad.Drafting.DB.CustomAnnotationEntity';item['annotation_type']=kind;return item
        rows=c.rows_from(audit([annotated(1,'ChamferDimension','1 x 45°',.001),annotated(2,'CircleDimension','Ø25',.025),annotated(3,'CircleDimension','R0,5',.0005),annotated(4,'CircleDimension','25',.025)]))
        self.assertEqual([x['type'] for x in rows],['chamfer','angle','diameter','radius',None]);self.assertIsNone(c.prepared_rows(rows,'m')[-1]['upper'])
    def test_fit_label_and_explicit_interval(self):
        def row(label,tol=''):return c.table_row(['1',label,tol,'','1','A1'],'FICTIF','r',None,0,'topsolid-csv')
        self.assertEqual(row('Ø25 u8','[+0,048;+0,081]')['maximum'],'25.081');self.assertEqual(row('Ø25 u8','[0;+0,1]')['status'],'fit-conflict')
        r=c.prepared_rows([row('Ø25 h7')],'m')[0];self.assertEqual(r['nominal'],'25');self.assertEqual(r['fit_code'],'h7');self.assertIsNone(r['upper']);self.assertFalse(a.eligible(r))
    def test_gui_restore_and_reload(self):
        import tkinter as tk
        try:r=tk.Tk()
        except tk.TclError:self.skipTest('Display required')
        old=a.EDITS;a.EDITS=self.p/'edits.json'
        try:
            app=a.InspectionApp(r);app.load(self.src);r.update();app.grid.selection_set('2')
            with patch.object(a.simpledialog,'askstring',side_effect=['1,3 x 45°','']),patch.object(a.messagebox,'askyesno',return_value=True),patch.object(a.messagebox,'showerror',side_effect=AssertionError('unexpected UI error')):app.restore_source()
            self.assertEqual(len(app.rows),6);self.assertEqual(app.rows[2]['maximum'],'1.5');self.assertTrue(app.source_edits_path.exists())
            app.load(self.src);self.assertEqual(len(app.rows),6);self.assertEqual(app.rows[3]['source_column_6'],'G1')
            app.grid.selection_set('3')
            with patch.object(a.messagebox,'askyesno',return_value=True):app.reset_source()
            self.assertEqual(len(app.rows),5);self.assertIsNone(app.rows[2]['nominal'])
        finally:r.destroy();a.EDITS=old
if __name__=='__main__':unittest.main(verbosity=2)
