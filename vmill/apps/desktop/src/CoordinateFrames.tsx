import {useEffect,useMemo,useState} from 'react';
import {CanvasTexture,Matrix4,SRGBColorSpace} from 'three';
import type {CoordinateFrame} from './shared/sceneCoordinates.mjs';
function FrameLabel({frame,size}:{frame:CoordinateFrame;size:number}){
 const texture=useMemo(()=>{const canvas=document.createElement('canvas');canvas.width=448;canvas.height=112;const c=canvas.getContext('2d')!;c.fillStyle='#fffffff0';c.fillRect(0,0,448,112);c.fillStyle='#163a52';c.font='bold 23px sans-serif';c.fillText(frame.label.slice(0,30),9,29);c.font='22px Consolas,monospace';c.fillText(frame.origin.map((v,i)=>`${'XYZ'[i]} ${Math.abs(v)<.0005?'0.000':v.toFixed(3)}`).join('  '),9,72);const t=new CanvasTexture(canvas);t.colorSpace=SRGBColorSpace;return t;},[frame.label,frame.origin.join(',')]);
 useEffect(()=>()=>texture.dispose(),[texture]);
 return <sprite position={[size*1.1,size*.25,size*.2]} scale={[size*2.7,size*.675,1]} raycast={()=>{}}><spriteMaterial map={texture} transparent depthTest={false} depthWrite={false}/></sprite>;
}
export function CoordinateFrames({frames,size}:{frames:CoordinateFrame[];size:number}){
 const[selected,setSelected]=useState<string|null>(null);
 return <>{frames.map(frame=>{const [x,y,z]=frame.basis,p=frame.origin;const matrix=new Matrix4().set(x[0],y[0],z[0],p[0],x[1],y[1],z[1],p[1],x[2],y[2],z[2],p[2],0,0,0,1);return <group key={frame.id} matrixAutoUpdate={false} matrix={matrix}><axesHelper args={[size]} raycast={()=>{}}/><mesh onClick={e=>{e.stopPropagation();setSelected(v=>v===frame.id?null:frame.id);}} onPointerMissed={()=>setSelected(null)} renderOrder={4}><sphereGeometry args={[size*.06,12,8]}/><meshBasicMaterial color={selected===frame.id?'#ef9b27':'#7a9da9'} transparent opacity={selected===frame.id?.95:.3} depthTest={false}/></mesh>{selected===frame.id&&<FrameLabel frame={frame} size={size}/>}</group>;})}</>;
}
