import {createContext} from 'react';
export const finishes={
 steel:{color:0x8e959b,metalness:1,roughness:.26,envMapIntensity:1.25},
 aluminium:{color:0xb4babf,metalness:1,roughness:.2,envMapIntensity:1.25},
 stainless:{color:0x9a9fa4,metalness:1,roughness:.5,envMapIntensity:1.25},
 titanium:{color:0x837e76,metalness:1,roughness:.34,envMapIntensity:1.25},
 brass:{color:0xc9a24c,metalness:1,roughness:.24,envMapIntensity:1.25},
 black:{color:0x1d1f23,metalness:.55,roughness:.34,clearcoat:.35,clearcoatRoughness:.4,envMapIntensity:1.25},
 blue:{color:0x2c5fae,metalness:.6,roughness:.30,clearcoat:.4,clearcoatRoughness:.35,envMapIntensity:1.25},
 red:{color:0xa3262b,metalness:.6,roughness:.30,clearcoat:.4,clearcoatRoughness:.35,envMapIntensity:1.25},
 painted:{color:0x7c868f,metalness:0,roughness:.55,clearcoat:.6,clearcoatRoughness:.25,envMapIntensity:1.25},
 polymer:{color:0x222326,metalness:0,roughness:.62,envMapIntensity:1.25},
 technical:{metalness:.08,roughness:.82,envMapIntensity:.55},
 matte:{metalness:.45,roughness:.65,envMapIntensity:.85},
 studio:{metalness:1,roughness:.26,envMapIntensity:1.25},
 polished:{metalness:1,roughness:.12,envMapIntensity:1.35},
} as const;
export type Finish=keyof typeof finishes;
export const appearanceDefaults={opacity:1,wireframe:false,finish:'studio' as Finish,edges:true,exposure:1,background:'studio',backgroundColor:'#e9ecef',partColor:'#b9c4cc',colorMode:'native',edgeColor:'#1a1d21',edgeOpacity:.55,keyLight:2.2,fillLight:.35};
export const RenderStyleContext=createContext(appearanceDefaults);
export function savedRenderStyle():typeof appearanceDefaults{
 try{const s=JSON.parse(localStorage.getItem('vmill.viewport.render.v1')??'{}');const result={...appearanceDefaults};
  if(Object.hasOwn(finishes,s.finish))result.finish=s.finish;
  if(['studio','dark','white','custom'].includes(s.background))result.background=s.background;
  if(['native','uniform'].includes(s.colorMode))result.colorMode=s.colorMode;
  if(typeof s.edges==='boolean')result.edges=s.edges;
  if(typeof s.wireframe==='boolean')result.wireframe=s.wireframe;
  for(const key of ['backgroundColor','partColor','edgeColor'] as const)if(/^#[a-f0-9]{6}$/i.test(s[key]))result[key]=s[key];
  for(const [key,min,max] of [['exposure',.3,2],['edgeOpacity',0,1],['keyLight',0,5],['fillLight',0,3]] as const)if(Number.isFinite(s[key]))result[key]=Math.max(min,Math.min(max,s[key]));
  return result;
 }catch{return {...appearanceDefaults};}
}

export function surfaceColor(style:typeof appearanceDefaults,native:string,source?:string|null):string|number{const finish=finishes[style.finish];return style.colorMode==='uniform'?style.partColor:source??('color' in finish?finish.color:native);}
