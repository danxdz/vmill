import {Vector3} from 'three';
export function surfaceKey(g,triangle){
 const p=g.getAttribute('position'),index=g.index,at=i=>new Vector3().fromBufferAttribute(p,index?index.getX(i):i),a=at(triangle*3),b=at(triangle*3+1),c=at(triangle*3+2);
 const n=b.sub(a).cross(c.sub(a)).normalize();return [...n.toArray().map(v=>Math.round(v*1e5)),Math.round(n.dot(a)*1e4)].join(',');
}
export function surfaceRef(g,triangle,slot){return `@surface:${slot}:${surfaceKey(g,triangle)}`;}
export function maskGeometry(g,hidden,slot,keep=false){
 const indices=[],count=(g.index?.count??g.getAttribute('position').count)/3;
 for(let i=0;i<count;i++)if(hidden.includes(surfaceRef(g,i,slot))===keep)for(let k=0;k<3;k++)indices.push(g.index?g.index.getX(i*3+k):i*3+k);
 const result=g.clone();result.clearGroups();result.setIndex(indices);return result;
}
export function cycleIndex(keys,current,previous,repeat){if(!keys.length)return -1;const start=repeat?previous:keys.indexOf(current);return (start+1)%keys.length;}
