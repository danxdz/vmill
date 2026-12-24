import test from 'node:test';import assert from 'node:assert/strict';import {decodeStockPacket} from '../apps/desktop/src/workbenches/simulation/stockPacket.mjs';
function packet(){const b=new ArrayBuffer(80+48),d=new DataView(b);[0x5653544b,1,9,3].forEach((v,i)=>d.setUint32(i*4,v,true));[8,7.123456789,2,.01,1234,1.5,2.5,NaN].forEach((v,i)=>d.setFloat64(16+i*8,v,true));new Float32Array(b,80,9).set([0,0,0,1,0,0,0,1,0]);new Uint32Array(b,116,3).set([0,1,2]);return b;}
test('native stock packet preserves f64 metadata and zero-copy mesh views',()=>{const b=packet(),m=decodeStockPacket(b);assert.equal(m.after,7.123456789);assert.equal(m.cell,.01);assert.equal(m.source_path_tolerance_mm,null);assert.equal(m.positions.buffer,b);assert.equal(m.indices.buffer,b);assert.deepEqual([...m.indices],[0,1,2]);});
test('invalid or truncated stock data fails explicitly',()=>{assert.throws(()=>decodeStockPacket(new ArrayBuffer(3)));const b=packet();new DataView(b).setUint32(8,999,true);assert.throws(()=>decodeStockPacket(b),/Truncated/);});

function delta(tiles,total=2,time=1){
 const size=80+tiles.reduce((n,t)=>n+16+4*(t.positions.length+t.indices.length),0),b=new ArrayBuffer(size),d=new DataView(b);
 [0x5653544b,2,tiles.length,total].forEach((v,i)=>d.setUint32(i*4,v,true));[8,7,time,.01,1234,1,2,.001].forEach((v,i)=>d.setFloat64(16+i*8,v,true));
 let offset=80;for(const t of tiles){[t.id,t.positions.length,t.indices.length,0].forEach((v,i)=>d.setUint32(offset+i*4,v,true));offset+=16;new Float32Array(b,offset,t.positions.length).set(t.positions);offset+=t.positions.length*4;new Uint32Array(b,offset,t.indices.length).set(t.indices);offset+=t.indices.length*4;}return b;
}
const triangle=id=>({id,positions:[0,0,0,1,0,0,0,1,0],indices:[0,1,2]});
test('tile deltas retain unchanged tile identity and replace removed geometry',()=>{
 const first=decodeStockPacket(delta([triangle(0),triangle(1)]));
 const next=decodeStockPacket(delta([{id:1,positions:[],indices:[]}],2,2),first);
 assert.equal(next.tiles[0],first.tiles[0]);assert.notEqual(next.tiles[1],first.tiles[1]);assert.equal(next.tiles[1].indices.length,0);assert.equal(next.changed_tiles,1);assert.equal(next.source_path_tolerance_mm,.001);
 const same=decodeStockPacket(delta([],2,3),next);assert.equal(same.tiles[0],next.tiles[0]);assert.equal(same.tiles[1],next.tiles[1]);assert.equal(same.transfer_bytes,80);
});
test('delta validation rejects missing baselines, duplicate identities and invalid indices',()=>{
 assert.throws(()=>decodeStockPacket(delta([triangle(1)])),/Initial/);
 assert.throws(()=>decodeStockPacket(delta([triangle(0),triangle(0)])),/identity/);
 assert.throws(()=>decodeStockPacket(delta([{...triangle(0),indices:[0,1,99]},triangle(1)])),/index/);
 const first=decodeStockPacket(delta([triangle(0),triangle(1)]));assert.throws(()=>decodeStockPacket(delta([],3),first),/mismatch/);
});

import {stockTileBatches,mergeStockTiles} from '../apps/desktop/src/workbenches/simulation/stockTiles.mjs';
test('fine stock grids retain unchanged render regions and bound draw calls',()=>{
 const tiles=Array.from({length:11750},(_,id)=>({...triangle(id),positions:new Float32Array(triangle(id).positions),indices:new Uint32Array([0,1,2])}));
 const first=stockTileBatches(tiles);assert.ok(first.length<=128);
 const updated=[...tiles];updated[15]={id:15,positions:new Float32Array(0),indices:new Uint32Array(0)};
 const next=stockTileBatches(updated,first);assert.notEqual(first[0],next[0]);assert.equal(first[1],next[1]);
 const merged=mergeStockTiles([tiles[0],updated[15],tiles[1]]);assert.deepEqual([...merged.indices],[0,1,2,3,4,5]);assert.equal(merged.positions.length,18);
});

test('retained tiles do not pin entire historical transport packets',()=>{
 const baseline=delta([triangle(0),triangle(1)]),first=decodeStockPacket(baseline);
 const update=delta([triangle(1)],2,2),next=decodeStockPacket(update,first);
 assert.equal(next.tiles[0],first.tiles[0]);
 const buffers=new Set(next.tiles.map(t=>t.positions.buffer));
 assert.equal([...buffers].reduce((n,b)=>n+b.byteLength,0),96);
 for(const t of next.tiles){assert.equal(t.positions.buffer,t.indices.buffer);assert.notEqual(t.positions.buffer,baseline);assert.notEqual(t.positions.buffer,update);}
});

test('Boolean surface normals survive stock batching without smoothing sharp rims',()=>{
 const t={...triangle(0),positions:new Float32Array(triangle(0).positions),indices:new Uint32Array([0,1,2]),normals:new Float32Array([0,0,1,0,0,1,0,0,1])};
 const merged=mergeStockTiles([t,{...t,id:1}]);assert.deepEqual([...merged.normals],[...t.normals,...t.normals]);
 assert.equal(mergeStockTiles([t,{...triangle(1),positions:new Float32Array(triangle(1).positions),indices:new Uint32Array([0,1,2])}]).normals,undefined);
});

test('single live render regions reuse transport buffers without allocating copies',()=>{
 const t={id:0,positions:new Float32Array([0,0,0,1,0,0,0,1,0]),indices:new Uint32Array([0,1,2]),normals:new Float32Array([0,0,1,0,0,1,0,0,1])};
 const merged=mergeStockTiles([t]);assert.equal(merged.positions,t.positions);assert.equal(merged.indices,t.indices);assert.equal(merged.normals,t.normals);
});

function compactQuad(){const b=new ArrayBuffer(96+48),d=new DataView(b);[0x5653544b,3,1,1].forEach((v,i)=>d.setUint32(i*4,v,true));[8,7,1,.05,100,1,2,NaN].forEach((v,i)=>d.setFloat64(16+i*8,v,true));[0,12,6,1].forEach((v,i)=>d.setUint32(80+i*4,v,true));new Float32Array(b,96,12).set([0,0,0,1,0,0,1,1,0,0,1,0]);return b;}
test('compact quad packets reconstruct identical indices and own their buffers',()=>{
 const b=compactQuad(),m=decodeStockPacket(b),t=m.tiles[0];assert.deepEqual([...t.indices],[0,1,2,0,2,3]);assert.equal(t.positions.length,12);assert.notEqual(t.positions.buffer,b);assert.equal(m.transfer_bytes,144);
 const empty=delta([],1,2);new DataView(empty).setUint32(4,3,true);new DataView(empty).setFloat64(40,.05,true);const next=decodeStockPacket(empty,m);assert.equal(next.tiles[0],t);
});
test('compact protocol rejects malformed quad counts, flags and truncation',()=>{
 const b=compactQuad();new DataView(b).setUint32(88,3,true);assert.throws(()=>decodeStockPacket(b),/quad/);
 const flags=compactQuad();new DataView(flags).setUint32(92,2,true);assert.throws(()=>decodeStockPacket(flags),/flags/);
 assert.throws(()=>decodeStockPacket(compactQuad().slice(0,140)),/Truncated/);
});
