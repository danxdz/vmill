const assert=require('node:assert/strict'),c=require('../Documentation/CuttingRoles.js');
// Closed 1mm tetrahedron; no proprietary tool geometry needed for this test.
const v=[0,0,0,1,0,0,0,1,0,0,0,1],f=[0,2,1,0,1,3,1,2,3,2,0,3],b=[[0,0,0],[1,1,1]],s=c.meshSignature(v,f,b);
assert(Math.abs(s.volume_mm3-1/6)<1e-10);assert.equal(c.meshSignature(v,f.slice(0,9),b),null);
const shape={native_key:'tool-A#32',scope:'source_document_mm',role:'cutting_shape',bounds_mm:b,volume_mm3:1/6};
const ev={schema:'tsm-native-cutting/1',units:'mm',source_document_id:'tool-A',shape_candidates:[shape]};
assert.equal(c.classify(ev,'tool-A',[s])[0].role,'cutting_shape');assert.deepEqual(c.classify(ev,'tool-B',[s]),[null]);assert.deepEqual(c.classify(ev,'tool-A',[s,s]),[null,null]);assert.deepEqual(c.classify(null,'tool-A',[s]),[null]);
assert.deepEqual(c.classify({...ev,shape_candidates:[{...shape,role:'cutting_profile'}]},'tool-A',[s]),[null]);
assert.deepEqual(c.classify({...ev,shape_candidates:[shape,{...shape,native_key:'tool-A#33'}]},'tool-A',[s]),[null]);
assert.deepEqual(c.classify({...ev,shape_candidates:[{...shape,volume_mm3:2}]},'tool-A',[s]),[null]);
assert.deepEqual(c.classify({...ev,shape_candidates:[shape,{...shape,role:'holder'}]},'tool-A',[s]),[null]);
console.log('PASS native signature matching; gray fallback, open mesh, revision, ambiguity, conflict, profile-only and volume rejection');
