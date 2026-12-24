import {useState} from 'react';
import {PolylineEditor} from '../../shared/PolylineEditor';
import {copyFaceOutline,type SketchPlane} from '../../shared/faceSketch.mjs';
import {outlineError} from '../../shared/polylineEdit.mjs';
import type {SketchConstraint} from '../../shared/sketchConstraints.mjs';
import type {Node,CadAsset} from '../../types';
export function FaceSketchEditor({node,asset,plane,busy,onApply,onClose}:{node:Node;asset?:CadAsset;plane:SketchPlane;busy:boolean;onApply:(feature:SketchPlane&{profile:[number,number][];constraints:SketchConstraint[];depth:number;operation:string})=>void;onClose:()=>void}){
 const[points,setPoints]=useState<[number,number][]>([[-10,-10],[10,-10],[10,10],[-10,10]]),[constraints,setConstraints]=useState<SketchConstraint[]>([]),[depth,setDepth]=useState('10'),[operation,setOperation]=useState('cut'),[reverse,setReverse]=useState(false),[error,setError]=useState('');
 const invalid=outlineError(points,true)||!Number.isFinite(Number(depth))||Number(depth)<=0;
 return <section><div className="two"><b>Face sketch · mm</b><button disabled={busy} onClick={onClose}>Close</button></div><div className="two"><button disabled={busy} onClick={()=>{try{setPoints(copyFaceOutline(node,asset,plane));setConstraints([]);setError('');}catch(e){setError(String(e));}}}>Copy face outline</button><button disabled={busy} onClick={()=>{setPoints([[-10,-10],[10,-10],[10,10],[-10,10]]);setConstraints([]);}}>Rectangle</button></div>
 <PolylineEditor points={points} onChange={setPoints} constraints={constraints} onConstraintsChange={setConstraints} disabled={busy}/>
 <div className="two"><select aria-label="Sketch feature" disabled={busy} value={operation} onChange={e=>setOperation(e.target.value)}><option value="cut">Cut</option><option value="add">Extrude</option></select><label>Depth mm<input aria-label="Feature depth" disabled={busy} type="number" min="0.001" max="10000" step="any" value={depth} onChange={e=>setDepth(e.target.value)}/></label></div><label className="check"><input type="checkbox" checked={reverse} disabled={busy} onChange={e=>setReverse(e.target.checked)}/>Reverse direction</label>
 <button className="primary full" disabled={busy||!!invalid||!!node.locked} onClick={()=>onApply({...plane,profile:points,constraints,depth:Number(depth)*(reverse?-1:1),operation})}>{busy?'Building…':'Create feature'}</button>{error&&<p role="alert">{error}</p>}
 </section>;
}
