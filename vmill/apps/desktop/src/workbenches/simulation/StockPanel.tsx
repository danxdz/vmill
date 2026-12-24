import {StockRemovalOverlay} from '../../StockRemovalOverlay';
import {useStockRemoval,type StockSample} from './useStockRemoval';
import type {StockMesh} from './stockPacket.mjs';
import {useEffect,useMemo,useState} from 'react';
import {Canvas,useThree} from '@react-three/fiber';
import {BufferGeometry,Float32BufferAttribute,Vector3,Box3,PerspectiveCamera} from 'three';
import {TrackballControls} from 'three/examples/jsm/controls/TrackballControls.js';
type Result=StockMesh;
function ViewControls({geometry}:{geometry:BufferGeometry}){
 const{camera,gl,invalidate}=useThree();
 useEffect(()=>{const box=new Box3().setFromBufferAttribute(geometry.getAttribute('position')as Float32BufferAttribute);const center=box.getCenter(new Vector3());const span=Math.max(1,box.getSize(new Vector3()).length());camera.up.set(0,0,1);camera.position.copy(center).add(new Vector3(1,-1,.8).multiplyScalar(span));(camera as PerspectiveCamera).near=Math.max(.001,span/10000);(camera as PerspectiveCamera).far=span*100;(camera as PerspectiveCamera).updateProjectionMatrix();const controls=new TrackballControls(camera,gl.domElement);controls.target.copy(center);controls.staticMoving=true;const change=()=>invalidate();controls.addEventListener('change',change);const update=()=>controls.update();gl.domElement.addEventListener('pointermove',update);gl.domElement.addEventListener('wheel',update);let animation=0;const tick=()=>{controls.update();animation=requestAnimationFrame(tick);};animation=requestAnimationFrame(tick);controls.update();return()=>{cancelAnimationFrame(animation);controls.dispose();gl.domElement.removeEventListener('pointermove',update);gl.domElement.removeEventListener('wheel',update);};},[geometry,camera,gl,invalidate]);return null;
}
function ResultView({result,spec}:{result:Result;spec:{size:number[];center:number[]}}){
 const geometry=useMemo(()=>{const g=new BufferGeometry(),[x,y,z]=spec.center,[w,h,d]=spec.size;g.setAttribute('position',new Float32BufferAttribute([x-w/2,y-h/2,z-d/2,x+w/2,y+h/2,z+d/2],3));return g;},[spec]);
 useEffect(()=>()=>geometry.dispose(),[geometry]);
 return <Canvas style={{height:260}} camera={{position:[100,-100,100],up:[0,0,1]}}><color attach="background" args={['#edf2f5']}/><ambientLight intensity={1}/><directionalLight position={[70,-100,120]} intensity={3}/><StockRemovalOverlay result={result} solid color="#b7c7ce"/><ViewControls geometry={geometry}/></Canvas>;
}
export default function StockPanel({samples,cell=.25}:{samples:StockSample[];cell?:number}){
 const [config,setConfig]=useState('{"size":[80,60,20],"center":[0,0,-10]}');
 const [spec,setSpec]=useState<{size:number[];center:number[]}|null>(null),[error,setError]=useState('');
 const result=useStockRemoval(!!spec,samples,samples.at(-1)?.time??0,cell,spec??{size:[80,60,20],center:[0,0,-10]},null,'offline');
 function run(){try{const next=JSON.parse(config);if(!Array.isArray(next.size)||next.size.length!==3||!Array.isArray(next.center)||next.center.length!==3)throw new Error('Provide three size and center values.');setSpec(next);setError('');}catch(e){setError(String(e));}}
 return <details><summary>Offline XYZ check</summary><p>Fixed +Z flat cutter. Samples must use the stock frame; this does not verify machine mapping.</p><input aria-label="Stock box JSON" style={{width:'100%'}} value={config} onChange={e=>{setConfig(e.target.value);setSpec(null);}}/><button disabled={samples.length<2} onClick={run}>Compute</button>{spec&&!result.mesh&&!result.error&&<><span>Calculating...</span><button onClick={()=>setSpec(null)}>Cancel</button></>}{(error||result.error)&&<p role="alert">{error||result.error}</p>}{result.mesh&&<><p>Removed {((result.mesh.before-result.mesh.after)/1000).toFixed(2)} cm3</p><ResultView result={result.mesh} spec={spec!}/></>}</details>;
}
