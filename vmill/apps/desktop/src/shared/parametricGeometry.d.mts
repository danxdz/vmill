import type {BufferGeometry} from 'three';
import type {ParametricBody,TurretLayout,Node,Triple} from '../types';
export function bodyGeometry(body:ParametricBody,pockets?:PocketFrame[]):BufferGeometry;
export function bodyMesh(body:ParametricBody,pockets?:PocketFrame[]):{type:'mesh';faces:{positions:number[][];normals:number[][];indices:number[]}[]};

export type PocketFrame={position:Triple;rotation_deg:Triple};
export function presetTurretBody(layout:TurretLayout,count:number,pivot?:Triple):ParametricBody;
export function pocketFrames(nodes:Node[],owner:string):PocketFrame[];
