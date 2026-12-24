"""Offline Chromium integration test; no TopSolid/SPC connections."""
import base64, importlib.util, json, pathlib, tempfile, zipfile, re, os
from playwright.sync_api import sync_playwright
ROOT=pathlib.Path(__file__).resolve().parents[1];DOC=ROOT/'Documentation'
spec=importlib.util.spec_from_file_location('dossier_inspection',ROOT/'Build-DossierInspection.py');m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
with tempfile.TemporaryDirectory() as tmp:
 tmp=pathlib.Path(tmp);src=tmp/'plan.csv';src.write_text('Repère;Valeur;Tolérance;Commentaire;Page;Zone\n1;3;;;1;A\n2;R2;;;1;C\n',encoding='utf-8-sig');rows=m.export._control.prepared_rows(m.export._control.read_source(src),'m');req=dict(cam_document_id='cam',pn='FICTIF',iso_class='m',review_confirmed=True,iso_confirmed=True,indices=[0,1],evidence_keys=[r['evidence_key'] for r in rows],effective_keys=[r['effective_key'] for r in rows],cap_keys=[rows[0]['effective_key']]);snapshot=m.snapshot(src,req)
 with zipfile.ZipFile(ROOT/'Templates/TopSolid_Modele_Atelier_Pro_v5_3.xlsx') as z: bundle={'schema':'tsm-workshop-xlsx/1','run_id':'fixture','parts':[{'name':f,'b64':base64.b64encode(z.read(f)).decode()} for f in z.namelist() if not f.endswith('/')],'images':[]}
 data=dict(version='9.19.100',geometry_pipeline='step_only',cam_document_id='cam',run_id='fixture',cam='Fixture',project='Test',machine='Test',entries=[],tools=[],operations=[],warnings=[],inspection=snapshot,excel_bundle=bundle)
 html=(DOC/'Gamme-Config.template.html').read_text();
 for tag,file in [('MOUNT_ENGINE','MountingEngine.js'),('CUTTING_ROLES','CuttingRoles.js'),('DRAWING_EDITOR','DrawingEditor.js')]:html=html.replace('__TSM_'+tag+'__',(DOC/file).read_text(encoding='utf-8-sig'))
 assets={'pv-three-b64':'three.module.min.js','pv-room-b64':'RoomEnvironment.js','pv-occ-b64':'occt-import-js.js','pv-wasm-b64':'occt-import-js.wasm'}
 html=html.replace('__TSM_RENDER_ASSETS__','\n'.join(f'<script type="application/octet-stream" id="{k}">{base64.b64encode((DOC/"RenderVendor"/v).read_bytes()).decode()}</script>' for k,v in assets.items())).replace('__TSM_DOSSIER_DATA__',json.dumps(data).replace('<','\\u003c'));file=tmp/'Gamme-Config.html';file.write_text(html)
 with sync_playwright() as pw:
  browser=pw.chromium.launch(executable_path=os.environ.get('CHROMIUM_PATH','/usr/bin/chromium'),args=['--no-sandbox','--enable-unsafe-swiftshader']);page=browser.new_page(accept_downloads=True);errors=[];page.on('pageerror',lambda e:errors.append(str(e)));page.set_content(html,wait_until="load");page.locator('#cfgTabs').wait_for(timeout=30000);page.get_by_role('button',name='Contrôle cotes',exact=True).click();assert page.locator('#cfgDetail tbody tr').count()==2
  page.get_by_label('Mesure 1 repère 1',exact=True).fill('3,01')
  for btn,key in [('CAP SPC','cap_b64'),('CSV Excel','csv_b64')]:
   with page.expect_download() as dl:page.get_by_role('button',name=btn,exact=True).click()
   assert pathlib.Path(dl.value.path()).read_bytes()==base64.b64decode(snapshot[key])
  with page.expect_download() as dl:page.locator('#cfgSave').click()
  saved=json.loads(re.search('id="dossier-data">(.*?)</script>',pathlib.Path(dl.value.path()).read_text(),re.S)[1]);assert saved['inspection']['measurements'][rows[0]['effective_key']][0]=='3,01'
  page.evaluate("for(const r of publicationPages())publicationOptions().selected[r.key]=r.key==='inspection-plan'")
  published=page.evaluate('publicationDocument()');assert '3,01' in published and 'inspection-table' in published and 'Hors CAP' in published
  with page.expect_download() as dl:page.evaluate("configDownload('test.xlsx',workbookBytes(data.excel_bundle,{run_id:data.run_id,images:[],views:[]}))")
  with zipfile.ZipFile(dl.value.path()) as z:
   assert z.testzip() is None;assert 'Contrôle cotes' in z.read('xl/workbook.xml').decode();assert any(b'3,01' in z.read(f) for f in z.namelist() if f.startswith('xl/worksheets/tsm-') and f.endswith('.xml'))
  assert not errors,errors;browser.close();print('PASS browser: page, exact CAP/CSV, saved measurements, HTML publication, XLSX worksheet')
