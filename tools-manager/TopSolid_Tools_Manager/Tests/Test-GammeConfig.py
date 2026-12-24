import json,re,zipfile,sys,xml.etree.ElementTree as ET
from pathlib import Path
from playwright.sync_api import sync_playwright
src=Path(sys.argv[1]).resolve()
with sync_playwright() as p:
 b=p.chromium.launch(executable_path='/usr/bin/chromium',args=['--no-sandbox','--enable-unsafe-swiftshader']);page=b.new_page(accept_downloads=True,viewport={'width':1450,'height':950});errors=[];page.on('pageerror',lambda e:errors.append(str(e)));page.on('dialog',lambda d:d.accept());page.set_content(src.read_text(),wait_until='load',timeout=90000);page.locator('#cfgDetail h2').wait_for(timeout=90000)
 assert page.locator('#cfgList .cfg-card').count()==2
 page.locator('#cfgDetail select').first.select_option('assembly');page.locator('#cfgDetail textarea').fill('TEST montage')
 page.get_by_role('button',name='2 · Outils',exact=True).click();assert page.locator('#cfgList .cfg-card').count()==page.evaluate('data.tools.filter(t=>!t.inventory_only).length')
 page.locator('#cfgSearch').fill('EP4 R2');page.locator('#cfgDetail .setup-live-view').first.get_by_role('button',name='↶ 90°',exact=True).click();page.locator('#cfgDetail .setup-live-view').first.get_by_role('button',name='+',exact=True).click();tool=page.evaluate("setupCameraStates['tool-003'].overall");assert tool['z']>0.86
 page.get_by_role('button',name='3 · Opérations',exact=True).click();assert page.locator('#cfgList .cfg-card').count()==59
 page.locator('#cfgSearch').fill('Ébauche Boost');page.locator('#cfgList .cfg-card').filter(has_text='#6 ').click()
 for i,d in [(1,'D102'),(2,'D202'),('custom','D303')]:
  form=page.locator('.cfg-form');sel=form.locator('select');sel.select_option(index=i) if isinstance(i,int) else sel.select_option(i)
  if i=='custom':form.locator('input[placeholder="Nom du point personnalisé"]').fill('Custom test');form.locator('input[placeholder^="X ; Y"]').fill('-0.5;0.13;-40.7')
  form.locator('input[placeholder="T NC (T101)"]').fill('T101');form.locator('input[placeholder="D NC (D201)"]').fill(d);form.locator('input[placeholder^="Source"]').fill('TEST ONLY');form.get_by_role('button',name='Ajouter point / D').click()
 assert page.locator('.cfg-assignment').count()==3
 assert page.evaluate("setupPoints(opView(data.tools.find(t=>t.asset==='tool-003'),data.operations.find(o=>o.index==='6'))).length")==3
 page.locator('#cfgDetail .setup-live-view').get_by_role('button',name='+',exact=True).click();assert page.evaluate("setupCameraStates['tool-003'].overall")==tool
 if len(sys.argv)>2:page.evaluate("window.scrollTo(0,0)");page.screenshot(path=sys.argv[2])
 with page.expect_download() as dl:page.locator('#cfgSave').click()
 saved=json.loads(re.search('id="dossier-data">(.*?)</script>',Path(dl.value.path()).read_text(),re.S)[1]);o=next(o for o in saved['operations'] if o['index']=='6');assert len(o['correctors'])==3 and o['custom_points'][0]['xyz']==[-.5,.13,-40.7];assert saved['gamme_config']['roles']['environment-001']=='assembly'
 print('PASS UI, custom points, independent camera, saved HTML',flush=True)
 with page.expect_download(timeout=180000) as xl:page.locator('#cfgExport').click()
 z=zipfile.ZipFile(xl.value.path());assert z.testzip() is None
 ns={'m':'http://schemas.openxmlformats.org/spreadsheetml/2006/main'};names=[e.attrib['name'] for e in ET.fromstring(z.read('xl/workbook.xml')).findall('.//m:sheet',ns)];print(names);assert 'Vues opérations' in names and 'Points par operation' in names and 'Fiches outils' in names and 'Correcteurs D' in names
 content=''.join(z.read(f).decode() for f in z.namelist() if f.startswith('xl/worksheets/tsm-') and f.endswith('.xml'));assert 'D303' in content and 'Custom test' in content and 'XYZ source (mm)' in content
 for f in z.namelist():
  if f.endswith(('.xml','.rels')):ET.fromstring(z.read(f))
 assert not errors,errors
 print('PASS Excel original template and operation images',flush=True);b.close()
