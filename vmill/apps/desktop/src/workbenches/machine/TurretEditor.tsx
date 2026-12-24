import {useLiveApply} from '../../shared/useLiveApply';
import {useState,useEffect} from 'react';
import type {StationOrientation,TurretLayout} from '../../types';

export function TurretFields({value:v,count,center=0,busy,onChange}:{value:TurretLayout;count:number;center?:number;busy:boolean;onChange:(v:TurretLayout)=>void}){
 const patch=(p:Partial<TurretLayout>)=>onChange({...v,...p});
 const radial=v.orientation==='radial';
 const offset=(radial?v.radial_axial:v.axial)-center;
 const setOffset=(n:number)=>patch(radial?{radial_axial:center+n}:{axial:center+n});
 const number=(key:'body_radius'|'body_depth'|'phase_deg'|'station_width',title:string,scale=1)=><label>{title}<input type="number" step="any" disabled={busy} value={v[key]*scale} onChange={e=>patch({[key]:Number(e.target.value)/scale})}/></label>;
 return <>
 <div className="two">{number('body_radius','Diameter · mm',2)}{number('body_depth','Thickness · mm')}</div>
 <label>Pocket direction<select disabled={busy} value={v.orientation} onChange={e=>patch({orientation:e.target.value as StationOrientation})}><option value="axial">Front face</option><option value="radial">Star / radial</option></select></label>
 <label>Pocket radius · mm<input aria-label="Pocket radius" type="number" min="0" step="any" disabled={busy} value={radial?v.radial_radius??v.body_radius:v.radius} onChange={e=>patch(radial?{radial_radius:Number(e.target.value)}:{radius:Number(e.target.value)})}/></label>
 <label>Offset from center · mm<div className="two"><input aria-label="Pocket offset from center" title="Along the turret axis; zero is the middle of its depth" type="number" step="any" disabled={busy} value={offset} onChange={e=>setOffset(Number(e.target.value))}/><button type="button" disabled={busy} onClick={()=>setOffset(0)}>Center</button></div></label>
 {number('phase_deg','Pattern angle · °')}
 <label className="check"><input type="checkbox" disabled={busy} checked={!!v.pocket_cut} onChange={e=>patch({pocket_cut:e.target.checked})}/>Cut pockets</label>
 {v.pocket_cut&&<div className="two"><label>Hole Ø · mm<input aria-label="Pocket diameter" type="number" min="1" max="500" step="any" disabled={busy} value={v.pocket_diameter??30} onChange={e=>patch({pocket_diameter:Number(e.target.value)})}/></label><label>Hole depth · mm<input aria-label="Pocket depth" type="number" min="0.1" max="1500" step="any" disabled={busy} value={v.pocket_depth??70} onChange={e=>patch({pocket_depth:Number(e.target.value)})}/></label></div>}
 <details><summary>Individual pockets / clearance</summary>
 {number('station_width','Pocket envelope · mm')}
 {radial&&<label className="check"><input type="checkbox" disabled={busy} checked={v.radial_radius===null} onChange={e=>patch({radial_radius:e.target.checked?null:v.body_radius})}/>Follow turret radius</label>}
 {Array.from({length:count},(_,i)=><label key={i}>Pocket {i+1}<select disabled={busy} value={v.station_overrides[String(i+1)]??'default'} onChange={e=>{const next={...v.station_overrides};if(e.target.value==='default')delete next[String(i+1)];else next[String(i+1)]=e.target.value as StationOrientation;patch({station_overrides:next});}}><option value="default">Follow pattern</option><option value="axial">Front face</option><option value="radial">Radial</option></select></label>)}
 <button disabled={busy} onClick={()=>patch({station_overrides:{}})}>Reset directions</button>
 </details>
 </>;
}
export function validTurretLayout(v:TurretLayout){
 return [v.body_radius,v.body_depth,v.radius,v.axial,v.phase_deg,v.station_width,v.radial_axial,v.pocket_diameter??30,v.pocket_depth??70].every(Number.isFinite)&&v.radius>=0&&v.radius<=1000&&v.body_radius>=Math.max(1,v.radius)&&v.body_radius<=1500&&v.body_depth>=1&&v.body_depth<=1000&&Math.abs(v.axial)<=1000&&Math.abs(v.radial_axial)<=1000&&Math.abs(v.phase_deg)<=360&&v.station_width>=1&&v.station_width<=500&&(v.radial_radius==null||Number.isFinite(v.radial_radius)&&v.radial_radius>=0&&v.radial_radius<=1500)&&(v.pocket_diameter??30)>=1&&(v.pocket_diameter??30)<=500&&(v.pocket_depth??70)>=.1&&(v.pocket_depth??70)<=1500;
}
export default function TurretEditor({layout,count,busy,onApply}:{layout:TurretLayout;count:number;busy:boolean;onApply:(v:TurretLayout)=>void}){
 const[draft,setDraft]=useState(layout),valid=validTurretLayout(draft);
 useEffect(()=>setDraft(layout),[JSON.stringify(layout)]);
 useLiveApply(draft,layout,busy,valid,onApply);
 return <><TurretFields value={draft} count={count} busy={busy} onChange={setDraft}/>{!valid&&<p className="warn">Check dimensions.</p>}</>;
}
