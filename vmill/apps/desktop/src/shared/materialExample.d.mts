import type {Snapshot} from '../types';
import type {ControllerSetup} from '../workbenches/simulation/ControllerPanel';
export const materialStock:{size:number[];center:number[];cell:number};
export const materialNC:string;
export const materialTool:{slot:number;radius:number;length:number;cut_length:number;tip:string};
export function materialSetup(machine:Snapshot):ControllerSetup;
