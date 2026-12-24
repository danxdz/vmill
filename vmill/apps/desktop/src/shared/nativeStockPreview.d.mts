import type {Snapshot} from '../types';
export type NativeStockCylinder={id:string;diameter:number;length:number;position:number[];basis:number[][];source:string};
export function nativeStockPreview(machine:Snapshot|null,data:unknown):NativeStockCylinder[];
