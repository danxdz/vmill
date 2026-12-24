from playwright.sync_api import sync_playwright
from pathlib import Path
import json,sys,os
from PIL import Image
f=Path(sys.argv[1]).resolve();out=Path(sys.argv[2]) if len(sys.argv)>2 else Path.cwd();out.mkdir(parents=True,exist_ok=True)
with sync_playwright() as p:
 b=p.chromium.launch(executable_path=os.environ.get('CHROMIUM_PATH'),args=['--no-sandbox','--enable-unsafe-swiftshader']);page=b.new_page(viewport={'width':1400,'height':1000});errors=[];page.on('pageerror',lambda e:errors.append(str(e)));page.set_content(f.read_text(),timeout=120000,wait_until='load');print('loaded',flush=True)
 stats=page.evaluate('''()=>({tools:data.tools.length,used:data.tools.filter(t=>!t.inventory_only).length,glb:data.entries.filter(e=>e.group==='Tools'&&e.mesh?.native_parts?.length).length,candidates:[...entries.values()].filter(e=>e.native_candidate&&e.group==='Tools').length,gl:!!gl})''');print(stats,flush=True);assert stats['tools']==stats['glb']==21 and stats['candidates']==18
 page.evaluate('''()=>{openAsset('tool-009');orientation=isoQ();draw()}''');page.wait_for_timeout(500);page.locator('#cv').screenshot(path=str(out/'B500-v9.19.73-tool-colors.png'),timeout=120000)
 expected=page.evaluate('''()=>sceneRanges.map(r=>r.o.color)''');assert '#ffff00' in expected and '#00ffff' in expected and '#ffbc00' in expected
 page.evaluate('''()=>{partColors['tool-009']={0:'#808080',1:'#808080',2:'#808080',3:'#808080',4:'#808080'};rebuildScene(false)}''');assert page.evaluate('''()=>sceneRanges.every(r=>r.o.color==='#808080')''');
 page.locator('#nativeColors').click(timeout=120000);assert page.evaluate('''()=>sceneRanges.map(r=>r.o.color)''')==expected;print('native reset passed',flush=True)
 page.locator('#grayMachine').click(timeout=120000);assert page.evaluate('''()=>sceneRanges.map(r=>r.o.color)''')==expected;print('gray isolation passed',flush=True)
 page.evaluate('''()=>{showNativeTurret(false);draw()}''');page.wait_for_timeout(700);page.locator('#cv').screenshot(path=str(out/'B500-v9.19.73-turret-colors.png'),timeout=120000);assert '#ffbc00' in page.evaluate('''()=>sceneRanges.map(r=>r.o.color)''');assert not errors,errors
 print('PASS actual B500 native materials, restore, gray isolation, turret rendering; renderer CPU fallback; no JS exceptions',flush=True);b.close()
