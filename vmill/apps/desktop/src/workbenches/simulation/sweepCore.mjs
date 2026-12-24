// Incremental fixed +Z flat-end cutter sweeps. Manifold closed-solid mesh CSG.
// A partial chord is always recomputed from its pre-cut stock, never from its
// previous preview. Arc/helix chords have a fixed global partition for seek invariance.
export class SweepStock {
 constructor(api,spec,primitives,tolerance=.025){
  if(!spec?.size?.length||spec.size.length!==3||spec.center?.length!==3||!spec.size.every(v=>Number.isFinite(v)&&v>0&&v<=10000)||!spec.center.every(Number.isFinite))throw Error('Invalid sweep stock box');
  if(!Number.isFinite(tolerance)||tolerance<.005||tolerance>.25)throw Error('Sweep tolerance must be 0.005 to 0.25 mm');
  if(!Array.isArray(primitives)||primitives.length>100000)throw Error('Invalid sweep primitives');
  let previous=0;
  for(const p of primitives){
   if(![p.start_time,p.end_time,p.radius,p.cut_length,...p.start,...p.end].every(Number.isFinite)||p.start.length!==3||p.end.length!==3||p.start_time<previous-1e-8||p.end_time<=p.start_time||p.radius<=0||p.cut_length<=0)throw Error('Invalid or overlapping sweep primitive');
   if(p.arc){const a=p.arc;if(a.center?.length!==2||![...a.center,a.sweep].every(Number.isFinite)||Math.abs(a.sweep)>1000*Math.PI)throw Error('Invalid sweep arc');
    const dx=p.start[0]-a.center[0],dy=p.start[1]-a.center[1],c=Math.cos(a.sweep),s=Math.sin(a.sweep);
    if(Math.hypot(a.center[0]+dx*c-dy*s-p.end[0],a.center[1]+dx*s+dy*c-p.end[1])>1e-5)throw Error('Sweep arc endpoint mismatch');
   }previous=p.end_time;
  }
  this.api=api;this.spec=spec;this.path=primitives;this.tolerance=tolerance;this.cutters=new Map();this.reset();
 }
 reset(){this.base?.delete();this.preview?.delete();this.preview=null;const cube=this.api.Manifold.cube(this.spec.size,true);try{this.base=cube.translate(this.spec.center);}finally{cube.delete();}this.before=this.base.volume();this.index=0;this.chord=0;this.time=0;this.committedTime=0;this.operations=0;}
 dispose(){this.base?.delete();this.preview?.delete();this.base=null;this.preview=null;for(const c of this.cutters.values())c.delete();this.cutters.clear();}
 partition(p){if(!p.arc)return 1;const radius=Math.hypot(p.start[0]-p.arc.center[0],p.start[1]-p.arc.center[1]);const angle=2*Math.acos(Math.max(-1,Math.min(1,1-this.tolerance/2/Math.max(radius,1e-12))));const n=Math.max(1,Math.ceil(Math.abs(p.arc.sweep)/Math.max(angle,1e-6)));if(n>20000)throw Error('Sweep arc subdivision limit exceeded');return n;}
 point(p,q){if(q===0)return p.start;if(q===1)return p.end;const out=p.start.map((v,i)=>v+(p.end[i]-v)*q);if(p.arc){const [x,y]=p.arc.center,a=p.arc.sweep*q,c=Math.cos(a),s=Math.sin(a),dx=p.start[0]-x,dy=p.start[1]-y;out[0]=x+dx*c-dy*s;out[1]=y+dx*s+dy*c;}return out;}
 cutter(p){const key=p.radius+':'+p.cut_length;let c=this.cutters.get(key);if(!c){const n=Math.max(24,Math.ceil(Math.PI/Math.acos(Math.max(-1,Math.min(1,1-this.tolerance/2/p.radius)))));if(n>4096)throw Error('Sweep cutter subdivision limit exceeded');c=this.api.Manifold.cylinder(p.cut_length,p.radius,p.radius,n,false);this.cutters.set(key,c);}return c;}
 subtractSegments(p,segments){
  const lo=this.spec.center.map((v,i)=>v-this.spec.size[i]/2),hi=this.spec.center.map((v,i)=>v+this.spec.size[i]/2);
  const sweeps=[];let combined,next;
  try{
   for(const [a,b] of segments){
    if(Math.max(a[0],b[0])+p.radius<=lo[0]||Math.min(a[0],b[0])-p.radius>=hi[0]||Math.max(a[1],b[1])+p.radius<=lo[1]||Math.min(a[1],b[1])-p.radius>=hi[1]||Math.max(a[2],b[2])+p.cut_length<=lo[2]||Math.min(a[2],b[2])>=hi[2])continue;
    let first,last;try{const cutter=this.cutter(p);first=cutter.translate(a);last=cutter.translate(b);sweeps.push(this.api.Manifold.hull([first,last]));}finally{first?.delete();last?.delete();}
   }
   if(!sweeps.length)return null;
   combined=this.api.Manifold.union(sweeps);next=this.base.subtract(combined);
   if(next.status()!=='NoError')throw Error('Sweep Boolean failed: '+next.status());next.volume();
   const result=next;next=null;this.operations++;return result;
  }finally{for(const sweep of sweeps)sweep.delete();combined?.delete();next?.delete();}
 }
 seek(target,budgetMs=30){
  if(!Number.isFinite(target)||target<0)throw Error('Invalid sweep time');
  if(target<this.committedTime-1e-9)this.reset();
  this.preview?.delete();this.preview=null;
  const started=performance.now();
  while(this.index<this.path.length){
   const p=this.path[this.index];if(target<=p.start_time){this.time=target;break;}
   const n=this.partition(p),q0=this.chord/n,q1=(this.chord+1)/n,t0=p.start_time+(p.end_time-p.start_time)*q0,t1=p.start_time+(p.end_time-p.start_time)*q1;
   if(target<=t0){this.time=target;break;}
   const q=Math.min(q1,(target-p.start_time)/(p.end_time-p.start_time));
   // Interpolate on the globally fixed chord, including partial seeks.
   const a=this.point(p,q0),end=this.point(p,q1),f=(q-q0)/(q1-q0),b=a.map((v,i)=>v+(end[i]-v)*f);
   if(target>=t1-1e-9){
    // Union a small batch of completed chord sweeps before touching the much
    // more complex stock. Never use a hull across the whole curved path.
    const completed=Math.min(n,Math.floor((target-p.start_time)/(p.end_time-p.start_time)*n+1e-8));
    const until=Math.min(completed,this.chord+24),segments=[];
    for(let k=this.chord;k<until;k++)segments.push([this.point(p,k/n),this.point(p,(k+1)/n)]);
    const next=this.subtractSegments(p,segments);if(next){this.base.delete();this.base=next;}
    this.chord=until;this.time=p.start_time+(p.end_time-p.start_time)*until/n;this.committedTime=this.time;
    if(this.chord===n){this.index++;this.chord=0;}
    if(performance.now()-started>=budgetMs)break;continue;
   }
   const next=this.subtractSegments(p,[[a,b]]);
   this.preview=next;this.time=target;break;
  }
  if(this.index===this.path.length)this.time=target;
  const cut_ms=performance.now()-started,solid=this.preview??this.base,meshStart=performance.now();
  if(solid.numTri()>250000)throw Error('Sweep display exceeds 250,000 triangles; use a coarser tolerance or Rust grid');
  let shaded;let positions,normals,indices;
  try{shaded=solid.calculateNormals(3,45);const m=shaded.getMesh(3);positions=new Float32Array(m.numVert*3);normals=new Float32Array(m.numVert*3);indices=new Uint32Array(m.triVerts);for(let i=0;i<m.numVert;i++){for(let k=0;k<3;k++){positions[i*3+k]=m.vertProperties[i*m.numProp+k];normals[i*3+k]=m.vertProperties[i*m.numProp+3+k];}}}
  finally{shaded?.delete();}
  return {positions,normals,indices,before:this.before,after:solid.volume(),time:this.time,reached:Math.abs(this.time-target)<1e-8,cut_ms,mesh_ms:performance.now()-meshStart,tolerance:this.tolerance,operations:this.operations};
 }
}
