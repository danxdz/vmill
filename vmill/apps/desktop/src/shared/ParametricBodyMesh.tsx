import {useContext,useMemo,useEffect} from 'react';
import type {ParametricBody} from '../types';
import {RenderStyleContext,finishes,surfaceColor} from './renderStyle';
import {MeshOutlines} from './MeshOutlines';
import {bodyGeometry,type PocketFrame} from './parametricGeometry.mjs';
export function ParametricBodyMesh({body,selected,native,pockets}:{body:ParametricBody;selected:boolean;native?:string|null;pockets?:PocketFrame[]}){
 const style=useContext(RenderStyleContext),key=JSON.stringify([body,pockets]);
 const geometry=useMemo(()=>bodyGeometry(body,pockets),[key]);
 useEffect(()=>()=>geometry.dispose(),[geometry]);
 return <mesh castShadow receiveShadow geometry={geometry}><meshPhysicalMaterial wireframe={style.wireframe} transparent={style.opacity<1} opacity={style.opacity} depthWrite={style.opacity===1} {...finishes[style.finish]} color={surfaceColor(style,'#aebbc5',native)} emissive={selected?'#0878bb':'#000000'} emissiveIntensity={selected?.18:0} polygonOffset polygonOffsetFactor={1} polygonOffsetUnits={1}/><MeshOutlines/></mesh>;
}
