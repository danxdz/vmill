import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {fileURLToPath} from 'node:url';
import path from 'node:path';
import {normalize,fromSnapshot} from '../data.mjs';
const base=path.dirname(fileURLToPath(import.meta.url));
const demo=JSON.parse(await readFile(path.resolve(base,'../examples/op10-demo.json'),'utf8'));
const id=[1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1];
test('demo schema validates and retains OP setup order',()=>{const d=normalize(demo);assert.equal(d.parts.length,5);assert.deepEqual(d.operations.map(o=>o.id),['op10-01','op10-02','op10-03','op20-01']);});
test('no guessed operation fields',()=>{const d=normalize(demo);assert.equal(d.operations[0].controlPoint,'CP-A');assert.equal(d.operations[3].diameterMm,null);});
test('duplicate components rejected',()=>assert.throws(()=>normalize({...demo,parts:[demo.parts[0],demo.parts[0]]}),/duplicate/i));
test('unknown operation part rejected',()=>assert.throws(()=>normalize({...demo,operations:[{id:'a',title:'a',setup:'OP10',component:'does-not-exist'}]}),/unknown component/i));
test('invalid pose rejects non-finite transforms',()=>assert.throws(()=>normalize({...demo,parts:[{...demo.parts[0],matrix:[...id.slice(0,3),NaN,...id.slice(4)]}]}),/Invalid pose/));
test('face triangle indices cannot exceed vertices',()=>assert.throws(()=>normalize({...demo,parts:[{...demo.parts[0],geometry:{type:'mesh',faces:[{positions:[[0,0,0],[1,0,0],[0,1,0]],indices:[0,1,3]}]}}]}),/Invalid face triangles/));
test('raw machine snapshot retains world transform, actual control point and tessellated asset',()=>{
 const matrixRows=[[1,0,0],[0,1,0],[0,0,1]];
 const machine={name:'Test mill',nodes:[{id:'tool-1',label:'Cutter',parent:null,world_position:[12,34,56],world_rotation:matrixRows}],axes:[{letter:'X',position:12,config:{kind:'linear'}}],tips:[{id:'tool-1',point:[12,34,56],direction:[0,0,1]}]};
 const assets={'tool-1':{faces:[{positions:[[0,0,0],[4,0,0],[0,4,0]],indices:[0,1,2]}]}};
 const d=fromSnapshot(machine,assets);assert.equal(d.parts[0].geometry.type,'mesh');assert.equal(d.parts[0].placeholder,false);assert.equal(d.parts[0].matrix[3],12);assert.equal(d.parts[0].matrix[7],34);assert.equal(d.parts[0].matrix[11],56);assert.deepEqual(d.controlPoints[0].position,[12,34,56]);assert.equal(d.operations.length,0);
});
test('fallback placeholder is explicitly labelled',()=>{const d=fromSnapshot({name:'x',nodes:[{id:'chuck',label:'',parent:null,world_position:[0,0,0],world_rotation:[[1,0,0],[0,1,0],[0,0,1]]}]});assert.equal(d.parts[0].placeholder,true);assert.match(d.meta.note,/Placeholder/);});
test('script injection data is inert JSON (no interpolated HTML)',()=>{const d=normalize({...demo,meta:{...demo.meta,title:'</script><img src=x onerror=alert(1)>'}});assert.match(d.meta.title,/<\/script>/);});

test('B-Rep normals survive scene data conversion and validation',()=>{
 const machine={name:'N',nodes:[{id:'tool-1',label:'Tool',parent:null,world_position:[0,0,0],world_rotation:[[1,0,0],[0,1,0],[0,0,1]]}]};
 const assets={'tool-1':{faces:[{positions:[[0,0,0],[1,0,0],[0,1,0]],indices:[0,1,2],normals:[[0,0,1],[0,0,1],[0,0,1]]}]}};
 const d=fromSnapshot(machine,assets);
 assert.deepEqual(d.parts[0].geometry.faces[0].normals,[[0,0,1],[0,0,1],[0,0,1]]);
 assert.throws(()=>normalize({...d,parts:[{...d.parts[0],geometry:{type:'mesh',faces:[{positions:[[0,0,0],[1,0,0],[0,1,0]],indices:[0,1,2],normals:[[0,0,1]]}]}}]}),/Invalid face triangles/);
});

test('demo chuck physically overlaps seated billet and cutter approaches end face',()=>{
 const d=normalize(demo);const byId=Object.fromEntries(d.parts.map(p=>[p.id,p]));
 assert.ok(byId.stock.matrix[3]-55<byId.chuck.matrix[3]+18,'Stock must overlap chuck along spindle axis');
 assert.ok(byId.stock.matrix[3]+55<byId.tool.matrix[3],'Tool front is ahead of stock face');
 assert.equal(d.controlPoints[0].direction[0],-1);
});

test('offline 3D viewer uses unrestricted camera and studio lighting contract',async()=>{
 const orbit=await readFile(path.resolve(base,'../freecontrols.js'),'utf8');
 const viewer=await readFile(path.resolve(base,'../viewer.js'),'utf8');
 const html=await readFile(path.resolve(base,'../build.mjs'),'utf8');
 assert.match(orbit,/camera\.up\.applyQuaternion/);
 assert.match(orbit,/pick\(ndcOf\(e\),camera\)/);
 assert.match(orbit,/mode === 'roll'|drag\.mode==='roll'/);
 assert.match(viewer,/new RoomEnvironment\(renderer\)/);
 assert.doesNotMatch(viewer,/new OrbitControls/);
 assert.match(html,/layers-menu/);
});
