import test from 'node:test';import assert from 'node:assert/strict';
import {StockFrameBuffer} from '../apps/desktop/src/workbenches/simulation/stockFrameBuffer.mjs';
const source={samples:[],primitives:[]},spec={size:[2,2,2],center:[0,0,0]};
function packet(time){const b=new ArrayBuffer(96+48),d=new DataView(b);[0x5653544b,3,1,1].forEach((v,i)=>d.setUint32(i*4,v,true));[8,7,time,.05,100,1,2,NaN].forEach((v,i)=>d.setFloat64(16+i*8,v,true));[0,12,6,1].forEach((v,i)=>d.setUint32(80+i*4,v,true));new Float32Array(b,96,12).set([0,0,time,1,0,time,1,1,time,0,1,time]);return b;}
function harness(){const calls=[];let active=0,maximum=0;const invoke=async(command,args)=>{calls.push({command,args});if(command==='stock_seek'){active++;maximum=Math.max(maximum,active);await new Promise(r=>setImmediate(r));active--;return packet(args.time);}};return {calls,buffer:new StockFrameBuffer(invoke,spec,.05,source),maximum:()=>maximum};}
test('look-ahead computes serially while returning exactly the requested display timestamp',async()=>{
 const h=harness();try{const first=await h.buffer.next(0,2,1);assert.equal(first.time,1/30);const positions=[...first.tiles[0].positions];await new Promise(r=>setTimeout(r,15));assert.ok(h.calls.filter(c=>c.command==='stock_seek').length>1);assert.deepEqual([...first.tiles[0].positions],positions);const second=await h.buffer.next(first.time,2,1);assert.equal(second.time,2/30);assert.equal(h.maximum(),1);assert.ok(h.calls.every(c=>c.args.lane==='playback'));}finally{h.buffer.dispose();}
});
test('rate changes, rewind and end clamping discard obsolete planned frames',async()=>{
 const h=harness();try{const a=await h.buffer.next(0,1,1);const b=await h.buffer.next(a.time,1,10);assert.ok(Math.abs(b.time-(a.time+10/30))<1e-10);const rewind=await h.buffer.exact(.01);assert.equal(rewind.time,.01);const end=await h.buffer.next(.01,.02,100);assert.equal(end.time,.02);}finally{h.buffer.dispose();}
});
test('disposing in-flight work rejects it and cancels only the playback lane',async()=>{
 const h=harness();const work=h.buffer.next(0,1,1);h.buffer.dispose();await assert.rejects(work,/superseded/);assert.ok(h.calls.some(c=>c.command==='stock_cancel'&&c.args.lane==='playback'));assert.ok(!h.calls.some(c=>c.args.lane==='live'||c.args.lane==='result'));
});
