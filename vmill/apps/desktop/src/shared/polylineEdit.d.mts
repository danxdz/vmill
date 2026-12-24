export type Point2=[number,number];
export function segmentProjection(p:Point2,a:Point2,b:Point2):Point2;
export function insertOnNearest(points:Point2[],p:Point2,closed?:boolean):{points:Point2[];index:number};
export function outlineError(points:Point2[],closed?:boolean):string;
