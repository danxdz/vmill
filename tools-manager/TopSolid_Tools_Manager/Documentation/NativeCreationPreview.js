/* Native mount candidate composition: source tool frame remains unchanged. */
const NativeCreationPreview=(()=>{
  const valid=MountingEngine.valid, inv=MountingEngine.inverseRigid, mul=MountingEngine.multiply, apply=MountingEngine.apply;
  function resolve(data,t,e,holder,r){
    if(!r||r.status!=='native_sibling_candidate'||r.tool_asset!==t.asset||!e||!holder||holder.group!=='NativeHolders'||r.holder_asset!==holder.id||!e.native_element_id||r.native_key!==data.cam_document_id+'#'+e.native_element_id||!r.creation_key?.startsWith(data.cam_document_id+'#'))return null;
    const a=r.tool_occurrence,b=r.holder_occurrence;
    if(!a||!b||a.role!=='ToolSource'||b.role!=='Holder'||a.creation_key!==r.creation_key||b.creation_key!==r.creation_key||!a.native_key?.startsWith(data.cam_document_id+'#')||!b.native_key?.startsWith(data.cam_document_id+'#')||a.native_key===b.native_key||!a.parent_key||a.parent_key!==b.parent_key||!a.parent_key.startsWith(data.cam_document_id+'#')||a.source_document_id!==e.source_document_id||b.source_document_id!==holder.source_document_id||a.source_document_id===b.source_document_id||b.owner_key===a.native_key||!valid(a.definition_transform)||!valid(b.definition_transform))return null;
    return mul(inv(a.definition_transform),b.definition_transform);
  }
  function compose(tool,holder,m){
    if(!valid(m)||!tool.n||!holder.n||tool.n.length!==tool.v.length||holder.n.length!==holder.v.length)throw Error('Invalid native mount mesh');
    if((tool.f.length+holder.f.length)/3>1500000)throw Error('Mounted preview too large');
    const v=new Float32Array(tool.v.length+holder.v.length),n=new Float32Array(v.length),f=new Uint32Array(tool.f.length+holder.f.length);v.set(tool.v);n.set(tool.n);f.set(tool.f);
    for(let i=0;i<holder.v.length;i+=3){v.set(apply(m,holder.v.subarray(i,i+3)),tool.v.length+i);const p=holder.n.subarray(i,i+3);n.set([0,1,2].map(j=>m[j*4]*p[0]+m[j*4+1]*p[1]+m[j*4+2]*p[2]),tool.v.length+i)}
    for(let i=0;i<holder.f.length;i++)f[tool.f.length+i]=holder.f[i]+tool.v.length/3;
    const lo=[Infinity,Infinity,Infinity],hi=[-Infinity,-Infinity,-Infinity];for(let i=0;i<v.length;i++){const j=i%3;lo[j]=Math.min(lo[j],v[i]);hi[j]=Math.max(hi[j],v[i])}
    return {v,n,f,bounds:[lo,hi],triangles:f.length/3,colored:tool.colored+holder.colored,ranges:[...tool.ranges,...holder.ranges.map(r=>({...r,start:r.start+tool.f.length}))]};
  }
  return {resolve,compose};
})();
