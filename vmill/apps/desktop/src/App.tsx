import {useStockFrameBuffer} from './workbenches/simulation/useStockFrameBuffer';
import {displayRoles} from './shared/displayRoles.mjs';
import {useSweepRemoval} from './workbenches/simulation/useSweepRemoval';
import {StockControls,StockStatus} from './workbenches/simulation/StockControls';
import {materialStock} from './shared/materialExample.mjs';
import {SpeedSlider} from './shared/SpeedSlider';
import {useStockRemoval,type StockSample,type StockPrimitive} from './workbenches/simulation/useStockRemoval';
import {listen} from '@tauri-apps/api/event';
import {ViewIcon} from './shared/ViewIcon';
import {FaceSketchEditor} from './workbenches/cad/FaceSketchEditor';
import {planeFrame,selectedPlane,type SketchPlane} from './shared/faceSketch.mjs';
import {sceneCoordinates,type NativeFrameEvidence} from './shared/sceneCoordinates.mjs';
import {offsetByTarget,setWorkOffset} from './shared/workCoordinates.mjs';
import {machineSample} from './shared/controllerMachine.mjs';
import {useAxisSweep} from './shared/useAxisSweep';
import {useCollisions} from './shared/useCollisions';
import {CollisionControls} from './workbenches/simulation/CollisionControls';
import {ConnectEditor} from './workbenches/machine/ConnectEditor';
import type {ConnectionEndpoint} from './types';
import {useLiveApply} from './shared/useLiveApply';
import {initPocketEngine} from './shared/pocketBoolean.mjs';
import {useMachineJog} from './shared/useMachineJog';
import {readDocument} from './shared/documentFiles.mjs';
import type {ControllerSetup} from './workbenches/simulation/ControllerPanel';
import {savedRenderStyle,surfaceColor,type Finish} from './shared/renderStyle';
import {KinematicsPanel} from './workbenches/machine/KinematicsPanel';
import {NativeCamPanel,type NativeCamData} from './NativeCamPanel';
import {aptScenePreview} from './shared/aptScenePreview.mjs';
import {millingScenePath} from './shared/millingPath.mjs';
import {nativePlacementKey} from './shared/nativePlacementKey.mjs';
import {nativeStockPreview} from './shared/nativeStockPreview.mjs';
import { useEffect,useRef,useState,useMemo,useCallback,lazy,Suspense } from 'react';
import { backend } from './api';
import {ErrorBoundary} from './shared/ErrorBoundary';
import {name,fmt,triple,download} from './shared/editorUtils';
import {Fields,MountFields,AxisEditor} from './workbenches/machine/AxisEditor';
import {ParametricBodyEditor} from './workbenches/machine/ParametricBodyEditor';
import {Tree} from './workbenches/machine/Tree';
import {RefSelect} from './workbenches/cad/RefSelect';
const MachineView=lazy(()=>import('./MachineView').then(m=>({default:m.MachineView})));
import LayoutEditor from './workbenches/machine/TurretEditor';
const ControllerPanel=lazy(()=>import('./workbenches/simulation/ControllerPanel'));
const SimulationPanel=lazy(()=>import('./workbenches/simulation/SimulationPanel'));
import { SAMPLE_NC } from './sampleNC';
import { nudgeMount, type MountKind } from './mountNudge';
import { fromSnapshot } from '../docs/data.mjs';
import type { Snapshot,Assets,NcMove,Triple,Pick,PickMode,Gizmo,ReferenceInfo,SurfacePick } from './types';
export default function App(){
 const controllerSetup=useRef<ControllerSetup|null>(null),controllerOwner=useRef('');const[controllerRevision,setControllerRevision]=useState(0);
 const [faceSketch,setFaceSketch]=useState<{id:string;plane:SketchPlane}|null>(null);
 const [legacyPreview,setLegacyPreview]=useState(false);
 const [nativeData,setNativeData]=useState<NativeCamData|null>(null),[pathView,setPathView]=useState(false),[showStock,setShowStock]=useState(true),[showPart,setShowPart]=useState(false),[partSolid,setPartSolid]=useState(true);
 const [stockCell,setStockCell]=useState(.15),[removalMode,setRemovalMode]=useState<'grid'|'sweep'>('grid'),[sweepTolerance,setSweepTolerance]=useState(.025);
 const [showTools,setShowTools]=useState(true),[toolsSolid,setToolsSolid]=useState(true),[toolsEdges,setToolsEdges]=useState(true);
 const [showHolders,setShowHolders]=useState(true),[holdersSolid,setHoldersSolid]=useState(true),[holdersEdges,setHoldersEdges]=useState(true);
 const [stockEdges,setStockEdges]=useState(false),[partEdges,setPartEdges]=useState(true);
 const [stockSolid,setStockSolid]=useState(false),[stockPlayback,setStockPlayback]=useState<{samples:StockSample[];time:number;primitives:StockPrimitive[]|null}>({samples:[],time:0,primitives:null});
 const receiveStockPlayback=useCallback((samples:StockSample[],time:number,primitives:StockPrimitive[]|null)=>setStockPlayback({samples,time,primitives}),[]);
 const [nativeFrames,setNativeFrames]=useState<NativeFrameEvidence|null>(null),[showFrames,setShowFrames]=useState(true);
 const [playedOperation,setPlayedOperation]=useState('');
 const [workFrame,setWorkFrame]=useState('G54'),[coordinateSetup,setCoordinateSetup]=useState<ControllerSetup|null>(null);
 const [fadeOthers,setFadeOthers]=useState(()=>{try{return localStorage.getItem('vmill.viewport.fadeOthers')!=='false'}catch{return true}}),[hiddenFaces,setHiddenFaces]=useState<Record<string,string[]>>({}),[viewHiddenBodies,setViewHiddenBodies]=useState<string[]>([]);
 useEffect(()=>{try{localStorage.setItem('vmill.viewport.fadeOthers',String(fadeOthers));}catch{}},[fadeOthers]);

 const [controllerRunning,setControllerRunning]=useState(false);const [speed,setSpeed]=useState(1);
 useEffect(()=>{const close=(e:Event)=>{for(const menu of document.querySelectorAll<HTMLDetailsElement>('.viewbuttons details[open]'))if(e instanceof KeyboardEvent?e.key==='Escape':!menu.contains(e.target as globalThis.Node))menu.open=false;};const opened=(e:Event)=>{const target=e.target;if(target instanceof HTMLDetailsElement&&target.open&&target.closest('.viewbuttons'))for(const other of document.querySelectorAll<HTMLDetailsElement>('.viewbuttons details[open]'))if(other!==target)other.open=false;};document.addEventListener('pointerdown',close);document.addEventListener('keydown',close);document.addEventListener('toggle',opened,true);return()=>{document.removeEventListener('pointerdown',close);document.removeEventListener('keydown',close);document.removeEventListener('toggle',opened,true);};},[]);
 const [renderStyle,setRenderStyle]=useState(savedRenderStyle),[kinematics,setKinematics]=useState(true),[jointAxes,setJointAxes]=useState(false);


 useEffect(()=>{try{localStorage.setItem('vmill.viewport.render.v1',JSON.stringify(renderStyle));}catch{}},[renderStyle]);
 const [machine,setMachine]=useState<Snapshot|null>(null),[assets,setAssets]=useState<Assets>({}),[selected,setSelected]=useState('turret');
 useEffect(()=>{setPathView(false);if(machine?.profile!=='native-cam'){setNativeData(null);setNativeFrames(null);}},[machine?.profile,machine?.name,assets]);
 const stockEndTime=Math.max(stockPlayback.samples.at(-1)?.time??0,stockPlayback.primitives?.at(-1)?.end_time??0);
 const gridStock=useStockFrameBuffer(machine?.profile==='mill-demo'&&removalMode==='grid',stockPlayback,stockPlayback.time,controllerRunning,Math.max(.05,stockCell),materialStock);
 const gridPart=useStockRemoval(machine?.profile==='mill-demo'&&showPart&&stockPlayback.primitives===null&&removalMode==='grid',stockPlayback.samples,stockEndTime,stockCell,materialStock,stockPlayback.primitives,'result');
 const sweepStock=useSweepRemoval(machine?.profile==='mill-demo'&&removalMode==='sweep',stockPlayback.primitives,stockPlayback.time,materialStock,sweepTolerance);
 const sweepPart=useSweepRemoval(machine?.profile==='mill-demo'&&showPart,stockPlayback.primitives,stockEndTime,materialStock,sweepTolerance);
 const stockResult=removalMode==='sweep'?sweepStock:gridStock,partResult=stockPlayback.primitives!==null?sweepPart:gridPart;
 const nativePartIds=useMemo(()=>{
  const keys=new Set((nativeData?.native_setup?.parts??[]).map(p=>p.native_key));
  return (nativeData?.geometry??[]).flatMap(g=>{
   const evidence=g.finished_part_evidence as {part_key?:unknown}|undefined;
   if(!evidence||!keys.has(evidence.part_key))return [];
   return (nativeData?.asset_nodes?.[String(g.id)]??[]).filter(id=>{
    let n=machine?.nodes.find(n=>n.id===id);if(!n)return false;
    while(n){if(n.id==='cam-source-library')return false;n=machine?.nodes.find(p=>p.id===n!.parent);}
    return true;
   });
  });
 },[nativeData,machine?.profile,machine?.name,assets]);
 useEffect(()=>{if(machine)setShowPart(machine.profile!=='mill-demo');},[machine?.profile]);
 const displayIds=useMemo(()=>displayRoles(machine,nativeData),[machine?.profile,machine?.name,machine?.nodes.map(n=>n.id).join('\n'),machine?.tips.map(t=>t.id).join('\n'),nativeData]);
 const toolDisplay={available:displayIds.tools.length>0,visible:showTools,solid:toolsSolid,edges:toolsEdges,onVisible:()=>setShowTools(v=>!v),onSolid:()=>setToolsSolid(v=>!v),onEdges:()=>setToolsEdges(v=>!v)};
 const holderDisplay={available:displayIds.holders.length>0,visible:showHolders,solid:holdersSolid,edges:holdersEdges,onVisible:()=>setShowHolders(v=>!v),onSolid:()=>setHoldersSolid(v=>!v),onEdges:()=>setHoldersEdges(v=>!v)};
 const nativePlacement=nativePlacementKey(machine,nativeData);
 const stockPreview=useMemo(()=>nativeStockPreview(machine,nativeData),[nativePlacement,nativeData]);
 const millingPath=useMemo(()=>millingScenePath(nativeData,playedOperation),[nativeData,playedOperation]);
 const aptPath=useMemo(()=>aptScenePreview(machine,nativeData),[nativePlacement,nativeData]);
 const scenePath=millingPath??aptPath;
 const coordinateFrames=useMemo(()=>sceneCoordinates(machine,nativeFrames),[machine,nativeFrames]);
 const nativeColorOwner=useRef<string|null>(null);
 useEffect(()=>{
  if(machine?.profile!=='native-cam'){nativeColorOwner.current=null;return;}
  const identity=machine.cam_transfer?.cam??machine.name;
  if(nativeColorOwner.current!==identity){nativeColorOwner.current=identity;setRenderStyle(s=>({...s,colorMode:'native'}));}
 },[machine?.profile,machine?.cam_transfer?.cam,machine?.name]);
 useEffect(()=>{setHiddenFaces({});setViewHiddenBodies([]);},[machine?.profile,machine?.name]);
 const [workbench,setWorkbench]=useState<'machine'|'cad'|'tools'|'simulation'>('machine'),[projection,setProjection]=useState<'perspective'|'orthographic'>('perspective'),[view,setView]=useState('iso'),[cameraUp,setCameraUp]=useState('auto'),[fit,setFit]=useState(0),[mode,setMode]=useState<PickMode>('object'),[gizmo,setGizmo]=useState<Gizmo>('none'),[picked,setPicked]=useState<Pick|null>(null),[isolate,setIsolate]=useState(false);
 const [tab,setTab]=useState<'mount'|'geometry'|'attach'|'mates'|'connect'|'cut'|'axis'>('mount'),[pos,setPos]=useState(['0','0','0']),[rot,setRot]=useState(['0','0','0']),[cutPoint,setCutPoint]=useState(['0','0','0']),[cutDir,setCutDir]=useState(['0','0','1']),[cutRef,setCutRef]=useState(''),[dirRef,setDirRef]=useState('');
 const [moveStep,setMoveStep]=useState(1),[rotateStep,setRotateStep]=useState(1),[snap,setSnap]=useState(true);
 const connectionPick=useRef<{expected:string|null;done:(e:ConnectionEndpoint)=>void}|null>(null);
 const [surfaceMode,setSurfaceMode]=useState(false),[surfaceStart,setSurfaceStart]=useState<SurfacePick|null>(null),[snapCandidate,setSnapCandidate]=useState<string|null>(null);
 const [referenceInfo,setReferenceInfo]=useState<ReferenceInfo|null>(null);
 const [busy,setBusy]=useState(false),[error,setError]=useState(''),[notice,setNotice]=useState('Ready'),[station,setStation]=useState(1),[nc,setNc]=useState(SAMPLE_NC),[moves,setMoves]=useState<NcMove[]>([]),[index,setIndex]=useState(0),[playing,setPlaying]=useState(false);
 const [importOutput,setImportOutput]=useState(''),[importing,setImporting]=useState(false),[importFailed,setImportFailed]=useState(false);
 async function openTopSolid(update=false){
  if(pending.current||controllerRunning||jog.moving)return;
  setImportOutput('Starting TopSolid import…');setImportFailed(false);setImporting(true);
  let unlisten:(()=>void)|undefined;
  try{
   unlisten=await listen<string>('topsolid-import-output',event=>setImportOutput(text=>(text+'\n'+event.payload).slice(-200000)));
   const ok=await act(()=>update?backend.updateTopSolid():backend.importTopSolid(),{assets:true,invalidate:true,message:update?'TopSolid changes applied':'TopSolid CAM imported'});
   if(ok){if(!update)setRenderStyle(s=>({...s,colorMode:'native'}));if(!update)setFit(v=>v+1);setWorkbench('machine');setImportOutput(text=>text+(update?'\nUpdate complete':'\nImport complete'));}
   else{setImportFailed(true);setNotice('TopSolid import failed');try{setImportOutput(await backend.topSolidImportLog())}catch(e){setImportOutput(text=>text+'\n'+String(e));}}
  }catch(e){setError(String(e));setImportFailed(true);setNotice('TopSolid import failed');}
  finally{unlisten?.();setImporting(false);}
 }
 const pending=useRef(false),projectInput=useRef<HTMLInputElement>(null),stepInput=useRef<HTMLInputElement>(null),ncInput=useRef<HTMLInputElement>(null),kitInput=useRef<HTMLInputElement>(null);
 const node=machine?.nodes.find(n=>n.id===selected),asset=assets[selected];const savedCut=machine?.tips.find(t=>t.id===selected);const fixedMate=machine?.fixed_mates.find(m=>m.child===selected);const rigidMate=fixedMate&&(fixedMate.relation??'rigid')==='rigid';
 useEffect(()=>{let live=true;const timer=setTimeout(()=>{if(live)setError('Rust startup did not respond within 15 seconds. Check the dev terminal and reload.')},15000);Promise.all([backend.snapshot(),backend.assets()]).then(([m,a])=>{if(live){setMachine(m);setAssets(a);if(m.profile==='mill-demo'){setWorkbench('simulation');setSelected('workpiece');setFadeOthers(false);}setError('')}}).catch(e=>{if(live)setError(String(e))}).finally(()=>clearTimeout(timer));return()=>{live=false;clearTimeout(timer)}},[]);
 useEffect(()=>{if(node){setPos(node.position.map(fmt));setRot(node.rotation_deg.map(fmt));}},[node?.id,JSON.stringify(node?.position),JSON.stringify(node?.rotation_deg)]);
 useEffect(()=>{setCutRef('');setDirRef('');},[selected]);
 useEffect(()=>{setCutPoint(savedCut?savedCut.local_point.map(fmt):['0','0','0']);setCutDir(savedCut?savedCut.local_direction.map(fmt):['0','0','1']);},[selected,JSON.stringify(savedCut?.local_point),JSON.stringify(savedCut?.local_direction)]);
 useEffect(()=>{let live=true;setReferenceInfo(null);if(picked&&!picked.ref.startsWith('@surface:')&&assets[picked.id])backend.inspect(picked.id,picked.ref).then(r=>{if(live)setReferenceInfo(r)}).catch(e=>{if(live)setError(String(e))});return()=>{live=false}},[picked,assets]);
 useEffect(()=>{if(!playing||busy)return;if(index>=moves.length){setPlaying(false);return;}const t=setTimeout(()=>{void seek(index+1).then(ok=>{if(!ok)setPlaying(false);});},30);return()=>clearTimeout(t)},[playing,busy,index,moves.length,speed]);
 const [collisionStop,setCollisionStop]=useState(0);const collisionHalt=useRef((_reason:string)=>{});
 const collisions=useCollisions(machine,assets,reason=>collisionHalt.current(reason));
 const axisSweep=useAxisSweep(speed,setMachine,setError,collisions.guard,collisions.enabled);
 const jog=useMachineJog(machine,speed,s=>{setMachine(s);setMoves([]);setIndex(0);},setError,collisions.guard,collisions.enabled);
 collisionHalt.current=(reason:string)=>{setPlaying(false);jog.stop();axisSweep.stop();setCollisionStop(v=>v+1);setNotice(reason+' · motion paused');};
 async function act(task:()=>Promise<Snapshot>,opts:{assets?:boolean;invalidate?:boolean;message?:string;select?:string}={}){if(pending.current||controllerRunning||jog.moving)return false;pending.current=true;setBusy(true);setPlaying(false);setError('');try{const m=await task();setMachine(m);setStation(m.turret_active);if(opts.assets)setAssets(await backend.assets());if(opts.invalidate){setMoves([]);setIndex(0);}if(opts.select){setPicked(null);setSelected(opts.select);if(opts.select.startsWith("station-")){setTab("mount");setGizmo("none");}}else if(!m.nodes.some(n=>n.id===selected))setSelected(m.nodes.find(n=>n.parent===null)?.id??m.nodes[0]?.id??'base');setNotice(opts.message??'Updated');return true;}catch(e){setError(String(e));return false;}finally{pending.current=false;setBusy(false);}}
 const invertPhysicalAxis=(axis:string)=>void act(async()=>{const next=await backend.invertAxis(axis);if(controllerSetup.current)controllerSetup.current={...controllerSetup.current,channels:controllerSetup.current.channels.map(c=>({...c,axes:c.axes.map(a=>{const joint=next.axes.find(j=>j.letter===a.target);return joint?{...a,position:joint.position,min:joint.min,max:joint.max}:a;})}))};setControllerRevision(v=>v+1);return next;},{invalidate:true});
 function receiveControllerSetup(setup:ControllerSetup){controllerSetup.current=setup;if(machine)controllerOwner.current=machine.profile+machine.name;setCoordinateSetup(old=>JSON.stringify(old)===JSON.stringify(setup)?old:setup);}
 function updateWorkOffset(axis:string,value:number){if(!machine||busy||playing||controllerRunning||jog.moving)return;try{const current=controllerOwner.current===machine.profile+machine.name&&controllerSetup.current?controllerSetup.current:machineSample(machine) as ControllerSetup;const next=setWorkOffset(current,workFrame,axis,value);receiveControllerSetup(next);setControllerRevision(v=>v+1);setNotice(workFrame+' offset updated');}catch(e){setError(String(e));}}
 function select(id:string){if(connectionPick.current)return;if(id!==selected){setFaceSketch(null);setSurfaceMode(false);setSurfaceStart(null);setSnapCandidate(null);const pocket=/^station-(\d+)$/.exec(id);if(pocket)setStation(Number(pocket[1]));setPicked(null);setSelected(id);setGizmo('none');const target=machine?.nodes.find(n=>n.id===id);setTab(target?.body?'geometry':target?.axis?'axis':'mount');}}
 function hideViewportSelection(){if(mode==='face'&&picked){setHiddenFaces(old=>({...old,[picked.id]:[...new Set([...(old[picked.id]??[]),picked.ref])]}));setPicked(null);}else if(node&&!node.hidden)runTreeAction('hide',node.id);}
 function showAllViewport(){setHiddenFaces({});if(machine?.nodes.some(n=>n.hidden&&viewHiddenBodies.includes(n.id)))void act(async()=>{let m=machine;for(const n of machine.nodes)if(n.hidden&&viewHiddenBodies.includes(n.id))m=await backend.nodeSettings(n.id,{hidden:false});return m;},{message:'Hidden selections restored'}).then(ok=>{if(ok)setViewHiddenBodies([]);});}
 function changeMount(id:string,p:Triple,r:Triple,snapped=false){setSnapCandidate(null);void act(()=>backend.mount(id,p,r),{message:snapped?'Magnetic snap placed · lock to keep attached':'Mount saved in Rust'}).then(ok=>{if(ok&&snapped)setSnapCandidate(id);})}
 const liveMount={id:node?.id??'',position:pos,rotation:rot};
 const serverMount={id:node?.id??'',position:node?.position.map(fmt)??['0','0','0'],rotation:node?.rotation_deg.map(fmt)??['0','0','0']};
 const validMount=!!node&&tab==='mount'&&!node.locked&&!rigidMate&&pos.every(v=>v.trim()!==''&&Number.isFinite(Number(v))&&Math.abs(Number(v))<=100000)&&rot.every(v=>v.trim()!==''&&Number.isFinite(Number(v))&&Math.abs(Number(v))<=3600);
 useLiveApply(liveMount,serverMount,busy||playing||controllerRunning||jog.moving,!!validMount,v=>changeMount(v.id,triple(v.position),triple(v.rotation)));
 function nudge(kind:MountKind,axis:number,delta:number){if(!node||busy||pending.current||rigidMate||node.locked)return;guarded(()=>{const p=pos.every((v,i)=>v===fmt(node.position[i]))?node.position:triple(pos);const r=rot.every((v,i)=>v===fmt(node.rotation_deg[i]))?node.rotation_deg:triple(rot);const next=nudgeMount(p,r,kind,axis,delta);changeMount(node.id,next.position,next.rotation);});}
 async function importStep(f?:File){if(!f||!node)return;if(node.locked){setError("Unlock this component before replacing its STEP geometry");return;}const id=node.id;if(f.size>20_000_000){setError('STEP file exceeds 20 MB');return;}const ok=await act(async()=>backend.step(id,f.name,await f.text()),{assets:true,message:'STEP imported through native OCCT'});if(ok){setTab('mount');setPicked(null);}}
 async function add(kind:string){const target=/^(?:station|holder|tool)-(\d+)$/.exec(selected)?.[1];const pocket=target?Number(target):station;const id=kind==='part'?undefined:`${kind}-${pocket}`;const before=new Set(machine?.nodes.map(n=>n.id));const ok=await act(()=>backend.add(selected,kind,pocket),{select:id,message:kind==='part'?'Component added':'Station assembly created'});if(ok){if(kind==='part'){const m=await backend.snapshot();const added=m.nodes.find(n=>!before.has(n.id));if(added)setSelected(added.id);}setTab('mount');}}
 async function parse(){if(pending.current)return;pending.current=true;setBusy(true);setPlaying(false);setError('');try{const r=await backend.ncLoad(nc);setMachine(r.machine);setMoves(r.moves);setIndex(0);setNotice(`${r.moves.length} validated NC moves`)}catch(e){setError(String(e));setMoves([]);setIndex(0)}finally{pending.current=false;setBusy(false)}}
 async function seek(i:number){if(!machine||pending.current||busy||controllerRunning||jog.moving||axisSweep.moving)return false;const target=i===0?{X:machine.axes.find(a=>a.letter==='X')!.home,Z:machine.axes.find(a=>a.letter==='Z')!.home}:{X:moves[i-1].to_x,Z:moves[i-1].to_z};pending.current=true;setBusy(true);try{const ok=await axisSweep.run(target);if(ok)setIndex(i);return ok;}finally{pending.current=false;setBusy(false);}}
 function switchBench(w:typeof workbench){connectionPick.current=null;setSurfaceMode(false);setSurfaceStart(null);setSnapCandidate(null);setWorkbench(w);setGizmo('none');setIsolate(false);setMode(w==='cad'?'face':'object');setTab(w==='cad'?'geometry':w==='tools'&&selected.startsWith('tool-')?'cut':'mount');}
 function guarded(f:()=>void){try{f()}catch(e){setError(String(e))}}
 const activeTip=machine?.tips.find(t=>t.active);
 useEffect(()=>{const cancel=(e:KeyboardEvent)=>{if(e.key==='Escape'&&connectionPick.current){connectionPick.current=null;setSurfaceMode(false);setSurfaceStart(null);setMode('object');setNotice('Reference selection cancelled');}};window.addEventListener('keydown',cancel);return()=>window.removeEventListener('keydown',cancel);},[]);
 function startFaceSketch(){if(!node)return;const id=node.id;const ready=(plane:SketchPlane)=>{setFaceSketch({id,plane});setWorkbench('cad');setTab('geometry');setGizmo('none');};if(picked?.id===id){try{ready(selectedPlane(node,asset,picked.ref));return;}catch{/* Pick a fresh plane below. */}}startConnectionPick(id,e=>{if(e.point&&e.direction){ready(planeFrame(e.point,e.direction));return;}try{ready(selectedPlane(node,asset,e.reference??''));}catch(e){setError(String(e));}});setNotice('Pick a planar face for the sketch');}
 function startConnectionPick(expected:string|null,done:(e:ConnectionEndpoint)=>void){connectionPick.current={expected,done};setSurfaceMode(true);setSurfaceStart(null);setGizmo('none');setIsolate(false);setMode('face');setTab('connect');setNotice('Pick a reference on '+(expected?name(expected):'the target component'));}
 function finishConnectionPick(e:ConnectionEndpoint){const request=connectionPick.current;if(!request)return;if(request.expected&&e.node!==request.expected){setNotice('Pick a reference on '+name(request.expected));return;}request.done(e);connectionPick.current=null;setSurfaceMode(false);setSurfaceStart(null);setMode('object');setNotice('Reference selected');}
 function chooseSurface(p:SurfacePick){if(connectionPick.current)finishConnectionPick({node:p.id,...(p.reference?{reference:p.reference}:{point:p.point,direction:p.normal})});}
 async function changeProfile(profile:string){
  if(!machine||profile===machine.profile)return;
  if(!window.confirm('Create a new '+profile+' machine? Save your current project first. This replaces the open machine.'))return;
  const ok=await act(()=>backend.newMachine(profile),{assets:true,invalidate:true,message:'New machine created'});
  if(ok){if(profile==='mill-demo'){setWorkbench('simulation');setSelected('workpiece');setShowStock(true);setShowPart(false);setFadeOthers(false);}collisions.restore();setFaceSketch(null);connectionPick.current=null;setHiddenFaces({});setViewHiddenBodies([]);const m=await backend.snapshot();setTab(profile==='ctx400'?'geometry':'mount');setSelected(profile==='mill-demo'?'workpiece':((profile==='lathe-turret'||profile==='ctx400')?'turret':profile==='lathe-head'?'milling-head':'table'));setGizmo('none');setSurfaceMode(false);setSurfaceStart(null);setPicked(null);setIsolate(false);setFit(v=>v+1);setStation(m.turret_active);}
 }
 function runTreeAction(action:string,id:string){
  const target=machine?.nodes.find(n=>n.id===id);if(!target)return;
  if(action==='rename'){
    const label=window.prompt('Component name (leave blank for default)',target.label||name(id));if(label!==null)void act(()=>backend.nodeSettings(id,{label}),{message:'Component renamed'});
  }else if(action==='hide'){
    void act(()=>backend.nodeSettings(id,{hidden:!target.hidden}),{message:target.hidden?'Component shown':'Component hidden'}).then(ok=>{if(ok)setViewHiddenBodies(old=>target.hidden?old.filter(x=>x!==id):[...new Set([...old,id])]);});
  }else if(action==='lock'){
    void act(()=>backend.nodeSettings(id,{locked:!target.locked}),{message:target.locked?'Component unlocked':'Component locked'});
    if(!target.locked)setGizmo('none');
  }else if(action==='duplicate'){
    void act(()=>backend.duplicate(id),{assets:true,message:'Component duplicated'});
  }else if(action==='export-kit'){
    void backend.exportKit(id).then(json=>downloadNamed(json,(target.label||name(id)).replace(/[^a-z0-9_-]/gi,'-')+'.vmill-component.json')).catch(e=>setError(String(e)));
  }else if(action==='remove'){
    if(window.confirm(`Remove ${target.label||name(id)}? Children must be removed first.`))void act(()=>backend.remove(id),{assets:true,message:'Component removed'});
  }
 }
 function downloadNamed(content:string,filename:string){const url=URL.createObjectURL(new Blob([content],{type:'application/json'}));const a=document.createElement('a');a.href=url;a.download=filename;a.click();setTimeout(()=>URL.revokeObjectURL(url),2000);}
 async function importKit(f?:File){
  if(!f||!node)return;
  if(f.size>60_000_000){setError('Component file exceeds 60 MB');return;}
  void act(async()=>backend.importKit(selected,await f.text()),{assets:true,message:'Component kit inserted under '+(node.label||name(selected))});
 }
 async function openDocument(file?:File){
  if(!file||busy||pending.current||jog.moving||controllerRunning)return;
  try{
   if(file.size>180_000_000)throw new Error('VMill file exceeds 180 MB');
   const text=await file.text();const doc=readDocument(text);collisions.restore();setFaceSketch(null);connectionPick.current=null;setHiddenFaces({});setViewHiddenBodies([]);
   if(busy||pending.current||jog.moving||controllerRunning)return;
   if(doc.kind==='controller'){
    const current=machine??await backend.snapshot();
    controllerSetup.current=doc.setup;controllerOwner.current=current.profile+current.name;
    if(!machine)setMachine(current);
    setControllerRevision(v=>v+1);setPlaying(false);setWorkbench('simulation');setError('');setNotice('Controller setup opened; current machine retained');
   }else{
    const ok=await act(async()=>{const next=await backend.projectImport(text);const savedStock=doc.project.stock_example;if(next.profile==='mill-demo')setStockCell(savedStock&&typeof savedStock==='object'&&'cell' in savedStock&&typeof savedStock.cell==='number'&&[1,.5,.25,.15,.1,.05,.01].includes(savedStock.cell)?savedStock.cell:.25);controllerSetup.current=doc.setup;controllerOwner.current=next.profile+next.name;setControllerRevision(v=>v+1);return next;},{assets:true,invalidate:true,message:'Project reopened'});
    if(ok&&doc.setup)setWorkbench('simulation');
   }
  }catch(e){setError(String(e));}
 }
 function pickReference(p:Pick){if(connectionPick.current&&!p.ref.startsWith('@surface:')){finishConnectionPick({node:p.id,reference:p.ref});return;}setPicked(p);}
 return <div className="app compact-ui">
  <header className="topbar">
   <div className="brand"><b className="logo">V</b><strong>VMill <small>Studio</small></strong></div>
   <nav aria-label="Workspace">
    <button className={workbench!=='simulation'?'active':''} onClick={()=>switchBench('machine')}>Build</button>
    <button className={workbench==='simulation'?'active':''} onClick={()=>switchBench('simulation')}>Simulate</button>
   </nav>
   <div className="machine-profile"><label htmlFor="machine-profile">Machine</label><select id="machine-profile" aria-label="Machine type" disabled={busy||!machine} value={machine?.profile??'lathe-turret'} onChange={e=>void changeProfile(e.target.value)}>
     {machine?.profile==='native-cam'&&<option value="native-cam">TopSolid · {machine.name}</option>}
     <option value="ctx400">CTX400 · Native geometry (X/Z/Z2/C)</option>
     <option value="lathe-turret">Lathe · Turret (X/Z/C)</option>
     <option value="lathe-head">Lathe · Milling head (X/Z/C)</option>
     <option value="mill-demo">Milling - material removal example</option>
     <option value="mill-xyz">Mill · XYZ</option>
     <option value="mill-xyza">Mill · XYZ+A</option>
    </select></div>
   <div className="header-actions">
    <button disabled={busy||importing||controllerRunning||jog.moving} onClick={()=>void openTopSolid()}>{importing?'Importing TopSolid…':'Open TopSolid CAM'}</button>
    {machine?.profile==='native-cam'&&<button title="Update this saved project from the same TopSolid CAM; preserve local edits and reuse unchanged geometry" aria-label="Update from TopSolid" disabled={busy||importing||controllerRunning||jog.moving||axisSweep.moving} onClick={()=>void openTopSolid(true)}>↻ Update</button>}
    <button disabled={busy} onClick={()=>projectInput.current?.click()}>Open</button>
    <button className="primary" disabled={busy||!machine} onClick={()=>void backend.projectExport().then(json=>{const data=JSON.parse(json);if(controllerSetup.current)data.controller_setup=controllerSetup.current;if(machine?.profile==='mill-demo')data.stock_example={...materialStock,cell:stockCell};download(JSON.stringify(data));}).catch(e=>setError(String(e)))}>Save</button>
   </div>
  </header>
  {machine?.cam_transfer&&<aside className="cam-transfer" aria-label="TopSolid transfer"><strong>{machine.cam_transfer.cam}</strong> · {machine.cam_transfer.tools} tools · {machine.cam_transfer.operations} operations · {machine.cam_transfer.assets} geometry sources<details><summary>{machine.cam_transfer.apt_playback_ready?'Machine preview ready':'Native CAM · Simulate to prepare motion'}</summary><ul>{machine.cam_transfer.blockers.map((b,i)=><li key={i}>{b}</li>)}</ul></details></aside>}
  {workbench!=='simulation'&&<div className="toolbar compact-toolbar" role="toolbar" aria-label="Assembly tools">
   <label className="add-selector">Add
    <select aria-label="Add component" value="" disabled={busy||!node} onChange={e=>{const k=e.target.value;if(k==='kit')kitInput.current?.click();else if(k)void add(k)}}>
     <option value="">Choose…</option><option value="part">New part</option>{(machine?.turret_count ?? 0) > 0&&<option value="holder">Holder in pocket</option>}{(machine?.turret_count ?? 0) > 0&&<option value="tool">Tool in holder</option>}<option value="kit">Component from file…</option>
    </select>
   </label>
   <button disabled={busy||!node} onClick={()=>stepInput.current?.click()} title="Import or replace selected component geometry">{asset?'Replace STEP':'Import STEP'}</button>
   <span className="divider"/>
   <button className={gizmo==='none'?'active':''} disabled={busy} onClick={()=>{setSurfaceMode(false);setSurfaceStart(null);connectionPick.current=null;setMode('object');setGizmo('none')}}>Select</button>
   <button className={gizmo==='translate'?'active':''} disabled={busy||!!rigidMate||!!node?.locked} onClick={()=>{setSurfaceMode(false);setSurfaceStart(null);connectionPick.current=null;setMode('object');setGizmo('translate')}}>Move</button>
   <button className={gizmo==='rotate'?'active':''} disabled={busy||!!rigidMate||!!node?.locked} onClick={()=>{setSurfaceMode(false);setSurfaceStart(null);connectionPick.current=null;setMode('object');setGizmo('rotate')}}>Rotate</button>
   <label className="magnet-switch" title="Approximate proximity snap; does not create a permanent connection"><input type="checkbox" checked={snap} onChange={e=>setSnap(e.target.checked)}/> Magnet</label>
   <span className="divider"/>
   {fixedMate?
    <button disabled={busy} onClick={()=>void act(()=>backend.releaseMate(selected),{invalidate:true,message:'Attachment released'})}>Release</button>
    : <button className={surfaceMode?'active primary':'primary'} disabled={busy||!node?.parent||!!node?.axis||selected.startsWith('station-')} onClick={()=>{if(surfaceMode){connectionPick.current=null;setSurfaceMode(false);setSurfaceStart(null);setMode('object');}else setTab('connect')}}>{surfaceMode?'Cancel pick':'Connect'}</button>}
   <button disabled={busy||controllerRunning||jog.moving||node?.body?.kind==='turret'||!!node?.locked||(!node?.body&&!asset)} title="Sketch planar faces of ordinary components; use Turret setup for generated turrets" onClick={startFaceSketch}>Sketch on face</button>
  </div>}
  <div className={`workspace ${workbench==='simulation'&&machine?.profile!=='native-cam'?'sim-workspace':''}`}>
   <aside className="treepanel">
    <div className="panel-title">Components <small>{machine?.nodes.length??0} objects · right-click</small></div>
    <div className="tree">{machine&&<Tree nodes={machine.nodes} selected={selected} mates={machine.fixed_mates} onSelect={select} onAction={runTreeAction} onReparent={(id,parent)=>void act(()=>backend.reparent(id,parent),{message:`Reparented ${name(id)}; world position preserved`})}/>}</div>
    {machine&&kinematics&&<KinematicsPanel frames={coordinateFrames} showFrames={showFrames} onShowFrames={setShowFrames} running={controllerRunning||playing||axisSweep.moving} workFrame={workFrame} onWorkFrame={setWorkFrame} workOffsets={offsetByTarget(coordinateSetup,workFrame)} onWorkOffset={updateWorkOffset} machine={machine} busy={busy||playing||controllerRunning} jointAxes={jointAxes} onJointAxes={setJointAxes} moving={jog.moving} onStop={()=>{setPlaying(false);jog.stop();axisSweep.stop();setCollisionStop(v=>v+1);}} onJog={(axis,delta)=>{const a=machine.axes.find(a=>a.letter===axis);if(a)void jog.move(axis,a.position+delta);}} onAxis={jog.move} onSelect={select} onIndex={station=>{const a=machine.axes.find(a=>a.letter==='T');if(a)void jog.move('T',-360*(station-1)/machine.turret_count*Math.sign(a.config.unit[2]),()=>backend.turret(station));}}/>}

   </aside>
   <main className="center">
    <div className="viewbar">
     <div><b>{isolate?(node?.label||name(selected)):machine?.name??'Machine'}</b><small>{surfaceMode?'Select two faces to attach':name(selected)}</small><StockStatus mesh={stockResult.mesh} mode={removalMode} sweepTolerance={sweepTolerance} removalSupported={machine?.profile==='mill-demo'} sweepAvailable={stockPlayback.primitives!==null} samples={stockPlayback.samples} error={stockResult.error||partResult.error} pending={machine?.profile==='mill-demo'&&(stockResult.pending||showPart&&partResult.pending)&&stockPlayback.samples.length>1} showPart={showPart} partMesh={partResult.mesh}/></div>
     <div className="viewbuttons" role="toolbar" aria-label="Viewport controls">
      {machine?.profile==='native-cam'&&<button aria-pressed={pathView} className={pathView?'active':''} disabled={!scenePath.segments.length} title={scenePath.reason||'Show the TopSolid path on the part; this is a preview'} onClick={()=>setPathView(v=>!v)}>Toolpath</button>}

      <StockControls tools={toolDisplay} holders={holderDisplay} stockEdges={stockEdges} onStockEdges={()=>setStockEdges(v=>!v)} partEdges={partEdges} onPartEdges={()=>setPartEdges(v=>!v)} mode={removalMode} onMode={setRemovalMode} sweepTolerance={sweepTolerance} onSweepTolerance={setSweepTolerance} sweepAvailable={stockPlayback.primitives!==null} removalSupported={machine?.profile==='mill-demo'} hasStock={machine?.profile==='mill-demo'||stockPreview.length>0} show={showStock} onShow={()=>setShowStock(v=>!v)} cell={stockCell} onCell={setStockCell} solid={stockSolid} onSolid={()=>setStockSolid(v=>!v)} mesh={stockResult.mesh} error={stockResult.error||partResult.error} pending={machine?.profile==='mill-demo'&&(stockResult.pending||showPart&&partResult.pending)&&stockPlayback.samples.length>1} samples={stockPlayback.samples} hasPart={machine?.profile==='mill-demo'||nativePartIds.length>0} showPart={showPart} onPart={()=>setShowPart(v=>!v)} partSolid={partSolid} onPartSolid={()=>setPartSolid(v=>!v)} partMesh={partResult.mesh} reason={machine?.profile==='native-cam'?'Native stock preview. Turning / tilted-tool removal is not connected.':'Live removal requires a verified stock frame and cutter mapping. Use the offline XYZ check only with stock-relative coordinates.'}/>

      {workbench!=='simulation'&&<SpeedSlider speed={speed} onChange={setSpeed}/>}
      <details className="render-settings view-settings"><summary title="Selection and visibility" aria-label="Selection and visibility"><ViewIcon name="select"/></summary><div className="render-menu">
      <label>Select<select aria-label="Selection mode" title="LMB selects; RMB cycles hits; RMB drag pans. Double-click frames a body or faces a surface." value={mode} onChange={e=>{setMode(e.target.value as PickMode);setPicked(null);setGizmo('none');setSurfaceMode(false);}}><option value="object">Body</option><option value="face">Face</option><option value="edge">Edge</option><option value="vertex">Vertex</option></select></label>
      <button aria-pressed={fadeOthers} className={fadeOthers?'active':''} onClick={()=>setFadeOthers(v=>!v)}><ViewIcon name="fade"/> Fade other components</button>
      <button disabled={busy||(mode==='face'?!picked:!node)} onClick={hideViewportSelection}><ViewIcon name="hide"/> Hide selection <kbd>H</kbd></button>
      <button disabled={busy||(!machine?.nodes.some(n=>n.hidden&&viewHiddenBodies.includes(n.id))&&!Object.values(hiddenFaces).some(v=>v.length))} onClick={showAllViewport}><ViewIcon name="eye"/> Show hidden <kbd>Shift H</kbd></button>
      <button aria-pressed={isolate} className={isolate?'active':''} onClick={()=>setIsolate(v=>!v)}><ViewIcon name="isolate"/> {isolate?'Exit isolation':'Isolate selection'}</button>
      </div></details>
      <details className="render-settings"><summary title="Display and appearance" aria-label="Display and appearance"><ViewIcon name="palette"/></summary><div className="render-menu"><label>Display<select aria-label="Display mode" value={renderStyle.wireframe?'wireframe':'shaded'} onChange={e=>setRenderStyle(s=>({...s,wireframe:e.target.value==='wireframe'}))}><option value="shaded">Shaded</option><option value="wireframe">Wireframe</option></select></label><label>Render<select aria-label="Surface finish" title="PartVeo surface finish" value={renderStyle.finish} onChange={e=>setRenderStyle(s=>({...s,finish:e.target.value as Finish}))}><option value="technical">Technical</option><option value="matte">Matte</option><option value="studio">Studio</option><option value="polished">Polished</option>{Object.entries({steel:'Machined steel',aluminium:'Aluminium',stainless:'Stainless, bead blasted',titanium:'Titanium',brass:'Brass',black:'Black anodized',blue:'Blue anodized',red:'Red anodized',painted:'Grey paint',polymer:'Black polymer'}).map(([v,label])=><option key={v} value={v}>{label}</option>)}</select></label>      
      <label className="render-switch"><input type="checkbox" checked={renderStyle.edges} onChange={e=>setRenderStyle(s=>({...s,edges:e.target.checked}))}/> Edges</label>
      <label>Background<select aria-label="Studio background" value={renderStyle.background} onChange={e=>setRenderStyle(s=>({...s,background:e.target.value}))}><option value="studio">Light studio</option><option value="dark">Dark studio</option><option value="white">White</option><option value="custom">Custom color</option></select></label><label>Background color<input aria-label="Background color" type="color" value={renderStyle.backgroundColor} onChange={e=>setRenderStyle(s=>({...s,background:'custom',backgroundColor:e.target.value}))}/></label><label>Part colors<select aria-label="Part color mode" value={renderStyle.colorMode} onChange={e=>setRenderStyle(s=>({...s,colorMode:e.target.value}))}><option value="native">Native / material</option><option value="uniform">Custom color</option></select></label>{renderStyle.colorMode==='uniform'&&<label>Part color<input aria-label="Part color" type="color" value={renderStyle.partColor} onChange={e=>setRenderStyle(s=>({...s,partColor:e.target.value}))}/></label>}<label>Edge color<input aria-label="Edge color" type="color" value={renderStyle.edgeColor} onChange={e=>setRenderStyle(s=>({...s,edgeColor:e.target.value}))}/></label><label>Edge strength<input aria-label="Edge strength" type="range" min="0" max="1" step="0.05" value={renderStyle.edgeOpacity} onChange={e=>setRenderStyle(s=>({...s,edgeOpacity:Number(e.target.value)}))}/></label>{(['keyLight','fillLight'] as const).map((key,i)=><label key={key}>{i===0?'Key light':'Fill light'}<input aria-label={i===0?'Key light':'Fill light'} type="range" min="0" max={i===0?5:3} step="0.05" value={renderStyle[key]} onChange={e=>setRenderStyle(s=>({...s,[key]:Number(e.target.value)}))}/></label>)}<label>Exposure <output>{renderStyle.exposure.toFixed(2)}</output><input aria-label="Lighting exposure" type="range" min="0.3" max="2" step="0.05" value={renderStyle.exposure} onChange={e=>setRenderStyle(s=>({...s,exposure:Number(e.target.value)}))}/></label>
</div></details>
      <span className="view-separator"/>
      <button title="Isometric view" aria-label="Isometric view" onClick={()=>setView(v=>v==='iso'?'iso-again':'iso')}><ViewIcon name="cube"/><span>Iso</span></button>
      <button title="Fit visible geometry" aria-label="Fit visible geometry" onClick={()=>setFit(x=>x+1)}><ViewIcon name="fit"/></button>
      <details className="render-settings view-settings"><summary title="Camera" aria-label="Camera"><ViewIcon name="camera"/></summary><div className="render-menu">
       <label>Projection<select aria-label="Camera projection" value={projection} onChange={e=>setProjection(e.target.value as typeof projection)}><option value="perspective">Perspective</option><option value="orthographic">Orthographic</option></select></label>
       <label>View<select aria-label="Camera view" value={view.startsWith('iso')?'iso':view} onChange={e=>setView(e.target.value)}><option value="iso">Isometric</option><option value="front">Front</option><option value="side">Side</option><option value="top">Top</option></select></label>
       <label>Horizon<select aria-label="Camera up axis" value={cameraUp} onChange={e=>setCameraUp(e.target.value)}><option value="auto">Machine default</option><option value="x">X up</option><option value="y">Y up</option><option value="z">Z up</option></select></label>
      </div></details>
      <button title="Show axis controls" aria-label="Show axis controls" aria-pressed={kinematics} className={kinematics?'active':''} onClick={()=>setKinematics(v=>!v)}><ViewIcon name="axes"/></button>
     </div>
    </div>
    <div className="viewport"><div className="main-machine-scene" style={{visibility:'visible'}}>{machine?<ErrorBoundary label="Machine viewport"><Suspense fallback={<div className="empty">Loading 3D viewport…</div>}>
     <MachineView toolIds={displayIds.tools} holderIds={displayIds.holders} showTools={showTools} showHolders={showHolders} toolsSolid={toolsSolid} holdersSolid={holdersSolid} toolsEdges={toolsEdges} holdersEdges={holdersEdges} stockEdges={stockEdges} partEdges={partEdges} removalStock={machine.profile==='mill-demo'&&showStock?stockResult.mesh:null} resultPart={machine.profile==='mill-demo'&&showPart?partResult.mesh:null} partIds={nativePartIds} showPart={showPart} partSolid={partSolid} stockColor='#2da84f' stockSolid={stockSolid} nativePath={pathView?scenePath:{segments:[],markers:[]}} active={true} stockPreview={showStock?stockPreview:[]} coordinateFrames={showFrames?coordinateFrames:[]} projection={projection} collisionIds={collisions.result?.collisions.flatMap(c=>[c.a,c.b])??[]} fadeOthers={fadeOthers} hiddenFaces={hiddenFaces} onHide={hideViewportSelection} onShowAll={showAllViewport} snapshot={machine} assets={assets} selected={selected} onSelect={select} mode={mode} reference={picked} referenceInfo={referenceInfo} pickParent={connectionPick.current?.expected??undefined} showPath={moves.length>0} onPick={pickReference} gizmo={gizmo} snap={snap} onMount={changeMount} surfaceMode={surfaceMode} surfaceStart={surfaceStart} onSurfacePick={chooseSurface} isolate={isolate} fit={fit} view={view} cameraUp={cameraUp} appearance={renderStyle} jointAxes={jointAxes&&kinematics}/>
    </Suspense></ErrorBoundary>:<div className="empty">{error?`Startup failed: ${error}`:'Connecting to Rust…'}</div>}</div>
     <div className="hud"><b>{node?.label||name(selected)}</b>{fixedMate&&<span>◆ Attached to {name(fixedMate.parent)}</span>}{picked&&<span>{picked.ref.startsWith('@surface:')?'Face':picked.ref}</span>}</div>
     {surfaceMode&&<div className="surface-guide" role="status">Pick a reference on {name(connectionPick.current?.expected??selected)}<button onClick={()=>{connectionPick.current=null;setSurfaceMode(false);setMode('object')}}>Cancel</button></div>}
     {snapCandidate===selected&&!fixedMate&&!surfaceMode&&<div className="surface-guide" role="status"><b>Magnet alignment</b><p>Keep this position attached to its parent?</p><div className="two"><button className="primary" disabled={busy} onClick={()=>void act(()=>backend.lockCurrent(selected),{invalidate:true,message:'Attached at current position'}).then(ok=>{if(ok)setSnapCandidate(null)})}>Lock here</button><button onClick={()=>setSnapCandidate(null)}>Keep free</button></div></div>}
     
    </div>
    <CollisionControls check={collisions} machine={machine} onSelect={select}/>
    {machine&&<div hidden={workbench!=='simulation'}><ErrorBoundary label="Controller"><Suspense fallback={<p>Loading controller…</p>}><ControllerPanel stockSync={gridStock.sync} onStockPlayback={receiveStockPlayback} checkMotion={collisions.guard} collisionMonitoring={collisions.enabled} onWorkFrame={setWorkFrame} onOperation={setPlayedOperation} stopRevision={collisionStop} speed={speed} onSpeed={setSpeed} disabled={busy||playing||jog.moving} onPlaybackChange={setControllerRunning} active={workbench==='simulation'} key={machine.profile+machine.name+controllerRevision} initialSetup={controllerOwner.current===machine.profile+machine.name?controllerSetup.current:null} onSetup={receiveControllerSetup} machine={machine} onMachine={s=>{setMachine(s);setPlaying(false);}}/></Suspense></ErrorBoundary></div>}
    {workbench==='simulation'&&!(machine?.profile==='native-cam'||machine?.profile.startsWith('mill-'))&&<button onClick={()=>{setLegacyPreview(v=>!v);setPlaying(false);}}>More · X/Z {legacyPreview?'▴':'▾'}</button>}
    {workbench==='simulation'&&legacyPreview&&!(machine?.profile==='native-cam'||machine?.profile.startsWith('mill-'))&&<ErrorBoundary label="Simulation"><Suspense fallback={<p className="note">Loading NC editor…</p>}><SimulationPanel nc={nc} busy={busy} onOpen={()=>ncInput.current?.click()} onValidate={()=>void parse()} onChange={value=>{setNc(value);setMoves([]);setIndex(0);setPlaying(false)}}/></Suspense></ErrorBoundary>}
    {workbench==='simulation'&&legacyPreview&&!(machine?.profile==='native-cam'||machine?.profile.startsWith('mill-'))&&<div className="playbar">
     <button disabled={!moves.length||(busy&&!axisSweep.moving)} onClick={()=>{if(axisSweep.moving){axisSweep.stop();setPlaying(false);}else if(playing)setPlaying(false);else if(index===moves.length)void seek(0).then(ok=>setPlaying(ok));else setPlaying(true)}}>{axisSweep.moving&&!playing?'Stop':playing?'Pause':'▶ Play'}</button>
     <button disabled={!moves.length||busy} onClick={()=>void seek(0)}>Reset NC</button>
     <button disabled={busy||index>=moves.length} onClick={()=>void seek(index+1)}>Step</button>
     <input aria-label="NC time" type="range" min={0} max={Math.max(1,moves.length)} value={index} disabled={!moves.length||busy} onChange={e=>void seek(Number(e.target.value))}/><small>{index}/{moves.length}</small>
    </div>}
   </main>
   <aside className="inspector">
    {machine?.profile==='native-cam'&&<NativeCamPanel onData={setNativeData} revision={assets} onFrames={setNativeFrames} identity={machine.cam_transfer?.cam??''} onInspect={asset=>{const target=machine.nodes.find(n=>n.id===asset||n.label===asset);if(target){select(target.id);setIsolate(true);setFit(v=>v+1)}}}/>} 
    <div className="panel-title">Selected component</div>
    {node&&workbench!=='simulation'&&<>
     <div className="object-title"><h2>{node.label||name(selected)}</h2><small>{node.parent?`On ${name(node.parent)}`:'Machine root'}</small></div>
     <section className="quick-properties">
      {fixedMate?<p className="mate-locked">◆ Attached to {name(fixedMate.parent)}</p>:<p className="note">{node.locked?'Locked · right-click to unlock.':node.axis?`Joint ${node.axis} · use Jog to move this axis.`:node.parent?'Drag to position, or click Attach faces to connect.':''}</p>}
      {node.body?<p className="note">{node.body.kind==='prism'?'Extruded section':node.body.kind==='turret'?`${node.body.count}-pocket turret`:node.body.kind==='cylinder'?'Cylinder':'Box'}</p>:asset?<p className="note">STEP geometry · {asset.solid_count} solid(s)</p>:<p className="note">{machine?.profile==='native-cam'?'Native mechanism frame':'Assembly frame'}</p>}
      {selected.startsWith('station-')&&<p className="note">Pocket {selected.slice(8)} · moves with turret</p>}
      {machine&&machine.turret_count>0&&(['turret','turret-frame','turret-support'].includes(selected)||selected.startsWith('station-'))&&<label>Index pocket
       <select aria-label="Active turret pocket" disabled={busy} value={(()=>{const a=machine.axes.find(a=>a.letter==='T');return a?Array.from({length:machine.turret_count},(_,i)=>i+1).find(n=>Math.abs(a.position+360*(n-1)/machine.turret_count*Math.sign(a.config.unit[2]))<1e-5)??0:machine.turret_active;})()} onChange={e=>{const n=Number(e.target.value);void act(()=>backend.turret(n),{select:`station-${n}`,invalidate:true,message:`Pocket ${n} indexed`})}}>
        <option value={0} disabled>Between stations</option>{Array.from({length:machine.turret_count},(_,i)=><option value={i+1} key={i+1}>{i+1}</option>)}
       </select></label>}
      <div className="component-color"><label htmlFor="component-color">Color</label><input id="component-color" aria-label="Component color" title="Change component color" type="color" disabled={busy||jog.moving||controllerRunning} value={node.color??(()=>{const c=surfaceColor(renderStyle,'#b4b8bd',asset?.faces.find(f=>f.color)?.color);return typeof c==='number'?'#'+c.toString(16).padStart(6,'0'):c})()} onChange={e=>void act(()=>backend.nodeSettings(selected,{color:e.target.value}),{message:'Component color saved'})}/><button aria-label="Reset component color" title="Restore source / default color" disabled={busy||!node.color||jog.moving||controllerRunning} onClick={()=>void act(()=>backend.nodeSettings(selected,{color:''}),{message:'Default color restored'})}>↺</button></div>
     </section>
     <div className="component-settings">
      <nav className="component-tabs" aria-label="Component settings">
       <button aria-pressed={tab==='mount'} onClick={()=>setTab('mount')}>Position</button>
       <button aria-pressed={tab==='geometry'} onClick={()=>setTab('geometry')}>Geometry</button>
       {node.axis&&<button aria-pressed={tab==='axis'} onClick={()=>setTab('axis')}>Axis</button>}
       {node.parent&&<button aria-pressed={tab==='connect'} onClick={()=>setTab('connect')}>Connect</button>}
       {selected.startsWith('tool-')&&<button aria-pressed={tab==='cut'} onClick={()=>setTab('cut')}>Tool tip</button>}
      </nav>
      {tab==='mount'&&<section>
       <MountFields title="Position" value={pos} onChange={setPos} step={moveStep} onStep={setMoveStep} steps={[0.1,0.5,1,5,10,25]} unit="mm" disabled={busy||!!rigidMate||!!node?.locked} onNudge={(i,d)=>nudge('position',i,d)}/>
       <MountFields title="Rotation" value={rot} onChange={setRot} step={rotateStep} onStep={setRotateStep} steps={[0.1,0.5,1,5,15,45,90]} unit="°" disabled={busy||!!rigidMate||!!node?.locked} onNudge={(i,d)=>nudge('rotation',i,d)}/>
      </section>}
      {tab==='connect'&&machine&&<ConnectEditor key={selected} node={node} machine={machine} assets={assets} busy={busy||jog.moving||controllerRunning} onPick={startConnectionPick} onConnect={(source,target,relation,persistent,flip,offset,roll)=>act(()=>backend.connect(source,target,relation,persistent,flip,offset,roll),{invalidate:true,message:persistent?'Connection saved':'Component positioned'})} onSave={(reference,id,kind)=>act(()=>backend.saveReference(reference,id,kind),{message:'Reference saved'})} onRelease={()=>void act(()=>backend.releaseMate(selected),{invalidate:true,message:'Connection released'})}/>}
      {tab==='axis'&&machine?.axes.filter(a=>a.letter===node.axis).map(a=><AxisEditor onInvert={()=>invertPhysicalAxis(a.letter)} key={JSON.stringify(a.config)} config={a.config} busy={busy||jog.moving||controllerRunning} pick={picked?.id===selected?referenceInfo:null} onApply={config=>{if(config.letter==='T'&&machine?.nodes.some(n=>n.id.startsWith('station-'))&&!confirm('Reposition all pockets?'))return;void act(()=>backend.configureAxis(config),{invalidate:true,message:'Axis configuration saved'})}}/>)}
      {faceSketch?.id===selected&&<FaceSketchEditor key={selected+JSON.stringify(faceSketch.plane)} node={node} asset={asset} plane={faceSketch.plane} busy={busy||playing||controllerRunning||jog.moving} onClose={()=>setFaceSketch(null)} onApply={feature=>{void act(()=>backend.faceFeature(selected,feature),{assets:true,invalidate:true,message:'CAD feature created'}).then(ok=>{if(ok){setFaceSketch(null);setPicked(null);}});}}/>}
      {tab==='geometry'&&faceSketch?.id!==selected&&<section>{machine&&!selected.startsWith('parametric-pocket:')&&<ParametricBodyEditor key={selected} node={node} asset={asset} layout={machine.turret_layout} pivotZ={machine.axes.find(a=>a.letter===node.axis)?.config.pivot[2]??0} busy={busy||jog.moving||controllerRunning} onApply={body=>void act(()=>backend.configureBody(selected,body),{invalidate:true,message:'Component geometry saved'}).then(ok=>{if(ok){setHiddenFaces(old=>({...old,[selected]:[]}));setPicked(null);}})}/>}{!node.body&&node.geometry_uri&&<p className="note">{node.geometry_uri}</p>}{asset&&!node.body&&<><button className="full" disabled={busy||!!node?.locked} onClick={()=>void act(()=>backend.clearGeometry(selected),{assets:true})}>Restore placeholder</button><p className="note">{asset.faces.length} faces · {asset.edges.length} edges</p><label>Pick reference type <select aria-label="Reference type" value={mode} onChange={e=>{setMode(e.target.value as PickMode);setGizmo('none')}}><option value="object">Object</option><option value="face">Face</option><option value="edge">Edge</option><option value="vertex">Vertex</option></select></label><RefSelect asset={asset} value={picked?.id===selected?picked.ref:''} onChange={ref=>setPicked(ref?{id:selected,ref}:null)}/></>}</section>}
      {tab==='cut'&&selected.startsWith('tool-')&&<section><b>Cutting tip</b><label>Point from topology</label><RefSelect asset={asset} value={cutRef} onChange={setCutRef} placeholder="Manual XYZ"/>{picked?.id===selected&&<button onClick={()=>setCutRef(picked.ref)}>Use picked point</button>}{!cutRef&&<Fields title="Local cutting point · mm" value={cutPoint} onChange={setCutPoint}/>}<label>Direction from topology</label><RefSelect asset={asset} value={dirRef} onChange={setDirRef} placeholder="Manual vector" directionOnly/>{!dirRef&&<Fields title="Local direction vector" value={cutDir} onChange={setCutDir}/>}<button className="full" disabled={busy} onClick={()=>guarded(()=>void act(()=>backend.cut(selected,triple(cutPoint),triple(cutDir),cutRef||null,dirRef||null),{message:'Cutting reference saved'}))}>Save cutting tip</button></section>}
      {machine&&machine.turret_count>0&&node.body?.kind!=='turret'&&(['turret','turret-frame','turret-support'].includes(selected)||selected.startsWith('station-'))&&<section className="turret-settings"><b>Turret setup</b><label>Pockets <select value={machine.turret_count} disabled={busy} onChange={e=>void act(()=>backend.stations(Number(e.target.value)),{invalidate:true})}>{Array.from({length:31},(_,i)=>i+2).map(n=><option value={n} key={n}>{n}</option>)}</select></label><ErrorBoundary label="Turret pattern"><Suspense fallback={<p className="note">Loading pattern…</p>}><LayoutEditor key={selected} layout={machine.turret_layout} count={machine.turret_count} busy={busy} onApply={layout=>{void act(()=>backend.configureTurret(layout),{invalidate:true,message:'Turret updated'})}}/></Suspense></ErrorBoundary></section>}
      {/^(part|holder|tool)-\d+$/.test(selected)&&<section><button className="danger full" disabled={busy} onClick={()=>{if(confirm('Remove selected component? Children must be removed first.'))void act(()=>backend.remove(selected),{assets:true})}}>Remove component</button></section>}
      <section className="docs-advanced"><b>3D documentation</b><p className="note">Export a machine scene with real CAD tessellations. CAM operation assignments are not inferred.</p><button className="full" disabled={busy||!machine} onClick={async()=>{if(!machine)return;try{if(machine.turret_layout?.pocket_cut||machine.nodes.some(n=>n.body?.layout.pocket_cut))await initPocketEngine();const doc=fromSnapshot(machine,assets);const filename=(machine.name||'vmill').replace(/[^a-z0-9_-]/gi,'-')+'-docs.json';downloadNamed(JSON.stringify(doc,null,2),filename);setNotice('3D documentation data exported · build offline HTML with docs/build.mjs')}catch(e){setError(String(e))}}}>Export 3D scene data</button></section>
      <section className="project-advanced"><button className="danger full" disabled={busy} onClick={()=>{if(confirm('Reset machine and discard current unsaved project?'))void act(backend.reset,{assets:true,invalidate:true})}}>Reset entire machine</button></section>
     </div>
    </>}
    {workbench==='simulation'&&<section><b>Active cutting point</b><p className="note">{activeTip?activeTip.point.map(fmt).join(' / ')+' mm':'Set a cutting tip on the tool to preview its path.'}</p></section>}
   </aside>
  </div>
 <footer><span className="dot"/>{importing?(importOutput.trim().split('\n').at(-1)||'Connecting to TopSolid…'):busy?'Working…':notice}<span className="spacer"/>{importOutput&&<details className="import-output" key={importFailed?'failed':'progress'} open={importFailed?true:undefined}><summary>{importFailed?'Import failed · output':'Import output'}</summary><div><button onClick={()=>downloadNamed(importOutput,'TopSolid-import.log')}>Save log</button><pre aria-live="polite">{importOutput}</pre></div></details>}</footer>{error&&<div className="error" role="alert"><span>{error}</span><button onClick={()=>setError('')}>×</button></div>}
 <input hidden ref={kitInput} type="file" accept=".json,.vmill-component.json" onChange={e=>{void importKit(e.target.files?.[0]);e.target.value=''}}/>
 <input hidden ref={projectInput} type="file" accept=".json" onChange={e=>{void openDocument(e.target.files?.[0]);e.target.value=''}}/><input hidden ref={stepInput} type="file" accept=".step,.stp" onChange={e=>{void importStep(e.target.files?.[0]);e.target.value=''}}/><input hidden ref={ncInput} type="file" accept=".nc,.mpf,.tap,.txt" onChange={e=>{const f=e.target.files?.[0];if(f)void f.text().then(s=>{setNc(s);setMoves([]);setIndex(0);setPlaying(false)});e.target.value=''}}/>
 </div>
}
