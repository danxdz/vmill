// Bound scene objects/draw calls at fine grids while retaining unchanged regions.
export function stockTileBatches(tiles,previous=[]){
 const size=2**Math.max(0,Math.ceil(Math.log2(Math.max(1,tiles.length/128))));
 const batches=[];
 for(let start=0;start<tiles.length;start+=size){
  const end=Math.min(start+size,tiles.length),old=previous[batches.length];
  batches.push(old&&old.length===end-start&&old.every((t,i)=>t===tiles[start+i])?old:tiles.slice(start,end));
 }
 return batches;
}
export function mergeStockTiles(tiles){
 // Most live batches contain one tile. Its transport arrays already belong to
 // this revision: reuse them directly instead of copying every changed surface.
 if(tiles.length===1){const t=tiles[0];return {positions:t.positions,indices:t.indices,normals:t.normals?.length===t.positions.length?t.normals:undefined};}

 const np=tiles.reduce((n,t)=>n+t.positions.length,0),ni=tiles.reduce((n,t)=>n+t.indices.length,0);
 const positions=new Float32Array(np),indices=new Uint32Array(ni),normals=tiles.every(t=>t.normals?.length===t.positions.length)?new Float32Array(np):undefined;let p=0,k=0;
 for(const tile of tiles){positions.set(tile.positions,p);if(normals)normals.set(tile.normals,p);for(const index of tile.indices)indices[k++]=index+p/3;p+=tile.positions.length;}
 return {positions,indices,normals};
}
