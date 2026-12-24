import {useEffect,useMemo,useState} from 'react';
import {invoke} from '@tauri-apps/api/core';
import {StockFrameBuffer,type StockSource} from './stockFrameBuffer.mjs';
import type {StockMesh} from './stockPacket.mjs';
export type ReadyStockFrame={time:number;commit:()=>void};
export type StockSync={next:(source:StockSource,from:number,end:number,rate:number)=>Promise<ReadyStockFrame>;exact:(source:StockSource,time:number)=>Promise<ReadyStockFrame>};
export function useStockFrameBuffer(enabled:boolean,source:StockSource,time:number,running:boolean,cell:number,spec:{size:number[];center:number[]}){
 const [mesh,setMesh]=useState<StockMesh|null>(null),[error,setError]=useState(''),[pending,setPending]=useState(false),specKey=JSON.stringify(spec);
 const owner=useMemo(()=>({active:true,source:null as StockSource|null,buffer:null as StockFrameBuffer|null}),[enabled,cell,specKey]);
 const sync=useMemo<StockSync|null>(()=>{
  if(!enabled)return null;
  const buffer=(s:StockSource)=>{if(!owner.active)throw Error('Stock playback cancelled');if(owner.source?.samples!==s.samples||owner.source?.primitives!==s.primitives){owner.buffer?.dispose();owner.source=s;owner.buffer=new StockFrameBuffer(invoke,JSON.parse(specKey),cell,s);}return owner.buffer!;};
  const prepare=async(s:StockSource,read:(b:StockFrameBuffer)=>Promise<StockMesh>)=>{
   const b=buffer(s);setPending(true);
   try{const result=await read(b);if(!owner.active||owner.buffer!==b)throw Error('Stock playback cancelled');return {time:result.time,commit:()=>{if(owner.active&&owner.buffer===b){setMesh(result);setError('');setPending(false);}}};}
   catch(e){if(owner.active&&owner.buffer===b){setError(String(e));setPending(false);}throw e;}
  };
  return {next:(s,from,end,rate)=>prepare(s,b=>b.next(from,end,rate)),exact:(s,t)=>prepare(s,b=>b.exact(t))};
 },[enabled,owner]);
 useEffect(()=>{owner.active=true;setMesh(null);setError('');return()=>{owner.active=false;owner.buffer?.dispose();owner.buffer=null;owner.source=null;};},[owner]);
 useEffect(()=>{if(!sync||running)return;let active=true;void sync.exact(source,time).then(f=>{if(active)f.commit();}).catch(()=>{});return()=>{active=false};},[sync,source.samples,source.primitives,time,running]);
 return {mesh,error,pending,sync};
}
