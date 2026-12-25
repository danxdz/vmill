import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {fileURLToPath} from 'node:url';
import path from 'node:path';
const root=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'..');
const require=createRequire(path.join(root,'apps/desktop/package.json'));
const ts=require('typescript');
const source=readFileSync(path.join(root,'apps/desktop/src/nativeClIntegrity.ts'),'utf8');
const output=ts.transpileModule(source,{compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2020}}).outputText;
const exports={};new Function('exports',output)(exports);
const analyze=exports.nativeClIntegrity;
assert.deepEqual(analyze({complete:true,operations:[{records:[{EVENT:1,GOTO_XYZ_3D:''}]}]}),{cursorComplete:true,coordinates:0,empty:0,motionReady:false});
const r=analyze({complete:true,operations:[{records:[{EVENT:29,GOTO_XYZ_3D:''},{TIME_GLOBAL:2,GOTO_XYZ_3D:' '},{EVENT:45,'3D_CENTER_XYZ':null}]}]});
assert.equal(r.empty,3);assert.equal(r.motionReady,false);
assert.equal(analyze({complete:false,operations:[]}).cursorComplete,false);
assert.equal(analyze({complete:true,operations:[{records:[{EVENT:29,GOTO_XYZ_3D:[1,2,3]}]}]}).empty,0);
// The real CAM export stays local (it is excluded from Git).
const local=path.join(root,'imports/OP10-CTX400-CAM.json');
if(existsSync(local)){
 const p=JSON.parse(readFileSync(local,'utf8'));
 const actual=analyze(p.trajectories);assert.ok(actual.empty>0);assert.equal(actual.motionReady,false);
 console.log(`PASS: modal defaults, missing points/arc centers, partial cursor, preserved triples and real OP10 (${actual.empty} empty values)`);
}else console.log('PASS: modal defaults, missing points/arc centers, partial cursor, preserved triples. SKIPPED: local OP10 export is missing');
