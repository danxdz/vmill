import type {Point2} from './polylineEdit.mjs';
export type SketchConstraint={kind:'horizontal'|'vertical'|'length';a:number;b:number;value?:number}|{kind:'fixed';a:number;point:Point2};
export function constraintError(points:Point2[],rules:SketchConstraint[]):string;
export function sketchResidual(points:Point2[],rules:SketchConstraint[]):number;
export function solveSketch(points:Point2[],rules:SketchConstraint[],drag?:{index:number;point:Point2}):{points:Point2[];error:string};
export function remapConstraints(rules:SketchConstraint[],index:number,remove?:boolean,splitEdge?:[number,number]):SketchConstraint[];
