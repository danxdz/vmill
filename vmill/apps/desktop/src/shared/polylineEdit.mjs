export function segmentProjection(p,a,b){const dx=b[0]-a[0],dy=b[1]-a[1],d=dx*dx+dy*dy,t=d?Math.max(0,Math.min(1,((p[0]-a[0])*dx+(p[1]-a[1])*dy)/d)):0;return [a[0]+t*dx,a[1]+t*dy];}
export function insertOnNearest(points,p,closed=true){
 let best=null,dist=Infinity;for(let i=0;i<points.length-(closed?0:1);i++){const q=segmentProjection(p,points[i],points[(i+1)%points.length]),d=Math.hypot(q[0]-p[0],q[1]-p[1]);if(d<dist){dist=d;best={index:i+1,point:q};}}
 if(!best)return {points:[...points,p],index:points.length};
 for(const i of [best.index-1,best.index%points.length])if(Math.hypot(points[i][0]-best.point[0],points[i][1]-best.point[1])<1e-8)return {points:points.slice(),index:i};
 const next=points.slice();next.splice(best.index,0,best.point);return {points:next,index:best.index};
}
export function outlineError(points,closed=true){
 if(points.length<(closed?3:2))return closed?'At least three points required':'At least two points required';
 if(points.length>(closed?64:10000))return closed?'Maximum 64 points':'Maximum 10000 points';if(points.some(p=>p.length!==2||p.some(x=>!Number.isFinite(x))))return 'Enter finite coordinates';
 const count=points.length-(closed?0:1),cross=(a,b,c)=>(b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0]);
 for(let i=0;i<count;i++){const a=points[i],b=points[(i+1)%points.length];if(Math.hypot(a[0]-b[0],a[1]-b[1])<1e-8)return 'Adjacent points must differ';}
 for(let i=0;i<count;i++){const a=points[i],b=points[(i+1)%points.length];
  if(closed)for(let j=i+1;j<count;j++){if(j===i+1||(i===0&&j===count-1))continue;const c=points[j],d=points[(j+1)%points.length];const overlap=[0,1].every(k=>Math.min(a[k],b[k])<=Math.max(c[k],d[k])+1e-10&&Math.min(c[k],d[k])<=Math.max(a[k],b[k])+1e-10);if(overlap&&cross(a,b,c)*cross(a,b,d)<=1e-16&&cross(c,d,a)*cross(c,d,b)<=1e-16)return 'Outline crosses itself';}
 }
 if(closed&&Math.abs(points.reduce((sum,a,i)=>{const b=points[(i+1)%points.length];return sum+a[0]*b[1]-b[0]*a[1]},0))<1e-8)return 'Outline needs an area';return '';
}
