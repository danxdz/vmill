import Factory from '../../vendor/manifold/manifold.js';
import wasmUrl from '../../vendor/manifold/manifold.wasm?url';
import {SweepStock} from './sweepCore.mjs';
let engine:SweepStock|null=null;
let apiPromise:ReturnType<typeof Factory>|null=null;
const worker=self as unknown as {onmessage:((e:MessageEvent)=>void)|null;postMessage:(data:unknown,transfer?:Transferable[])=>void};
worker.onmessage=async({data})=>{
 try{
  if(data.type==='configure'){
   apiPromise??=Factory({locateFile:()=>wasmUrl}).then(api=>{api.setup();return api;});
   const api=await apiPromise;engine?.dispose();engine=new SweepStock(api,data.spec,data.primitives,data.tolerance);worker.postMessage({type:'ready'});
  }else if(data.type==='seek'){
   if(!engine)throw Error('Sweep engine not ready');const result=engine.seek(data.time);
   worker.postMessage({type:'result',result},[result.positions.buffer,result.normals.buffer,result.indices.buffer]);
  }
 }catch(error){worker.postMessage({type:'error',error:String(error)});}
};
