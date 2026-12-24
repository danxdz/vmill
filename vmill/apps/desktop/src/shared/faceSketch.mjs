import {Vector3} from 'three';
import {bodyGeometry} from './parametricGeometry.mjs';
export function planeFrame(origin,normal){if([...origin,...normal].some(x=>!Number.isFinite(x)))throw Error('Invalid sketch plane');const n=new Vector3(...normal).normalize();if(n.lengthSq()<.99)throw Error('Pick a planar face');const seed=Math.abs(n.z)<.9?new Vector3(0,0,1):new Vector3(0,1,0),u=seed.cross(n).normalize(),v=n.clone().cross(u).normalize();return {origin:[...origin],u:u.toArray(),v:v.toArray()};}
export function selectedPlane(node,asset,ref){
 if(ref.startsWith('@surface:')){const values=ref.split(':')[2]?.split(',').map(Number);if(!values||values.length!==4)throw Error('Select a planar face');const n=new Vector3(...values.slice(0,3)).multiplyScalar(1e-5),d=values[3]*1e-4;const g=node.body?bodyGeometry(node.body):null;if(!g)throw Error('Pick the face for sketching');try{const p=g.getAttribute('position'),center=new Vector3();let count=0;for(let i=0;i<p.count;i++){const q=new Vector3().fromBufferAttribute(p,i);if(Math.abs(n.dot(q)-d)<.002){center.add(q);count++;}}if(!count)throw Error('Face no longer exists');return planeFrame(center.divideScalar(count).toArray(),n.toArray());}finally{g.dispose();}}
 const face=asset?.faces.find(f=>f.id===ref);if(!face||face.kind!=='plane'||!face.direction)throw Error('Select a planar face');return planeFrame(face.center,face.direction);
}
export function copyFaceOutline(node,asset,plane){
 let g;const faces=node.body?(()=>{g=bodyGeometry(node.body);const p=g.getAttribute('position');return [{positions:Array.from({length:p.count},(_,i)=>[p.getX(i),p.getY(i),p.getZ(i)]),indices:g.index?Array.from(g.index.array):Array.from({length:p.count},(_,i)=>i)}];})():asset?.faces??[];
 const u=new Vector3(...plane.u),v=new Vector3(...plane.v),n=u.clone().cross(v),o=new Vector3(...plane.origin),edges=new Map(),vertices=new Map();const key=p=>p.map(x=>Math.round(x*1e5)).join(',');
 try{for(const f of faces)for(let i=0;i<f.indices.length;i+=3){const points=f.indices.slice(i,i+3).map(j=>f.positions[j]);if(points.some(p=>Math.abs(new Vector3(...p).sub(o).dot(n))>.002))continue;for(let j=0;j<3;j++){const a=key(points[j]),b=key(points[(j+1)%3]),k=[a,b].sort().join('|');vertices.set(a,points[j]);vertices.set(b,points[(j+1)%3]);edges.set(k,edges.has(k)?null:[a,b]);}}
 const links=new Map();for(const e of edges.values())if(e){for(let i=0;i<2;i++)links.set(e[i],[...(links.get(e[i])??[]),e[1-i]]);}
 if([...links.values()].some(list=>list.length!==2))throw Error('Face outline is open or ambiguous');
 const loops=[];while(links.size){const start=links.keys().next().value;let current=start,previous=null,loop=[];for(let i=0;i<10000;i++){loop.push(current);const next=(links.get(current)??[]).find(k=>k!==previous);links.delete(current);if(!next||next===start)break;previous=current;current=next;}if(loop.length>=3)loops.push(loop.map(k=>{const p=new Vector3(...vertices.get(k)).sub(o);return[p.dot(u),p.dot(v)];}));}
 const area=l=>Math.abs(l.reduce((sum,p,i)=>{const q=l[(i+1)%l.length];return sum+p[0]*q[1]-p[1]*q[0];},0));const outline=loops.sort((a,b)=>area(b)-area(a))[0];if(!outline)throw Error('No closed planar outline found');
 // Remove collinear tessellation points, preserving true corners.
 let changed=true;while(changed&&outline.length>3){changed=false;for(let i=0;i<outline.length;i++){const a=outline[(i+outline.length-1)%outline.length],b=outline[i],c=outline[(i+1)%outline.length];if(Math.abs((b[0]-a[0])*(c[1]-b[1])-(b[1]-a[1])*(c[0]-b[0]))<1e-7){outline.splice(i,1);changed=true;break;}}}
 if(outline.length>64)throw Error('Outline exceeds 64 points; draw a simpler profile');return outline;
 }finally{g?.dispose();}
}
