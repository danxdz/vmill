import {test} from 'node:test';
import assert from 'node:assert/strict';
import {BoxGeometry,Raycaster,Mesh,MeshBasicMaterial,Vector3,DoubleSide} from 'three';
import {insertOnNearest,outlineError} from './polylineEdit.mjs';
import {surfaceKey,surfaceRef,maskGeometry,cycleIndex} from './viewportPicking.mjs';
import {bodyGeometry} from './parametricGeometry.mjs';
import {fromSnapshot} from '../../docs/data.mjs';
const square=[[-5,-5],[5,-5],[5,5],[-5,5]];
test('outline inserts on closest edge including the closing edge',()=>{
 const next=insertOnNearest(square,[-7,1]);assert.equal(next.index,4);assert.deepEqual(next.points[4],[-5,1]);assert.equal(outlineError(next.points),'');assert.equal(square.length,4);
 const vertex=insertOnNearest(square,[-8,-8]);assert.deepEqual(vertex.points,square);
});
test('open paths preserve their endpoints and do not acquire a closing segment',()=>{
 const line=[[0,0],[10,0],[10,10]],next=insertOnNearest(line,[0,8],false);
 assert.deepEqual(next.points,line);
 assert.equal(next.points.length,3);assert.equal(outlineError([[0,0],[1,1]],false),'');
 assert.equal(outlineError(Array.from({length:100},(_,i)=>[i,i]),false),'');
});
test('closed section validation rejects crossings, collapsed and duplicate outlines',()=>{
 assert.match(outlineError([[-1,-1],[1,1],[-1,1],[1,-1]]),/crosses/);
 assert.match(outlineError([[0,0],[1,0],[2,0]]),/area/);
 assert.match(outlineError([[0,0],[1,0],[1,0],[0,1]]),/differ/);
 assert.equal(outlineError([[-1,-1],[1,-1],[1,1],[0,0],[-1,1]]),'');
});
test('face masks remove both triangles of one planar face and preserve source geometry',()=>{
 const box=new BoxGeometry(10,20,30),ref=surfaceRef(box,0,0),masked=maskGeometry(box,[ref],0),only=maskGeometry(box,[ref],0,true);
 assert.equal(surfaceKey(box,0),surfaceKey(box,1));assert.notEqual(surfaceKey(box,0),surfaceKey(box,2));
 assert.equal(box.index.count,36);assert.equal(masked.index.count,30);assert.equal(only.index.count,6);
 const normal=box.getAttribute('normal');assert.deepEqual(Array.from(masked.getAttribute('normal').array),Array.from(normal.array));
 // Ray from the hidden +X face now reaches the back face instead.
 const mesh=new Mesh(masked,new MeshBasicMaterial({side:DoubleSide}));mesh.updateMatrixWorld();
 const hits=new Raycaster(new Vector3(30,0,0),new Vector3(-1,0,0)).intersectObject(mesh);
 assert.ok(hits.length);assert.equal(hits[0].point.x,-5);box.dispose();masked.dispose();only.dispose();mesh.material.dispose();
});
test('RMB selection cycling starts after current selection and wraps',()=>{
 const keys=['near','middle','far'];assert.equal(cycleIndex(keys,'near',-1,false),1);assert.equal(cycleIndex(keys,'other',-1,false),0);assert.equal(cycleIndex(keys,'middle',2,true),0);assert.equal(cycleIndex([], '',0,true),-1);
});
test('edited section is extruded with its pose and exported with component color',()=>{
 const body={kind:'prism',profile:square.map(p=>p.map(x=>x/10)),size:[10,20,6],center:[4,5,6],rotation_deg:[0,0,90],count:8,layout:{}};
 const g=bodyGeometry(body);g.computeBoundingBox();const b=g.boundingBox;assert.ok(Math.abs(b.min.x+6)<1e-5);assert.ok(Math.abs(b.max.x-14)<1e-5);assert.equal(b.min.z,3);assert.equal(b.max.z,9);
 const node={id:'part',label:'Section',parent:null,body,color:'#4488aa',world_position:[100,0,0],world_rotation:[[1,0,0],[0,1,0],[0,0,1]]};
 const d=fromSnapshot({name:'Test',nodes:[node]});assert.equal(d.parts[0].placeholder,false);assert.equal(d.parts[0].color,'#4488aa');assert.equal(d.parts[0].matrix[3],100);assert.equal(d.parts[0].geometry.type,'mesh');g.dispose();
});
test('documentation retains native face colors and excludes descendants of hidden parents',()=>{
 const pose={world_position:[0,0,0],world_rotation:[[1,0,0],[0,1,0],[0,0,1]]},face={positions:[[0,0,0],[1,0,0],[0,1,0]],indices:[0,1,2],color:'#aabbcc'};
 const doc=fromSnapshot({nodes:[{...pose,id:'root',label:'Root',hidden:true},{...pose,id:'child',label:'Child',parent:'root'},{...pose,id:'visible',label:'Visible'}]},{visible:{faces:[face]}});
 assert.deepEqual(doc.parts.map(p=>p.id),['visible']);assert.equal(doc.parts[0].geometry.faces[0].color,'#aabbcc');
});
