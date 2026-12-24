# Real B500 records, actual T3 mesh, reduced payload for focused browser test.
import base64,io,json,os,re,sys,zipfile,xml.etree.ElementTree as ET
from pathlib import Path
from playwright.sync_api import sync_playwright
root=Path(__file__).resolve().parents[1]/'Documentation'
d=json.loads(re.search(r'id="dossier-data">(.*?)</script>',Path(sys.argv[1]).read_text(),re.S)[1]);assert len(d['tools'])==21
for e in d['entries']:
 if e['id']!='tool-003': e['mesh']=None;e['glb_data']='';e['fallback_png']=''
d['mounting']=None
html=(root/'Dossier.template.html').read_text()
for tag,f in [('MOUNT_ENGINE','MountingEngine.js'),('CUTTING_ROLES','CuttingRoles.js')]:html=html.replace('__TSM_'+tag+'__',(root/f).read_text())
html=html.replace('__TSM_DOSSIER_DATA__',json.dumps(d).replace('<','\\u003c'))
with sync_playwright() as p:
 b=p.chromium.launch(executable_path=os.environ.get('CHROMIUM_PATH'),args=['--no-sandbox','--enable-unsafe-swiftshader']);page=b.new_page(accept_downloads=True,viewport={'width':1500,'height':1000});errors=[];page.on('pageerror',lambda e:errors.append(str(e)));page.set_content(html,wait_until='load',timeout=90000)
 assert page.locator('.setup-detail').count()==21
 t=page.locator('.tool-card').filter(has_text='TR_25_MULTI_EXT_EP4 R2').first
 t.get_by_text('Fiche atelier · détail outil').click();t.locator('.setup-live').wait_for();assert t.get_by_text('Zoom point').count()==2
 assert 'Non renseigné' in t.locator('.setup-detail').inner_text()
 assert t.locator('.setup-live-view canvas').count()==2
 overall=t.locator('.setup-live-view').nth(0);detail=t.locator('.setup-live-view').nth(1)
 before=page.evaluate("setupViewState(data.tools.find(t=>t.asset==='tool-003'),'detail')")
 overall.get_by_role('button',name='↶ 90°',exact=True).click();overall.get_by_role('button',name='+',exact=True).click()
 canvas=overall.locator('canvas');canvas.scroll_into_view_if_needed();rect=canvas.bounding_box();page.mouse.move(rect['x']+rect['width']/2,rect['y']+rect['height']/2);page.mouse.down(button='right');page.mouse.move(rect['x']+rect['width']/2+35,rect['y']+rect['height']/2+20,steps=4);page.mouse.up(button='right')
 saved=page.evaluate("setupCameraStates['tool-003'].overall");assert saved['z']>.86 and abs(saved['pan'][0])>0.01
 assert page.evaluate("setupViewState(data.tools.find(t=>t.asset==='tool-003'),'detail')")==before
 with page.expect_download() as dl:t.get_by_role('button',name='Enregistrer dossier préparé (HTML)').click()
 exported=Path(dl.value.path()).read_text();state=json.loads(re.search(r'id="dossier-data">(.*?)</script>',exported,re.S)[1]);assert state['setup_camera_views']['tool-003']['overall']==saved

 t.get_by_text('Zoom point').first.click();assert page.evaluate('zoom')>1
 assert page.evaluate('Math.hypot(...V(center,sceneCutPoints().find(p=>p.key===cutChoice).display))')<1e-8
 # Test coincident native offset identities and a documented T/D pair in printable card.
 page.evaluate("""()=>{const o=data.operations.find(o=>o.asset==='tool-003'),p=nativeCutPoints(entries.get('tool-003')).filter(p=>p.kind==='compensation');o.correctors=p.map((v,i)=>({point:v.id,t:'T101',d:i?'D202':'D102',source:'TEST ONLY'}));renderTools()}""")
 t=page.locator('.tool-card').filter(has_text='TR_25_MULTI_EXT_EP4 R2').first;t.get_by_text('Fiche atelier · détail outil').click();t.locator('.setup-live').wait_for();assert 'D102' in t.inner_text() and 'D202' in t.inner_text()
 if len(sys.argv)>2:
  t.locator('.setup-live').screenshot(path=sys.argv[2])
 encoded=page.evaluate("async()=>{const blob=workbookBytes(data.excel_bundle,{run_id:data.run_id,images:[],views:[]});const bytes=new Uint8Array(await blob.arrayBuffer());let s='';for(let i=0;i<bytes.length;i+=8192)s+=String.fromCharCode(...bytes.slice(i,i+8192));return btoa(s)}")
 z=zipfile.ZipFile(io.BytesIO(base64.b64decode(encoded)));assert z.testzip() is None
 ns={'m':'http://schemas.openxmlformats.org/spreadsheetml/2006/main'};names=[e.attrib['name'] for e in ET.fromstring(z.read('xl/workbook.xml')).findall('.//m:sheet',ns)];assert 'Fiches outils' in names and 'Points par operation' in names and 'Correcteurs D' in names
 drawing=ET.fromstring(z.read('xl/drawings/tsm-workshop-montages.xml'));assert len(drawing)==42
 sheet=ET.fromstring(z.read('xl/worksheets/tsm-workshop-montages.xml')); vals=[t.text for t in sheet.findall('.//m:t',ns)];assert any('Sortie outil' in v for v in vals if v) and any('D102' in v for v in vals if v)
 for file in z.namelist():
  if file.endswith(('.xml','.rels')):ET.fromstring(z.read(file))
 page=b.new_page();page.on('pageerror',lambda e:errors.append(str(e)));page.set_content(exported,wait_until='load',timeout=90000)
 assert page.evaluate("setupViewState(data.tools.find(t=>t.asset==='tool-003'),'overall')")==saved
 assert not errors,errors
 print('PASS 21 independent setup cards, actual T3 geometry, coincident points, explicit T/D, point focus, 42 separate Excel images and editable cell text, original sheets and valid XML')
 b.close()
