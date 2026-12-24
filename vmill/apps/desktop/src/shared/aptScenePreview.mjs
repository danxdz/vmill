const vector=p=>Array.isArray(p)&&p.length===3&&p.every(Number.isFinite);
const distance=(a,b)=>Math.hypot(...a.map((v,i)=>v-b[i]));
const equal=(a,b)=>vector(a)&&vector(b)&&distance(a,b)<=.001;
const place=(f,p)=>f.origin_mm.map((v,i)=>v+f.x[i]*p[0]+f.y[i]*p[1]+f.z[i]*p[2]);
function validFrame(f){
 if(!f||![f.origin_mm,f.x,f.y,f.z].every(vector))return false;
 const b=[f.x,f.y,f.z],dot=(a,b)=>a.reduce((s,v,i)=>s+v*b[i],0);
 return b.every((a,i)=>b.every((c,j)=>Math.abs(dot(a,c)-(i===j?1:0))<1e-6))&&dot([b[0][1]*b[1][2]-b[0][2]*b[1][1],b[0][2]*b[1][0]-b[0][0]*b[1][2],b[0][0]*b[1][1]-b[0][1]*b[1][0]],b[2])>1-1e-6;
}
const world=(n,p)=>n.world_rotation.map((row,i)=>row.reduce((s,v,j)=>s+v*p[j],n.world_position[i]));
export function aptScenePreview(machine,data,{tool=''}={}){
 const empty=reason=>({segments:[],markers:[],unresolved:0,reason,preview_only:true});
 const id=data?.cam_document_id,frames=data?.trajectories?.motion_frames,apt=data?.apt_mapping;
 if(machine?.profile!=='native-cam'||typeof id!=='string'||!id||frames?.cam_document_id!==id||!frames?.source_state_preserved||!apt?.source_verified)return empty('Native path/frame evidence unavailable');
 const native=data.trajectories.native_apt;
 if(native?.cam_document_id!==id||!native.source_state_preserved||native.status!=='exported'||native.exporter?.replaceAll('\\','/').split('/').at(-1)!=='TopSolid_Apt_IBMmillturn.ini')return empty('APT exporter or revision unverified');
 const origins=(frames.origins??[]).filter(o=>typeof o.key==='string'&&o.key.startsWith(id+'#')&&validFrame(o.frame)&&machine.nodes.some(n=>n.id===o.group));
 // Establish the exporter millimetre scale with the independently checked
 // native drill approach. This places a display preview, not machine targets.
 const checked=(data.native_motion?.operations??[]).filter(o=>o.status==='approach_checked'&&vector(o.placed_point_mm)&&o.residual_mm<=.001);
 const proof=new Set();
 for(const o of origins)for(const check of checked.filter(c=>c.origin_key===o.key)){
  const operation=data.operations?.find(op=>id+'#'+op.native_point_usage?.operation_element_id===check.nc_operation_key);
  if(!operation)continue;
  for(const file of apt.files??[])for(const event of file.events??[]){
   const p=event.detail?.to?.part_position;
   if(event.kind==='position'&&String(event.tool?.station)===String(operation.t)&&vector(p)&&equal(place(o.frame,p),check.placed_point_mm))proof.add(o.key);
  }
 }
 const segments=[],markers=[];let unresolved=0;
 for(const [fileIndex,file]of(apt.files??[]).entries()){
  const declared=new Map();let active=null,prior=null;
  for(const [index,e]of(file.events??[]).entries()){
   if(e.kind==='units'&&!['MM','MILLIMETERS','MILLIMETRES'].includes(String(e.detail?.declaration).toUpperCase())){active=null;declared.clear();prior=null;continue;}
   if(e.kind==='frame'){
    prior=null;active=null;const origin=e.detail??e.origin;
    if(vector(origin?.declared_offset)){
     const candidates=origins.filter(o=>proof.has(o.key)&&equal(o.frame.origin_mm,origin.declared_offset));
     if(candidates.length===1)declared.set(origin.origin_number,candidates[0]);else declared.delete(origin?.origin_number);
    }
    active=declared.get(origin?.origin_number)??null;continue;
   }
   if(!active)continue;
   if(tool&&String(e.tool?.station)!==String(tool)){prior=null;continue;}
   const node=machine.nodes.find(n=>n.id===active.group);if(!node||!vector(node.world_position)||!Array.isArray(node.world_rotation)||!node.world_rotation.every(vector))continue;
   const d=e.detail??{},p=d.to?.part_position,from=d.from?.part_position;
   const convert=p=>world(node,place(active.frame,p));
   if(e.kind==='position'&&vector(p)){
    // Rust already breaks links at tool/layout/frame/arc/cycle boundaries.
    // Also require continuity in this selected native frame.
    if(vector(from)&&prior&&equal(prior,from))segments.push({from:convert(from),to:convert(p),mode:d.mode??'unspecified',index,file:fileIndex,tool:e.tool?.station});
    markers.push({point:convert(p),kind:'position',index,file:fileIndex});prior=p;
   }else if(e.kind==='start_position'&&vector(p)){markers.push({point:convert(p),kind:e.kind,index,file:fileIndex});prior=p;}
   else{
    if(e.kind==='implicit_arc'&&vector(d.geometry?.endpoint_part_xyz)){markers.push({point:convert(d.geometry.endpoint_part_xyz),kind:e.kind,index,file:fileIndex});unresolved++;}
    else if(e.kind==='cycle_location'&&vector(p)){markers.push({point:convert(p),kind:e.kind,index,file:fileIndex});unresolved++;}
    if(['position','start_position','implicit_arc','cycle_location','tool_change','home','frame','multiaxis','unknown','units'].includes(e.kind))prior=null;
   }
  }
 }
 return{segments,markers,unresolved,reason:segments.length?'':'No path has a checked native placement',preview_only:true};
}
