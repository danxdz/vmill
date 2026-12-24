import type {ControllerSetup} from '../workbenches/simulation/ControllerPanel';
export function controllerSetup(value:unknown):ControllerSetup;
export function readDocument(source:string):{kind:'controller';setup:ControllerSetup}|{kind:'project';project:Record<string,unknown>;setup:ControllerSetup|null};
