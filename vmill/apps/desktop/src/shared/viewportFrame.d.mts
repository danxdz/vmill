export function cameraUpAxis(choice:string,profile:string):string;
export function cameraPreset(axis:string,view:string,profile?:string):{up:[number,number,number];direction:[number,number,number]};
export function visibleNodeIds(nodes:{id:string;parent:string|null;hidden?:boolean}[],isolate:boolean,selected:string):string[];

export function cameraClipPlanes(radius:number,distance:number):{near:number;far:number};

export function faceCameraFrame(normal:[number,number,number],axis:string):{direction:[number,number,number];up:[number,number,number]};
