import test from 'node:test';
import assert from 'node:assert/strict';
import {sceneCoordinates,pointInFrame} from '../apps/desktop/src/shared/sceneCoordinates.mjs';
import {readFileSync} from 'node:fs';
const identity=[[1,0,0],[0,1,0],[0,0,1]];
const node=(id,parent=null)=>({id,parent,world_position:[0,0,0],world_rotation:identity});
const evidence=JSON.parse(readFileSync(new URL('./op10-motion-frames.json',import.meta.url),'utf8').replace(/^\uFEFF/,''));
const group=evidence.origins[0].group;
const snapshot={profile:'native-cam',nodes:[node('root'),node(group,'root'),node('cam-source-library')],tips:[]};
test('OP10 native part origin is displayed at its exact imported frame',()=>{
 const frames=sceneCoordinates(snapshot,evidence);assert.equal(frames.length,2);assert.equal(frames[0].kind,'machine');assert.equal(frames[1].kind,'part');assert.ok(Math.abs(frames[1].origin[2]-195.25)<1e-6);assert.deepEqual(frames[1].basis,identity);
});
test('part frame follows its actual rigid group under translation and spindle rotation',()=>{
 const machine=structuredClone(snapshot),n=machine.nodes[1];n.world_position=[10,20,30];n.world_rotation=[[0,-1,0],[1,0,0],[0,0,1]];
 const frame=sceneCoordinates(machine,evidence)[1];assert.ok(Math.abs(frame.origin[2]-225.25)<1e-6);assert.deepEqual(frame.basis[0],[0,1,0]);
 const tip=[frame.origin[0],frame.origin[1]+5,frame.origin[2]+2];const local=pointInFrame(tip,frame);assert.ok(Math.abs(local[0]-5)<1e-6);assert.ok(Math.abs(local[1])<1e-6);assert.ok(Math.abs(local[2]-2)<1e-6);
});
test('stale, disconnected, modified or reflected native origins are not drawn',()=>{
 for(const change of [e=>e.cam_document_id='different',e=>e.origins[0].group='missing',e=>e.source_state_preserved=false,e=>e.origins[0].frame.x=[-1,0,0],e=>e.origins[0].frame.origin_mm=[NaN,0,0]]){const e=structuredClone(evidence);change(e);assert.equal(sceneCoordinates(snapshot,e).length,1);}
 assert.equal(pointInFrame([0,0,0],{origin:[0,0,0],basis:[]}),null);
});
test('ordinary machines use the actual workpiece component frame, not an inferred controller offset',()=>{
 const part=node('workpiece','base');part.world_position=[20,0,50];const frames=sceneCoordinates({profile:'ctx400',nodes:[node('base'),part]});assert.deepEqual(frames[1].origin,[20,0,50]);assert.match(frames[1].label,/component/);
});
