import test from 'node:test';import assert from 'node:assert/strict';
import {planeFrame,selectedPlane,copyFaceOutline} from './faceSketch.mjs';import {bodyGeometry} from './parametricGeometry.mjs';import {surfaceRef} from './viewportPicking.mjs';
const node={body:{kind:'box',size:[10,20,30],center:[3,4,5],rotation_deg:[0,0,0]}};
test('plane basis is orthonormal and rejects zero normals',()=>{const p=planeFrame([1,2,3],[0,0,1]);assert.deepEqual(p.u,[1,0,0]);assert.deepEqual(p.v,[0,1,0]);assert.throws(()=>planeFrame([0,0,0],[0,0,0]));});
test('primitive selected face decodes its plane and copies closed outer rectangle',()=>{const g=bodyGeometry(node.body);try{const p=selectedPlane(node,undefined,surfaceRef(g,0,0));const outline=copyFaceOutline(node,undefined,p);assert.equal(outline.length,4);const area=Math.abs(outline.reduce((s,a,i)=>{const b=outline[(i+1)%outline.length];return s+a[0]*b[1]-b[0]*a[1]},0))/2;assert.equal(area,600);}finally{g.dispose();}});
test('native curved faces cannot start planar sketches',()=>{assert.throws(()=>selectedPlane({}, {faces:[{id:'F1',kind:'cylinder',direction:[0,0,1]}]}, 'F1'));});
