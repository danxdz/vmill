import {useEffect,useMemo,useRef,useState} from 'react';
import {Canvas,useFrame,useThree} from '@react-three/fiber';
import {Box3,BufferGeometry,Float32BufferAttribute,PerspectiveCamera,Vector3} from 'three';
import {freeControls} from './shared/partveoControls.mjs';
import {aptPreview} from './shared/aptPreview.mjs';
export type AptMapping={source_verified:boolean;files:{path?:string;goto_records:number;implicit_arcs:number;cycle_locations:number;tool_changes:number;events?:any[]}[];blockers:string[];playback_ready:boolean};
function PathLines({segments,color}:{segments:any[];color:string}){
 const geometry=useMemo(()=>{const g=new BufferGeometry();g.setAttribute('position',new Float32BufferAttribute(segments.flatMap(s=>[...s.from,...s.to]),3));return g;},[segments]);
 useEffect(()=>()=>geometry.dispose(),[geometry]);return <lineSegments geometry={geometry}><lineBasicMaterial color={color}/></lineSegments>;
}
function PointMarks({markers,color,size}:{markers:any[];color:string;size:number}){
 const geometry=useMemo(()=>{const g=new BufferGeometry();g.setAttribute('position',new Float32BufferAttribute(markers.flatMap(m=>m.point),3));return g;},[markers]);
 useEffect(()=>()=>geometry.dispose(),[geometry]);return <points geometry={geometry}><pointsMaterial color={color} size={size} sizeAttenuation={false}/></points>;
}
function PathCamera({points,fit}:{points:number[][];fit:number}){
 const{camera,gl}=useThree(),controls=useRef<ReturnType<typeof freeControls>|null>(null);
 useEffect(()=>{const c=freeControls(camera,gl.domElement,{});controls.current=c;return()=>{c.dispose();controls.current=null;}},[camera,gl]);
 useEffect(()=>{if(!points.length)return;const box=new Box3().setFromPoints(points.map(p=>new Vector3(...p as [number,number,number]))),center=box.getCenter(new Vector3()),span=Math.max(1,box.getSize(new Vector3()).length());camera.up.set(0,0,1);camera.position.copy(center).add(new Vector3(1,-1,.7).normalize().multiplyScalar(span*2));if(camera instanceof PerspectiveCamera){camera.near=Math.max(.001,span/10000);camera.far=span*100;camera.updateProjectionMatrix();}controls.current?.target.copy(center);controls.current?.update();},[fit,camera]);
 useFrame(()=>controls.current?.update());return null;
}
export default function AptToolpathPreview({mapping,expanded=false}:{mapping:AptMapping;expanded?:boolean}){
 const[file,setFile]=useState(0),[tool,setTool]=useState(''),[frame,setFrame]=useState(''),[cursor,setCursor]=useState(Infinity),[playing,setPlaying]=useState(false),[fit,setFit]=useState(0);
 const all=useMemo(()=>aptPreview(mapping,{file}),[mapping,file]);
 const chosen=frame||all.frames[0]?.key||'';
 const visible=useMemo(()=>aptPreview(mapping,{file,tool,frame:chosen,cursor}),[mapping,file,tool,chosen,cursor]);
 const full=useMemo(()=>aptPreview(mapping,{file,tool,frame:chosen}),[mapping,file,tool,chosen]);
 const points=useMemo(()=>full.markers.map(m=>m.point),[full]);
 const rapid=useMemo(()=>visible.segments.filter(s=>s.mode==='rapid'),[visible]);
 const feed=useMemo(()=>visible.segments.filter(s=>s.mode==='feed'),[visible]);
 const unspecified=useMemo(()=>visible.segments.filter(s=>!['feed','rapid'].includes(s.mode)),[visible]);
 const arcs=useMemo(()=>visible.markers.filter(m=>m.kind==='implicit_arc'),[visible]);
 const cycles=useMemo(()=>visible.markers.filter(m=>m.kind==='cycle_location'),[visible]);
 const index=Math.min(Number.isFinite(cursor)?cursor:all.events.length-1,Math.max(0,all.events.length-1));
 useEffect(()=>{setPlaying(false);setCursor(Infinity);setFit(v=>v+1);},[file,tool,chosen]);
 useEffect(()=>{if(!playing)return;const timer=setInterval(()=>setCursor(v=>{const next=Number.isFinite(v)?v+1:0;if(next>=all.events.length-1){setPlaying(false);return all.events.length-1;}return next;}),60);return()=>clearInterval(timer);},[playing,all.events.length]);
 if(!mapping.source_verified)return <p>APT source identity is unverified.</p>;
 const last=visible.markers.at(-1),scale=points.reduce((largest,p)=>Math.max(largest,...p.map(Math.abs)),1)*.006;
 return <section aria-label="APT toolpath preview" style={expanded?{height:'100%',display:'flex',flexDirection:'column',padding:8,boxSizing:'border-box'}:undefined}>
  <div className="controller-toolbar"><select aria-label="APT file" value={file} onChange={e=>{setFrame('');setTool('');setFile(Number(e.target.value));}}>{mapping.files.map((f,i)=><option key={i} value={i}>{f.path?.split(/[\\/]/).at(-1)||`File ${i+1}`}</option>)}</select><select aria-label="APT coordinate frame" value={chosen} onChange={e=>setFrame(e.target.value)}>{all.frames.map(f=><option key={f.key} value={f.key}>{f.label}</option>)}</select><select aria-label="APT tool" value={tool} onChange={e=>setTool(e.target.value)}><option value="">All tools</option>{all.tools.map(t=><option key={t} value={t}>T{t}</option>)}</select><button onClick={()=>setFit(v=>v+1)}>Fit</button></div>
  <p className="note">APT source coordinates · machine placement and length scaling unverified. Blue: feed · orange: rapid · grey: unspecified. Arcs and cycles remain unexpanded.</p>
  <Canvas style={{height:expanded?'100%':320,flex:expanded?1:undefined,minHeight:140}} camera={{position:[200,-200,150],up:[0,0,1],fov:35}}><color attach="background" args={['#edf2f5']}/><PathLines segments={feed} color="#1673bf"/><PathLines segments={rapid} color="#db8b22"/><PathLines segments={unspecified} color="#77818a"/><PointMarks markers={arcs} color="#c832a0" size={6}/><PointMarks markers={cycles} color="#168f63" size={6}/>{last&&<mesh position={last.point as [number,number,number]}><sphereGeometry args={[scale,12,8]}/><meshBasicMaterial color={last.kind==='implicit_arc'?'#c832a0':last.kind==='cycle_location'?'#168f63':'#ef4444'}/></mesh>}<axesHelper args={[Math.max(1,scale*15)]}/><PathCamera points={points} fit={fit}/></Canvas>
  <div className="controller-toolbar"><button disabled={!all.events.length} onClick={()=>{if(index===all.events.length-1)setCursor(0);setPlaying(v=>!v);}}>{playing?'Pause':'Preview'}</button><input aria-label="APT source record" type="range" min={0} max={Math.max(0,all.events.length-1)} value={index} onChange={e=>{setPlaying(false);setCursor(Number(e.target.value));}}/><output>{index+1}/{all.events.length}</output></div>
  {last&&<output className="path-coordinate-readout">{last.point.map((v,i)=>`${'XYZ'[i]} ${v.toFixed(3)}`).join('   ')}</output>}
  <small>{visible.segments.length} straight segments · {visible.unresolved} unresolved arc/cycle/position records. Source-record playback; speed is not feed timing.</small>
  <pre style={{whiteSpace:'pre-wrap',wordBreak:'break-word'}}>{all.events[index]?.raw??'No decoded coordinates'}</pre>
 </section>;
}
