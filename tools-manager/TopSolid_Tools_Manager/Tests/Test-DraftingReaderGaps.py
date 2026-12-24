import importlib.util,json,pathlib,tempfile,unittest,hashlib,sys
ROOT=pathlib.Path(sys.argv[1]) if len(sys.argv)>1 else pathlib.Path(__file__).resolve().parents[1]
# Avoid passing a folder to unittest's test selector.
sys.argv=sys.argv[:1]
def load(name,file):
 s=importlib.util.spec_from_file_location(name,ROOT/file);m=importlib.util.module_from_spec(s);s.loader.exec_module(m);return m
control=load('reader_control','Build-DraftingControl.py');rendered=load('reader_rendered','DraftingRenderedText.py')
def dxf(items):
 rows=['0','SECTION','2','ENTITIES']
 for i,(text,x,y,rotation) in enumerate(items):rows+=['0','TEXT','5',str(i+1),'8','0','10',str(x),'20',str(y),'40','2.5','50',str(rotation),'1',text]
 rows+=['0','ENDSEC','0','EOF'];return '\n'.join(rows)+'\n'
class NativeGaps(unittest.TestCase):
 def test_four_columns_preserve_missing_chamfer(self):
  vals=[['1','3','[0;0,1]',''],['7','','','']]
  table=dict(id='211',native_type='TopSolid.Cad.Drafting.DB.DimensionsTable.DimensionsTableEntity',rows=2,columns=4,cells=[dict(row=r,column=c,text=v,status='read') for r,row in enumerate(vals) for c,v in enumerate(row)])
  doc=dict(name='Draft',revision='rev',dirty_unchanged=True,dirty_before=False,dirty_after=False,tables=[table])
  a=dict(schema='tsm-drafting-dimensions-audit/1',read_only=True,status='read-completed-review-required',documents=[doc])
  rows=control.rows_from(a);self.assertEqual(len(rows),2);self.assertEqual(rows[0]['maximum'],'3.1');self.assertIsNone(rows[1]['nominal']);self.assertFalse(rows[0]['source_column_5']);self.assertFalse(rows[0]['source_column_6'])
  table['columns']=5
  with self.assertRaises(ValueError):control.rows_from(a)
 def test_visible_pair_and_zero_angle_retained(self):
  with tempfile.TemporaryDirectory() as td:
   p=pathlib.Path(td)/'Native-drawing.dxf';p.write_text(dxf([('7,8',0,0,0),('×',4,0,0),('45°',6,0,0),('14,1 × 0°',30,20,0)]),encoding='utf-8')
   pack=rendered.rendered_chamfers(p);self.assertEqual([x['label'] for x in pack['candidates']],['7,8 × 45°','14,1 × 0°']);self.assertTrue(all(x['annotation_key'] is None and x['limits'] is None for x in pack['candidates']))
 def test_ambiguous_size_is_not_bound(self):
  with tempfile.TemporaryDirectory() as td:
   p=pathlib.Path(td)/'Native-drawing.dxf';p.write_text(dxf([('7,8',0,0,0),('8',1,0,0),('×',4,0,0),('45°',6,0,0)]));self.assertEqual(rendered.rendered_chamfers(p)['candidates'],[])
 def test_evidence_revision_hash_and_fixed_filename(self):
  with tempfile.TemporaryDirectory() as td:
   p=pathlib.Path(td)/'Native-drawing.dxf';p.write_text(dxf([('2 × 45°',0,0,0)]));ev=dict(status='exported',revision='rev',file=p.name,sha256=hashlib.sha256(p.read_bytes()).hexdigest());a=dict(documents=[dict(name='Draft',revision='rev',rendered_text=ev)])
   self.assertEqual(len(rendered.audit_rendered_chamfers(a,pathlib.Path(td)/'audit.json')),1)
   for field,value in [('sha256','wrong'),('revision','foreign'),('file','../outside.dxf')]:
    b=json.loads(json.dumps(a));b['documents'][0]['rendered_text'][field]=value
    with self.assertRaises(ValueError):rendered.audit_rendered_chamfers(b,pathlib.Path(td)/'audit.json')
if __name__=='__main__':unittest.main(verbosity=2)
