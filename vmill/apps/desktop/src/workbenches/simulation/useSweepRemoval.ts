import {useEffect,useRef,useState} from 'react';
import type {StockPrimitive} from './useStockRemoval';
import type {StockMesh} from './stockPacket.mjs';
import type {SweepResult} from './sweepCore.mjs';
export function useSweepRemoval(enabled:boolean,primitives:StockPrimitive[]|null,time:number,spec:{size:number[];center:number[]},tolerance=.025){
 const [mesh,setMesh]=useState<StockMesh|null>(null),[error,setError]=useState('');
 type Session={worker:Worker;ready:boolean;busy:boolean;failed:boolean;sent:number;reached:boolean;last:number;timer:ReturnType<typeof setTimeout>|null};
 const session=useRef<Session|null>(null),latest=useRef(time);latest.current=time;
 const pump=useRef(()=>{}),specKey=JSON.stringify(spec);
 pump.current=()=>{
  const s=session.current;if(!s||!s.ready||s.busy||s.failed||s.sent===latest.current&&s.reached)return;
  if(s.timer)return;const wait=1000/60-(performance.now()-s.last);
  if(wait>0){s.timer=setTimeout(()=>{s.timer=null;pump.current();},wait);return;}
  s.busy=true;s.sent=latest.current;s.last=performance.now();s.worker.postMessage({type:'seek',time:s.sent});
 };
 useEffect(()=>{
  setMesh(null);setError('');if(!enabled||primitives===null)return;
  const worker=new Worker(new URL('./sweepWorker.ts',import.meta.url),{type:'module'});
  const s:Session={worker,ready:false,busy:false,failed:false,sent:NaN,reached:false,last:-Infinity,timer:null};session.current=s;
  const fail=(message:string)=>{if(session.current!==s)return;s.failed=true;s.busy=false;setError(message);};
  worker.onerror=e=>fail(e.message||'Sweep worker failed');
  worker.onmessage=({data})=>{
   if(session.current!==s)return;
   if(data.type==='error'){fail(data.error);return;}
   if(data.type==='ready'){s.ready=true;pump.current();return;}
   if(data.type!=='result')return;
   const result=data.result as SweepResult;
   s.busy=false;s.reached=result.reached;
   const tile={id:0,positions:result.positions,normals:result.normals,indices:result.indices};
   setMesh({tiles:[tile],positions:result.positions,indices:result.indices,changed_tiles:1,transfer_bytes:result.positions.byteLength+result.normals.byteLength+result.indices.byteLength,before:result.before,after:result.after,time:result.time,cell:tolerance,allocated_bytes:0,cut_ms:result.cut_ms,mesh_ms:result.mesh_ms,source_path_tolerance_mm:tolerance,engine:'Swept solid Boolean (Manifold)',round_trip_ms:performance.now()-s.last});
   setError('');pump.current();
  };
  worker.postMessage({type:'configure',spec:JSON.parse(specKey),primitives,tolerance});
  return()=>{if(session.current===s)session.current=null;if(s.timer)clearTimeout(s.timer);worker.terminate();};
 },[enabled,primitives,specKey,tolerance]);
 useEffect(()=>{pump.current();},[time]);
 return {mesh,error,pending:enabled&&primitives!==null&&!error&&(!mesh||Math.abs(mesh.time-time)>1e-8)};
}
