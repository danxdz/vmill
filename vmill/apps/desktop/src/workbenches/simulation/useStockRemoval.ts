import {useEffect,useRef,useState} from 'react';
import {invoke} from '@tauri-apps/api/core';
import {materialStock} from '../../shared/materialExample.mjs';
import {decodeStockPacket,type StockMesh} from './stockPacket.mjs';
export type RemovalMesh=StockMesh;
export type StockSample={time:number;tip:number[];tool:number;motion:number;radius:number;cut_length:number};
export type StockPrimitive={start_time:number;end_time:number;start:number[];end:number[];tool:number;radius:number;cut_length:number;arc:{center:number[];sweep:number}|null};
let sequence=0;
export function useStockRemoval(enabled:boolean,samples:StockSample[],time:number,cell=materialStock.cell,spec:{size:number[];center:number[]}=materialStock,primitives:StockPrimitive[]|null=null,lane:'live'|'result'|'offline'='live'){
 const specKey=JSON.stringify(spec);
 const [mesh,setMesh]=useState<RemovalMesh|null>(null),[error,setError]=useState('');
 type Session={id:number;ready:boolean;inflight:boolean;failed:boolean;sent:number;mesh:StockMesh|null;configure:()=>Promise<unknown>};
 const session=useRef<Session|null>(null),latest=useRef(time);latest.current=time;
 const source=useRef<{samples:StockSample[];primitives:StockPrimitive[]|null;specKey:string}|null>(null);
 const finals=useRef(new Map<number,StockMesh>());
 const endTime=Math.max(samples.at(-1)?.time??0,primitives?.at(-1)?.end_time??0);
 const pump=useRef(()=>{});
 pump.current=()=>{
  const s=session.current;if(!s||s.inflight||s.failed||s.sent===latest.current)return;
  const target=latest.current,cached=finals.current.get(cell);
  if(target===endTime&&cached){s.sent=target;setMesh(cached);setError('');return;}
  s.inflight=true;s.sent=target;
  void (async()=>{
   if(!s.ready){await s.configure();if(session.current!==s)return;s.ready=true;}
   const buffer=await invoke<ArrayBuffer>('stock_seek',{id:s.id,lane,time:target,full:s.mesh===null});
   if(session.current!==s)return;
   s.mesh=decodeStockPacket(buffer,s.mesh);setMesh(s.mesh);setError('');
   if(endTime>0&&s.mesh.time===endTime){
    finals.current.delete(cell);finals.current.set(cell,s.mesh);
    while(finals.current.size>2)finals.current.delete(finals.current.keys().next().value!);
   }
  })().catch(e=>{if(session.current===s){s.mesh=null;s.failed=true;setError(String(e));}}).finally(()=>{if(session.current===s){s.inflight=false;pump.current();}});
 };
 useEffect(()=>{
  const old=source.current,same=old?.samples===samples&&old?.primitives===primitives&&old?.specKey===specKey;
  if(!same){finals.current.clear();setMesh(null);}
  source.current={samples,primitives,specKey};setError('');
  if(!enabled){setMesh(null);return;}
  const id=Date.now()*1000+(sequence++%1000);
  const s:Session={id,ready:false,inflight:false,failed:false,sent:NaN,mesh:null,
   configure:()=>invoke('stock_configure',{id,lane,spec:{...JSON.parse(specKey),cell},samples,primitives})};
  session.current=s;pump.current();
  return()=>{if(session.current===s)session.current=null;void invoke('stock_cancel',{id:s.id,lane}).catch(()=>{});};
 },[enabled,samples,cell,specKey,primitives,lane]);
 useEffect(()=>{pump.current();},[time]);
 const pending=enabled&&!error&&(!mesh||mesh.cell!==cell||Math.abs(mesh.time-time)>1e-8);
 return {mesh,error,pending};
}
