from pathlib import Path
import re,json,html
root=Path(__file__).parent
page=(root/'index.html').read_text()
css=(root/'style.css').read_text()
core=(root/'core.mjs').read_text()
renderer=(root/'render.mjs').read_text()
app=(root/'app.mjs').read_text()
module_order=['registry.mjs','machine-lathe.mjs','nc-basic.mjs','geometry-primitives.mjs','geometry-vmesh.mjs','services.mjs']
mod='\n'.join((root/'modules'/n).read_text() for n in module_order)
core=re.sub(r'\bexport\s+','',core)
renderer=re.sub(r'^import\s+.*?;\s*$', '',renderer,flags=re.M)
renderer=re.sub(r'\bexport\s+','',renderer)
app=re.sub(r'^import\s+.*?;\s*$', '',app,flags=re.M)
mod=re.sub(r'^import\s+.*?;\s*$', '',mod,flags=re.M)
mod=re.sub(r'\bexport\s+','',mod)
asset=json.loads((root/'assets/lathe-session-day1.vmesh.json').read_text())
# Blob-free and dependency-free: a plain inline module works when opening file://.
js="globalThis.__vmillSampleMesh="+json.dumps(asset,separators=(',',':'))+';\n'+core+'\n'+mod+'\n'+renderer+'\n'+app
page=page.replace('<link rel="stylesheet" href="./style.css">','<style>'+css+'</style>')
page=page.replace('<script type="module" src="./app.mjs"></script>','<script type="module">'+js+'</script>')
out=root/'vmill-v07.html';out.write_text(page)
print(out, out.stat().st_size)
