import test from 'node:test';
import assert from 'node:assert/strict';
import {Color} from 'three';
import {batchedCadGeometry} from './batchedCadGeometry.mjs';
test('CAD batching keeps native vertices, triangle winding, normals and per-face colors in one draw',()=>{
 const faces=[{positions:[[0,0,0],[1,0,0],[0,1,0]],indices:[0,1,2],normals:[[0,0,1],[0,0,1],[0,0,1]],color:'#ff0000'},
 {positions:[[0,0,2],[0,1,2],[1,0,2]],indices:[0,1,2],color:'#0080ff'}];
 const geometry=batchedCadGeometry(faces,f=>f.color);
 assert.deepEqual(Array.from(geometry.index.array),[0,1,2,3,4,5]);assert.equal(geometry.groups.length,0);
 const normals=geometry.getAttribute('normal');assert.equal(normals.getZ(0),1);assert.equal(normals.getZ(3),-1);
 const colors=geometry.getAttribute('color'),blue=new Color('#0080ff');assert.equal(colors.getX(0),1);assert.ok(Math.abs(colors.getY(3)-blue.g)<1e-6);
 assert.equal(geometry.boundingBox.max.z,2);geometry.dispose();
});
