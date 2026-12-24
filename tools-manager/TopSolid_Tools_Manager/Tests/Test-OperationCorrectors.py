# Actual B500 operation records and workbook bundle; test data T/D assignments are artificial.
import json,sys,re,os,zipfile,io,base64,xml.etree.ElementTree as ET
from pathlib import Path
from playwright.sync_api import sync_playwright
root=Path(__file__).resolve().parents[1]/'Documentation'
source=Path(sys.argv[1]);d=json.loads(re.search(r'id="dossier-data">(.*?)</script>',source.read_text(),re.S)[1]);assert len(d['operations'])==59
# Retain the real T3 mesh and native point evidence; omit other meshes for a fast focused test.
for e in d['entries']:
 if e['id']!='tool-003':
  e['mesh']=None;e['glb_data']='';e['fallback_png']=''
d['mounting']=None
html=(root/'Dossier.template.html').read_text()
for tag,f in [('MOUNT_ENGINE','MountingEngine.js'),('CUTTING_ROLES','CuttingRoles.js')]:html=html.replace('__TSM_'+tag+'__',(root/f).read_text())
html=html.replace('__TSM_DOSSIER_DATA__',json.dumps(d).replace('<','\\u003c'))
with sync_playwright() as p:
 b=p.chromium.launch(executable_path=os.environ.get('CHROMIUM_PATH'),args=['--no-sandbox','--enable-unsafe-swiftshader']);page=b.new_page(accept_downloads=True);errors=[];page.on('pageerror',lambda e:errors.append(str(e)));page.set_content(html,wait_until='load',timeout=90000)
 assert page.evaluate('operationCorrectorRows().length')==59
 assert page.evaluate('correctorPreparationRows().length')==0
 op=page.locator('#operations tbody tr').filter(has_text='[6: Ébauche Boost]')
 op.get_by_text('Renseigner point / T / D').click()
 ids=page.evaluate("nativeCutPoints(entries.get('tool-003')).filter(p=>p.kind==='compensation')")
 assert len(ids)==2 and ids[0]['xyz']==ids[1]['xyz'] and ids[0]['id']!=ids[1]['id']
 for point,t,dd in [(ids[0]['id'],'T101','D102'),(ids[1]['id'],'T101','D202')]:
  if not op.get_by_label('Point piloté',exact=True).is_visible():op.get_by_text('Renseigner point / T / D').click()
  op.get_by_label('Point piloté',exact=True).select_option(point)
  op.get_by_label('T NC',exact=True).fill(t);op.get_by_label('D NC',exact=True).fill(dd);op.get_by_label('Source NC / CAM',exact=True).fill('TEST ONLY N100 / N200');op.get_by_text('Ajouter association').click()
 assert page.evaluate('operationCorrectorRows().length')==60
 assert page.evaluate('correctorPreparationRows().map(r=>r[1])')==['D102','D202']
 op.get_by_text('Voir points utilisés').click();assert page.evaluate('operationPointFilter.ids.size')==2
 assert 'D102' in page.locator('#cutPointInfo').inner_text() and 'D202' in page.locator('#cutPointInfo').inner_text()
 # Verify actual workbook generation, preserving existing sheets, with the two new sheets.
 encoded=page.evaluate("async()=>{const blob=workbookBytes(data.excel_bundle,{run_id:data.run_id,images:[],views:[]});const bytes=new Uint8Array(await blob.arrayBuffer());let s='';for(let i=0;i<bytes.length;i+=8192)s+=String.fromCharCode(...bytes.slice(i,i+8192));return btoa(s)}")
 z=zipfile.ZipFile(io.BytesIO(base64.b64decode(encoded)));assert z.testzip() is None
 ns={'m':'http://schemas.openxmlformats.org/spreadsheetml/2006/main'}
 names=[e.attrib['name'] for e in ET.fromstring(z.read('xl/workbook.xml')).findall('.//m:sheet',ns)]
 assert 'Points par operation' in names and 'Correcteurs D' in names
 for name in z.namelist():
  if name.startswith('xl/worksheets/tsm-correctors') and name.endswith('.xml'):
   x=ET.fromstring(z.read(name));values=[t.text for t in x.findall('.//m:t',ns)];assert 'D102' in values and 'D202' in values
 assert not errors,errors
 print('PASS 59 real B500 records; distinct coincident T3 points; two explicit T/D associations in one operation; viewer selection and actual workbook sheets; no fabricated default assignments')
 b.close()
