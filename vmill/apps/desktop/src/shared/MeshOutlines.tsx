import {useContext,useLayoutEffect,useRef} from 'react';
import {BufferGeometry,EdgesGeometry,LineSegments,Mesh} from 'three';
import {RenderStyleContext} from './renderStyle';
// Refresh feature edges only when the parent replaces its geometry.
export function MeshOutlines(){
 const {edges,edgeColor,edgeOpacity}=useContext(RenderStyleContext),lines=useRef<LineSegments>(null),source=useRef<BufferGeometry|null>(null),outline=useRef<EdgesGeometry|null>(null);
 useLayoutEffect(()=>{
  const line=lines.current,parent=line?.parent;
  if(!edges||!(parent instanceof Mesh)){outline.current?.dispose();outline.current=null;source.current=null;return;}
  if(source.current!==parent.geometry){outline.current?.dispose();outline.current=new EdgesGeometry(parent.geometry,25);source.current=parent.geometry;}
  line!.geometry=outline.current!;
 });
 useLayoutEffect(()=>()=>{outline.current?.dispose();},[]);
 return edges?<lineSegments ref={lines} raycast={()=>{}} renderOrder={1}><lineBasicMaterial color={edgeColor} transparent opacity={edgeOpacity} depthTest depthWrite={false}/></lineSegments>:null;
}
