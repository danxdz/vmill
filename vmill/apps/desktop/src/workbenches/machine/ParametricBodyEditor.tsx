import {useLiveApply} from '../../shared/useLiveApply';
import {TurretFields,validTurretLayout} from './TurretEditor';
import {sketchResidual} from '../../shared/sketchConstraints.mjs';
import {PolylineEditor} from '../../shared/PolylineEditor';
import {outlineError} from '../../shared/polylineEdit.mjs';
import {useState,useEffect} from 'react';
import type {Node,CadAsset,ParametricBody,TurretLayout,Triple} from '../../types';
export function ParametricBodyEditor({node,asset,layout,pivotZ=0,busy,onApply}:{node:Node;asset?:CadAsset;layout:TurretLayout;pivotZ?:number;busy:boolean;onApply:(body:ParametricBody|null)=>void}){
 function initial():ParametricBody{
  if(node.body)return structuredClone(node.body);
  const lo=[Infinity,Infinity,Infinity],hi=[-Infinity,-Infinity,-Infinity];for(const f of asset?.faces??[])for(const p of f.positions)for(let i=0;i<3;i++){lo[i]=Math.min(lo[i],p[i]);hi[i]=Math.max(hi[i],p[i]);}
  const center=lo.map((v,i)=>Number.isFinite(v)?(v+hi[i])/2:0) as Triple,size=lo.map((v,i)=>Number.isFinite(v)?Math.max(.1,hi[i]-v):100) as Triple;
  const radius=Math.max(2,Math.min(1000,Math.max(size[0],size[1])/2));const bodyLayout=asset?{...structuredClone(layout),body_radius:radius,radius:radius*.75,body_depth:Math.max(1,Math.min(1000,size[2])),axial:Math.min(1000,size[2]/2),station_width:Math.max(1,Math.min(500,radius*.35)),station_overrides:{}}:structuredClone(layout);
  return {kind:'box',size,center,rotation_deg:[0,0,0],count:8,layout:bodyLayout,profile:[[-.5,-.5],[.5,-.5],[.5,.5],[-.25,.5],[-.5,.1]]};
 }
 const[draft,setDraft]=useState(initial),[source,setSource]=useState(node.body?'parametric':'source');
 const disabled=busy||node.locked;
 const serverKey=JSON.stringify(node.body??null);
 useEffect(()=>{if(node.body){setDraft(structuredClone(node.body));setSource('parametric');}else setSource('source');},[serverKey]);
 const valid=source==='source'||draft.size.every(v=>Number.isFinite(v)&&v>=.1&&v<=10000)&&draft.center.every(v=>Number.isFinite(v)&&Math.abs(v)<=100000)&&draft.rotation_deg.every(v=>Number.isFinite(v)&&Math.abs(v)<=3600)&&validTurretLayout(draft.layout)&&(draft.kind!=='turret'||Number.isInteger(draft.count)&&draft.count>=2&&draft.count<=32)&&(draft.kind!=='prism'||!outlineError(draft.profile??[])&&sketchResidual((draft.profile??[]).map(p=>[p[0]*draft.size[0],p[1]*draft.size[1]]),draft.constraints??[])<=1e-5);
 useLiveApply(source==='source'?null:draft,node.body??null,!!disabled,valid,onApply);
 const vector=(key:'size'|'center'|'rotation_deg',title:string)=><label>{title}<div className="xyz">{draft[key].map((v,i)=><input key={i} aria-label={`${title} ${'XYZ'[i]}`} type="number" step="any" min={key==='size'?.1:undefined} disabled={disabled} value={v} onChange={e=>setDraft(b=>({...b,[key]:b[key].map((x,j)=>i===j?Number(e.target.value):x) as Triple}))}/>)}</div></label>;
 return <>
 <label>Geometry<select aria-label="Body geometry" disabled={disabled} value={source==='source'?'source':draft.kind} onChange={e=>{const value=e.target.value;setSource(value==='source'?'source':'parametric');if(value!=='source')setDraft(b=>({...b,kind:value as ParametricBody['kind'],profile:b.profile?.length?b.profile:[[-.5,-.5],[.5,-.5],[.5,.5],[-.25,.5],[-.5,.1]]}));}}><option value="source">Original geometry</option><option value="box">Box</option><option value="prism">Extruded section</option><option value="cylinder">Cylinder</option><option value="turret">Turret</option></select></label>
 {node.locked&&<p className="note">Unlock this component from its right-click menu to edit geometry.</p>}
 {source==='parametric'&&<>
 {draft.kind==='box'||draft.kind==='prism'?vector('size','Size XYZ · mm'):draft.kind==='cylinder'?<>{<label>Diameter · mm<input type="number" min="0.1" step="any" disabled={disabled} value={draft.size[0]} onChange={e=>setDraft(b=>({...b,size:[Number(e.target.value),Number(e.target.value),b.size[2]]}))}/></label>}<label>Length · mm<input type="number" min="0.1" step="any" disabled={disabled} value={draft.size[2]} onChange={e=>setDraft(b=>({...b,size:[b.size[0],b.size[1],Number(e.target.value)]}))}/></label></>:<>
 <label>Pockets<input aria-label="Parametric pocket count" type="number" min="2" max="32" step="1" disabled={disabled} value={draft.count} onChange={e=>setDraft(b=>({...b,count:Number(e.target.value),layout:{...b.layout,station_overrides:Object.fromEntries(Object.entries(b.layout.station_overrides).filter(([n])=>Number(n)<=Number(e.target.value)))}}))}/></label>
 <TurretFields value={draft.layout} count={draft.count} center={node.id==='turret'?(draft.pocket_origin?.position[2]??node.body?.center[2]??draft.center[2])-pivotZ:0} busy={!!disabled} onChange={layout=>setDraft(b=>({...b,layout}))}/>

 </>}
 {draft.kind==='prism'&&<PolylineEditor constraints={draft.constraints??[]} onConstraintsChange={constraints=>setDraft(b=>({...b,constraints}))} points={(draft.profile??[]).map(p=>[p[0]*draft.size[0],p[1]*draft.size[1]])} bounds={[[-draft.size[0]/2,-draft.size[1]/2],[draft.size[0]/2,draft.size[1]/2]]} disabled={disabled} onChange={points=>setDraft(b=>{const size:[number,number,number]=[Math.max(b.size[0],...points.map(p=>Math.abs(p[0])*2)),Math.max(b.size[1],...points.map(p=>Math.abs(p[1])*2)),b.size[2]];return {...b,size,profile:points.map(p=>[p[0]/size[0],p[1]/size[1]])};})}/>}
 {draft.kind==='turret'?<details><summary>Shape placement</summary>{vector('center','Center XYZ · mm')}{vector('rotation_deg','Local rotation XYZ · °')}</details>:<>{vector('center','Center XYZ · mm')}{vector('rotation_deg','Local rotation XYZ · °')}</>}
 </>}
 {!valid&&<p className="warn">Check dimensions or constraints.</p>}
 </>;
}
