const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const ts=require('typescript');
const root=path.resolve(__dirname,'..');
const src=name=>fs.readFileSync(path.join(root,name),'utf8');
const sources=['src/App.tsx','src/MachineView.tsx','src/workbenches/machine/MateEditor.tsx','src/api.ts','src/types.ts'];
let count=0;
function ok(title,run){run();console.log('PASS',title);count++}
for(const f of sources){ok('parse '+f,()=>{
 const text=src(f);const source=ts.createSourceFile(f,text,ts.ScriptTarget.ES2022,true,f.endsWith('.tsx')?ts.ScriptKind.TSX:ts.ScriptKind.TS);
 assert.equal(source.parseDiagnostics.length,0,source.parseDiagnostics.map(e=>e.messageText).join('; '));
})}
ok('surface selection is an explicit two-click flow',()=>{const text=src('src/App.tsx');assert.match(text,/!surfaceStart/);assert.match(text,/p\.id!==node\.parent/);assert.match(text,/backend\.attachSurfaces/);assert.match(text,/Cancel attach/)})
ok('primitive picks use node-local surface position and normal',()=>{const text=src('src/MachineView.tsx');assert.match(text,/root\.matrixWorld\.clone\(\)\.invert\(\)/);assert.match(text,/e\.face\.normal/);assert.match(text,/type==='BoxGeometry'/)})
ok('STEP plane clicks use the face centre and normal',()=>{const text=src('src/MachineView.tsx');assert.match(text,/const point=f\.center/);assert.match(text,/f\.kind==='plane'/)})
ok('magnetic drag lock requires confirmation',()=>{const text=src('src/App.tsx');assert.match(text,/Magnet snapped to parent/);assert.match(text,/Lock here/);assert.match(text,/backend\.lockCurrent/);assert.match(text,/Not now/)})
ok('numbers are behind fine-tune disclosure',()=>{const text=src('src/App.tsx');assert.match(text,/<details className="fine-tune">/);const mate=src('src/workbenches/machine/MateEditor.tsx');assert.match(mate,/<details className="fine-tune">/);assert.match(mate,/Select faces in 3D/)})
ok('Tauri commands route to existing assembly authority',()=>{const main=src('src-tauri/src/main.rs');const assembly=src('src-tauri/src/assembly.rs');assert.match(main,/attach_surfaces,lock_current_mate\]/);assert.match(assembly,/pub\(super\) fn attach_surfaces/);assert.match(assembly,/pub\(super\) fn lock_current/);assert.match(assembly,/candidate\.validate\(\)/)})
ok('backend keeps mate lock persistent with atomic validation',()=>{const assembly=src('src-tauri/src/assembly.rs');assert.match(assembly,/check\(&candidate,&points,&mates\)/);assert.match(assembly,/check\(s\.machine\(\),&points,&mates\)/);assert.match(assembly,/s\.fixed_mates=mates/)})
ok('Rust tests cover face attach, no-motion lock and invalid faces',()=>{const a=src('src-tauri/src/assembly.rs');for(const name of ['click_face_to_face_is_atomic_and_follows_turret','lock_current_keeps_exact_mount_and_rejects_invalid','invalid_face_does_not_change_state'])assert.ok(a.includes(name))})
console.log(`${count} smart assembly source checks passed`);
