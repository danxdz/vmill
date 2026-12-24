// Offline test of the document-family-scoped visual holder candidate selector.
const assert=require('node:assert/strict');const fs=require('node:fs');const path=require('node:path');
const text=fs.readFileSync(path.join(__dirname,'../Documentation/Dossier.template.html'),'utf8');
const select=eval(text.slice(text.indexOf('const b500EnvironmentHolders='),text.indexOf('function b500HolderCandidates('))+';b500HolderMatches');
const evidence={machine:'B500',cam_document_id:'19_xwhoxyr3wu4e7e7m36lm3y3f7q&6fdb_0_18',tools:[{role:'turret',logical_position:'T1-P1'},{role:'turret',logical_position:'T2-P2'},{role:'turret',logical_position:'T3-P1'}]};
const mk=(id,triangles,bounds)=>({id,group:'Environment',parent_asset:'environment-001',mesh:{triangles,bounds}});
const scene=[mk('holder1',1664,[[205,-48,859.150024],[353,48,954.150024]]),mk('holder2',1598,[[208.182907,42.534679,859.150024],[369.146698,156.261795,954.150024]]),mk('holder3',1032,[[250.181793,99.097321,859.150024],[404.694702,245.676102,954.150024]]),mk('spindle',1114,[[-137,-137,-20],[137,137,180]])];
assert.deepEqual(select(scene,evidence,true).map(x=>x.id),['holder1','holder2','holder3']);
assert.equal(select(scene,evidence,false).length,0);assert.equal(select(scene,{...evidence,cam_document_id:evidence.cam_document_id.replace('_18','_19')},true).length,3);assert.equal(select(scene,{...evidence,cam_document_id:'other'},true).length,0);
assert.equal(select([...scene,{...scene[0],id:'duplicate'}],evidence,true).length,2);
assert.equal(select(scene,{...evidence,tools:[]},true).length,0);
console.log('PASS B500 holder candidate selection; unrelated geometry, missing tools, foreign family and ambiguous matches excluded');
