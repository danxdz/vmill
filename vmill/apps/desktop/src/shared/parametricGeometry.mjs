import {cutPocketGeometry,requirePocketEngine} from './pocketBoolean.mjs';
import {BoxGeometry,CylinderGeometry,ExtrudeGeometry,Shape,Euler,Matrix4,Quaternion,Vector3} from 'three';
// Local body geometry shared by the live viewport and portable documentation.
export function bodyGeometry(body,pockets){
 if(body.kind==='turret'&&body.layout.pocket_cut)requirePocketEngine();
 let g;
 if(body.kind==='prism'){
  const shape=new Shape();(body.profile??[]).forEach((p,i)=>{if(i===0)shape.moveTo(p[0]*body.size[0],p[1]*body.size[1]);else shape.lineTo(p[0]*body.size[0],p[1]*body.size[1]);});shape.closePath();
  g=new ExtrudeGeometry(shape,{depth:body.size[2],bevelEnabled:false,steps:1});g.translate(0,0,-body.size[2]/2);
 }else if(body.kind==='box')g=new BoxGeometry(...body.size);
 else{
  const turret=body.kind==='turret',sides=body.count===2?4:body.count,radius=turret?body.layout.body_radius/Math.cos(Math.PI/sides):body.size[0]/2;
  g=new CylinderGeometry(radius,radius,turret?body.layout.body_depth:body.size[2],turret?sides:64);
  g.rotateX(Math.PI/2);
  if(turret)g.rotateZ((body.layout.phase_deg+180-180/sides)*Math.PI/180);
 }
 const rotation=new Quaternion().setFromEuler(new Euler(...body.rotation_deg.map(v=>v*Math.PI/180),'ZYX'));
 g.applyMatrix4(new Matrix4().compose(new Vector3(...body.center),rotation,new Vector3(1,1,1)));
 if(body.kind==='turret'&&body.layout.pocket_cut){
  const frames=((pockets?.length?pockets:undefined)??Array.from({length:body.count},(_,i)=>{
   const l=body.layout,n=i+1,a=(l.phase_deg+360*i/body.count)*Math.PI/180,radial=(l.station_overrides[String(n)]??l.orientation)==='radial';
   const r=radial?l.radial_radius??l.body_radius:l.radius,z=radial?l.radial_axial:l.axial;
   const pos=new Vector3(-r*Math.sin(a),r*Math.cos(a),z).applyQuaternion(rotation).add(new Vector3(...body.center));
   const tilt=new Quaternion().setFromEuler(new Euler(radial?-Math.PI/2:0,0,a,'ZYX')),q=rotation.clone().multiply(tilt);
   return {position:pos.toArray(),rotation_deg:new Euler().setFromQuaternion(q,'ZYX').toArray().slice(0,3).map(v=>v*180/Math.PI)};
  })).map(f=>({...f,euler:new Euler(...f.rotation_deg.map(v=>v*Math.PI/180),'ZYX')}));
  try{const cut=cutPocketGeometry(g,frames,body.layout.pocket_diameter??30,body.layout.pocket_depth??70);g.dispose();g=cut;}catch(e){g.dispose();throw e;}
 }
 return g;
}
export function bodyMesh(body,pockets){
 const g=bodyGeometry(body,pockets);
 try{
  const p=g.getAttribute('position'),n=g.getAttribute('normal');
  const positions=Array.from({length:p.count},(_,i)=>[p.getX(i),p.getY(i),p.getZ(i)]);
  const normals=Array.from({length:n.count},(_,i)=>[n.getX(i),n.getY(i),n.getZ(i)]);
  const indices=g.index?Array.from(g.index.array):Array.from({length:p.count},(_,i)=>i);
  return {type:'mesh',faces:[{positions,normals,indices}]};
 }finally{g.dispose();}
}

export function presetTurretBody(layout,count,pivot=[0,0,0]){return {kind:'turret',size:[layout.body_radius*2,layout.body_radius*2,layout.body_depth],center:pivot,rotation_deg:[0,0,0],count,layout};}
export function pocketFrames(nodes,owner){return nodes.filter(n=>n.parent===owner&&(/^[s]tation-\d+$/.test(n.id)||n.id.startsWith('parametric-pocket:'))).map(n=>({position:n.position,rotation_deg:n.rotation_deg}));}
