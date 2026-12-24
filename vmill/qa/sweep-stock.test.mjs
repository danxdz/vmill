import test from 'node:test';import assert from 'node:assert/strict';import {fileURLToPath} from 'node:url';
import Factory from '../apps/desktop/src/vendor/manifold/manifold.js';import {SweepStock} from '../apps/desktop/src/workbenches/simulation/sweepCore.mjs';
const api=await Factory({locateFile:()=>fileURLToPath(new URL('../apps/desktop/src/vendor/manifold/manifold.wasm',import.meta.url))});api.setup();
const spec={size:[30,30,10],center:[0,0,-5]};
const line={start_time:1,end_time:3,start:[-10,0,-5],end:[10,0,-5],tool:1,radius:2,cut_length:10,arc:null};
test('growing straight sweep agrees with capsule volume and final seek partition',()=>{
 const s=new SweepStock(api,spec,[line],.01);try{
  const blank=s.seek(.5);assert.equal(blank.before,blank.after);
  const partial=s.seek(2);assert.ok(partial.after<9000);assert.ok(partial.after>8500);
  const result=s.seek(3,Infinity),removed=result.before-result.after,expected=(20*4+Math.PI*4)*5;
  assert.ok(Math.abs(removed-expected)<1,`${removed} / ${expected}`);
  assert.ok(result.normals.every(Number.isFinite));assert.equal(result.normals.length,result.positions.length);
  s.seek(1.4);s.seek(2.4);const again=s.seek(3,Infinity);assert.ok(Math.abs(again.after-result.after)<1e-7);
 }finally{s.dispose();}
});
test('arc preserves its centre island instead of subtracting a convex hull across the arc',()=>{
 const p={...line,start:[5,0,-5],end:[5,0,-5],arc:{center:[0,0],sweep:Math.PI*2}};
 const s=new SweepStock(api,spec,[p],.025);try{
  const result=s.seek(3,Infinity),expected=Math.PI*((5+2)**2-(5-2)**2)*5;
  assert.ok(Math.abs(result.before-result.after-expected)<12);
  assert.ok(result.indices.length<30000);assert.ok(result.reached);
 }finally{s.dispose();}
});
test('helical and sloped finite sweeps are invariant to refresh and rewind',()=>{
 const path=[{...line,start:[4,0,-1],end:[4,0,-7],cut_length:2,arc:{center:[0,0],sweep:Math.PI*2}},{...line,start_time:4,end_time:6,start:[-10,-6,-2],end:[10,-6,-7],cut_length:2}];
 const s=new SweepStock(api,spec,path,.025);try{
  const direct=s.seek(6,Infinity);s.seek(0);
  for(let t=.25;t<6;t+=.25)s.seek(t,Infinity);const stepped=s.seek(6,Infinity);
  assert.ok(Math.abs(direct.after-stepped.after)<1e-6);assert.ok(stepped.after>0&&stepped.after<9000);
 }finally{s.dispose();}
});
test('tool changes and time gaps cannot create connecting cuts; invalid geometry rejected',()=>{
 const path=[{...line,end:[-8,0,-5]},{...line,start_time:5,end_time:6,start:[8,0,-5],end:[10,0,-5],tool:2}];
 const s=new SweepStock(api,spec,path);try{const a=s.seek(3,Infinity),gap=s.seek(4,Infinity);assert.equal(a.after,gap.after);}finally{s.dispose();}
 assert.throws(()=>new SweepStock(api,spec,[{...line,radius:NaN}]),/Invalid/);
 assert.throws(()=>new SweepStock(api,spec,[{...line,arc:{center:[0,0],sweep:1}}]),/endpoint/);
});
test('representative face, helix and pocket sweep streaming benchmark',()=>{
 let t=0;const path=[];const add=(start,end,arc=null)=>{path.push({...line,start_time:t,end_time:t+1,start,end,radius:6,cut_length:30,arc});t++;};
 for(let i=0;i<7;i++)add([i%2?46:-46,-30+i*10,-8],[i%2?-46:46,-30+i*10,-8]);
 for(let i=0;i<7;i++)add([4,0,-8-i*2],[4,0,-10-i*2],{center:[0,0],sweep:2*Math.PI});
 for(const radius of [8,12,16])add([radius,0,-14],[radius,0,-14],{center:[0,0],sweep:2*Math.PI});
 const s=new SweepStock(api,{size:[80,60,20],center:[0,0,-10]},path,.025);const started=performance.now();let max=0,result;
 try{for(let time=.2;time<=t+.001;time+=.2){const a=performance.now();do{result=s.seek(Math.min(time,t),20);}while(!result.reached);max=Math.max(max,performance.now()-a);}
  console.log(JSON.stringify({sweep_benchmark:{updates:Math.round(t/.2),total_ms:performance.now()-started,max_update_ms:max,triangles:result.indices.length/3,removed:result.before-result.after}}));assert.ok(result.after>0&&result.after<result.before);
 }finally{s.dispose();}
});
