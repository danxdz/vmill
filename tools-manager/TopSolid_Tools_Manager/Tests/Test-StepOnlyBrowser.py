from pathlib import Path
import base64,json,re,tempfile,os
from playwright.sync_api import sync_playwright
root=Path(__file__).resolve().parents[1]; doc=root/'Documentation'; vendor=doc/'RenderVendor'
step=base64.b64encode((root/'Tests/Colored-Assembly.step').read_bytes()).decode()
assets='\n'.join(f'<script type="application/octet-stream" id="{i}">'+base64.b64encode((vendor/n).read_bytes()).decode()+'</script>' for i,n in {'pv-three-b64':'three.module.min.js','pv-room-b64':'RoomEnvironment.js','pv-occ-b64':'occt-import-js.js','pv-wasm-b64':'occt-import-js.wasm'}.items())
entries=[dict(id='tool-001',group='Tools',label='T1 | test',step='geometry/tool-001.step',step_data=step,mesh=None,scope='Source test',status='STEP',frames=[]),dict(id='tool-002',group='Tools',label='T2 | test',step='geometry/tool-001.step',step_source_asset='tool-001',mesh=None,scope='Source test',status='STEP',frames=[]),dict(id='reference-001',group='References',label='Fixture test',step='geometry/reference-001.step',step_data=step,mesh=None,scope='Source test',status='STEP',frames=[])]
data=dict(version='9.19.83',geometry_pipeline='step_only',cam='Fixture TEST',machine='Test',entries=entries,tools=[dict(asset='tool-001',t='1',name='Test',count=1),dict(asset='tool-002',t='2',name='Test duplicate',count=0,inventory_only=True)],operations=[],warnings=[],parts=[],wcs=[])
with tempfile.TemporaryDirectory() as tmp:
 for name in ['Gamme-Config','Dossier']:
  s=(doc/(name+'.template.html')).read_text();s=s.replace('__TSM_RENDER_ASSETS__',assets).replace('__TSM_DOSSIER_DATA__',json.dumps(data));
  for tag,n in [('MOUNT_ENGINE','MountingEngine.js'),('CUTTING_ROLES','CuttingRoles.js')]:s=s.replace('__TSM_'+tag+'__',(doc/n).read_text())
  (Path(tmp)/(name+'.html')).write_text(s)
  for i,js in enumerate(re.findall(r'<script(?:\s[^>]*)?>(.*?)</script>',s,re.S)):
   if 'function' in js[:200] or "'use strict'" in js[:200]:
    p=Path(tmp)/f'{name}-{i}.js';p.write_text(js);os.system(f'node --check "{p}"')
 with sync_playwright() as pw:
  b=pw.chromium.launch(executable_path=os.environ.get('CHROMIUM','/usr/bin/chromium'),args=['--no-sandbox','--enable-unsafe-swiftshader','--use-angle=swiftshader'])
  for name in ['Gamme-Config','Dossier']:
   page=b.new_page(viewport={'width':1100,'height':750});page.context.set_offline(True);errors=[];http=[];page.on('pageerror',lambda e:errors.append(str(e)));page.on('request',lambda r:http.append(r.url) if r.url.startswith(('http:','https:')) else None);page.set_content((Path(tmp)/(name+'.html')).read_text(),wait_until='domcontentloaded',timeout=20000)
   page.wait_for_function('typeof StepDocumentation!=="undefined" && StepDocumentation.active.size===3',timeout=30000)
   page.wait_for_function('!document.querySelector("#stepBoot") && '+('!!document.querySelector("#studioStatus") && !studioState.busy' if name=='Gamme-Config' else 'document.querySelectorAll("#summary > div").length>0'),timeout=30000)
   result=page.evaluate('''()=>({entries:data.entries.map(e=>({id:e.id,triangles:e.mesh?.triangles,colored:e.mesh?.native_colored_triangles,source:e.mesh?.native_color_source})),gpu:WorkshopStudio.ready(),warnings:data.warnings,studio:document.querySelector('#studioStatus')?.textContent})'''); print(name,result,flush=True)
   assert all(x['triangles']==344 and x['colored']==344 for x in result['entries']);assert not errors,errors;assert not http,http
   if name=='Gamme-Config':
    page.locator('#cfgTabs [data-tab="tools"]').click();page.wait_for_selector('.setup-live-view canvas',timeout=20000);print('Tool card visible',flush=True)
   page.close()
  b.close()
print('STEP-only automatic offline browser hydration PASS',flush=True)
