import type {Snapshot} from '../types';
export type CoordinateFrame={id:string;label:string;kind:string;origin:number[];basis:number[][]};
export type NativeFrameEvidence={schema:string;cam_document_id:string;source_state_preserved:boolean;origins:{key:string;name:string;part:string;group:string;frame:{origin_mm:number[];x:number[];y:number[];z:number[]}}[]};
export function sceneCoordinates(machine:Snapshot|null,evidence?:NativeFrameEvidence|null):CoordinateFrame[];
export function pointInFrame(position:number[],frame:CoordinateFrame):number[]|null;
