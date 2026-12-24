/* Native publication -> source mesh candidate. No shape/size-only guesses.
   Bounds + volume are a conservative display match, not CAD identity or collision evidence. */
(function(root,factory){const api=factory();if(typeof module==='object'&&module.exports)module.exports=api;else root.CuttingRoles=api;})(typeof globalThis!=='undefined'?globalThis:this,function(){
'use strict';
function meshSignature(v,f,bounds){
  if(!bounds||bounds.length!==2||!bounds.every(a=>a.length===3&&a.every(Number.isFinite)))return null;
  // Require a closed oriented mesh, welding only identical vertex coordinates.
  const map=new Map(),ids=new Map(),edges=new Map();let volume=0;
  const base=bounds[0];
  function id(i){if(ids.has(i))return ids.get(i);const k=[v[3*i],v[3*i+1],v[3*i+2]].join(',');if(!map.has(k))map.set(k,map.size);const r=map.get(k);ids.set(i,r);return r;}
  for(let i=0;i<f.length;i+=3){const a=f[i],b=f[i+1],c=f[i+2],x=id(a),y=id(b),z=id(c);if(x===y||y===z||z===x)return null;
    for(const [u,w] of [[x,y],[y,z],[z,x]]){const k=Math.min(u,w)+':'+Math.max(u,w),n=edges.get(k)||[0,0];n[0]++;n[1]+=u<w?1:-1;edges.set(k,n);}
    const A=[v[3*a]-base[0],v[3*a+1]-base[1],v[3*a+2]-base[2]],B=[v[3*b]-base[0],v[3*b+1]-base[1],v[3*b+2]-base[2]],C=[v[3*c]-base[0],v[3*c+1]-base[1],v[3*c+2]-base[2]];
    volume+=(A[0]*(B[1]*C[2]-B[2]*C[1])+A[1]*(B[2]*C[0]-B[0]*C[2])+A[2]*(B[0]*C[1]-B[1]*C[0]))/6;
  }
  if(![...edges.values()].every(([n,s])=>n===2&&s===0)||!Number.isFinite(volume)||Math.abs(volume)<1e-8)return null;
  return {bounds_mm:bounds,volume_mm3:Math.abs(volume)};
}
function compatible(s,c){if(!s||!c||c.scope!=='source_document_mm'||!Array.isArray(c.bounds_mm)||c.bounds_mm.length!==2||!c.bounds_mm.every(x=>Array.isArray(x)&&x.length===3&&x.every(Number.isFinite))||!Number.isFinite(c.volume_mm3)||c.volume_mm3<=0)return false;
  const extent=Math.max(...c.bounds_mm[1].map((x,i)=>x-c.bounds_mm[0][i]));if(!(extent>0))return false;
  const tol=Math.min(.10,Math.max(.015,extent*.001));
  return c.bounds_mm.every((a,k)=>a.every((x,j)=>Math.abs(x-s.bounds_mm[k][j])<=tol))&&Math.abs(s.volume_mm3-c.volume_mm3)<=c.volume_mm3*.025;
}
function classify(evidence,revision,signatures){const roles=signatures.map(()=>null);if(!revision||evidence?.schema!=='tsm-native-cutting/1'||evidence.units!=='mm'||evidence.source_document_id!==revision)return roles;
  const unique=new Map();for(const c of evidence.shape_candidates||[]){if(typeof c.native_key!=='string'||!c.native_key.startsWith(revision+'#')||!['cutting_shape','holder'].includes(c.role))continue;const old=unique.get(c.native_key);if(old&&old.role!==c.role){unique.set(c.native_key,{...c,role:'conflict'});continue}if(old?.role==='conflict')continue;unique.set(c.native_key,c);}
  const matches=[...unique.values()].filter(c=>c.role!=='conflict').map(c=>({c,indices:signatures.flatMap((s,i)=>compatible(s,c)?[i]:[])}));
  for(const {c,indices} of matches){if(indices.length!==1)continue;const i=indices[0];if(matches.filter(m=>m.indices.includes(i)).length!==1)continue;roles[i]={role:c.role,native_key:c.native_key,status:'native_signature_match_candidate'};}
  return roles;
}
return {meshSignature,compatible,classify};});
