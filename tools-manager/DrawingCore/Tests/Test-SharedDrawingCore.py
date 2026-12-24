import hashlib, importlib.util, json, pathlib, tempfile, unittest
ROOT=pathlib.Path(__file__).resolve().parents[1]
s=importlib.util.spec_from_file_location('shared_drawing_test',ROOT/'Build-DraftingControl.py')
c=importlib.util.module_from_spec(s);s.loader.exec_module(c)

def drawing(items):
    out=['0','SECTION','2','ENTITIES']
    for i,(text,x,y) in enumerate(items):
        out+=['0','TEXT','5',str(i+1),'8','0','10',str(x),'20',str(y),'40','2.5','50','0','1',text]
    return '\n'.join(out+['0','ENDSEC','0','EOF'])+'\n'

class SharedDrawing(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup);self.p=pathlib.Path(self.tmp.name)
        self.items=[('Repère',0,50),('Valeur',20,50),('Tolérance',40,50),('Commentaire',60,50),
                    ('1',0,10),('10',14,10),('2',0,20),('20',14,20),('3',0,30),('7,8',14,30),('×',18,30),('45°',20,30)]
        vals=[['1','10','',''],['2','20','',''],['3','','','']]
        self.doc=dict(name='D',revision='R',dirty_before=False,dirty_after=False,dirty_unchanged=True,
            tables=[dict(id='211',native_type='TopSolid.Cad.Drafting.DB.DimensionsTable.DimensionsTableEntity',rows=3,columns=4,
                cells=[dict(row=r,column=k,text=v,status='read') for r,row in enumerate(vals) for k,v in enumerate(row)])])
    def read(self,items=None):
        data=drawing(self.items if items is None else items).encode('utf-8');(self.p/'Native-drawing.dxf').write_bytes(data)
        self.doc['rendered_text']=dict(status='exported',revision='R',file='Native-drawing.dxf',sha256=hashlib.sha256(data).hexdigest())
        audit=dict(schema='tsm-drafting-dimensions-audit/1',read_only=True,status='read-completed-review-required',documents=[self.doc])
        self.audit=self.p/'audit.json';self.audit.write_text(json.dumps(audit),encoding='utf-8')
        return c.read_source(self.audit)
    def test_table_marker_binding_and_separate_angle(self):
        rows=self.read();self.assertEqual([(r['marker'],r['nominal']) for r in rows],[(1,'10'),(2,'20'),(3,'7.8'),('3.A','45')])
        height,angle=c.prepared_rows(rows,'m')[-2:]
        self.assertEqual(height['status'],'limits-from-iso-proposal')
        self.assertEqual((height['minimum'],height['maximum']),('6.8','8.8'))
        self.assertEqual(angle['status'],'dxf-table-review');self.assertIsNone(angle['minimum'])
        for r in (height,angle):self.assertIsNone(r['rendered_evidence']['native_annotation_id'])
        self.assertTrue(all(r['minimum'] is None for r in c.prepared_rows(rows,'off')[-2:]))
    def test_native_value_conflict_blocks_all_recovery(self):
        rows=self.read([(t if t!='10' else '11',x,y) for t,x,y in self.items]);self.assertIsNone(rows[-1]['nominal'])
    def test_duplicate_complete_table_is_ambiguous(self):
        rows=self.read(self.items+[(t,x+100,y) for t,x,y in self.items]);self.assertIsNone(rows[-1]['nominal'])
    def test_duplicate_marker_is_ambiguous(self):
        rows=self.read(self.items+[('3',0,35)]);self.assertIsNone(rows[-1]['nominal'])
    def test_no_header_no_binding(self):
        rows=self.read(self.items[4:]);self.assertIsNone(rows[-1]['nominal'])
    def test_zero_angle_remains_review(self):
        rows=self.read([('0°' if t=='45°' else t,x,y) for t,x,y in self.items]);self.assertEqual(rows[-1]['status'],'native-angle-review');self.assertIsNone(rows[-1]['minimum'])
    def test_prefix_preserved(self):
        rows=self.read(self.items+[('dfg',11,30)]);self.assertEqual(rows[-2]['label'],'dfg 7,8 × 45°');self.assertTrue(all(r['minimum'] is None for r in c.prepared_rows(rows,'m')[-2:]))
    def test_changed_evidence_rejected(self):
        self.read();(self.p/'Native-drawing.dxf').write_text('changed')
        with self.assertRaises(ValueError):c.read_source(self.audit)
    def test_explicit_review_can_apply_edge_and_angle_rules(self):
        rows=self.read();height,angle=rows[-2:]
        common=dict(confirmed=True,iso_class='m',comment='')
        h=c.edited_row(height,dict(common,mode='edge-iso',type='chamfer',unit='mm',nominal=height['nominal']))
        a=c.edited_row(angle,dict(common,mode='angle-iso',type='angle',unit='°',nominal=angle['nominal'],shorter_side='7.8'))
        self.assertEqual(h['status'],'limits-from-manual-review');self.assertEqual(a['status'],'limits-from-manual-review')
        self.assertEqual(height['status'],'dxf-table-review')
    def test_missing_companion_keeps_native_rows(self):
        self.read();(self.p/'Native-drawing.dxf').unlink()
        rows=c.read_source(self.audit);self.assertEqual(rows[0]['nominal'],'10');self.assertIsNone(rows[-1]['nominal'])
    def test_save_copies_companion(self):
        self.read();dest=self.p/'saved';dest.mkdir();c.copy_audit_companion(self.audit,dest/'audit.json')
        self.assertEqual((dest/'Native-drawing.dxf').read_bytes(),(self.p/'Native-drawing.dxf').read_bytes())
        (dest/'Native-drawing.dxf').write_text('foreign')
        with self.assertRaises(ValueError):c.copy_audit_companion(self.audit,dest/'audit.json')
if __name__=='__main__':unittest.main(verbosity=2)
