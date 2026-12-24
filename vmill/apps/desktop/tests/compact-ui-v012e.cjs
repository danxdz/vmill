const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const ts = require('typescript');
const root=path.resolve(__dirname,'..');
const read=p=>fs.readFileSync(path.join(root,p),'utf8');
const app=read('src/App.tsx'),mate=read('src/workbenches/machine/MateEditor.tsx'),css=read('src/styles.css');
let checks=0;
function verify(title,fn){fn();checks++;console.log('PASS',title)}
for(const file of ['src/App.tsx','src/workbenches/machine/MateEditor.tsx']){
 verify('TSX parser: '+file,()=>{const src=read(file);const doc=ts.createSourceFile(file,src,ts.ScriptTarget.Latest,true,ts.ScriptKind.TSX);assert.equal(doc.parseDiagnostics.length,0,doc.parseDiagnostics.map(d=>String(d.messageText)).join('\n'));});
}
verify('only two main workspaces Build and Simulate',()=>{assert.match(app,/\>Build<\/button>/);assert.match(app,/\>Simulate<\/button>/);assert.doesNotMatch(app,/\(\['machine','cad','tools','simulation'\] as const\)/);});
verify('Open, Save and one STEP import action',()=>{assert.equal((app.match(/stepInput\.current\?\.click\(\)/g)||[]).length,1);assert.match(app,/>Open<\/button>/);assert.match(app,/>Save<\/button>/)});
verify('one contextual attachment action in toolbar',()=>{assert.match(app,/role="toolbar" aria-label="Assembly tools"/);assert.match(app,/>\{surfaceMode\?'Cancel attach':'Attach faces'\}<\/button>/);assert.match(app,/hideQuickActions/);assert.match(mate,/!hideQuickActions&&/)});
verify('three object manipulation modes and optional magnetic positioning',()=>{for(const key of ["setGizmo('none')","setGizmo('translate')","setGizmo('rotate')",'onMount={changeMount}','onSurfacePick={chooseSurface}','backend.lockCurrent'])assert.ok(app.includes(key),key);assert.match(app,/Magnet alignment/)});
verify('one active pocket selector, no grid of pocket buttons',()=>{assert.match(app,/aria-label="Active turret pocket"/);assert.doesNotMatch(app,/className="station-grid"/);assert.match(app,/backend\.turret\(n\)/)});
verify('numeric parameters, CAD references, mate points and turret layout are advanced only',()=>{assert.match(app,/<details className="advanced-controls">/);assert.match(app,/tab==='mount'/);assert.match(app,/tab==='geometry'/);assert.match(app,/tab==='mates'/);assert.match(app,/tab==='attach'/);assert.match(app,/tab==='cut'/);assert.match(app,/tab==='axis'/);assert.match(app,/className="turret-settings"/)});
verify('jog panel is collapsed with two buttons per axis',()=>{assert.match(app,/<details className="jog-disclosure">/);assert.match(app,/a\.config\.kind==='rotary'\?90:10/);assert.match(app,/backend\.jog\(a\.letter,-step\)/);assert.match(app,/backend\.jog\(a\.letter,step\)/);assert.doesNotMatch(app,/\[-90,-10,10,90\]/)});
verify('simulation playback hidden in builder',()=>{assert.match(app,/\{workbench==='simulation'&&!machine\?\.profile\.startsWith\('mill-'\)&&<div className="playbar">/);assert.match(app,/\{workbench==='simulation'&&!machine\?\.profile\.startsWith\('mill-'\)&&<ErrorBoundary label="Simulation">/)});
verify('saved project, release mate and existing manual tool controls still available',()=>{for(const key of ['backend.projectExport','backend.projectImport','backend.releaseMate','backend.matePoint','backend.fixMate','backend.autoMate','backend.cut','backend.stations','backend.configureTurret','backend.configureAxis','backend.align','backend.reset'])assert.ok(app.includes(key),key)});
verify('CSS provides default compact layout and advanced disclosure',()=>{for(const key of ['.compact-toolbar','.compact-ui .workspace','.compact-ui .advanced-controls','.compact-ui .jog-disclosure'])assert.ok(css.includes(key),key)});
console.log(`${checks} compact UI checks passed`);
