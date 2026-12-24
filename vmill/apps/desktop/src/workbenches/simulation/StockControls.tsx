import {ViewIcon} from '../../shared/ViewIcon';
import type {RemovalMesh,StockSample} from './useStockRemoval';
import StockPanel from './StockPanel';
export type DisplayControl={available:boolean;visible:boolean;solid:boolean;edges:boolean;onVisible:()=>void;onSolid:()=>void;onEdges:()=>void};
type Props={tools:DisplayControl;holders:DisplayControl;stockEdges:boolean;onStockEdges:()=>void;partEdges:boolean;onPartEdges:()=>void;mode:'grid'|'sweep';onMode:(v:'grid'|'sweep')=>void;sweepTolerance:number;onSweepTolerance:(v:number)=>void;sweepAvailable:boolean;removalSupported:boolean;hasStock:boolean;show:boolean;onShow:()=>void;cell:number;onCell:(v:number)=>void;solid:boolean;onSolid:()=>void;mesh:RemovalMesh|null;error:string;pending:boolean;samples:StockSample[];hasPart:boolean;showPart:boolean;onPart:()=>void;partSolid:boolean;onPartSolid:()=>void;partMesh:RemovalMesh|null;reason:string};
function DisplayButtons({label,available,visible,solid,edges,onVisible,onSolid,onEdges,description}:{label:string;available:boolean;visible:boolean;solid:boolean;edges:boolean;onVisible:()=>void;onSolid:()=>void;onEdges:()=>void;description:string}){
 return <div className="stock-display-group" role="group" aria-label={`${label} display`}>
  <button className="stock-visibility" disabled={!available} aria-label={`${label} visibility`} aria-pressed={visible} title={`${visible?'Hide':'Show'} ${description}`} onClick={onVisible}><ViewIcon name={visible?'eye':'hide'}/><span>{label}</span></button>
  <button disabled={!available} aria-label={`${label} translucent`} aria-pressed={!solid} title={`Make ${label.toLowerCase()} ${solid?'translucent':'solid'}`} onClick={onSolid}><ViewIcon name="fade"/></button>
  <button disabled={!available} aria-label={`${label} edges`} aria-pressed={edges} title={`${edges?'Hide':'Show'} ${label.toLowerCase()} edges`} onClick={onEdges}><ViewIcon name="edges"/></button>
 </div>;
}
export function StockControls(p:Props){
 return <div className="stock-controls">
  <DisplayButtons label="Stock" available={p.hasStock} visible={p.show} solid={p.solid} edges={p.stockEdges} onVisible={p.onShow} onSolid={p.onSolid} onEdges={p.onStockEdges} description="live stock"/>
  <DisplayButtons label="Part" available={p.hasPart} visible={p.showPart} solid={p.partSolid} edges={p.partEdges} onVisible={p.onPart} onSolid={p.onPartSolid} onEdges={p.onPartEdges} description={p.removalSupported?'NC machined result':'identified CAD part'}/>
  <DisplayButtons label="Tools" {...p.tools} description="tools (combined tool/holder assets stay together)"/>
  <DisplayButtons label="Holders" {...p.holders} description="separate tool holders"/>
  <details className="stock-settings"><summary aria-label="Removal settings" title="Removal settings"><ViewIcon name="settings"/></summary>
   <div className="stock-settings-popup">
    {p.removalSupported&&<><label>Removal <select aria-label="Removal engine" value={p.mode} onChange={e=>p.onMode(e.target.value as 'grid'|'sweep')}><option value="grid">Live grid (fast)</option><option value="sweep">Solid Boolean (slower)</option></select></label>{p.mode==='sweep'&&<label>Tolerance <select aria-label="Sweep tolerance" value={p.sweepTolerance} onChange={e=>p.onSweepTolerance(Number(e.target.value))}>{[.1,.05,.025,.01,.005].map(v=><option key={v} value={v}>{v} mm</option>)}</select></label>}</>}
    {(p.mode==='grid'||!p.removalSupported)&&<label>Grid <select aria-label="Stock resolution" disabled={!p.removalSupported&&p.samples.length<2} value={p.cell} onChange={e=>p.onCell(Number(e.target.value))}>{[1,.5,.25,.15,.1,.05,.01].map(v=><option key={v} value={v}>{v} mm{v===.01?' (finished)':''}</option>)}</select></label>}
    {p.removalSupported&&p.mode==='grid'&&p.cell<.05&&<small>Live: 0.05 mm. Result: {p.cell} mm.</small>}
    {!p.removalSupported&&<p>{p.reason}</p>}
    {!p.removalSupported&&p.samples.length>1&&<StockPanel samples={p.samples} cell={p.cell}/>}
   </div>
  </details>

 </div>;
}

export function StockStatus(p:Pick<Props,'mesh'|'mode'|'sweepTolerance'|'removalSupported'|'sweepAvailable'|'samples'|'error'|'pending'|'showPart'|'partMesh'>){
 return <div className="stock-status" aria-label="Stock calculation status">
  {p.mesh&&<small title={`${p.mesh.engine}; ${p.mesh.cell} mm ${p.mode==='sweep'?'sweep tolerance':'grid'}; cut ${p.mesh.cut_ms.toFixed(1)} ms, mesh ${p.mesh.mesh_ms.toFixed(1)} ms${p.mesh.round_trip_ms===undefined?'':`, worker ${p.mesh.round_trip_ms.toFixed(1)} ms`}; ${p.mesh.changed_tiles}/${p.mesh.tiles.length} tiles, ${(p.mesh.transfer_bytes/1024).toFixed(1)} KiB. ${p.mesh.source_path_tolerance_mm===null?'Source path tolerance unknown (sampled).':p.mode==='sweep'?`Polygonal cutter and chordal path tolerance ${p.sweepTolerance} mm; fixed +Z flat cutter. Not analytical BREP.`:`Direct primitives; arc sagitta <= ${p.mesh.source_path_tolerance_mm} mm. Grid error is separate.`}`}>Removed {((p.mesh.before-p.mesh.after)/1000).toFixed(2)} cm3</small>}
  {p.removalSupported&&p.mode==='sweep'&&!p.sweepAvailable&&p.samples.length>1&&<small role="alert">Sweeps require verified XYZ primitives. Select Live grid for sampled paths.</small>}
  {p.error&&<small role="alert">{p.error}</small>}
  <small className="stock-pending" style={{visibility:p.pending?'visible':'hidden'}}>{p.showPart&&!p.partMesh?'Calculating result...':'Updating...'}</small>
 </div>;
}
