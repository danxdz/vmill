import type {BufferGeometry} from 'three';
export function surfaceKey(g:BufferGeometry,triangle:number):string;
export function surfaceRef(g:BufferGeometry,triangle:number,slot:number):string;
export function maskGeometry(g:BufferGeometry,hidden:string[],slot:number,keep?:boolean):BufferGeometry;
export function cycleIndex(keys:string[],current:string,previous:number,repeat:boolean):number;
