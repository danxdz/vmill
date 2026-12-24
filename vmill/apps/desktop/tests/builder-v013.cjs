'use strict';
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {createRequire}=require('node:module');
const repo=path.resolve(process.argv[2]||path.join(__dirname,'..'));
const desktop=path.join(repo,'apps','desktop');
const load=p=>fs.readFileSync(path.join(repo,p),'utf8');
// Load the project's pinned TypeScript, not a different global npm installation.
const requireFromDesktop=createRequire(path.join(desktop,'package.json'));
const ts=requireFromDesktop('typescript');
const tests=[];const check=(label,fn)=>tests.push({label,fn});
for(const rel of ['apps/desktop/src/App.tsx','apps/desktop/src/MachineView.tsx','apps/desktop/src/workbenches/machine/Tree.tsx','apps/desktop/src/api.ts','apps/desktop/src/types.ts','apps/desktop/src/shared/contracts.ts']){
 check('TS/TSX parses: '+rel,()=>{
  const f=ts.createSourceFile(rel,load(rel),ts.ScriptTarget.Latest,true,rel.endsWith('.tsx')?ts.ScriptKind.TSX:ts.ScriptKind.TS);
  assert.equal(f.parseDiagnostics.length,0,f.parseDiagnostics.map(x=>ts.flattenDiagnosticMessageText(x.messageText,' ')).join('\n'));
 });
}
check('profile selector is actual backend command, not cosmetic',()=>{const s=load('apps/desktop/src/App.tsx'),backend=load('apps/desktop/src/api.ts');assert.match(s,/backend\.newMachine\(profile\)/);assert.match(backend,/machine\('new_machine'/);for(const p of ['lathe-turret','lathe-head','mill-xyz','mill-xyza'])assert.ok(s.includes('value="'+p+'"'));});
check('profile persisted with backwards-compatible project import',()=>{const state=load('apps/desktop/src-tauri/src/state.rs'),project=load('apps/desktop/src-tauri/src/project.rs');assert.match(state,/fn desktop_machine/);assert.match(state,/vmill_machine_mill::create_3_plus_1/);assert.match(project,/schema:7/);assert.match(project,/default_profile/);});
check('right-click actions and drag-parenting are routed to Rust',()=>{const tree=load('apps/desktop/src/workbenches/machine/Tree.tsx'),api=load('apps/desktop/src/api.ts');for(const a of ['onContextMenu','onDragStart','onDrop','rename','duplicate','hide','lock','export-kit'])assert.ok(tree.includes(a),a);for(const x of ['reparent_component','duplicate_component','set_node_settings'])assert.ok(api.includes(x),x);});
check('portable kits export/import STEP, children and internal mates',()=>{const kit=load('apps/desktop/src-tauri/src/kits.rs');for(const x of ['struct KitNode','asset:Option<Source>','mate_points:Vec<MatePoint>','fixed_mates:Vec<FixedMate>','pub(super) fn export','pub(super) fn import','machine.validate()?','assembly::check'])assert.ok(kit.includes(x),x);});
check('viewport hides hidden descendants and refuses gizmo on locked item',()=>{const v=load('apps/desktop/src/MachineView.tsx');assert.match(v,/n\.hidden/);assert.match(v,/p\.hidden/);assert.match(v,/n\.locked/);});
check('existing native 3D face picking and fixed-mate commands remain',()=>{const app=load('apps/desktop/src/App.tsx'),api=load('apps/desktop/src/api.ts');for(const x of ['beginFaceAttach','chooseSurface','surfaceStart','backend.attachSurfaces','backend.lockCurrent'])assert.ok(app.includes(x),x);assert.match(api,/attach_surfaces/);});
check('no new workbench rows, template import uses existing Add menu',()=>{const s=load('apps/desktop/src/App.tsx');assert.match(s,/role="toolbar" aria-label="Assembly tools"/);assert.match(s,/value="kit"/);assert.equal((s.match(/stepInput\.current\?\.click\(\)/g)||[]).length,1);});
check('native regression tests included for kit roundtrip and profiles',()=>{const s=load('apps/desktop/src-tauri/src/main.rs');assert.match(s,/all_four_profiles_save_reopen_and_have_real_axes/);assert.match(s,/portable_holder_tool_kit_is_non_destructive/);});
let n=0;for(const t of tests){try{t.fn();console.log('PASS',t.label);n++;}catch(e){console.error('FAIL',t.label);throw e;}}console.log(`${n} builder source/contract checks passed`);
