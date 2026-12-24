import sys,unittest,tempfile,pathlib
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parents[1]))
import SPC_Standalone as a
class Standalone(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup);self.p=pathlib.Path(self.tmp.name)
        self.source=self.p/'table.csv';self.source.write_text('Repère;Valeur;Tolérance;Commentaire;Page;Zone\n1;Ø25;u8;;1;F4\n2;1 × 45°;;;1;G2\n3;;;;1;A1\n',encoding='utf-8-sig')
        self.rows=a.control.prepared_rows(a.import_csv(self.source),'m')
    def test_roundtrip_csv(self):
        p=self.p/'out.csv';p.write_bytes(a.export.csv_payload(self.rows));rows=a.import_csv(p);self.assertEqual(len(rows),4);self.assertEqual(sum(map(a.eligible,rows)),2);self.assertEqual(rows[1]['source_column_6'],'G2');self.assertEqual(rows[-1]['status'],'nominal-missing')
    def test_roundtrip_xlsx(self):
        try:import openpyxl
        except ImportError:self.skipTest('openpyxl optionnel')
        p=self.p/'out.xlsx';a.xlsx_export(self.rows,p);rows=a.import_excel(p);self.assertEqual(len(rows),4);self.assertEqual(sum(map(a.eligible,rows)),2);self.assertEqual(rows[0]['maximum'],'25.081')
    def test_cap_unchanged(self):
        s=a.export.spc;p=self.p/'in.cap';payload=a.export.cap_payload([r for r in self.rows if a.eligible(r)],'PTEST',True);p.write_bytes(payload);doc=s.parse_cap_file(p);items=[s.ImportedCharacteristic(tuple(r.fields)) for r in doc.records];self.assertEqual(s.export_payload(items,'PTEST',doc),payload)
    def test_gui_smoke(self):
        import tkinter as tk
        try:r=tk.Tk()
        except tk.TclError:self.skipTest('Display required')
        old=a.EDITS;a.EDITS=self.p/'edits.json'
        try:
            app=a.InspectionApp(r);app.load(self.source);r.update();self.assertEqual(len(app.rows),4);app.select_all();app.sort('nominal');r.update();self.assertEqual(len(app.grid.selection()),4)
        finally:r.destroy();a.EDITS=old
if __name__=='__main__':unittest.main(verbosity=2)
