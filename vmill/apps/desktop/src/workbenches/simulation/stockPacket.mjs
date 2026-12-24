// Each changed tile owns compact geometry buffers. Unchanged
// tile objects keep their identity so React/Three can retain their GPU buffers.
export function decodeStockPacket(buffer,previous=null){
 if(!(buffer instanceof ArrayBuffer)||buffer.byteLength<80)throw Error('Invalid Rust stock packet');
 const d=new DataView(buffer),version=d.getUint32(4,true);
 if(d.getUint32(0,true)!==0x5653544b||![1,2,3].includes(version))throw Error('Unsupported Rust stock packet');
 const before=d.getFloat64(16,true),after=d.getFloat64(24,true),time=d.getFloat64(32,true),cell=d.getFloat64(40,true),tolerance=d.getFloat64(72,true);
 const allocated_bytes=d.getFloat64(48,true),cut_ms=d.getFloat64(56,true),mesh_ms=d.getFloat64(64,true);
 if(![before,after,time,cell,allocated_bytes,cut_ms,mesh_ms].every(Number.isFinite)||cell<=0||before<0||after<0||after>before+1e-6||allocated_bytes<0||cut_ms<0||mesh_ms<0||(!Number.isNaN(tolerance)&&(!Number.isFinite(tolerance)||tolerance<=0)))throw Error('Invalid Rust stock metadata');
 const count=d.getUint32(8,true),total=d.getUint32(12,true);
 let tiles,offset=80,changed=[];
 const geometry=(id,np,ni,quad=false)=>{
  if(quad&&(np%12||ni!==np/2))throw Error('Invalid stock quad geometry');
  const storedIndices=quad?0:ni;
  if(np%3||ni%3||offset+4*(np+storedIndices)>buffer.byteLength)throw Error('Truncated Rust stock geometry');
  let positions=new Float32Array(buffer,offset,np),indices=quad?null:new Uint32Array(buffer,offset+np*4,ni);offset+=4*(np+storedIndices);
  // A retained tile must not pin an entire historical multi-tile packet. Own
  // just this tile's data; unchanged tile objects still keep their identity.
  if(version>=2){const owned=new ArrayBuffer(4*(np+ni));const p=new Float32Array(owned,0,np),i=new Uint32Array(owned,np*4,ni);p.set(positions);if(!quad)i.set(indices);positions=p;indices=i;}
  if(quad)for(let q=0,k=0;q<np/3;q+=4){indices[k++]=q;indices[k++]=q+1;indices[k++]=q+2;indices[k++]=q;indices[k++]=q+2;indices[k++]=q+3;}
  for(const index of indices)if(index>=np/3)throw Error('Invalid stock tile index');
  return {id,positions,indices};
 };
 if(version===1){const tile=geometry(0,count,total);tiles=[tile];changed=[tile];}
 else{
  if(total<1||total>500000||count>total)throw Error('Invalid stock tile count');
  if(previous&&(previous.tiles.length!==total||previous.cell!==cell||previous.before!==before))throw Error('Stock tile session mismatch');
  if(!previous&&count!==total)throw Error('Initial stock tiles missing');
  tiles=previous?[...previous.tiles]:new Array(total);const seen=new Set();
  for(let n=0;n<count;n++){
   if(offset+16>buffer.byteLength)throw Error('Truncated Rust stock tile header');
   const id=d.getUint32(offset,true),np=d.getUint32(offset+4,true),ni=d.getUint32(offset+8,true),flags=d.getUint32(offset+12,true);offset+=16;
   if(version===3&&flags>1)throw Error('Invalid stock geometry flags');
   if(id>=total||seen.has(id))throw Error('Invalid stock tile identity');seen.add(id);
   const tile=geometry(id,np,ni,version===3&&flags===1);tiles[id]=tile;changed.push(tile);
  }
 }
 if(offset!==buffer.byteLength)throw Error('Truncated Rust stock geometry');
 const only=version===1?tiles[0]:null;
 return {tiles,changed_tiles:changed.length,transfer_bytes:buffer.byteLength,positions:only?.positions??new Float32Array(0),indices:only?.indices??new Uint32Array(0),before,after,time,cell,allocated_bytes,cut_ms,mesh_ms,source_path_tolerance_mm:Number.isNaN(tolerance)?null:tolerance,engine:'Rust tiled Z dexels'};
}
