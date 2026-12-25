import type {Node} from '../types';
import type {NativePath} from '../NativePathOverlay';
export function millingScenePath(data:unknown,playing?:string):(NativePath&{group:string;unresolved:number;reason:string;preview_only:boolean})|null;
export function placementOf(nodes:Node[]|undefined,group:string|undefined):number[]|null;
