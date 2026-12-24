import {strict as assert} from 'node:assert';
import {test} from 'node:test';
import {cameraUpAxis,cameraPreset,visibleNodeIds,cameraClipPlanes,faceCameraFrame} from './viewportFrame.mjs';
test('native Y-up keeps spindle Z horizontal in front view',()=>{const f=cameraPreset(cameraUpAxis('auto','native-cam'),'front');assert.deepEqual(f.up,[0,1,0]);assert.equal(f.direction[2],0);assert.equal(f.up[2],0);assert.equal(cameraUpAxis('auto','mill-xyz'),'z');assert.equal(cameraUpAxis('z','native-cam'),'z');});
test('every fixed view has a nonparallel camera up vector',()=>{for(const axis of ['x','y','z'])for(const view of ['iso','front','side','top']){const f=cameraPreset(axis,view),[a,b,c]=f.direction,[x,y,z]=f.up;assert.ok(Math.hypot(b*z-c*y,c*x-a*z,a*y-b*x)>0,axis+' '+view);}});
test('whole-machine framing excludes hidden CAM source library; isolate can inspect its source',()=>{const nodes=[{id:'root',parent:null},{id:'machine',parent:'root'},{id:'library',parent:null,hidden:true},{id:'tool',parent:'library'}];assert.deepEqual(visibleNodeIds(nodes,false,'machine'),['root','machine']);assert.deepEqual(visibleNodeIds(nodes,true,'tool'),['tool']);});

test('zooming into a whole machine does not retain the distant Fit near plane',()=>{
 const r=1500;for(const d of [6000,1500,100,1,0]){const clip=cameraClipPlanes(r,d);assert.ok(clip.near<=0.15);assert.ok(clip.near>0);assert.ok(clip.far>d+r);}
 assert.ok(cameraClipPlanes(r,1).near<cameraClipPlanes(r,6000).near);
});
test('zooming far out keeps all geometry within the far plane',()=>{
 for(const r of [.01,10,1500,100000])for(const d of [r/1000,r,r*100]){const c=cameraClipPlanes(r,d);assert.ok(c.near<Math.max(.00002,r/100));assert.ok(c.far>d+r);assert.ok(c.far>c.near);}
});

test('CTX default view faces the open work area with Y up',()=>{const f=cameraPreset(cameraUpAxis('auto','ctx400'),'iso','ctx400');assert.deepEqual(f.up,[0,1,0]);assert.ok(f.direction[0]<0);assert.ok(f.direction[1]>0);});

test('face alignment removes camera roll and keeps the machine horizon upright',()=>{
 for(const axis of ['x','y','z'])for(const normal of [[1,2,3],[-1,-2,-3],[1,0,0],[0,1,0],[0,0,1]]){
  const f=faceCameraFrame(normal,axis);assert.ok(Math.abs(Math.hypot(...f.direction)-1)<1e-10);assert.ok(Math.abs(Math.hypot(...f.up)-1)<1e-10);
  assert.ok(Math.abs(f.direction.reduce((sum,v,i)=>sum+v*f.up[i],0))<1e-10);
  const preferred=cameraPreset(axis,'front').up;assert.ok(f.up.reduce((sum,v,i)=>sum+v*preferred[i],0)>-1e-10);
 }
 assert.deepEqual(faceCameraFrame([0,0,1],'z').up,[0,1,0]);
 assert.deepEqual(faceCameraFrame([0,1,0],'y').up,[0,0,-1]);
 assert.throws(()=>faceCameraFrame([0,0,0],'z'),/normal/);
});
