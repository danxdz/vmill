import type {ControllerSetup} from '../workbenches/simulation/ControllerPanel';
import type {Snapshot} from '../types';
export function bindMachineAxes(setup:ControllerSetup,machine:Snapshot):ControllerSetup;
export function machineSample(machine:Snapshot):ControllerSetup;

export function setupAtMachinePosition(setup:ControllerSetup,machine:Snapshot):ControllerSetup;
