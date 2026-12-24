import {useEffect,useRef,useState} from 'react';
import {MotionCheckGate} from './motionCheckGate';
import type {Snapshot,Assets} from '../types';
export type CollisionResult={contacts?:{a:string;b:string;volume:number;key:string}[];collisions:{a:string;b:string;volume:number;key:string}[];skipped:{id:string;reason:string}[];solids:number;tested:number;filtered:number};
export function useCollisions(machine:Snapshot|null,assets:Assets,onHit:(reason:string)=>void){
 const[enabled,setEnabled]=useState(false),[includeFixed,setIncludeFixed]=useState(false),[ignored,setIgnored]=useState<string[]>([]),[result,setResult]=useState<CollisionResult|null>(null),[checking,setChecking]=useState(false),[error,setError]=useState(''),[checked,setChecked]=useState<Snapshot|null>(null);
 const gate=useRef(new MotionCheckGate()),verified=useRef<{machine:Snapshot;epoch:number;ok:boolean}|null>(null);
 const worker=useRef<Worker|null>(null),inflight=useRef<{machine:Snapshot;id:number;epoch:number}|null>(null),queued=useRef<Snapshot|null>(null),serial=useRef(0),epoch=useRef(0),callback=useRef(onHit),options=useRef({includeFixed,ignored}),latest=useRef(machine),auto=useRef(enabled),pump=useRef<()=>void>(()=>{});
 callback.current=onHit;latest.current=machine;auto.current=enabled;options.current={includeFixed,ignored};
 pump.current=()=>{if(inflight.current||!queued.current||!worker.current)return;const m=queued.current;queued.current=null;const request={machine:m,id:++serial.current,epoch:epoch.current};inflight.current=request;setChecking(true);worker.current.postMessage({type:'check',...request,options:options.current});};
 useEffect(()=>{
  const w=new Worker(new URL('./collisionWorker.mjs',import.meta.url),{type:'module'});worker.current=w;
  w.onmessage=({data})=>{const request=inflight.current;if(!request||request.id!==data.id)return;inflight.current=null;const ok=request.epoch===epoch.current&&!data.error&&!data.result?.collisions.length;verified.current={machine:request.machine,epoch:request.epoch,ok};gate.current.finish(request.machine,ok);if(request.epoch===epoch.current){if(data.error){setError(data.error);setResult(null);if(auto.current)callback.current('Collision check failed');}else{setError('');setResult(data.result);setChecked(request.machine);if(auto.current&&data.result.collisions.length)callback.current('Interference detected');}}setChecking(false);pump.current();};
  w.onerror=e=>{gate.current.cancel();setError(e.message||'Collision worker failed');inflight.current=null;queued.current=null;setChecking(false);if(auto.current)callback.current('Collision worker failed');};
  return()=>{gate.current.cancel();w.terminate();worker.current=null;inflight.current=null;queued.current=null;};
 },[]);
 useEffect(()=>{epoch.current++;gate.current.cancel();verified.current=null;setResult(null);setChecked(null);worker.current?.postMessage({type:'assets',assets});if(auto.current&&latest.current){queued.current=latest.current;pump.current();}},[assets,machine?.profile,machine?.name]);
 useEffect(()=>{epoch.current++;gate.current.cancel();verified.current=null;setResult(null);setChecked(null);if(enabled&&machine){queued.current=machine;pump.current();}else queued.current=null;},[enabled,includeFixed,ignored]);
 useEffect(()=>{if(enabled&&machine&&inflight.current?.machine!==machine&&verified.current?.machine!==machine&&!queued.current){queued.current=machine;pump.current();}},[machine,enabled]);
 async function guard(m:Snapshot){
  if(!auto.current)return true;
  const known=verified.current;if(known?.machine===m&&known.epoch===epoch.current)return known.ok;
  const answer=gate.current.wait(m);
  if(inflight.current?.machine!==m){if(queued.current&&queued.current!==m)gate.current.finish(queued.current,false);queued.current=m;pump.current();}
  return answer;
 }
 function check(){if(machine){queued.current=machine;pump.current();}}
 return{guard,enabled,setEnabled,includeFixed,setIncludeFixed,ignored,restore:()=>setIgnored([]),ignore:(key:string)=>setIgnored(old=>[...new Set([...old,key])]),result,checking,error,check,stale:checked!==machine};
}
