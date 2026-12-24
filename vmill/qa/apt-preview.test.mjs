import test from 'node:test';
import assert from 'node:assert/strict';
import {aptPreview} from '../apps/desktop/src/shared/aptPreview.mjs';
const origin={origin_number:1},p=(position,frame=origin)=>({part_position:position,layout:'part_zxy',origin:frame});
const move=(a,b,extra={})=>({kind:'position',tool:{station:4},origin,detail:{from:a,to:b,mode:'feed'},...extra});
const report=events=>({source_verified:true,files:[{events}]});
test('only explicit decoded segments are shown, preserving rapid mode and tool identities',()=>{
 const r=aptPreview(report([move(p([0,0,0]),p([1,0,0])),move(p([1,0,0]),p([2,0,0]),{tool:{station:8},detail:{from:p([1,0,0]),to:p([2,0,0]),mode:'rapid'}})]));
 assert.equal(r.segments.length,2);assert.equal(r.segments[1].mode,'rapid');assert.deepEqual(r.tools,[4,8]);
 assert.equal(aptPreview(report([move(p([0,0,0]),p([1,0,0]))]),{tool:'8'}).segments.length,0);
});
test('frame changes, invalid and unknown coordinates never invent connecting segments',()=>{
 const r=aptPreview(report([move(p([0,0,0]),p([1,0,0],{origin_number:2})),move(null,p([2,0,0])),move(p([0,0,0]),p([NaN,0,0])),move(p([0,0,0]),{position:[3,0,0],part_position:null})]));assert.equal(r.segments.length,0);
});
test('arc endpoints and cycle surfaces are markers, without chords or cycle expansion',()=>{
 const r=aptPreview(report([{kind:'implicit_arc',origin,detail:{start:p([1,0,0]),geometry:{endpoint_part_xyz:[0,0,1]}}},{kind:'cycle_location',origin,detail:{to:p([0,0,5])}}]));assert.equal(r.segments.length,0);assert.equal(r.markers.length,2);assert.equal(r.unresolved,2);
});
test('preview respects file, frame, tool and source-record boundaries',()=>{
 const a=move(p([0,0,0]),p([1,0,0])),b=move(p([1,0,0]),p([2,0,0]));
 const r=report([a,b]);r.files.push({events:[move(p([10,0,0]),p([11,0,0]))]});
 assert.equal(aptPreview(r,{cursor:0}).segments.length,1);assert.deepEqual(aptPreview(r,{file:1}).segments[0].to,[11,0,0]);assert.equal(aptPreview({...r,source_verified:false}).segments.length,0);
});
