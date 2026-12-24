from pathlib import Path
import json
from playwright.sync_api import sync_playwright
root=Path(__file__).resolve().parents[1]
html=(root/'web/vmill-v07.html').read_text()
results=[]; errors=[]
with sync_playwright() as p:
  browser=p.chromium.launch(headless=True,executable_path='/usr/bin/chromium',args=['--no-sandbox','--disable-dev-shm-usage'])
  page=browser.new_page(viewport={'width':1536,'height':920},accept_downloads=True)
  page.on('pageerror',lambda e:errors.append(str(e)))
  page.on('console',lambda m:errors.append('console: '+m.text) if m.type=='error' else None)
  page.set_content(html,wait_until='domcontentloaded',timeout=20000)
  page.wait_for_timeout(450)
  assert page.locator('#renderMode').inner_text()=='Canvas 2D fallback'
  assert page.locator('[data-object]').count()==9
  results.append('Offline HTML boot + CPU renderer + tree')
  page.locator('[data-axis="Z"][data-delta="10"]').click()
  assert '10.000' in page.locator('#outZ').inner_text()
  page.locator('#btnUndo').click()
  assert '0.000' in page.locator('#outZ').inner_text()
  page.locator('#btnRedo').click()
  assert '10.000' in page.locator('#outZ').inner_text()
  results.append('Jog + undo/redo')
  page.locator('[data-object="headstock"]').click()
  x=page.locator('[data-edit="mountPos0"]');original=x.input_value();x.fill('-250');x.press('Tab');assert page.locator('[data-edit="mountPos0"]').input_value()=='-250'
  results.append('Mount XYZ editor')
  page.locator('[data-object="turretDisk"]').click()
  tilt=page.locator('[data-edit="turretTilt"]');tilt.fill('90');tilt.press('Tab')
  page.locator('#stationCount').select_option('12')
  page.locator('[data-index="7"]').click()
  assert 'T07 / 12' in page.locator('#readout').inner_text()
  page.locator('#stationType').select_option('drill')
  results.append('Turret orientation, 12 stations, station 7 assignment')
  page.locator('#btnNC').click()
  assert page.locator('#ncPanel').is_visible()
  page.locator('#nc').fill('O0010\nG21 G90\nG0 X40 Z30\nG1 Z-20 F120\nG1 X28 F100\nM30')
  page.locator('#btnParse').click()
  assert 'Validated 3 moves' in page.locator('#ncStatus').inner_text()
  page.locator('#btnStep').click()
  assert '40.000' in page.locator('#outX').inner_text()
  page.locator('#btnPlay').click();page.wait_for_timeout(250);page.locator('#btnPlay').click()
  results.append('NC editor parse + step + play/pause')
  page.locator('#nc').fill('G2 X20 Z10');page.locator('#btnParse').click()
  assert 'unsupported G2' in page.locator('#ncStatus').inner_text()
  results.append('Reject unsupported NC motions')
  page.locator('#btnSample').click()
  page.locator('#btnModules').click()
  assert page.locator('#modulesDialog').is_visible()
  page.locator('#geometrySelect').select_option('geometry.primitives')
  page.locator('#btnCloseModules').click()
  results.append('Plugin registry + provider switch')
  with page.expect_download() as event: page.locator('#btnSave').click()
  download=event.value
  path=str(root/'qa/saved-project.json');download.save_as(path)
  data=json.loads(Path(path).read_text())
  assert data['format']=='vmill.project/0.7'
  assert next(c for c in data['machine']['components'] if c['id']=='headstock')['pos'][0]==-250
  assert data['machine']['turret']['activeStation']==7 and data['machine']['turret']['stationCount']==12
  assert data['machine']['turret']['stations'][6]['type']=='drill'
  assert data['modules']['geometry']=='geometry.primitives'
  results.append('Export project JSON with edits and plugin settings')
  page.locator('[data-object="headstock"]').click()
  page.locator('[data-edit="mountPos0"]').fill('-265');page.locator('[data-edit="mountPos0"]').press('Tab')
  page.locator('#openFile').set_input_files(path)
  page.wait_for_timeout(200)
  assert page.locator('[data-edit="mountPos0"]').input_value()=='-250'
  results.append('Open saved project and restore component state')
  page.locator('#btnNC').click()  # close drawer
  page.screenshot(path=str(root/'qa/screenshot-full.png'))
  assert not errors, errors
  print('\n'.join('PASS '+x for x in results))
  print('PASS no uncaught JS errors')
  browser.close()
