import {workFrames,workPosition} from '../../shared/workCoordinates.mjs';
import {pointInFrame,type CoordinateFrame} from '../../shared/sceneCoordinates.mjs';
import {useState} from 'react';
import {AxisSlider} from './AxisSlider';
import type {Snapshot} from '../../types';
import {fmt} from '../../shared/editorUtils';
const dro=(v:number)=>Math.abs(v)<.0005?'0.000':v.toFixed(3);
export function KinematicsPanel({frames,showFrames,onShowFrames,running,workFrame,onWorkFrame,workOffsets,onWorkOffset,machine,busy,moving,onStop,jointAxes,onJointAxes,onJog,onAxis,onSelect,onIndex}:{frames:CoordinateFrame[];showFrames:boolean;onShowFrames:(v:boolean)=>void;running:boolean;workFrame:string;onWorkFrame:(v:string)=>void;workOffsets:Record<string,number>;onWorkOffset:(axis:string,value:number)=>void;machine:Snapshot;busy:boolean;moving:boolean;onStop:()=>void;jointAxes:boolean;onJointAxes:(v:boolean)=>void;onJog:(axis:string,delta:number)=>void;onAxis:(axis:string,value:number)=>Promise<boolean>;onSelect:(id:string)=>void;onIndex:(station:number)=>void}){
 const [linear,setLinear]=useState('1'),[angular,setAngular]=useState('1');
 const part=frames.find(f=>f.kind==='part'),tip=machine.tips.find(t=>t.active),tcp=tip&&part?pointInFrame(tip.point,part):null;
 const machineFrame=frames.find(f=>f.kind==='machine'),partOrigin=part&&machineFrame?pointInFrame(part.origin,machineFrame):null;
 return <section className="kinematics-panel machine-dro" aria-label="Machine coordinates and jogging">
  <div className="panel-title">Position <small className="dro-state">{running?'RUN':moving?'JOG':'READY'}</small><button className="dro-stop" disabled={!moving&&!running} onClick={onStop} aria-label="Stop machine motion">Stop</button></div>
  <div className="dro-mode"><select aria-label="Work coordinate readout" value={workFrame} onChange={e=>onWorkFrame(e.target.value)}>{workFrames.map(w=><option key={w}>{w}</option>)}</select><label className="check"><input type="checkbox" checked={showFrames} onChange={e=>onShowFrames(e.target.checked)}/>M / P</label><small>mm / °</small></div>
  <div className="dro-step"><label>Step mm<input aria-label="Linear jog step" type="number" min="0.001" step="any" value={linear} onChange={e=>setLinear(e.target.value)}/></label><label>Step °<input aria-label="Rotary jog step" type="number" min="0.001" step="any" value={angular} onChange={e=>setAngular(e.target.value)}/></label></div>
  <details className="kinematics-options"><summary>Offsets / joint axes</summary>
   <label><input type="checkbox" checked={jointAxes} onChange={e=>onJointAxes(e.target.checked)}/> Joint axes</label>
   <small>Offsets change the readout, not the axis position. — means no controller binding.</small>
   {machine.axes.filter(a=>Object.hasOwn(workOffsets,a.letter)).map(a=><label key={a.letter}>{workFrame} · {a.letter}<input aria-label={`${workFrame} ${a.letter} offset`} disabled={busy||moving} type="number" step="any" value={workOffsets[a.letter]??0} onChange={e=>{if(e.target.value.trim())onWorkOffset(a.letter,Number(e.target.value));}}/><button disabled={busy||moving} onClick={()=>onWorkOffset(a.letter,a.position)} title="Set current machine coordinate as this work origin">Zero here</button></label>)}
  </details>
  <div className="dro-head"><span>Axis</span><span title="Joint machine coordinates; home is separate">MACH</span><span>{workFrame}</span></div>
  <div className="kinematics-axes">{machine.axes.map(a=>{
   const rotary=a.config.kind==='rotary',units=rotary?'°':'mm',step=Number(rotary?angular:linear),valid=Number.isFinite(step)&&step>0;
   const driven=machine.nodes.find(n=>n.axis===a.letter),indexed=a.letter==='T'&&machine.turret_count>0;
   const station=indexed?Array.from({length:machine.turret_count},(_,i)=>i+1).find(n=>Math.abs(a.position+360*(n-1)/machine.turret_count*Math.sign(a.config.unit[2]))<1e-5)??0:0;
   return <div className="kinematic-axis" key={a.letter}>
    <div className="dro-row"><button className="axis-select" disabled={!driven} onClick={()=>driven&&onSelect(driven.id)} title={driven?.label||driven?.id}>{a.letter}{!rotary&&a.config.physical_per_program===.5?' Ø':''}</button><output aria-label={`${a.letter} machine coordinate`} title={`${units} · machine joint position`}>{dro(a.position)}</output><output aria-label={`${a.letter} ${workFrame} coordinate`} title={Object.hasOwn(workOffsets,a.letter)?units:'Controller work offset is not bound'}>{!indexed&&Object.hasOwn(workOffsets,a.letter)?dro(workPosition(a.position,workOffsets[a.letter])):'—'}</output></div>
    {indexed&&<select aria-label="Turret station" disabled={busy} value={station} onChange={e=>onIndex(Number(e.target.value))}>{station===0&&<option value={0} disabled>Between stations</option>}{Array.from({length:machine.turret_count},(_,i)=><option key={i+1} value={i+1}>Station {i+1}</option>)}</select>}
    <div className="jogbuttons"><AxisSlider axis={a} busy={busy} moving={moving} onAxis={onAxis}/><button aria-label={`Jog ${a.letter} negative`} disabled={busy||!valid||a.position-step<a.min} onClick={()=>onJog(a.letter,-step)}>−</button><button aria-label={`Jog ${a.letter} positive`} disabled={busy||!valid||a.position+step>a.max} onClick={()=>onJog(a.letter,step)}>+</button><button disabled={busy||a.home<a.min||a.home>a.max} title={`Return ${a.letter} to imported home`} onClick={()=>onAxis(a.letter,a.home)} aria-label={`Home ${a.letter}`}>⌂</button></div>
    <small className="dro-travel" title="Remaining travel to the lower and upper limits; not distance to go in the NC block">Travel −{fmt(Math.max(0,a.position-a.min))} / +{fmt(Math.max(0,a.max-a.position))} {units}</small>
   </div>;
  })}</div>
  {part&&<div className="dro-part"><b>{part.label}</b>{partOrigin&&<div><small>Origin in M · mm</small>{partOrigin.map((v,i)=><span key={i}>{'XYZ'[i]} <output>{dro(v)}</output></span>)}</div>}{tcp&&<div><small>Active tool tip in P · Cartesian mm</small>{tcp.map((v,i)=><span key={i}>{'XYZ'[i]} <output>{dro(v)}</output></span>)}</div>}</div>}
 </section>;
}
