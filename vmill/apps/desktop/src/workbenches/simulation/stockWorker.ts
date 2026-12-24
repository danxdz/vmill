import Factory from '../../vendor/manifold/manifold.js';
import wasmUrl from '../../vendor/manifold/manifold.wasm?url';
import {cutStock} from './stockCore.mjs';
type Stock={size:number[];center:number[]};
type Sample={tip:number[];tool:number;motion:number;radius:number;cut_length:number};
const worker=self as unknown as {onmessage:((e:MessageEvent<{stock:Stock;samples:Sample[]}>)=>void)|null;postMessage:(data:unknown)=>void};
worker.onmessage=async e=>{try{const api=await Factory({locateFile:()=>wasmUrl});api.setup();const result=await cutStock(api,e.data.stock,e.data.samples,(progress:number)=>worker.postMessage({progress}));worker.postMessage({result});}catch(error){worker.postMessage({error:String(error)});}};
