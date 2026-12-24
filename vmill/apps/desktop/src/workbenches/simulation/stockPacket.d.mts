export type StockTile={id:number;normals?:Float32Array;positions:Float32Array;indices:Uint32Array};
export type StockMesh={round_trip_ms?:number;tiles:StockTile[];changed_tiles:number;transfer_bytes:number;positions:Float32Array;indices:Uint32Array;before:number;after:number;time:number;cell:number;allocated_bytes:number;cut_ms:number;mesh_ms:number;source_path_tolerance_mm:number|null;engine:string};
export function decodeStockPacket(buffer:ArrayBuffer,previous?:StockMesh|null):StockMesh;
