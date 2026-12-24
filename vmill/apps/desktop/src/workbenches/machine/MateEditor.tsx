import {useEffect,useState} from 'react';
import type {FixedMate,MateInterface,MatePoint,Node,Snapshot,Triple} from '../../types';
import {fmt,triple,name} from '../../shared/editorUtils';
const kinds:MateInterface[]=['generic','face','pin','socket'];
const defaults=(points:MatePoint[],node:string)=>[{id:'origin',interface:'generic' as MateInterface,node,position:[0,0,0] as Triple,rotation_deg:[0,0,0] as Triple},...points.filter(p=>p.node===node)];
export function MateEditor({node,machine,busy,pickedPoint,onBeginFaceAttach,hideQuickActions=false,onCreate,onDelete,onFix,onAuto,onRelease}:{
 node:Node;machine:Snapshot;busy:boolean;pickedPoint?:Triple;onBeginFaceAttach:()=>void;hideQuickActions?:boolean;
 onCreate:(id:string,pos:Triple,rot:Triple,kind:MateInterface)=>void;
 onDelete:(id:string)=>void;
 onFix:(childPoint:string,parentPoint:string,flip:boolean,offset:number)=>void;
 onAuto:(distance:number)=>void;
 onRelease:()=>void;
}){
 const [pointId,setPointId]=useState('mount-1'),[kind,setKind]=useState<MateInterface>('generic');
 const [pos,setPos]=useState(['0','0','0']),[rot,setRot]=useState(['0','0','0']);
 const [childPoint,setChildPoint]=useState('origin'),[parentPoint,setParentPoint]=useState('origin');
 const [flip,setFlip]=useState(false),[offset,setOffset]=useState('0'),[tolerance,setTolerance]=useState('15');
 const parent=node.parent;
 const myPoints=defaults(machine.mate_points,node.id);
 const parentPoints=parent?defaults(machine.mate_points,parent):[];
 const mate:FixedMate|undefined=machine.fixed_mates.find(m=>m.child===node.id);
 const canMate=!!parent&&!node.axis&&!node.id.startsWith('station-')&&/^(holder|tool|part)-\d+$/.test(node.id);
 useEffect(()=>{if(mate){setChildPoint(mate.child_point);setParentPoint(mate.parent_point);setFlip(mate.flip);setOffset(fmt(mate.offset_mm));}else{setChildPoint('origin');setParentPoint('origin');setFlip(false);setOffset('0')}},[node.id,mate?.child_point,mate?.parent_point,mate?.flip,mate?.offset_mm]);
 return <section className="mates-editor">
  {!hideQuickActions&&<><b>Attach two faces</b><p className="note">Click a face on this component, then a face on its parent. VMill finds the centre and locks both parts together.</p>
  {mate?<><p className="mate-locked">● Attached · moves with {name(mate.parent)}</p><button className="full" disabled={busy} onClick={onRelease}>Release attachment</button></>:<button className="primary full" disabled={busy||!canMate} onClick={onBeginFaceAttach}>Select faces in 3D</button>}</>}
  <details className="fine-tune"><summary>Advanced · connector points and offsets</summary>
  <b>Connection points</b><p className="note">Define named mating frames manually only when the 3D face workflow is insufficient.</p>
  <label>Point name <input aria-label="Mate point name" value={pointId} onChange={e=>setPointId(e.target.value)} placeholder="e.g. tool-seat" maxLength={48}/></label>
  <label>Interface <select value={kind} onChange={e=>setKind(e.target.value as MateInterface)}>{kinds.map(k=><option key={k} value={k}>{k==='generic'?'Universal':k==='face'?'Flat face':k==='pin'?'Male / pin':'Female / socket'}</option>)}</select></label>
  <b className="subsection">Point origin (local mm)</b><div className="fields three">{pos.map((v,i)=><label key={i}>{['X','Y','Z'][i]}<input aria-label={`Mate point ${['X','Y','Z'][i]}`} type="number" value={v} onChange={e=>setPos(old=>old.map((x,j)=>i===j?e.target.value:x))}/></label>)}</div>
  {pickedPoint&&<button className="full" type="button" onClick={()=>setPos(pickedPoint.map(fmt))}>Use picked CAD point</button>}
  <b className="subsection">Direction (Euler degrees)</b><div className="fields three">{rot.map((v,i)=><label key={i}>{['RX','RY','RZ'][i]}<input type="number" value={v} onChange={e=>setRot(old=>old.map((x,j)=>i===j?e.target.value:x))}/></label>)}</div>
  <button className="primary full" disabled={busy||!pointId||pointId==='origin'} onClick={()=>{try{onCreate(pointId,triple(pos),triple(rot),kind)}catch(e){alert(String(e))}}}>+ Save mate point</button>
  <div className="mate-point-list">{machine.mate_points.filter(p=>p.node===node.id).map(p=><div className="mate-point-row" key={p.id}><span>◆ {p.id} <small>{p.interface}</small></span><button disabled={busy} title="Delete point (requires mate to be released)" onClick={()=>onDelete(p.id)}>×</button></div>)}</div>
  <hr/>
  <b>Fixed mate to parent</b>
  <p className="note">{parent?`Target: ${name(parent)}. The parent joint remains free; the child follows it.`:'Root component has no parent.'}</p>
  {mate&&<p className="mate-locked">● Mated · {mate.child_point} → {mate.parent_point} ({fmt(mate.offset_mm)} mm)</p>}
  <label>Child point <select value={myPoints.some(p=>p.id===childPoint)?childPoint:'origin'} onChange={e=>setChildPoint(e.target.value)}>{myPoints.map(p=><option key={p.id} value={p.id}>{p.id} · {p.interface}</option>)}</select></label>
  <label>Parent point <select value={parentPoints.some(p=>p.id===parentPoint)?parentPoint:'origin'} onChange={e=>setParentPoint(e.target.value)}>{parentPoints.map(p=><option key={p.id} value={p.id}>{p.id} · {p.interface}</option>)}</select></label>
  <label>Offset along parent normal (mm) <input type="number" value={offset} onChange={e=>setOffset(e.target.value)}/></label>
  <label className="check"><input type="checkbox" checked={flip} onChange={e=>setFlip(e.target.checked)}/> Reverse orientation 180°</label>
  <button className="primary full" disabled={!canMate||busy||mate!==undefined||!Number.isFinite(Number(offset))||offset.trim()===''} onClick={()=>onFix(childPoint,parentPoint,flip,Number(offset))}>Mate & lock</button>
  <div className="two"><button disabled={!canMate||busy||mate!==undefined} onClick={()=>onAuto(Number(tolerance))} title="Find closest compatible child and parent points in world coordinates">Auto mate near</button><label className="mate-tolerance">Tolerance (mm)<input type="number" min="0.1" max="100" value={tolerance} onChange={e=>setTolerance(e.target.value)}/></label></div>

  <p className="note">Permanent rigid placement, not collision proof. Currently only direct parent mates are supported.</p></details>
 </section>;
}
