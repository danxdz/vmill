import type {Snapshot} from '../types';
export type NativeStockCylinder={id:string;diameter:number;length:number;position:number[];basis:number[][];source:string};
export type NativeStockBlock={id:string;size:number[];position:number[];basis:number[][];source:string};
export type NativeStock=NativeStockCylinder|NativeStockBlock;
export function nativeStockPreview(machine:Snapshot|null,data:unknown):NativeStock[];
