// Position-based solver for straight-line sections. All driving lengths are mm.
export function constraintError(points,rules){
 if(!Array.isArray(rules)||rules.length>256)return 'Maximum 256 sketch constraints';
 for(const r of rules){if(!Number.isInteger(r.a)||!points[r.a])return 'Missing constrained point';
  if(r.kind==='fixed'){if(!Array.isArray(r.point)||r.point.length!==2||!r.point.every(Number.isFinite))return 'Invalid locked point';}
  else if(!['horizontal','vertical','length'].includes(r.kind)||!Number.isInteger(r.b)||!points[r.b]||r.a===r.b||(r.kind==='length'&&(!Number.isFinite(r.value)||r.value<=0||r.value>20000)))return 'Invalid edge constraint';
 }return '';
}
export function sketchResidual(points,rules){if(constraintError(points,rules))return Infinity;let error=0;for(const r of rules){const a=points[r.a],b=points[r.b];const e=r.kind==='fixed'?Math.hypot(a[0]-r.point[0],a[1]-r.point[1]):r.kind==='horizontal'?Math.abs(b[1]-a[1]):r.kind==='vertical'?Math.abs(b[0]-a[0]):Math.abs(Math.hypot(b[0]-a[0],b[1]-a[1])-r.value);error=Math.max(error,e);}return error;}
export function solveSketch(points,rules,drag){
 const invalid=constraintError(points,rules);if(invalid||points.some(p=>!p.every(Number.isFinite)))return {points,error:invalid||'Invalid coordinates'};
 const q=points.map(p=>p.slice()),pinned=new Map();
 for(const r of rules)if(r.kind==='fixed'){const prev=pinned.get(r.a);if(prev&&Math.hypot(prev[0]-r.point[0],prev[1]-r.point[1])>1e-6)return {points,error:'Conflicting locked points'};pinned.set(r.a,r.point);}
 if(drag){const fixed=pinned.get(drag.index);if(fixed&&Math.hypot(fixed[0]-drag.point[0],fixed[1]-drag.point[1])>1e-6)return {points,error:'This point is locked'};pinned.set(drag.index,drag.point);}
 const pin=()=>{for(const [i,p]of pinned)q[i]=p.slice();};pin();
 for(let iter=0;iter<512;iter++){
  for(const r of rules){if(r.kind==='fixed')continue;const a=q[r.a],b=q[r.b],wa=pinned.has(r.a)?0:1,wb=pinned.has(r.b)?0:1,sum=wa+wb;if(!sum)continue;
   if(r.kind==='horizontal'||r.kind==='vertical'){const k=r.kind==='horizontal'?1:0,d=(b[k]-a[k])/sum;a[k]+=wa*d;b[k]-=wb*d;}
   else{let x=b[0]-a[0],y=b[1]-a[1],length=Math.hypot(x,y);if(length<1e-12){x=1;y=0;length=1;}const delta=(Math.hypot(b[0]-a[0],b[1]-a[1])-r.value)/sum;for(let k=0;k<2;k++){const shift=(k?y:x)/length*delta;a[k]+=wa*shift;b[k]-=wb*shift;}}
  }pin();if(sketchResidual(q,rules)<1e-6)return {points:q,error:''};
 }return {points,error:'Conflicting dimensions or locked geometry'};
}
export function remapConstraints(rules,index,remove=false,splitEdge){
 const mapped=[];for(const r of rules){if(remove&&(r.a===index||r.b===index))continue;if(splitEdge&&r.kind!=='fixed'&&((r.a===splitEdge[0]&&r.b===splitEdge[1])||(r.a===splitEdge[1]&&r.b===splitEdge[0])))continue;const shift=i=>i===undefined?undefined:i+(remove?(i>index?-1:0):(i>=index?1:0));mapped.push({...r,a:shift(r.a),...(r.b===undefined?{}:{b:shift(r.b)})});}return mapped;
}
