import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {initPocketEngine} from './pocketBoolean.mjs';
import {CollisionScene,pairKey} from './collisionGeometry.mjs';
await initPocketEngine(await readFile(new URL('../vendor/manifold/manifold.wasm',import.meta.url)));
const layout={radius:30,axial:50,phase_deg:0,body_radius:50,body_depth:100,station_width:20,orientation:'axial',radial_radius:null,radial_axial:0,station_overrides:{},pocket_cut:true,pocket_diameter:30,pocket_depth:70};
const body=(size=[10,10,10])=>({kind:'box',size,center:[0,0,0],rotation_deg:[0,0,0],count:8,layout});
function node(id,x=0,parent=null,axis=null,shape=body()) {return {id,parent,axis,body:shape,position:[0,0,0],rotation_deg:[0,0,0],world_position:[x,0,0],world_rotation:[[1,0,0],[0,1,0],[0,0,1]],hidden:false};}
function machine(nodes){return {nodes,axes:[],fixed_mates:[],turret_layout:layout,turret_count:8};}
function run(nodes,options={includeFixed:true},assets={}){const scene=new CollisionScene();try{return scene.check(machine(nodes),assets,options);}finally{scene.dispose();}}
test('closed solids detect overlap with actual intersection volume',()=>{const r=run([node('a'),node('b',8)]);assert.equal(r.collisions.length,1);assert.ok(Math.abs(r.collisions[0].volume-200)<1e-5);});
test('containment is interference even without triangle crossings',()=>{const r=run([node('outer',0,null,null,body([20,20,20])),node('inner')]);assert.equal(r.collisions.length,1);assert.ok(Math.abs(r.collisions[0].volume-1000)<1e-5);});
test('separation and touching faces do not trigger volume alarms',()=>{for(const x of [10,20])assert.equal(run([node('a'),node('b',x)]).collisions.length,0);});
test('bounding-box candidates alone are not reported as collisions',()=>{
 const a=node('a',0,null,null,body([20,2,2])),b=node('b',0,null,null,body([20,2,2]));const c=Math.SQRT1_2;
 a.world_rotation=b.world_rotation=[[c,-c,0],[c,c,0],[0,0,1]];b.world_position=[-3*c,3*c,0];
 const r=run([a,b]);assert.equal(r.tested,1);assert.equal(r.collisions.length,0);
});
test('hidden physical geometry remains included',()=>{const b=node('b',8);b.hidden=true;assert.equal(run([node('a'),b]).collisions.length,1);});
test('tools waiting for the spindle are not there yet',()=>{const used=node('spindle-tool:1:1',8),waiting=node('spindle-tool:2:1',8);waiting.hidden=true;assert.deepEqual(run([node('a'),used,waiting]).collisions.map(v=>v.key),[pairKey('a',used.id)]);});
test('unmounted CAM source library and marker-only pockets are excluded',()=>{const library=node('cam-source-library',0,null,null,null),source=node('source',0,library.id),pocket=node('station-1',0,null,null,null);const r=run([node('a'),library,source,pocket]);assert.equal(r.collisions.length,0);assert.equal(r.solids,1);});
test('fixed groups are filtered but distinct kinematic branches are checked',()=>{
 assert.equal(run([node('a'),node('b',8)],{}).collisions.length,0);
 assert.equal(run([node('a'),node('b',8,null,'X')],{}).collisions.length,1);
 assert.equal(run([node('a',0,null,'X'),node('b',8,'a')],{}).collisions.length,0);
});
test('ignored contacts are symmetric and do not hide other pairs',()=>{const r=run([node('a'),node('b',8),node('c',-8)],{includeFixed:true,ignored:[pairKey('b','a')]});assert.deepEqual(r.collisions.map(v=>v.key),[pairKey('a','c')]);});
test('missing and non-closed meshes are reported as unchecked',()=>{
 const asset={faces:[{positions:[[0,0,0],[1,0,0],[0,1,0]],indices:[0,1,2]}]};
 const r=run([node('placeholder',0,null,null,null),node('open',0,null,null,null)],{includeFixed:true},{open:asset});
 assert.equal(r.solids,0);assert.equal(r.skipped.length,2);assert.match(r.skipped[1].reason,/Non-closed|invalid|Not manifold/i);
});
test('actual pocket voids allow insertion without a false solid-body alarm',()=>{
 const turret=node('t',0,null,null,{...body([100,100,100]),kind:'turret'}),pin=node('pin',0,null,null,body([8,8,30]));pin.world_position=[0,30,30];
 assert.equal(run([turret,pin]).collisions.length,0);pin.world_position=[0,30,-15];assert.equal(run([turret,pin]).collisions.length,1);
});
test('cached geometry follows new world poses and refreshes after body edits',()=>{
 const scene=new CollisionScene(),a=node('a'),b=node('b',30);try{
 assert.equal(scene.check(machine([a,b]),{},{includeFixed:true}).collisions.length,0);
 b.world_position=[8,0,0];assert.equal(scene.check(machine([a,b]),{},{includeFixed:true}).collisions.length,1);
 b.body=body([1,1,1]);assert.equal(scene.check(machine([a,b]),{},{includeFixed:true}).collisions.length,0);
 }finally{scene.dispose();}
});
test('free connections remain eligible even without a separate machine axis',()=>{
 const a=node('a'),b=node('b',8,'a'),m=machine([a,b]);m.fixed_mates=[{child:'b',relation:'planar'}];const scene=new CollisionScene();try{assert.equal(scene.check(m).collisions.length,1);}finally{scene.dispose();}
});

test('unchanged pair intersections are reused but movement and geometry edits invalidate them',()=>{
 const scene=new CollisionScene(),a=node('a'),b=node('b',8),m=machine([a,b]);
 try{
 const first=scene.check(m,{}, {includeFixed:true});assert.equal(first.reused,0);assert.equal(first.collisions.length,1);
 const repeat=scene.check(structuredClone(m),{}, {includeFixed:true});assert.equal(repeat.reused,1);assert.deepEqual(repeat.collisions,first.collisions);
 b.world_position[0]=9;const moved=scene.check(m,{}, {includeFixed:true});assert.equal(moved.reused,0);assert.ok(Math.abs(moved.collisions[0].volume-100)<1e-5);
 b.body=body([2,2,2]);const resized=scene.check(m,{}, {includeFixed:true});assert.equal(resized.collisions.length,0);
 scene.dispose();assert.equal(scene.pairs.size,0);
 }finally{scene.dispose();}
});
