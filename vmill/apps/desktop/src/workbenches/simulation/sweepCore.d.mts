import type {StockPrimitive} from './useStockRemoval';
import type {ManifoldToplevel} from '../../vendor/manifold/manifold';
export type SweepResult={positions:Float32Array;normals:Float32Array;indices:Uint32Array;before:number;after:number;time:number;reached:boolean;cut_ms:number;mesh_ms:number;tolerance:number;operations:number};
export class SweepStock {
 constructor(api:ManifoldToplevel,spec:{size:number[];center:number[]},primitives:StockPrimitive[],tolerance?:number);
 seek(time:number,budgetMs?:number):SweepResult;
 dispose():void;
}
