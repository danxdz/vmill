import {useEffect,useMemo} from 'react';
import {BufferGeometry,Float32BufferAttribute,Matrix4,Vector2} from 'three';
import {useThree} from '@react-three/fiber';
import {LineSegments2} from 'three/addons/lines/LineSegments2.js';
import {LineSegmentsGeometry} from 'three/addons/lines/LineSegmentsGeometry.js';
import {LineMaterial} from 'three/addons/lines/LineMaterial.js';
export type NativePath={group?:string;fine?:boolean;segments:{from:number[];to:number[];mode:string}[];markers:{point:number[];kind:string}[]};
function Lines({segments,color,fine=false}:{segments:NativePath['segments'];color:string;fine?:boolean}){
 const {size}=useThree();
 const geometry=useMemo(()=>new LineSegmentsGeometry().setPositions(segments.flatMap(s=>[...s.from,...s.to])),[segments]);
 const materials=useMemo(()=>[new LineMaterial({color:'#102733',linewidth:fine?2.4:5,transparent:true,opacity:.85,depthTest:false,depthWrite:false}),new LineMaterial({color,linewidth:fine?1.2:2.5,transparent:true,opacity:1,depthTest:false,depthWrite:false})],[color,fine]);
 const lines=useMemo(()=>materials.map((m,i)=>{const line=new LineSegments2(geometry,m);line.renderOrder=990+i;line.raycast=()=>{};line.frustumCulled=false;return line;}),[geometry,materials]);
 useEffect(()=>{for(const m of materials){m.resolution.copy(new Vector2(size.width,size.height));m.toneMapped=false;}},[materials,size]);
 useEffect(()=>()=>{geometry.dispose();},[geometry]);
 useEffect(()=>()=>{for(const m of materials)m.dispose();},[materials]);
 return <>{lines.map((line,i)=><primitive key={i} object={line} dispose={null}/>)}</>;
}
export function NativePathOverlay({path,placement=null}:{path:NativePath;placement?:number[]|null}){
 const matrix=useMemo(()=>placement?new Matrix4().set(...placement as Parameters<Matrix4['set']>):new Matrix4(),[placement?.join()]);
 const groups=useMemo(()=>({rapid:path.segments.filter(s=>s.mode==='rapid'),feed:path.segments.filter(s=>s.mode==='feed'),other:path.segments.filter(s=>!['rapid','feed'].includes(s.mode))}),[path]);
 const points=useMemo(()=>new BufferGeometry().setAttribute('position',new Float32BufferAttribute(path.markers.filter(m=>m.kind!=='position').flatMap(m=>m.point),3)),[path]);
 useEffect(()=>()=>points.dispose(),[points]);
 return <group name="native-apt-path" matrixAutoUpdate={false} matrix={matrix}><Lines segments={groups.feed} color="#22c8ff" fine={path.fine}/><Lines segments={groups.rapid} color="#ffb52e" fine={path.fine}/><Lines segments={groups.other} color="#697e8b"/><points geometry={points} raycast={()=>null} renderOrder={995}><pointsMaterial color="#da40a1" size={7} sizeAttenuation={false} depthTest={false} depthWrite={false} toneMapped={false}/></points></group>;
}
