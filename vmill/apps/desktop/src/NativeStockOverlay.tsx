import {useEffect,useMemo} from 'react';
import {Matrix4,BoxGeometry,CylinderGeometry,EdgesGeometry} from 'three';
import type {NativeStock} from './shared/nativeStockPreview.mjs';
function Body({stock,opacity,solid,edges}:{stock:NativeStock;opacity:number;solid:boolean;edges:boolean}){
 const block='size' in stock,shape=block?stock.size.join():`${stock.diameter},${stock.length}`;
 const geometry=useMemo(()=>'size' in stock?new BoxGeometry(...stock.size as [number,number,number]):new CylinderGeometry(stock.diameter/2,stock.diameter/2,stock.length,80),[block,shape]);
 const outlines=useMemo(()=>edges?new EdgesGeometry(geometry,35):null,[geometry,edges]);
 useEffect(()=>()=>geometry.dispose(),[geometry]);useEffect(()=>()=>outlines?.dispose(),[outlines]);
 const [x,y,z]=stock.basis,p=stock.position,m=new Matrix4().set(x[0],y[0],z[0],p[0],x[1],y[1],z[1],p[1],x[2],y[2],z[2],p[2],0,0,0,1);
 return <group matrixAutoUpdate={false} matrix={m}><group rotation={[block?0:Math.PI/2,0,0]}><mesh geometry={geometry} raycast={()=>{}} renderOrder={2}><meshPhysicalMaterial color="#2da84f" transparent={!solid} opacity={solid?1:opacity} depthWrite roughness={.6} metalness={0}/></mesh>{outlines&&<lineSegments geometry={outlines} raycast={()=>{}} renderOrder={3}><lineBasicMaterial color="#244f43" transparent opacity={solid?.65:.45} depthTest depthWrite={false}/></lineSegments>}</group></group>;
}
export function NativeStockOverlay({stocks,opacity=.22,solid=false,edges=false}:{stocks:NativeStock[];opacity?:number;solid?:boolean;edges?:boolean}){
 return <>{stocks.map(stock=><Body key={stock.id} stock={stock} opacity={opacity} solid={solid} edges={edges}/>)}</>;
}
