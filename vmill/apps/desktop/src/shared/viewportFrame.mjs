export function cameraUpAxis(choice,profile){return choice==='auto'?((profile==='native-cam'||profile==='ctx400')?'y':'z'):choice;}
export function cameraPreset(axis,view,profile){
 const frames={
  z:{up:[0,0,1],topUp:[0,1,0],iso:[650,-760,500],front:[600,0,0],side:[0,-850,0],top:[0,0,850]},
  y:{up:[0,1,0],topUp:[0,0,-1],iso:[650,500,760],front:[650,0,0],side:[0,0,850],top:[0,850,0]},
  x:{up:[1,0,0],topUp:[0,0,1],iso:[500,-650,760],front:[0,-650,0],side:[0,0,850],top:[850,0,0]},
 };
 const f=profile==='ctx400'&&axis==='y'?{...frames.y,iso:[-650,500,760],front:[-650,0,0]}:frames[axis]??frames.z;return {up:view==='top'?f.topUp:f.up,direction:f[view]??f.iso};
}
export function visibleNodeIds(nodes,isolate,selected){
 const byId=new Map(nodes.map(n=>[n.id,n]));
 return nodes.filter(n=>{
  if(isolate)return n.id===selected;
  let current=n;const seen=new Set();
  while(current){if(current.hidden||seen.has(current.id))return false;seen.add(current.id);current=byId.get(current.parent);}
  return true;
 }).map(n=>n.id);
}

// Recompute on zoom/pan, independently of Fit. Keep the near plane small even
// when the camera is inside a large assembly, while covering distant geometry.
export function cameraClipPlanes(radius,distance){
 const r=Math.max(0.001,radius),d=Math.max(0,distance);
 return {near:Math.max(0.00001,Math.min(r/10000,Math.max(d,0.001)/1000)),far:Math.max(r*16,d+r*4,1)};
}


// Face-on camera orientation with a deterministic machine horizon, independent
// of the rolled camera orientation before the double-click.
export function faceCameraFrame(normal,axis){
 const length=Math.hypot(...normal);if(!Number.isFinite(length)||length<1e-10)throw Error('Invalid face normal');
 const direction=normal.map(v=>v/length),preferred=cameraPreset(axis,'front').up;
 const project=v=>{const dot=v.reduce((sum,x,i)=>sum+x*direction[i],0);return v.map((x,i)=>x-dot*direction[i]);};
 let up=project(preferred);let size=Math.hypot(...up);
 if(size<1e-6){up=project(cameraPreset(axis,'top').up);size=Math.hypot(...up);}
 return {direction,up:up.map(v=>v/size)};
}
