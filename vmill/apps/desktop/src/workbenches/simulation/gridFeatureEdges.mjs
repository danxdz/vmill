export function gridFeatureEdges(positions,indices,threshold=35){
 const edges=new Map(),vertices=new Map(),out=[],limit=Math.cos(threshold*Math.PI/180);
 const key=i=>{let k=vertices.get(i);if(k===undefined){k=`${Math.round(positions[i*3]*10000)},${Math.round(positions[i*3+1]*10000)},${Math.round(positions[i*3+2]*10000)}`;vertices.set(i,k)}return k;};
 for(let t=0;t<indices.length;t+=6){
  const ids=[indices[t],indices[t+1],indices[t+2],indices[t+5]];
  const p=ids.map(i=>[positions[i*3],positions[i*3+1],positions[i*3+2]]);
  const a=p[1].map((v,i)=>v-p[0][i]),b=p[2].map((v,i)=>v-p[0][i]);
  const normal=[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]],length=Math.hypot(...normal);
  if(!length)continue;for(let i=0;i<3;i++)normal[i]/=length;
  for(let n=0;n<4;n++){
   const next=(n+1)%4,k0=key(ids[n]),k1=key(ids[next]),hash=k0<k1?`${k0}|${k1}`:`${k1}|${k0}`,old=edges.get(hash);
   if(old){if(!old.used&&normal.reduce((v,x,i)=>v+x*old.normal[i],0)<=limit)out.push(...p[n],...p[next]);old.used=true;}
   else edges.set(hash,{normal,used:false});
  }
 }
 return new Float32Array(out);
}
