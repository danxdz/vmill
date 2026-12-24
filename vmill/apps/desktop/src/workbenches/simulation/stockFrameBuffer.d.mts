import type {StockSample,StockPrimitive} from './useStockRemoval';
import type {StockMesh} from './stockPacket.mjs';
export type StockSource={samples:StockSample[];primitives:StockPrimitive[]|null};
export class StockFrameBuffer {
 constructor(invoke:(command:string,args:Record<string,unknown>)=>Promise<any>,spec:{size:number[];center:number[]},cell:number,source:StockSource);
 next(from:number,end:number,rate:number):Promise<StockMesh>;
 exact(time:number):Promise<StockMesh>;
 dispose():void;
}
