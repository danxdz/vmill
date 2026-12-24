import {useEffect,useState} from 'react';
import type {Axis} from '../../types';
export function AxisSlider({axis,busy,moving,onAxis}:{axis:Axis;busy:boolean;moving:boolean;onAxis:(axis:string,value:number)=>Promise<boolean>}){
 const [draft,setDraft]=useState<number|null>(null);
 useEffect(()=>{if(draft!==null&&Math.abs(axis.position-draft)<1e-6)setDraft(null);},[axis.position,draft]);
 useEffect(()=>{if(busy)setDraft(null);},[busy]);
 useEffect(()=>{if(!moving)setDraft(null);},[moving]);
 const finite=Number.isFinite(axis.min)&&Number.isFinite(axis.max)&&axis.min<axis.max;
 return <input className="axis-slider" aria-label={`Jog ${axis.letter} position`} title={`Target ${axis.letter}`} type="range" min={finite?axis.min:0} max={finite?axis.max:1} step="any" value={draft??axis.position} disabled={!finite||busy} onChange={e=>{const value=Number(e.target.value);setDraft(value);void onAxis(axis.letter,value).then(ok=>{if(!ok)setDraft(null);});}}/>;
}
