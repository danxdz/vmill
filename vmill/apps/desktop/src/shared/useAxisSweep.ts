import {useEffect,useRef,useState} from 'react';
import {backend} from '../api';
import type {Snapshot} from '../types';
export function useAxisSweep(speed:number,onMachine:(s:Snapshot)=>void,onError:(e:string)=>void,guard:(s:Snapshot)=>Promise<boolean>=async()=>true,monitored=false){
 const check=useRef(guard),monitor=useRef(monitored);check.current=guard;monitor.current=monitored;
 const[moving,setMoving]=useState(false),version=useRef(0),running=useRef(false),mounted=useRef(true),rate=useRef(speed),receive=useRef(onMachine),error=useRef(onError);rate.current=speed;receive.current=onMachine;error.current=onError;
 useEffect(()=>{mounted.current=true;return()=>{mounted.current=false;version.current++;};},[]);
 function stop(){version.current++;}
 async function run(targets:Record<string,number>){if(running.current)return false;running.current=true;setMoving(true);const token=++version.current;let last=performance.now();
  try{while(mounted.current&&token===version.current){const now=await new Promise<number>(resolve=>requestAnimationFrame(resolve));if(!mounted.current||token!==version.current)return false;const dt=Math.min(.033,Math.max(.001,(now-last)/1000),monitor.current?.005/Math.max(1,rate.current):.033);const result=await backend.sweep(targets,dt,rate.current);last=now;if(mounted.current)receive.current(result.machine);if(!await check.current(result.machine))return false;if(token!==version.current)return false;if(result.reached)return true;}return false;}
  catch(e){if(mounted.current)error.current(String(e));return false;}finally{running.current=false;if(mounted.current)setMoving(false);}
 }
 return{moving,run,stop};
}
