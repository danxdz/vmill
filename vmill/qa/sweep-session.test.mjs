import test from 'node:test';import assert from 'node:assert/strict';import {readFileSync} from 'node:fs';import {createRequire} from 'node:module';import vm from 'node:vm';
const require=createRequire(new URL('../apps/desktop/package.json',import.meta.url)),ts=require('typescript');
const source=readFileSync(new URL('../apps/desktop/src/workbenches/simulation/useSweepRemoval.ts',import.meta.url),'utf8').replace("new URL('./sweepWorker.ts',import.meta.url)","'mock'");
const code=ts.transpileModule(source,{compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022}}).outputText;
test('sweep worker coalesces time requests and ignores responses after cancellation',()=>{
 const slots=[],effects=[],workers=[];let cursor=0,now=100;
 const react={useRef(value){const i=cursor++;return slots[i]??={current:value};},useState(value){const i=cursor++;if(!(i in slots))slots[i]=value;return [slots[i],v=>slots[i]=v];},useEffect(fn,deps){const i=cursor++,old=slots[i];if(!old||deps.some((d,j)=>!Object.is(d,old.deps[j])))effects.push(()=>{old?.cleanup?.();slots[i]={deps,cleanup:fn()};});}};
 class Worker{constructor(){this.messages=[];workers.push(this);}postMessage(data){this.messages.push(data);}terminate(){this.terminated=true;}emit(data){now+=100;this.onmessage({data});}}
 const exports={};vm.runInNewContext(code,{exports,require:()=>react,Worker,performance:{now:()=>now},setTimeout,clearTimeout,JSON,Math,Infinity,Float32Array,Uint32Array});
 const path=[],spec={size:[10,10,10],center:[0,0,0]};
 const render=(time,primitives=path)=>{cursor=0;const state=exports.useSweepRemoval(true,primitives,time,spec);while(effects.length)effects.shift()();return state;};
 const result=time=>({positions:new Float32Array(9),normals:new Float32Array(9),indices:new Uint32Array([0,1,2]),before:1000,after:900,time,reached:true,cut_ms:1,mesh_ms:1});
 render(0);const first=workers[0];first.emit({type:'ready'});render(5);render(6);
 first.emit({type:'result',result:result(0)});
 assert.deepEqual(first.messages.filter(m=>m.type==='seek').map(m=>m.time),[0,6]);
 first.emit({type:'result',result:result(6)});assert.equal(render(6).mesh.time,6);
 render(0,[]);assert.ok(first.terminated);first.emit({type:'error',error:'stale'});
 const fresh=render(0,workers);assert.equal(fresh.error,'');assert.equal(fresh.mesh,null);
});
