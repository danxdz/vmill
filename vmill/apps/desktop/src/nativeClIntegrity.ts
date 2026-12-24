export type ClIntegrityInput={complete?:boolean;operations?:{records:Record<string,unknown>[];complete?:boolean}[]};
// EVENT 1 contains default/unset modal fields. Only explicit non-header values
// can demonstrate coordinate loss; their absence never proves playback readiness.
export function nativeClIntegrity(paths:ClIntegrityInput){
 let empty=0,coordinates=0;
 for(const operation of paths.operations??[])for(const row of operation.records){
  if(row.EVENT===1)continue;
  for(const key of ['GOTO_XYZ_3D','3D_CENTER_XYZ','CYCLE_START_3D','CYCLE_END_3D']){
   if(!Object.prototype.hasOwnProperty.call(row,key))continue;
   coordinates++;
   if(row[key]==null||typeof row[key]==='string'&&!row[key].trim())empty++;
  }
 }
 return {cursorComplete:paths.complete===true,coordinates,empty,motionReady:false as const};
}
