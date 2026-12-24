import type {Camera,Vector2,Vector3,Object3D} from 'three';
export function freeControls(camera:Camera,el:HTMLElement,options?:{pick?:(ndc:Vector2,camera:Camera)=>Vector3|null}):{target:Vector3;minDistance:number;maxDistance:number;enabled:boolean;rotateSpeed:number;update:(delta?:number)=>boolean;dispose:()=>void;handleResize:()=>void};
export function picker(objects:()=>Object3D[],threshold?:number):(ndc:Vector2,camera:Camera)=>Vector3|null;
