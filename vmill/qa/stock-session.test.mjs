import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import vm from 'node:vm';
const require=createRequire(new URL('../apps/desktop/package.json',import.meta.url));
const ts=require('typescript');
const source=readFileSync(new URL('../apps/desktop/src/workbenches/simulation/useStockRemoval.ts',import.meta.url),'utf8');
const code=ts.transpileModule(source,{compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022}}).outputText;
function harness(){
 const slots=[],effects=[],calls=[];let cursor=0;
 const react={
  useRef(value){const i=cursor++;return slots[i]??=( {current:value});},
  useState(value){const i=cursor++;if(!(i in slots))slots[i]=value;return [slots[i],v=>{slots[i]=v;}];},
  useEffect(fn,deps){const i=cursor++,old=slots[i];if(!old||deps.some((d,j)=>!Object.is(d,old.deps[j]))){effects.push(()=>{old?.cleanup?.();slots[i]={deps,cleanup:fn()};});}}
 };
 const invoke=async(command,args)=>{calls.push({command,args});if(command==='stock_seek')return {time:args.time,cell:currentCell};};
 let currentCell=.1;const exports={};
 vm.runInNewContext(code,{exports,require:name=>name==='react'?react:name==='@tauri-apps/api/core'?{invoke}:name.includes('materialExample')?{materialStock:{cell:.1,size:[1,1,1],center:[0,0,0]}}:{decodeStockPacket:b=>b},Date,Map,Math,JSON,Promise});
 const samples=[{time:0},{time:10}],spec={size:[1,1,1],center:[0,0,0]};
 function render(time,cell=.1,path=samples,lane='live'){currentCell=cell;cursor=0;const result=exports.useStockRemoval(true,path,time,cell,spec,null,lane);while(effects.length)effects.shift()();return result;}
 const settle=()=>new Promise(resolve=>setImmediate(resolve));
 return {calls,render,settle,samples};
}
test('one lane reuses its session and retains the last valid result during refinement',async()=>{
 const h=harness();h.render(3);await h.settle();assert.equal(h.render(3).mesh.time,3);
 h.render(10);await h.settle();assert.equal(h.render(10).mesh.time,10);
 assert.equal(h.calls.filter(c=>c.command==='stock_configure').length,1);
 h.render(2);await h.settle();h.render(10);await h.settle();assert.equal(h.render(10).mesh.time,10);
 assert.equal(h.calls.filter(c=>c.command==='stock_seek').length,3);
 const retained=h.render(10,.01);assert.equal(retained.mesh.cell,.1);assert.equal(retained.pending,true);
 await h.settle();assert.equal(h.render(10,.01).mesh.cell,.01);
 const count=h.calls.filter(c=>c.command==='stock_configure').length;
 h.render(10,.1);await h.settle();assert.equal(h.render(10,.1).mesh.cell,.1);
 assert.equal(h.calls.filter(c=>c.command==='stock_configure').length,count);
 const changed=[...h.samples];h.render(10,.1,changed);await h.settle();
 assert.equal(h.calls.filter(c=>c.command==='stock_configure').length,count+1);
});

test('result commands carry their lane through configure, seek and cancellation',async()=>{
 const h=harness();h.render(10,.1,h.samples,'result');await h.settle();
 assert.ok(h.calls.filter(c=>c.command!=='stock_cancel').every(c=>c.args.lane==='result'));
 h.render(10,.01,h.samples,'result');await h.settle();
 assert.ok(h.calls.some(c=>c.command==='stock_cancel'&&c.args.lane==='result'));
});
