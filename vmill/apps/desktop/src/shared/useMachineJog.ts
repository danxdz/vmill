import {jogStep} from './jogMotion.mjs';
import {useEffect,useRef,useState} from 'react';
import {backend} from '../api';
import type {Snapshot} from '../types';
export function useMachineJog(machine:Snapshot|null,speed:number,onMachine:(s:Snapshot)=>void,onError:(e:string)=>void,guard:(s:Snapshot)=>Promise<boolean>=async()=>true,monitored=false){
 const check=useRef(guard),monitor=useRef(monitored);check.current=guard;monitor.current=monitored;
 const [moving,setMoving]=useState(false);const current=useRef(machine),rate=useRef(speed),live=useRef(true),running=useRef(false),target=useRef<{axis:string;value:number;finish?:()=>Promise<Snapshot>}|null>(null),animation=useRef(0);
 const receive=useRef(onMachine),error=useRef(onError);current.current=machine;rate.current=speed;receive.current=onMachine;error.current=onError;
 useEffect(()=>{live.current=true;return()=>{live.current=false;target.current=null;cancelAnimationFrame(animation.current);};},[]);
 function stop(){target.current=null;}
 async function move(axis:string,value:number,finish?:()=>Promise<Snapshot>){
  const a=current.current?.axes.find(a=>a.letter===axis);if(!a||!Number.isFinite(value)||value<a.min||value>a.max)return false;
  target.current={axis,value,finish};if(running.current)return true;running.current=true;setMoving(true);let last=performance.now();
  async function tick(now:number){
   const next=target.current;const a=current.current?.axes.find(a=>a.letter===next?.axis);
   if(!live.current||!next||!a){running.current=false;if(live.current)setMoving(false);return;}
   const elapsed=Math.max(0,Math.min(.1,(now-last)/1000));last=now;
   const dt=monitor.current?Math.min(elapsed,.005/Math.max(1,rate.current)):Math.min(elapsed,.033);
   const value=jogStep(a,next.value,dt,rate.current);
   try{const state=await backend.axis(a.letter,value);if(!live.current)return;current.current=state;receive.current(state);if(!await check.current(state)){target.current=null;}if(target.current===next&&Math.abs(value-next.value)<1e-8){target.current=null;if(next.finish){const final=await next.finish();if(live.current){current.current=final;receive.current(final);}}}}
   catch(e){target.current=null;if(live.current)error.current(String(e));}
   if(live.current)animation.current=requestAnimationFrame(tick);
  }
  animation.current=requestAnimationFrame(tick);return true;
 }
 return {move,stop,moving};
}
