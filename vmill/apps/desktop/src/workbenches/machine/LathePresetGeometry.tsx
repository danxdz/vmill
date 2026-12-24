import {MeshOutlines} from '../../shared/MeshOutlines';
import {RenderStyleContext,finishes,surfaceColor} from '../../shared/renderStyle';
import {createContext,useContext,useMemo,useEffect} from 'react';
import {BufferGeometry,Float32BufferAttribute} from 'three';
import type {Triple} from '../../types';
export const SelectionContext=createContext(false);
function Surface({color}:{color:string;roughness:number;metalness:number}){const selected=useContext(SelectionContext),style=useContext(RenderStyleContext);return <meshPhysicalMaterial wireframe={style.wireframe} transparent={style.opacity<1} opacity={style.opacity} depthWrite={style.opacity===1} {...finishes[style.finish]} color={surfaceColor(style,color)} emissive={selected?'#075aa1':'#000000'} emissiveIntensity={selected?0.18:0} polygonOffset polygonOffsetFactor={1} polygonOffsetUnits={1}/>;}
function Block({dims,color,position=[0,0,0]}:{dims:Triple;color:string;position?:Triple}){return <mesh castShadow position={position}><boxGeometry args={dims}/><Surface color={color} roughness={0.72} metalness={0.18}/><MeshOutlines key={dims.join(",")}/></mesh>;}
// Simple slant-bed casting with a planar 45-degree guideway surface.
function BedCasting(){const g=useMemo(()=>{const yz=[[-5,21],[150,21],[150,165.645],[10,25.645]];const p=[...yz.map(([y,z])=>[-370,y,z]),...yz.map(([y,z])=>[370,y,z])].flat();const b=new BufferGeometry();b.setAttribute('position',new Float32BufferAttribute(p,3));b.setIndex([0,2,1,0,3,2,4,5,6,4,6,7,0,1,5,0,5,4,1,2,6,1,6,5,2,3,7,2,7,6,3,0,4,3,4,7]);const flat=b.toNonIndexed();flat.computeVertexNormals();b.dispose();return flat},[]);useEffect(()=>()=>g.dispose(),[g]);return <mesh castShadow geometry={g}><Surface color="#697b87" roughness={0.8} metalness={0.12}/><MeshOutlines/></mesh>}
export function Round({radius,depth,color,position=[0,0,0],sides=48}:{radius:number;depth:number;color:string;position?:Triple;sides?:number}){return <mesh castShadow position={position} rotation={[Math.PI/2,0,0]}><cylinderGeometry args={[radius,radius,depth,sides]}/><Surface color={color} roughness={0.45} metalness={0.38}/><MeshOutlines key={`${radius}/${depth}/${sides}`}/></mesh>;}
export function LathePresetGeometry({id}:{id:string}){return <>
 {id==='base'&&<><Block dims={[800,340,42]} color="#455762"/><BedCasting/>{[-42,42].map(y=><group key={y} position={[0,50+(y+21)*Math.SQRT1_2,101+(y-21)*Math.SQRT1_2]} rotation={[Math.PI/4,0,0]}><Block dims={[735,14,10]} color="#b5c2ca"/></group>)}</>}
 {id==='headstock'&&<><Block dims={[145,151,158]} color="#61727f"/><Block dims={[145,165,18]} position={[0,0,-83]} color="#4e5b65"/><Block dims={[145,165,49]} position={[0,0,-116.5]} color="#52646f"/><Block dims={[145,151,6]} position={[0,0,81]} color="#84939d"/></>}
 {id==='spindle'&&<Round radius={57} depth={32} color="#778d99"/>}
 {id==='chuck'&&<><Round radius={69} depth={36} color="#9baab3"/><Round radius={53} depth={8} position={[0,0,22]} color="#687a86"/>{[0,1,2].map(i=><group key={i} rotation={[0,0,i*Math.PI*2/3]}><Block dims={[25,33,30]} position={[53,0,23]} color="#b7c4cc"/></group>)}</>}
 {id==='milling-head'&&<Block dims={[125,120,70]} color="#657b8a"/>}
 {id==='milling-spindle'&&<Round radius={28} depth={90} color="#9cabbb"/>}
 {id==='tool-mount'&&<Round radius={17} depth={18} color="#90a8b9"/>}
 {id==='tool-tip'&&<Round radius={7} depth={100} color="#c0c8c7"/>}
 {id==='workpiece'&&<Round radius={38} depth={100} color="#c4c5ba"/>}
 {id==='saddle'&&<Block dims={[220,118,32]} color="#647c89"/>}{id==='cross'&&<Block dims={[166,105,31]} color="#8799a3"/>}
 {id==='turret-support'&&<Block dims={[100,92,86]} color="#657783"/>}{id==='turret-frame'&&<Round radius={42} depth={32} color="#627582"/>}
 {id.startsWith('holder-')&&<Block dims={[20,30,38]} position={[0,0,19]} color="#567b90"/>}{id.startsWith('tool-')&&<Round radius={7} depth={45} position={[0,0,40]} color="#c2c6c4"/>}{id.startsWith('part-')&&<Block dims={[25,25,25]} color="#9daeb5"/>}
</>}
