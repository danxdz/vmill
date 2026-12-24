import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {aptScenePreview} from '../apps/desktop/src/shared/aptScenePreview.mjs';
const fixture=JSON.parse(readFileSync(new URL('./op10-path-scene-fixture.json',import.meta.url),'utf8'));
const close=(a,b)=>Math.hypot(...a.map((v,i)=>v-b[i]))<1e-6;
test('real CTX APT is placed beside the part with the checked drill endpoint and no doubled origin',()=>{
 const p=aptScenePreview(fixture.machine,fixture.data);
 assert.equal(p.segments.length,111);assert.equal(p.unresolved,9);assert.equal(p.preview_only,true);
 assert.ok(p.markers.some(m=>close(m.point,[0,0,197.75])));
 assert.ok(!p.markers.some(m=>close(m.point,[0,0,393])));
 for(const s of p.segments)assert.equal(fixture.data.apt_mapping.files[s.file].events[s.index].kind,'position');
 assert.equal(p.markers.filter(m=>m.kind==='implicit_arc').length,7);
 assert.equal(p.markers.filter(m=>m.kind==='cycle_location').length,2);
});
test('scene path follows the actual part group under spindle rotation and translation',()=>{
 const {machine,data}=structuredClone(fixture);const group=data.trajectories.motion_frames.origins[0].group;
 const node=machine.nodes.find(n=>n.id===group);node.world_position=[10,20,30];node.world_rotation=[[0,-1,0],[1,0,0],[0,0,1]];
 const a=aptScenePreview(fixture.machine,data),b=aptScenePreview(machine,data);
 assert.equal(a.segments.length,b.segments.length);
 assert.ok(close(b.segments[0].from,[10-a.segments[0].from[1],20+a.segments[0].from[0],30+a.segments[0].from[2]]));
});
test('missing, shifted, stale or ambiguous placement evidence never draws a guessed overlay',()=>{
 for(const alter of [d=>d.trajectories.motion_frames.cam_document_id='old',d=>d.trajectories.native_apt.cam_document_id='old',d=>d.trajectories.native_apt.exporter='unknown',d=>d.native_motion.operations=[],d=>d.trajectories.motion_frames.origins[0].frame.origin_mm[2]+=1,d=>d.trajectories.motion_frames.origins.push(structuredClone(d.trajectories.motion_frames.origins[0]))]){
  const {machine,data}=structuredClone(fixture);alter(data);assert.equal(aptScenePreview(machine,data).segments.length,0);
 }
 for(const data of [null,undefined,{}])assert.equal(aptScenePreview(fixture.machine,data).segments.length,0);
});
test('tool selection and a changed APT origin cannot join unrelated path segments',()=>{
 const only=aptScenePreview(fixture.machine,fixture.data,{tool:'1'});assert.ok(only.segments.length>0);assert.ok(only.segments.every(s=>s.tool===1));
 const {machine,data}=structuredClone(fixture);data.apt_mapping.files[0].events.unshift({kind:'frame',detail:{origin_number:999,declared_offset:[1,2,3]}});
 const path=aptScenePreview(machine,data);assert.equal(path.segments.length,111);
});
