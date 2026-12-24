import type {Node,CadAsset,Triple} from '../types';
export type SketchPlane={origin:Triple;u:Triple;v:Triple};
export function planeFrame(origin:Triple,normal:Triple):SketchPlane;
export function selectedPlane(node:Node,asset:CadAsset|undefined,ref:string):SketchPlane;
export function copyFaceOutline(node:Node,asset:CadAsset|undefined,plane:SketchPlane):[number,number][];
