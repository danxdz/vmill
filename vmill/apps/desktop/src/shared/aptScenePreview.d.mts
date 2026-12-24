import type {Snapshot} from '../types';
import type {NativePath} from '../NativePathOverlay';
export function aptScenePreview(machine:Snapshot|null,data:unknown,options?:{tool?:string}):NativePath&{unresolved:number;reason:string;preview_only:boolean};
