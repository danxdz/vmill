import type {StockTile} from './stockPacket.mjs';
export function stockTileBatches(tiles:StockTile[],previous?:StockTile[][]):StockTile[][];
export function mergeStockTiles(tiles:StockTile[]):{normals?:Float32Array;positions:Float32Array;indices:Uint32Array};
