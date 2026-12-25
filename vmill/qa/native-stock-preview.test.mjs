import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {nativeStockPreview} from '../apps/desktop/src/shared/nativeStockPreview.mjs';
const data=JSON.parse(readFileSync(new URL('./native-stock-op10-fixture.json',import.meta.url),'utf8'));
const group=data.trajectories.motion_frames.origins[0].group;
const machine={profile:'native-cam',nodes:[{id:group,world_position:[0,0,0],world_rotation:[[1,0,0],[0,1,0],[0,0,1]]}]};
test('real OP10 native parameters produce the Ø60 x 120 stock at Z137',()=>{
 const stock=nativeStockPreview(machine,data);assert.equal(stock.length,1);assert.equal(stock[0].diameter,60);assert.equal(stock[0].length,120);assert.deepEqual(stock[0].position,[0,0,137]);assert.equal(stock[0].source,'native_parameter_cylinder');
});
test('native stock follows the actual spindle group without changing source dimensions',()=>{
 const m=structuredClone(machine);m.nodes[0].world_position=[10,20,30];m.nodes[0].world_rotation=[[1,0,0],[0,0,-1],[0,1,0]];
 const stock=nativeStockPreview(m,data)[0];assert.deepEqual(stock.position,[10,-117,30]);assert.deepEqual(stock.basis[2],[0,-1,0]);assert.equal(stock.length,120);
});
test('stale, ambiguous, unsupported and dimensionally inconsistent definitions are omitted',()=>{
 for(const change of [d=>d.native_setup.cam_document_id='stale',d=>d.trajectories.motion_frames.source_state_preserved=false,d=>d.native_setup.parts[0].parameters.find(p=>p.name.endsWith('.InitialStockForm')).value='User',d=>d.native_setup.parts[0].parameters.find(p=>p.name.endsWith('.InitialStockCylinderDiameter')).value='0.06m',d=>d.native_setup.parts[0].parameters.find(p=>p.name.endsWith('.InitialStockCylinderLength')).value='119mm',d=>d.trajectories.motion_frames.origins[0].frame.z=[1,0,0]]){const copy=structuredClone(data);change(copy);assert.equal(nativeStockPreview(machine,copy).length,0);}
});

test('native CAM loading and cleared project data never dereference null',()=>{
 const machine={profile:'native-cam'};
 for(const data of [null,undefined,{}, {cam_document_id:''}, {native_setup:{}}, {cam_document_id:'cam',native_setup:{cam_document_id:'cam'}}, {cam_document_id:'cam',native_setup:{cam_document_id:'cam'},trajectories:null}, {cam_document_id:'cam',native_setup:{cam_document_id:'cam'},trajectories:{motion_frames:null}}]){
  assert.deepEqual(nativeStockPreview(machine,data),[]);
 }
});

test('a measured block stock keeps its size and follows the table',()=>{
 const cam='cam',part='cam#1';
 const box={status:'native_shape_measured',axis_aligned_block:true,cam_document_id:cam,part_key:part,bounds_mm:[[0,0,0],[80,12,40]]};
 const block=(boxes=[box])=>({cam_document_id:cam,native_setup:{cam_document_id:cam,parts:[{native_key:part,parameters:[],initial_stock_boxes:boxes}]},trajectories:{motion_frames:{cam_document_id:cam,source_state_preserved:true,origins:[{part,group:'table'}]}}});
 const m={profile:'native-cam',nodes:[{id:'table',world_position:[5,0,0],world_rotation:[[0,-1,0],[1,0,0],[0,0,1]]}]};
 const [stock]=nativeStockPreview(m,block());
 assert.deepEqual(stock.size,[80,12,40]);assert.deepEqual(stock.position,[-1,40,20]);assert.deepEqual(stock.basis[0],[0,1,0]);assert.equal(stock.source,'native_shape_block');
 for(const change of [{axis_aligned_block:false},{status:'unavailable'},{cam_document_id:'older'},{part_key:'cam#2'},{bounds_mm:[[0,0,0],[80,0,40]]}])assert.deepEqual(nativeStockPreview(m,block([{...box,...change}])),[]);
 assert.deepEqual(nativeStockPreview(m,block([box,box])),[]);
});
