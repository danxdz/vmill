import {gridFeatureEdges} from './workbenches/simulation/gridFeatureEdges.mjs';
import {stockDepthPriority} from './shared/stockDepthPriority.mjs';
import {memo,useEffect,useMemo,useRef} from 'react';
import {BufferGeometry,BufferAttribute,MeshStandardMaterial,EdgesGeometry,LineBasicMaterial} from 'three';
import type {RemovalMesh} from './workbenches/simulation/useStockRemoval';
import type {StockTile} from './workbenches/simulation/stockPacket.mjs';
import {stockTileBatches,mergeStockTiles} from './workbenches/simulation/stockTiles.mjs';
const Region=memo(function Region({tiles,solid,material,edgeMaterial,edges}:{edgeMaterial:LineBasicMaterial;tiles:StockTile[];solid:boolean;edges:boolean;material:MeshStandardMaterial}){
 const geometry=useMemo(()=>{const data=mergeStockTiles(tiles),g=new BufferGeometry();g.setAttribute('position',new BufferAttribute(data.positions,3));if(data.normals)g.setAttribute('normal',new BufferAttribute(data.normals,3));g.setIndex(new BufferAttribute(data.indices,1));return g;},[tiles]);
 const outlines=useMemo(()=>{
  if(!edges)return null;
  if(tiles.every(t=>!!t.normals))return new EdgesGeometry(geometry,35);
  const data=geometry.getAttribute('position').array as Float32Array,index=geometry.index!.array as Uint32Array;
  return new BufferGeometry().setAttribute('position',new BufferAttribute(gridFeatureEdges(data,index),3));
 },[geometry,edges,tiles]);
 useEffect(()=>()=>geometry.dispose(),[geometry]);
 useEffect(()=>()=>outlines?.dispose(),[outlines]);
 if(!geometry.index?.count)return null;
 return <group><mesh name={`stock-region-${tiles[0].id}`} geometry={geometry} material={material} raycast={()=>{}} renderOrder={2} castShadow={solid} receiveShadow/>{outlines&&<lineSegments geometry={outlines} material={edgeMaterial} raycast={()=>{}} renderOrder={3}/>}</group>;
});
export function StockRemovalOverlay({result,solid,color,offset=false,edges=false}:{result:RemovalMesh;solid:boolean;color:string;offset?:boolean;edges?:boolean}){
 const previous=useRef<StockTile[][]>([]);
 const batches=useMemo(()=>stockTileBatches(result.tiles,previous.current),[result.tiles]);
 useEffect(()=>{previous.current=batches;},[batches]);
 const smooth=result.tiles.every(t=>!!t.normals);
 const material=useMemo(()=>{const m=new MeshStandardMaterial({flatShading:!smooth,color,transparent:!solid,opacity:solid?1:.42,depthWrite:true,metalness:.08,roughness:.6,polygonOffset:false});
 if(offset)stockDepthPriority(m);
 return m;
 },[solid,color,offset,smooth]);
 const edgeMaterial=useMemo(()=>{const m=new LineBasicMaterial({color:'#244f43',transparent:true,opacity:solid?.65:.45,depthTest:true,depthWrite:false});if(offset)stockDepthPriority(m);return m;},[solid,offset]);
 useEffect(()=>()=>material.dispose(),[material]);
 useEffect(()=>()=>edgeMaterial.dispose(),[edgeMaterial]);
 return <group name="material-removal-stock">{batches.map(tiles=><Region key={tiles[0].id} tiles={tiles} edges={edges} solid={solid} material={material} edgeMaterial={edgeMaterial}/>)}</group>;
}
