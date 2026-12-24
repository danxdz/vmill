import {useEffect,useRef,useLayoutEffect,type RefObject} from 'react';
import {useThree} from '@react-three/fiber';
import {BufferGeometry,Group,Mesh,MeshBasicMaterial,Raycaster,Vector2,Matrix3,type Intersection} from 'three';
import type {Pick,PickMode,Triple} from '../types';
import {surfaceRef,maskGeometry,cycleIndex} from './viewportPicking.mjs';
type FaceView={point:Triple;normal:Triple;serial:number};
export type {FaceView};
// Rendering-only masks; source B-Rep/parametric geometry is never changed.
export function useSurfaceVisibility(root:RefObject<Group|null>,id:string,hidden:string[],picked:string,fade:boolean,geometry:unknown){
 const hiddenKey=JSON.stringify(hidden);
 const entries=useRef(new Map<Mesh,{source:BufferGeometry;mask:BufferGeometry|null;signature:string;overlay:Mesh|null;pick:string}>());
 useLayoutEffect(()=>{
  const seen=new Set<Mesh>();let slot=0;
  root.current?.traverse(o=>{
   if(!(o instanceof Mesh)||o.userData.selectionOverlay)return;seen.add(o);const number=slot++;
   if(o.userData.sourceCastShadow===undefined)o.userData.sourceCastShadow=o.castShadow;o.castShadow=!fade&&o.userData.sourceCastShadow;
   o.userData.modelId=id;o.userData.surfaceSlot=number;
   let entry=entries.current.get(o);if(!entry){entry={source:o.geometry,mask:null,signature:'',overlay:null,pick:''};entries.current.set(o,entry);}
   const changed=o.geometry!==entry.source&&o.geometry!==entry.mask;
   if(changed){entry.mask?.dispose();entry.source=o.geometry;entry.mask=null;entry.signature='';entry.pick='';}
   const ref=o.userData.surfaceRef as string|undefined,signature=JSON.stringify(hidden);
   o.visible=!ref||!hidden.includes(ref);
   if(entry.signature!==signature){entry.mask?.dispose();entry.mask=!ref&&hidden.some(k=>k.startsWith(`@surface:${number}:`))?maskGeometry(entry.source,hidden,number):null;o.geometry=entry.mask??entry.source;entry.signature=signature;}
   if(entry.pick!==picked){
    if(entry.overlay){o.remove(entry.overlay);entry.overlay.geometry.dispose();(entry.overlay.material as MeshBasicMaterial).dispose();entry.overlay=null;}
    if(!ref&&picked.startsWith(`@surface:${number}:`)&&!hidden.includes(picked)){
     const overlay=new Mesh(maskGeometry(entry.source,[picked],number,true),new MeshBasicMaterial({color:'#f0a330',transparent:true,opacity:.38,depthWrite:false,polygonOffset:true,polygonOffsetFactor:-2,polygonOffsetUnits:-2}));overlay.userData.selectionOverlay=true;overlay.raycast=()=>{};o.add(overlay);entry.overlay=overlay;
    }entry.pick=picked;
   }
  });
  for(const [mesh,entry]of entries.current)if(!seen.has(mesh)){entry.mask?.dispose();if(entry.overlay){entry.overlay.geometry.dispose();(entry.overlay.material as MeshBasicMaterial).dispose();}entries.current.delete(mesh);}
 },[id,hiddenKey,picked,fade,geometry]);
 useEffect(()=>()=>{for(const [mesh,e]of entries.current){if(e.mask){mesh.geometry=e.source;e.mask.dispose();}if(e.overlay){mesh.remove(e.overlay);e.overlay.geometry.dispose();(e.overlay.material as MeshBasicMaterial).dispose();}}entries.current.clear();},[]);
}
type Props={mode:PickMode;selected:string;reference:Pick|null;blocked:boolean;onSelect:(id:string)=>void;onPick:(p:Pick)=>void;onFaceView:(p:FaceView)=>void;onFrame:(id?:string)=>void;onHide:()=>void;onShowAll:()=>void};
export function SceneSelection(props:Props){
 const {camera,gl,scene}=useThree(),latest=useRef(props);latest.current=props;
 useEffect(()=>{
  const el=gl.domElement,ray=new Raycaster(),abort=new AbortController();let down:{x:number;y:number;travel:number}|null=null,cycle={x:Infinity,y:Infinity,keys:'',index:-1};
  const on=(type:string,handler:EventListener)=>el.addEventListener(type,handler,{capture:true,signal:abort.signal});
  const hits=(e:MouseEvent)=>{const r=el.getBoundingClientRect();ray.setFromCamera(new Vector2((e.clientX-r.left)/r.width*2-1,-(e.clientY-r.top)/r.height*2+1),camera);const candidates=ray.intersectObjects(scene.children.filter(o=>o.name.startsWith('node-')),true);const seen=new Set<string>();return candidates.filter(h=>{if(!(h.object instanceof Mesh)||!h.face||h.object.userData.selectionOverlay||!h.object.userData.modelId)return false;let p:typeof h.object|null=h.object;while(p){if(!p.visible)return false;p=p.parent as typeof p;}const key=keyOf(h);if(seen.has(key))return false;seen.add(key);return true;});};
  const refOf=(h:Intersection)=>h.object.userData.surfaceRef??surfaceRef((h.object as Mesh).geometry,h.faceIndex??0,h.object.userData.surfaceSlot);
  const keyOf=(h:Intersection)=>latest.current.mode==='face'?`${h.object.userData.modelId}/${refOf(h)}`:h.object.userData.modelId as string;
  const choose=(h:Intersection)=>{const p=latest.current;p.onSelect(h.object.userData.modelId);if(p.mode==='face')p.onPick({id:h.object.userData.modelId,ref:refOf(h)});};
  on('pointerdown',((e:PointerEvent)=>{down={x:e.clientX,y:e.clientY,travel:0};}) as EventListener);
  on('pointermove',((e:PointerEvent)=>{if(down)down.travel=Math.max(down.travel,Math.hypot(e.clientX-down.x,e.clientY-down.y));}) as EventListener);
  on('click',((e:MouseEvent)=>{const p=latest.current;if(p.blocked||!['object','face'].includes(p.mode))return;e.stopImmediatePropagation();if((down?.travel??0)>4)return;el.focus({preventScroll:true});const list=hits(e);if(list[0]){choose(list[0]);cycle={x:e.clientX,y:e.clientY,keys:list.map(keyOf).join('|'),index:0};}}) as EventListener);
  on('contextmenu',((e:MouseEvent)=>{e.preventDefault();const p=latest.current;if(p.blocked||(down?.travel??0)>4||!['object','face'].includes(p.mode))return;el.focus({preventScroll:true});const list=hits(e),keys=list.map(keyOf),signature=keys.join('|'),repeat=Math.hypot(e.clientX-cycle.x,e.clientY-cycle.y)<6&&signature===cycle.keys,current=p.mode==='face'?`${p.reference?.id}/${p.reference?.ref}`:p.selected;const index=cycleIndex(keys,current,cycle.index,repeat);if(index>=0){choose(list[index]);cycle={x:e.clientX,y:e.clientY,keys:signature,index};}}) as EventListener);
  on('dblclick',((e:MouseEvent)=>{if(latest.current.blocked||(down?.travel??0)>4)return;const h=hits(e)[0];e.stopImmediatePropagation();if(latest.current.mode!=='face'||!h?.face){latest.current.onFrame(h?.object.userData.modelId);return;}const normal=h.face.normal.clone().applyMatrix3(new Matrix3().getNormalMatrix(h.object.matrixWorld)).normalize();if(normal.dot(camera.position.clone().sub(h.point))<0)normal.negate();latest.current.onFaceView({point:h.point.toArray() as Triple,normal:normal.toArray() as Triple,serial:performance.now()});}) as EventListener);
  on('keydown',((e:KeyboardEvent)=>{if(e.key.toLowerCase()!=='h'||e.ctrlKey||e.altKey||e.metaKey||latest.current.blocked)return;e.preventDefault();e.shiftKey?latest.current.onShowAll():latest.current.onHide();}) as EventListener);
  const old=el.tabIndex;el.tabIndex=0;return()=>{abort.abort();el.tabIndex=old;};
 },[camera,gl,scene]);return null;
}
