import type {StockSync} from './useStockFrameBuffer';
import type {StockPrimitive} from './useStockRemoval';
import {SpeedSlider} from '../../shared/SpeedSlider';
import {ViewIcon} from '../../shared/ViewIcon';
import {materialSetup} from '../../shared/materialExample.mjs';
import {setupAtMachinePosition,machineSample} from '../../shared/controllerMachine.mjs';
import {readDocument,controllerSetup as validateControllerSetup} from '../../shared/documentFiles.mjs';
import {backupProgramFiles,readBackupFiles,isBackupProgram} from '../../shared/backupPrograms.mjs';
import {frameAt,nextPlaybackTime,toolSelections,machineFrame,MotionBudget,PlaybackTiming,compactPlaybackFrames} from '../../shared/playback.mjs';
import {memo,useEffect,useMemo,useRef,useState} from 'react';
import {invoke} from '@tauri-apps/api/core';
import type {Snapshot} from '../../types';
import {validateSnapshot} from '../../shared/contracts';

type Axis={name:string;target:string;min:number;max:number;position:number;rotary:boolean};
type Channel={id:number;source:string;axes:Axis[];tools:{slot:number;radius:number;length:number;cut_length?:number;tip?:string}[];tool_change?:string;offsets:Record<string,Record<string,number>>};
type Setup={backup_program?:string;continue_stops?:boolean;channels:Channel[];files:Record<string,string>;macros:Record<string,string>;max_seconds:number};
export type ControllerSetup=Setup;
type Frame={time:number;positions:Record<string,number>;channels:{wcs?:string;id:number;file:string;line:number;tool:number;spindle:number;coolant:boolean;motion:number;feed?:number}[]};
type Preview={source?:string|null;index_axes:string[];tool_bindings:Record<string,string>;machine_key:string;can_apply:boolean;blocked_reason:string|null;report:{cut_primitives?:StockPrimitive[]|null;frames:Frame[];cut_samples:{time:number;tip:number[];tool:number;motion:number;radius:number;cut_length:number}[];events:{channel:number;file:string;line:number;text:string;time:number}[];warnings:string[];complete:boolean;duration:number;stop_reason:string|null}};
function initial(machine:Snapshot):Setup{
 if(machine.profile==='mill-demo')return materialSetup(machine);
 if(machine.profile==='ctx400'&&machine.name==='CTX400 · Native geometry'&&machine.axes.find(a=>a.letter==='X')?.position===372&&machine.axes.find(a=>a.letter==='Z')?.position===757)return machineSample(machine);
 const mapped=machine.axes.filter(a=>/^[XYZABC]$/.test(a.letter));
 const axes:Axis[]=mapped.length?mapped.map(a=>({name:a.letter,target:machine.profile==='native-cam'?'':a.letter,min:a.min,max:a.max,position:a.position,rotary:a.config.kind==='rotary'})):['X','Y','Z'].map(name=>({name,target:'',min:-1000,max:1000,position:0,rotary:false}));
 return {channels:[{id:1,tool_change:machine.turret_count>0?'direct':'m6',source:machine.profile==='native-cam'?'': 'G21 G90\nM30',axes,tools:[],offsets:{}}],files:{},macros:{},max_seconds:120};
}
function save(name:string,text:string){const url=URL.createObjectURL(new Blob([text],{type:'application/json'}));const a=document.createElement('a');a.href=url;a.download=name;a.click();setTimeout(()=>URL.revokeObjectURL(url),2000);}

const AptSource=memo(function AptSource({source,line}:{source:string;line:number}){
 const editor=useRef<HTMLPreElement>(null);
 const lines=useMemo(()=>source.split('\n').map((text,i)=><span key={i} data-line={i+1}><i aria-hidden="true">{i+1}</i>{text||' '}{'\n'}</span>),[source]);
 useEffect(()=>{
  const box=editor.current;if(!box)return;
  const previous=box.querySelector('.current-apt-line');previous?.classList.remove('current-apt-line');previous?.removeAttribute('aria-current');
  const current=box.querySelector<HTMLElement>(`[data-line="${line}"]`);if(!current)return;
  current.classList.add('current-apt-line');current.setAttribute('aria-current','step');
  const top=current.offsetTop; // the list is the offset parent
  if(top<box.scrollTop||top+current.offsetHeight>box.scrollTop+box.clientHeight)box.scrollTop=Math.max(0,top-box.clientHeight/2);
 },[line,source]);
 return <pre ref={editor} className="controller-apt-source" aria-label="Native path source" tabIndex={0}>{lines}</pre>;
});

export default function ControllerPanel({stockSync,checkMotion,collisionMonitoring,onStockPlayback,onWorkFrame,onOperation,stopRevision,machine,onMachine,active:visible,initialSetup,onSetup,disabled,onPlaybackChange,speed,onSpeed}:{stockSync:StockSync|null;onSpeed:(speed:number)=>void;onStockPlayback:(samples:Preview['report']['cut_samples'],time:number,primitives:StockPrimitive[]|null)=>void;checkMotion:(s:Snapshot)=>Promise<boolean>;collisionMonitoring:boolean;onWorkFrame:(label:string)=>void;onOperation:(name:string)=>void;stopRevision:number;speed:number;disabled:boolean;onPlaybackChange:(playing:boolean)=>void;machine:Snapshot;onMachine:(s:Snapshot)=>void;active:boolean;initialSetup:Setup|null;onSetup:(setup:Setup)=>void}){
 const[setup,setSetup]=useState<Setup>(()=>initialSetup??initial(machine)),[channel,setChannel]=useState(0),[preview,setPreview]=useState<Preview|null>(null),[index,setIndex]=useState(0),[playing,setPlaying]=useState(false),[busy,setBusy]=useState(false),[error,setError]=useState(''),[apply,setApply]=useState(false),[config,setConfig]=useState(''),[generation,setGeneration]=useState(0);
 const [timing,setTiming]=useState<ReturnType<PlaybackTiming['sample']>|null>(null);
 const [time,setTime]=useState(0),[positioning,setPositioning]=useState(false);const cursor=useRef(0),motionVersion=useRef(0),rate=useRef(speed);rate.current=speed;
 const input=useRef<HTMLInputElement>(null),folder=useRef<HTMLInputElement>(null),session=useRef<HTMLInputElement>(null),pending=useRef(false),mounted=useRef(true),revision=useRef(0),latestStep=useRef<Snapshot|null>(null);
 useEffect(()=>{mounted.current=true;return()=>{mounted.current=false;motionVersion.current++;};},[]);
 useEffect(()=>{if(!visible||disabled){setPlaying(false);motionVersion.current++;}},[visible,disabled]);
 useEffect(()=>{setPlaying(false);motionVersion.current++;},[stopRevision]);
 useEffect(()=>{onPlaybackChange(playing||positioning);return()=>onPlaybackChange(false);},[playing,positioning,onPlaybackChange]);
 useEffect(()=>{onSetup(setup);},[setup,onSetup]);
 useEffect(()=>{if(visible&&(machine.profile==='native-cam'||machine.profile==='mill-demo')&&!preview&&!pending.current)void compile(false);},[visible,machine.profile]);
 useEffect(()=>{onStockPlayback(preview?.report.cut_samples??[],time,preview?.report.cut_primitives??null);},[preview,time,onStockPlayback]);
 const active=setup.channels[channel]??setup.channels[0],baseFrame=preview?.report.frames[index];
 // Native APT frames describe the move ending at their timestamp.
 const frame=preview?.source&&baseFrame&&time>baseFrame.time+1e-9?preview.report.frames[Math.min(index+1,preview.report.frames.length-1)]:baseFrame;
 const operation=visible?frame?.channels[0]?.file??'':'';
 useEffect(()=>{onOperation(operation);},[operation,onOperation]);
 function change(next:Setup){revision.current++;motionVersion.current++;setSetup(next);setPreview(null);setPlaying(false);setIndex(0);cursor.current=0;setTime(0);setTiming(null);setError('');setGeneration(g=>g+1);}
 const stockCommit=useRef<(()=>void)|null>(null);
 function publishStep(){const state=latestStep.current;latestStep.current=null;if(mounted.current){stockCommit.current?.();stockCommit.current=null;if(state)onMachine(state);}}
 async function applyStep(p:Preview,f:{positions:Record<string,number>;channels:Frame['channels']},elapsed:number,isPositioning:boolean){
  const result=await invoke<{machine:unknown;reached:boolean}>('controller_apply',{...machineFrame(f.positions,p.index_axes),tools:toolSelections(f.channels,p.tool_bindings),machineKey:p.machine_key,elapsedSeconds:elapsed,speed:rate.current,positioning:isPositioning,collisionMonitoring});
  const state=validateSnapshot(result.machine);latestStep.current=state;if(!await checkMotion(state)){motionVersion.current++;setPlaying(false);throw new Error('Motion paused by collision monitoring');}return result.reached;
 }
 async function positionTo(p:Preview,f:Frame){
  const version=++motionVersion.current;setPositioning(true);let last=performance.now();const budget=new MotionBudget();
  try{while(mounted.current&&version===motionVersion.current){const now=await new Promise<number>(resolve=>requestAnimationFrame(resolve));if(!mounted.current||version!==motionVersion.current)return false;budget.add((now-last)/1000);last=now;const deadline=performance.now()+8;try{for(let steps=0;steps<128&&performance.now()<deadline;steps++){const elapsed=budget.take(rate.current,false);if(!elapsed)break;const reached=await applyStep(p,f,elapsed,true);if(!mounted.current||version!==motionVersion.current)return false;if(reached)return true;}}finally{publishStep();}}return false;}
  finally{if(mounted.current)setPositioning(false);}
 }
 async function compile(start=false){
  if(pending.current||disabled)return;const version=revision.current;pending.current=true;setBusy(true);setPlaying(false);setError('');setPreview(null);setTiming(null);
  try{
   const live=machine.profile==='native-cam'?machine:validateSnapshot(await invoke('machine_snapshot'));
   const request=setupAtMachinePosition(setup,live);setSetup(request);
   const result=await invoke<Preview>('controller_preview',{request:{...request,files:backupProgramFiles(request.files,setup.backup_program)}});
   if(!mounted.current||version!==revision.current)return;
   if(!result.source)result.report.frames=compactPlaybackFrames(result.report.frames);
   if(machine.profile==='native-cam')onMachine(validateSnapshot(await invoke('machine_snapshot')));setPreview(result);if(result.source&&machine.profile==='native-cam')setSetup(old=>({...old,channels:old.channels.map((c,i)=>i===0?{...c,source:result.source!}:c)}));setApply(result.can_apply);setIndex(0);cursor.current=result.report.frames[0]?.time??0;setTime(cursor.current);
   if(start&&result.can_apply&&result.report.frames.length){
    const reached=await positionTo(result,result.report.frames[0]);
    if(reached&&mounted.current&&version===revision.current)setPlaying(true);
   }
  }catch(e){if(mounted.current)setError(String(e));}finally{pending.current=false;if(mounted.current)setBusy(false);}
 }
 async function seek(next:number){if(pending.current||!preview||disabled)return false;pending.current=true;setBusy(true);try{const f=preview.report.frames[next];if(apply&&preview.can_apply&&!await positionTo(preview,f))return false;if(mounted.current){setIndex(next);cursor.current=f.time;setTime(f.time);if(f.channels[0]?.wcs)onWorkFrame(f.channels[0].wcs);}return true;}catch(e){if(mounted.current){setError(String(e));setPlaying(false);}return false;}finally{pending.current=false;if(mounted.current)setBusy(false);}}

 useEffect(()=>{
  if(!playing||!preview||disabled)return;
  const frames=preview.report.frames;if(!frames.length){setPlaying(false);return;}
  const end=frames[frames.length-1].time,version=revision.current;let last=performance.now();
  const clock=new PlaybackTiming(last,cursor.current);setTiming(null);
  let cancelled=false,animation=0;const budget=new MotionBudget();let held:ReturnType<typeof frameAt>|null=null;
  async function tick(now:number){
   if(cancelled)return;
   if(pending.current){animation=requestAnimationFrame(tick);return;}
   pending.current=true;let advanced:ReturnType<typeof frameAt>|null=null;
   try{
    budget.add((now-last)/1000);last=now;const deadline=performance.now()+8;
    if(!collisionMonitoring){
     // Rust visits prepared path boundaries internally; one snapshot per display tick.
     if(stockSync&&budget.seconds<1/30){animation=requestAnimationFrame(tick);return;}
     const elapsed=stockSync?1/30:budget.seconds;budget.seconds=stockSync?Math.max(0,Math.min(.1,budget.seconds-elapsed)):0;
     let prepared:Awaited<ReturnType<StockSync['next']>>|null=null;
     if(stockSync){const waiting=performance.now();prepared=await stockSync.next({samples:preview!.report.cut_samples,primitives:preview!.report.cut_primitives??null},cursor.current,end,speed);last+=performance.now()-waiting;if(cancelled||!mounted.current||version!==revision.current)return;}
     const target=prepared?.time??Math.min(end,cursor.current+elapsed*speed);
     if(target>cursor.current+1e-9){
      let actual=target;
      if(apply&&preview!.can_apply){
       const result=await invoke<{machine:unknown;time:number;processed:number}>('controller_advance',{machineKey:preview!.machine_key,fromTime:cursor.current,toTime:target,collisionMonitoring:false});
       latestStep.current=validateSnapshot(result.machine);actual=result.time;
      }
      if(!mounted.current||version!==revision.current)return;
      if(stockSync&&prepared){if(Math.abs(actual-prepared.time)>1e-8)prepared=await stockSync.exact({samples:preview!.report.cut_samples,primitives:preview!.report.cut_primitives??null},actual);stockCommit.current=prepared.commit;}
      budget.add(Math.max(0,(target-actual)/speed));cursor.current=actual;advanced=frameAt(frames,actual);
      if(cancelled){setTime(actual);setIndex(advanced.index);return;}
      if(actual>=end){setPlaying(false);return;}
     }
    }else for(let steps=0;steps<128&&!cancelled&&performance.now()<deadline;steps++){
     // A short APT block consumes only its own duration, not a whole render slice.
     // Keep the remaining budget for the following block; never skip its corner.
     const boundary=nextPlaybackTime(frames,cursor.current,.05,speed);
     const elapsed=budget.take(speed,false,held?Infinity:(boundary-cursor.current)/speed);if(!elapsed)break;
     // Finish the same bounded target before advancing the source clock.
     const sample=held??frameAt(frames,nextPlaybackTime(frames,cursor.current,elapsed,speed));let reached=true;
     const prepared=stockSync?await stockSync.exact({samples:preview!.report.cut_samples,primitives:preview!.report.cut_primitives??null},sample.time):null;
     if(cancelled||!mounted.current||version!==revision.current)return;
     if(apply&&preview!.can_apply)reached=await applyStep(preview!,{positions:sample.positions,channels:frames[sample.index].channels},elapsed,false);
     if(cancelled||!mounted.current||version!==revision.current)return;
     held=reached?null:sample;
     if(reached){stockCommit.current=prepared?.commit??null;cursor.current=sample.time;advanced=sample;}else if(stockSync){latestStep.current=null;}
     if(reached&&sample.time>=end){setPlaying(false);return;}
    }
   }catch(e){if(stockSync&&!advanced){latestStep.current=null;stockCommit.current=null;}if(mounted.current&&!cancelled){setError(String(e));setPlaying(false);}return;}
   finally{if(mounted.current&&!cancelled)setTiming(clock.sample(performance.now(),cursor.current,speed));if(advanced&&mounted.current&&!cancelled&&version===revision.current){setTime(advanced.time);setIndex(advanced.index);const wcs=frames[advanced.index].channels[0]?.wcs;if(wcs)onWorkFrame(wcs);}publishStep();pending.current=false;}
   if(!cancelled)animation=requestAnimationFrame(tick);
  }
  animation=requestAnimationFrame(tick);
  return()=>{cancelled=true;cancelAnimationFrame(animation);if(mounted.current)setTiming(clock.sample(performance.now(),cursor.current,speed));};
 },[playing,preview,apply,speed,disabled,collisionMonitoring,stockSync]);
 async function open(file?:File){if(!file)return;if(file.size>1_000_000){setError('Program exceeds 1 MB');return;}const source=await file.text();change({...setup,backup_program:undefined,channels:setup.channels.map((c,i)=>i===channel?{...c,source}:c)});}
 async function loadFolder(list:FileList|null){if(!list)return;try{const {files,skipped}=await readBackupFiles(list);change({...setup,files,backup_program:undefined});setError(skipped?`${skipped} unsupported files skipped.`:'');}catch(e){setError(String(e));}}
 async function job(name:string){try{const selection=await invoke<{channel:number;name:string;source:string}[]>('controller_job',{job:setup.files[name],files:backupProgramFiles(setup.files,name)});const channels=selection.map(s=>{const old=setup.channels.find(c=>c.id===s.channel);return old?{...old,source:s.source}:{...setup.channels[0],id:s.channel,source:s.source,axes:setup.channels[0].axes.map(a=>({...a,target:''})),offsets:{}}});change({...setup,backup_program:name,channels});setChannel(0);}catch(e){setError(String(e));}}
 return <section className="controller-panel" aria-label="Controller NC editor">
  <div className="controller-toolbar"><strong>{machine.profile==='native-cam'?(active?.source?.startsWith('; TopSolid')?'Path':'APT'):'NC'}</strong>{setup.channels.length>1&&<select aria-label="NC channel" value={channel} disabled={busy||playing} onChange={e=>setChannel(Number(e.target.value))}>{setup.channels.map((c,i)=><option key={c.id} value={i}>CH{c.id}</option>)}</select>}
   {machine.profile!=='native-cam'&&<details className="controller-files" onClick={e=>{if(e.target instanceof HTMLButtonElement)e.currentTarget.open=false;}}><summary>File</summary><div>
    <button disabled={busy||playing} onClick={()=>input.current?.click()}>Open NC</button><button disabled={busy||playing} onClick={()=>folder.current?.click()}>Open backup</button><button disabled={busy||playing} onClick={()=>session.current?.click()}>Open setup</button><button onClick={()=>save('controller.vmill-nc.json',JSON.stringify({...setup,schema:'vmill-controller/1'},null,2))}>Save setup</button>
    {machine.profile!=='native-cam'&&<button disabled={busy||playing} onClick={()=>{try{change(machineSample(machine));setChannel(0);}catch(e){setError(String(e));}}}>Machine sample</button>}
   </div></details>}
   {preview&&<small title="Program time is calculated at 100%. Playback target includes the current override. Elapsed excludes initial positioning and pauses.">{collisionMonitoring?'Checked playback - ':''}Program {preview.report.duration.toFixed(2)} s | @{Math.round(speed*100)}% {(preview.report.duration/speed).toFixed(2)} s{timing&&<> | Elapsed {timing.wall_seconds.toFixed(2)} s</>}</small>}
  </div>
  <input hidden ref={input} type="file" accept=".nc,.mpf,.spf,.txt" onChange={e=>{void open(e.target.files?.[0]);e.target.value='';}}/>
  <input hidden ref={folder} type="file" multiple {...{webkitdirectory:'',directory:''}} onChange={e=>{void loadFolder(e.target.files);e.target.value='';}}/>
  <input hidden ref={session} type="file" accept=".json" onChange={async e=>{const f=e.target.files?.[0];e.target.value='';if(!f)return;try{if(f.size>12_000_000)throw new Error('Setup exceeds 12 MB');const doc=readDocument(await f.text());if(!doc.setup)throw new Error('This machine project has no controller setup. Open it with the main Open button.');change(doc.setup);setChannel(0);}catch(e){setError(String(e));}}}/>
  {preview?.blocked_reason&&<div className="controller-status" role="status">{preview.blocked_reason}{machine.profile!=='native-cam'&&<button disabled={busy||playing} onClick={()=>{try{change(machineSample(machine));setChannel(0);}catch(e){setError(String(e));}}}>Load machine sample</button>}</div>}
  <div className="controller-toolbar controller-transport"><button className="primary transport-play" title={positioning?'Stop positioning':playing?'Pause':'Play edited NC'} aria-label={positioning?'Stop positioning':playing?'Pause':'Play'} disabled={(busy&&!positioning)||disabled} onClick={async()=>{
    if(positioning){motionVersion.current++;setPlaying(false);return;}
    if(playing){setPlaying(false);return;}
    if(!preview||(machine.profile!=='native-cam'&&(cursor.current<=preview.report.frames[0].time+1e-9||index>=preview.report.frames.length-1))){await compile(true);return;}
    if(machine.profile==='native-cam'&&index>=preview.report.frames.length-1){if(await seek(0))setPlaying(true);return;}
    // Resume at the interpolated paused position, not the preceding NC boundary.
    const sample=frameAt(preview.report.frames,cursor.current);
    if(!apply||!preview.can_apply||await positionTo(preview,{...sample,channels:preview.report.frames[sample.index].channels}))setPlaying(true);
   }}><ViewIcon name={positioning?'stop':playing?'pause':'play'}/><span>{positioning?'Stop':busy?'Preparing...':playing?'Pause':'Play'}</span></button><button disabled={!preview||playing||busy} onClick={()=>void seek(0)} title="Reset" aria-label="Reset simulation"><ViewIcon name="rewind"/></button><button disabled={!preview||playing||busy||index>=(preview?.report.frames.length??0)-1} onClick={()=>{if(!preview)return;const here=preview.report.frames[index];const next=preview.report.frames.findIndex((f,i)=>i>index&&f.channels.some((c,j)=>c.line!==here.channels[j]?.line||c.file!==here.channels[j]?.file));void seek(next<0?preview.report.frames.length-1:next);}} title="Next NC block" aria-label="Step block"><ViewIcon name="step"/></button><input aria-label="Controller timeline" type="range" min={0} max={Math.max(0,(preview?.report.frames.length??1)-1)} value={index} disabled={!preview||playing||busy} onChange={e=>void seek(Number(e.target.value))}/><SpeedSlider speed={speed} onChange={onSpeed}/></div>
  <div className="controller-editor">{machine.profile==='native-cam'?<AptSource source={active?.source??''} line={frame?.channels.find(c=>c.id===active?.id)?.line??0}/>:<textarea aria-label="NC source" readOnly={machine.profile==='native-cam'} spellCheck={false} disabled={busy||playing} value={active?.source??''} onChange={e=>change({...setup,channels:setup.channels.map((c,i)=>i===channel?{...c,source:e.target.value}:c)})}/>}<div className="controller-readout">{frame?<><b>{time.toFixed(2)} s</b>{machine.tips.filter(t=>t.active).map(t=><div key={t.id} title={t.point.map(v=>v.toFixed(3)).join(' / ')+' mm'}>{machine.nodes.find(n=>n.id===t.id)?.label||t.id}</div>)}{frame.channels.map(c=><p key={c.id}>CH{c.id} · {c.file}:{c.line}<br/>T{c.tool} · S{c.spindle}{Number.isFinite(c.feed)&&<> · {c.motion===0?'G0':`F${Number(c.feed!.toFixed(3))}`}</>}</p>)}{Object.entries(frameAt(preview!.report.frames,time).positions).map(([k,v])=><div key={k}>{k} <output>{v.toFixed(3)}</output></div>)}</>:<p>Ready</p>}</div></div>

  {error&&<p role="alert" className="controller-error">{error}</p>}
  {machine.profile!=='native-cam'&&<details className="controller-setup"><summary>Setup</summary>
  <details><summary>Tools ({active?.tools.length??0})</summary>
   <label>Activate on <select aria-label="Tool change mode" disabled={busy||playing} value={active?.tool_change??'direct'} onChange={e=>change({...setup,channels:setup.channels.map((c,i)=>i===channel?{...c,tool_change:e.target.value}:c)})}><option value="direct">T</option><option value="m6">M6</option></select></label>
   <div className="controller-tool-table">{active?.tools.map((t,ti)=><div key={ti}>
    <input aria-label={`Tool ${ti+1} T number`} title="T number" type="number" min="1" step="1" value={t.slot} disabled={busy||playing} onChange={e=>change({...setup,channels:setup.channels.map((c,i)=>i===channel?{...c,tools:c.tools.map((v,j)=>j===ti?{...v,slot:Number(e.target.value)}:v)}:c)})}/>
    <select aria-label={`T${t.slot} mounted cutting point`} title="Mounted tool and cutting point" value={t.tip??''} disabled={busy||playing} onChange={e=>change({...setup,channels:setup.channels.map((c,i)=>i===channel?{...c,tools:c.tools.map((v,j)=>j===ti?{...v,tip:e.target.value}:v)}:c)})}><option value="">Select mounted tool</option>{machine.tips.map(p=><option key={p.id} value={p.id}>{machine.nodes.find(n=>n.id===p.id)?.label||p.id}</option>)}</select>
    {(['radius','length','cut_length'] as const).map(field=><input key={field} aria-label={`T${t.slot} ${field}`} title={`${field==='radius'?'Cutter radius':field==='length'?'Gauge length':'Cutting length'} (mm)`} type="number" min="0" step="any" value={t[field]??0} disabled={busy||playing} onChange={e=>change({...setup,channels:setup.channels.map((c,i)=>i===channel?{...c,tools:c.tools.map((v,j)=>j===ti?{...v,[field]:Number(e.target.value)}:v)}:c)})}/>)}
    <button aria-label={`Remove T${t.slot}`} title="Remove tool mapping" disabled={busy||playing} onClick={()=>change({...setup,channels:setup.channels.map((c,i)=>i===channel?{...c,tools:c.tools.filter((_,j)=>j!==ti)}:c)})}>×</button>
   </div>)}</div>
   <button disabled={busy||playing} onClick={()=>change({...setup,channels:setup.channels.map((c,i)=>i===channel?{...c,tools:[...c.tools,{slot:Math.max(0,...c.tools.map(t=>t.slot))+1,tip:'',radius:0,length:0,cut_length:0}]}:c)})}>+ Tool</button>
  </details>
  <div className="axis-bindings" aria-label="Controller axis bindings">{setup.channels.flatMap((c,ci)=>c.axes.map((a,ai)=><label key={`${c.id}:${a.name}`}>CH{c.id} {a.name} →<select aria-label={`CH${c.id} ${a.name} physical axis`} value={a.target} disabled={busy||playing||disabled||machine.profile==='native-cam'} onChange={e=>{const target=e.target.value,m=machine.axes.find(x=>x.letter===target);change({...setup,channels:setup.channels.map((ch,j)=>j===ci?{...ch,axes:ch.axes.map((ax,k)=>k===ai?{...ax,target,...(m?{min:m.min,max:m.max,position:m.position}:{} )}:ax)}:ch)});}}><option value="">Preview only</option>{machine.axes.filter(m=>m.letter!=='T'&&(m.config.kind==='rotary')===a.rotary).map(m=><option key={m.letter} value={m.letter}>{m.letter}{m.config.physical_per_program===.5?' (diameter)':''}</option>)}</select></label>))}</div>
<label><input type="checkbox" checked={apply} disabled={!preview?.can_apply||playing} onChange={e=>setApply(e.target.checked)}/> Machine motion</label>  <label><input type="checkbox" checked={setup.continue_stops??false} disabled={busy||playing} onChange={e=>change({...setup,continue_stops:e.target.checked})}/> Ignore M0/M1</label>  <details onToggle={e=>{if(e.currentTarget.open)setConfig(JSON.stringify(setup,null,2));}}><summary>Controller JSON</summary><textarea key={generation} className="controller-config" aria-label="Controller configuration JSON" value={config} onChange={e=>setConfig(e.target.value)}/><button disabled={busy||playing} onClick={()=>{try{const data=validateControllerSetup(JSON.parse(config));change(data);setChannel(0);}catch(e){setError(String(e));}}}>Apply setup</button></details>
  </details>}
  {Object.keys(setup.files).length>0&&<details><summary>Backup programs ({Object.keys(setup.files).length})</summary><select aria-label="Load backup program" defaultValue="" onChange={e=>{const name=e.target.value;if(!name)return;if(/\.job$/i.test(name))void job(name);else change({...setup,backup_program:name,channels:setup.channels.map((c,i)=>i===channel?{...c,source:setup.files[name]}:c)});e.target.value='';}}><option value="">Load a program or JOB…</option>{Object.keys(setup.files).filter(isBackupProgram).sort().map(k=><option key={k}>{k}</option>)}</select></details>}
  {preview&&<details><summary>Diagnostics ({preview.report.events.length})</summary>{timing&&<p title="Active playback only; initial positioning and pauses excluded. Expected duration includes the selected speed override.">Timing - expected {timing.expected_seconds.toFixed(2)} s | elapsed {timing.wall_seconds.toFixed(2)} s | {(timing.ratio*100).toFixed(1)}%</p>}{preview.report.warnings.map(w=><p key={w}>{w}</p>)}{preview.report.events.slice(0,200).map((e,i)=><div key={i}>{e.time.toFixed(2)} s · CH{e.channel} · {e.file}:{e.line} · {e.text}</div>)}</details>}
 </section>;
}
