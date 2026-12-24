import type {Snapshot} from '../../types';
import type {useCollisions} from '../../shared/useCollisions';
export function CollisionControls({check,machine,onSelect}:{check:ReturnType<typeof useCollisions>;machine:Snapshot|null;onSelect:(id:string)=>void}){
 const label=(id:string)=>machine?.nodes.find(n=>n.id===id)?.label||id;
 const r=check.result;
 return <details className="collision-controls"><summary>Collisions{r?.collisions.length?' · '+r.collisions.length:check.enabled?' · on':''}</summary>
 <div className="two"><label className="check"><input type="checkbox" checked={check.enabled} onChange={e=>check.setEnabled(e.target.checked)}/>Monitor + pause</label><button disabled={!machine||check.checking} onClick={check.check}>{check.checking?'Checking…':'Check pose'}</button></div>
 <label className="check"><input type="checkbox" checked={check.includeFixed} onChange={e=>check.setIncludeFixed(e.target.checked)}/>Include fixed and mounting contacts</label>
 <small>Sampled closed-mesh overlaps &gt; 0.01 mm³. Monitored jog and playback wait for each pose check; this is sampled detection, not continuous collision detection. Hidden physical parts are included; display placeholders are unchecked.</small>
 {check.error&&<p role="alert">{check.error}</p>}
 {r&&<><p role="status">{r.collisions.length?`${r.collisions.length} interference pair(s)`:'No unexpected interference found'} · {check.stale?'last checked pose':'current pose'} · {r.solids} solids · {r.skipped.length} unchecked</p>
 {r.collisions.map(c=><div className="two" key={c.key}><button onClick={()=>onSelect(c.a)} title={'Select '+label(c.a)}>{label(c.a)} ↔ {label(c.b)} · {c.volume.toFixed(2)} mm³</button><button onClick={()=>check.ignore(c.key)} title="Exclude this intentional contact from checks">Ignore pair</button></div>)}
 {!!r.contacts?.length&&<details><summary>Mounting contacts ({r.contacts.length})</summary><small>Native spindle bearing / tailstock guide. Included in full contact inspection above.</small>{r.contacts.map(c=><div key={c.key}>{label(c.a)} / {label(c.b)} · {c.volume.toFixed(2)} mm³</div>)}</details>}
 {r.skipped.length>0&&<details><summary>Unchecked ({r.skipped.length})</summary>{r.skipped.map((s,i)=><div key={i}>{label(s.id)} · {s.reason}</div>)}</details>}</>}
 {check.ignored.length>0&&<button onClick={check.restore}>Restore {check.ignored.length} ignored pair(s)</button>}
 </details>;
}
