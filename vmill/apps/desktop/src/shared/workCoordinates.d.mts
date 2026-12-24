import type {ControllerSetup} from '../workbenches/simulation/ControllerPanel';
export const workFrames:string[];
export function offsetByTarget(setup:ControllerSetup|null,label:string):Record<string,number>;
export function setWorkOffset(setup:ControllerSetup,label:string,target:string,value:number):ControllerSetup;
export function workPosition(machinePosition:number,offset:number):number;
