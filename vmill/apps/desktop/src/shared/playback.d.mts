export function playbackTime(start:number,wallStart:number,now:number,rate:number,end:number):number;
export function frameAt(frames:{time:number;positions:Record<string,number>}[],time:number):{index:number;time:number;positions:Record<string,number>};

export function toolSelections(channels:{id:number;tool:number}[],bindings:Record<string,string>):{channel:number;slot:number;tip:string|null}[];

export function machineFrame(positions:Record<string,number>,indexAxes?:string[]):{positions:Record<string,number>;indexing:Record<string,number>};

export function nextPlaybackTime(frames:{time:number}[],time:number,elapsed:number,rate:number):number;

export class MotionBudget{seconds:number;add(elapsed:number):void;take(rate:number,checked:boolean,maxSeconds?:number):number;}

export type PlaybackTimingResult={simulated_seconds:number;expected_seconds:number;wall_seconds:number;ratio:number};
export class PlaybackTiming{constructor(now:number,sourceTime:number);sample(now:number,sourceTime:number,rate:number):PlaybackTimingResult;}

export function compactPlaybackFrames<T extends {time:number;positions:Record<string,number>;channels:unknown}>(frames:T[]):T[];
