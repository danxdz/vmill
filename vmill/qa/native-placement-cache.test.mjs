import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {nativePlacementKey} from '../apps/desktop/src/shared/nativePlacementKey.mjs';
import {aptScenePreview} from '../apps/desktop/src/shared/aptScenePreview.mjs';
const fixture=JSON.parse(readFileSync(new URL('./op10-path-scene-fixture.json',import.meta.url),'utf8'));
test('tool and slide movement retains native overlay placement while moving the part invalidates it',()=>{
 const {machine,data}=structuredClone(fixture),group=data.trajectories.motion_frames.origins[0].group;
 const key=nativePlacementKey(machine,data);machine.nodes.push({id:'jogged-tool',world_position:[0,0,0],world_rotation:[[1,0,0],[0,1,0],[0,0,1]]});
 for(let n=0;n<100;n++){machine.nodes.at(-1).world_position=[n,n*2,n*3];assert.equal(nativePlacementKey(machine,data),key);}
 const part=machine.nodes.find(n=>n.id===group);part.world_position[0]+=10;assert.notEqual(nativePlacementKey(machine,data),key);
 const shifted=aptScenePreview(machine,data),original=aptScenePreview(fixture.machine,data);assert.ok(Math.abs(shifted.segments[0].from[0]-original.segments[0].from[0]-10)<1e-6);
 const moved=nativePlacementKey(machine,data);part.world_rotation=[[0,-1,0],[1,0,0],[0,0,1]];assert.notEqual(nativePlacementKey(machine,data),moved);
 const rotated=nativePlacementKey(machine,data);machine.nodes=machine.nodes.filter(n=>n.id!==group);assert.notEqual(nativePlacementKey(machine,data),rotated);
});
test('empty and different machine profiles cannot retain a native overlay cache entry',()=>{
 assert.doesNotThrow(()=>nativePlacementKey(null,null));const {machine,data}=structuredClone(fixture),key=nativePlacementKey(machine,data);machine.profile='ctx400';assert.notEqual(nativePlacementKey(machine,data),key);
});
