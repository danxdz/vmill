const assert=require('node:assert/strict'),crypto=require('node:crypto'),S=require('../Documentation/PartVeo-Render-Adapter.js'),C=require('../Documentation/Step-Cache.js');
for(const size of [0,1,55,56,64,1000,1000000]){const data=crypto.randomBytes(size);assert.equal(C.sha256(data),crypto.createHash('sha256').update(data).digest('hex'));}
assert.deepEqual([...S.outlineIndices(Uint32Array.from([0,1,2,3,4,5,6,7,8]),[{start:0,length:3,opacity:1},{start:3,length:3,opacity:.25},{start:6,length:3,opacity:.6}])],[0,1,2,6,7,8]);
const m={v:Float32Array.from([-1,0,0,1,0,0,1,1,0]),n:Float32Array.from([0,0,1,0,0,1,0,0,1]),f:Uint32Array.from([0,1,2]),ranges:[{start:0,length:3,color:'#ff0000',opacity:.25,native:true}],bounds:[[-1,0,0],[1,1,0]],triangles:1,colored:1};
const enc=a=>Buffer.from(a.buffer,a.byteOffset,a.byteLength).toString('base64'),dec=s=>Uint8Array.from(Buffer.from(s,'base64')).buffer;
assert.deepEqual([...C.unpack(C.pack(m,enc),dec).n],[...m.n]);
const c=S.clipMesh(m,0,0,true);assert.equal(c.triangles,2);assert.equal(c.bounds[0][0],0);assert.equal(c.ranges[0].opacity,.25);assert.equal(c.colored,2);assert.equal(S.clipMesh(m,0,2,true),null);assert.equal(S.clipMesh(m,0,0,false).triangles,1);assert.deepEqual([...m.f],[0,1,2]);
console.log('PASS cache SHA-256, typed geometry, ghost edges, visual section, normals and source preservation');
