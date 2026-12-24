import {useEffect,useRef} from 'react';
// Debounce numeric edits; invalid/incomplete drafts never reach Rust.
export function useLiveApply<T>(draft:T,server:T,busy:boolean,valid:boolean,onApply:(v:T)=>void){
 const key=JSON.stringify(draft),serverKey=JSON.stringify(server),last=useRef(serverKey),callback=useRef(onApply);callback.current=onApply;
 useEffect(()=>{last.current=serverKey;},[serverKey]);
 useEffect(()=>{if(busy||!valid||key===last.current)return;const timer=setTimeout(()=>{last.current=key;callback.current(draft);},350);return()=>clearTimeout(timer);},[key,serverKey,busy,valid]);
}
