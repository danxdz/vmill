import assert from 'node:assert/strict';
import {test} from 'node:test';
import {millingScenePath,placementOf} from '../apps/desktop/src/shared/millingPath.mjs';
const segment=(operation,x,mode='feed')=>({from:[x,0,0],to:[x+1,0,0],mode,operation});
const data=()=>({milling_path:{group:'part',operations:['Face','Side'],segments:[segment(0,0),segment(0,1,'rapid'),segment(1,5)]}});
test('the complete path shows until an operation plays',()=>{
 const all=millingScenePath(data());
 assert.equal(all.segments.length,3);assert.equal(all.group,'part');assert.equal(all.reason,'');
 assert.deepEqual(millingScenePath(data(),'Side').segments.map(s=>s.from[0]),[5]);
 assert.equal(millingScenePath(data(),'TopSolid toolpath').segments.length,3);
});
test('a CAM without a verified milling path draws nothing',()=>{
 assert.equal(millingScenePath(null),null);assert.equal(millingScenePath({milling_path:null}),null);
 const broken=data();for(const s of broken.milling_path.segments)s.to=[0,NaN,0];
 const r=millingScenePath(broken);assert.equal(r.segments.length,0);assert.equal(r.unresolved,3);assert.ok(r.reason);
});
test('the path follows the component that carries the part',()=>{
 const nodes=[{id:'part',world_rotation:[[0,-1,0],[1,0,0],[0,0,1]],world_position:[10,20,30]}];
 assert.deepEqual(placementOf(nodes,'part'),[0,-1,0,10,1,0,0,20,0,0,1,30,0,0,0,1]);
 assert.equal(placementOf(nodes,'other'),null);assert.equal(placementOf(nodes,undefined),null);
});
