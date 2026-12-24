const prefix='$TopSolid.Cam.NC.Kernel.DB.Entities.Part.';
function mm(value){if(typeof value!=='string'||!/^[-+]?\d+(?:[.,]\d+)?(?:[eE][-+]?\d+)?mm$/.test(value.trim()))return null;const n=Number(value.trim().slice(0,-2).replace(',','.'));return Number.isFinite(n)?n:null;}
const dot=(a,b)=>a.reduce((s,v,i)=>s+v*b[i],0);
export function nativeStockPreview(machine,data){
 if(machine?.profile!=='native-cam'||!data||typeof data.cam_document_id!=='string'||!data.cam_document_id||data.native_setup?.cam_document_id!==data.cam_document_id)return[];
 const frames=data.trajectories?.motion_frames;
 if(!frames||frames.cam_document_id!==data.cam_document_id||!frames.source_state_preserved)return[];
 const out=[];
 for(const part of data.native_setup.parts??[]){
  if(typeof part.native_key!=='string'||!part.native_key.startsWith(data.cam_document_id+'#'))continue;
  const params=new Map();let duplicate=false;
  for(const p of part.parameters??[]){if(params.has(p.name)){duplicate=true;break;}params.set(p.name,p.value);}if(duplicate)continue;
  if(params.get(prefix+'InitialStockForm')!=='Cylinder')continue;
  const diameter=mm(params.get(prefix+'InitialStockCylinderDiameter')),length=mm(params.get(prefix+'InitialStockCylinderLength'));
  const bounds=['X','Y','Z'].map(a=>[mm(params.get(prefix+'Stock'+a+'Min')),mm(params.get(prefix+'Stock'+a+'Max'))]);
  if(!(diameter>0&&length>0)||bounds.flat().some(v=>v===null)||bounds.some(([a,b])=>b<=a))continue;
  if(bounds.some(([a,b],i)=>Math.abs(b-a-(i===2?length:diameter))>.01))continue;
  const origins=(frames.origins??[]).filter(o=>o.part===part.native_key);
  const groups=[...new Set(origins.map(o=>o.group))];if(groups.length!==1)continue;
  if(origins.some(o=>!Array.isArray(o.frame?.z)||o.frame.z.length!==3||Math.abs(o.frame.z[0])>1e-6||Math.abs(o.frame.z[1])>1e-6||Math.abs(Math.abs(o.frame.z[2])-1)>1e-6))continue;
  const node=machine.nodes.find(n=>n.id===groups[0]);if(!node)continue;
  const center=bounds.map(([a,b])=>(a+b)/2),position=node.world_rotation.map((row,i)=>dot(row,center)+node.world_position[i]);
  out.push({id:part.native_key,diameter,length,position,basis:[0,1,2].map(i=>node.world_rotation.map(row=>row[i])),source:'native_parameter_cylinder'});
 }
 return out;
}
