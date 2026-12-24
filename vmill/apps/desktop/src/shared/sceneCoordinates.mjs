const vector=v=>Array.isArray(v)&&v.length===3&&v.every(Number.isFinite);
const dot=(a,b)=>a.reduce((s,v,i)=>s+v*b[i],0);
const cross=(a,b)=>[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]];
function validBasis(b){return Array.isArray(b)&&b.length===3&&b.every(vector)&&b.every((a,i)=>b.every((c,j)=>Math.abs(dot(a,c)-(i===j?1:0))<1e-6))&&dot(cross(b[0],b[1]),b[2])>1-1e-6;}
const rotate=(node,v)=>node.world_rotation.map(row=>dot(row,v));
const transform=(node,v)=>rotate(node,v).map((x,i)=>x+node.world_position[i]);
function marker(node,id,label,origin,basis,kind){
 if(!vector(node.world_position)||!validBasis(node.world_rotation)||!vector(origin)||!validBasis(basis))return null;
 return{id,label,kind,origin:transform(node,origin),basis:basis.map(v=>rotate(node,v))};
}
const identity=[[1,0,0],[0,1,0],[0,0,1]];
export function sceneCoordinates(machine,evidence){
 if(!machine)return[];
 const roots=machine.nodes.filter(n=>n.parent===null&&n.id!=='cam-source-library');
 const frames=[];
 if(roots.length===1){const m=marker(roots[0],'machine','M · machine',[0,0,0],identity,'machine');if(m)frames.push(m);}
 if(machine.profile==='native-cam'){
  if(evidence?.schema!=='vmill-native-motion-frames/1'||!evidence.source_state_preserved||!evidence.cam_document_id)return frames;
  const keys=new Set();
  for(const origin of evidence.origins??[]){
   if(typeof origin.key!=='string'||!origin.key.startsWith(evidence.cam_document_id+'#')||typeof origin.part!=='string'||!origin.part.startsWith(evidence.cam_document_id+'#')||keys.has(origin.key))continue;
   const group=machine.nodes.find(n=>n.id===origin.group);if(!group)continue;
   const f=origin.frame??{},p=marker(group,origin.key,`P${keys.size+1} · ${origin.name||'part'}`,f.origin_mm,[f.x,f.y,f.z],'part');
   if(p){keys.add(origin.key);frames.push(p);}
  }
 }else{
  const part=machine.nodes.find(n=>n.id==='workpiece');
  if(part){const p=marker(part,'part','P · part component',[0,0,0],identity,'part');if(p)frames.push(p);}
 }
 return frames;
}
export function pointInFrame(position,frame){
 if(!frame||!vector(position)||!vector(frame.origin)||!validBasis(frame.basis))return null;
 const d=position.map((x,i)=>x-frame.origin[i]);return frame.basis.map(axis=>dot(axis,d));
}
