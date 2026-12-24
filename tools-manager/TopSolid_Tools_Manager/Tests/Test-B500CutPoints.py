from pathlib import Path
from playwright.sync_api import sync_playwright
import sys,os,math
f=Path(sys.argv[1]).resolve();out=Path(sys.argv[2]).resolve();out.mkdir(exist_ok=True,parents=True)
with sync_playwright() as p:
 b=p.chromium.launch(executable_path=os.environ.get('CHROMIUM_PATH'),args=['--no-sandbox','--enable-unsafe-swiftshader']);page=b.new_page(viewport={'width':1500,'height':1000});errors=[];page.on('pageerror',lambda e:errors.append(str(e)));page.goto(f.as_uri(),timeout=120000,wait_until='load');print('loaded',flush=True)
 stats=page.evaluate('''()=>{const es=data.entries.filter(e=>e.group==='Tools'),ps=es.flatMap(nativeCutPoints);return {tools:es.length,origins:ps.filter(p=>p.kind==='origin'&&p.xyz).length,comp:ps.filter(p=>p.kind==='compensation').length,available:ps.filter(p=>p.kind==='compensation'&&p.xyz).length,materials:es.filter(e=>e.mesh?.native_parts?.length).length,candidates:[...entries.values()].filter(e=>e.native_candidate&&e.group==='Tools').length}}''');print(stats,flush=True);assert stats==dict(tools=21,origins=14,comp=28,available=0,materials=21,candidates=18)
 page.evaluate("openAsset('tool-001');orientation=isoQ();draw()")
 colors=page.evaluate('sceneRanges.map(r=>r.o.color)');assert '#ffbc00' in colors
 page.locator('#cutPointsToggle').click();pts=page.evaluate('sceneCutPoints()');valid=[p for p in pts if p['display']];assert len(valid)==1,pts;assert valid[0]['display']==valid[0]['xyz'];page.locator('#cutPointChoice').select_option(valid[0]['key']);assert 'X ' in page.locator('#cutPointInfo').inner_text();page.locator('#viewerPanel').screenshot(path=str(out/'B500-v9.19.74-cut-point.png'),timeout=120000)
 # Saved screenshot and Excel image include overlay; geometry appearance remains untouched.
 png=page.evaluate('snapshot()');assert png.startswith('data:image/png;base64,');page.evaluate('captureExcelView()');assert page.evaluate("excelViews['tool-001'].png.startsWith('data:image/png;base64,')");assert page.evaluate('sceneRanges.map(r=>r.o.color)')==colors
 page.evaluate("composition.find(o=>o.id==='tool-001').offset=[10,20,30];rebuildScene(false)");q=page.evaluate('sceneCutPoints().find(p=>p.display).display');assert all(abs(q[i]-valid[0]['xyz'][i]-[10,20,30][i])<1e-8 for i in range(3))
 page.evaluate('showNativeTurret(false);draw()');pts=page.evaluate('sceneCutPoints()');mounted=[p for p in pts if p['display']];assert mounted;assert page.evaluate('''()=>sceneCutPoints().filter(p=>p.display).every(p=>{const e=entries.get(p.object),o=composition.find(o=>o.id===p.object),v=MountingEngine.apply(e.point_display_transform,p.xyz);return v.every((x,i)=>Math.abs(x-p.display[i])<1e-7)})''')
 page.locator('#cutPointChoice').select_option('');page.locator('#fit').click();page.locator('#viewerPanel').screenshot(path=str(out/'B500-v9.19.74-turret-points.png'),timeout=120000);print('mounted origins',len(mounted),flush=True)
 assert '#ffbc00' in page.evaluate('sceneRanges.map(r=>r.o.color)');assert not errors,errors
 print('PASS actual B500 source and mounted marker transforms, coordinate selection, Excel capture, native materials, no JS exceptions',flush=True);b.close()
