import {Matrix4,Box3,Vector3} from 'three';
import {requirePocketEngine} from './pocketBoolean.mjs';
import {bodyGeometry,pocketFrames,presetTurretBody} from './parametricGeometry.mjs';
export const pairKey=(a,b)=>JSON.stringify([a,b].sort());
// Rendering visibility is deliberately not a physical exclusion. One exception: a milling
// CAM keeps a copy of each tool in the spindle and only playback shows the one in use, so
// the hidden copies are not physically there.
const waitingInSpindle=n=>n.hidden&&n.id.startsWith('spindle-tool:');
function chain(node,byId){const out=[],seen=new Set();while(node){if(seen.has(node.id))throw Error('Cyclic machine graph');seen.add(node.id);out.push(node);node=byId.get(node.parent);}return out;}
function pose(n){const r=n.world_rotation,p=n.world_position;return new Matrix4().set(r[0][0],r[0][1],r[0][2],p[0],r[1][0],r[1][1],r[1][2],p[1],r[2][0],r[2][1],r[2][2],p[2],0,0,0,1);}
export class CollisionScene{
 constructor(){this.cache=new Map();this.pairs=new Map();}
 dispose(){for(const v of this.cache.values()){v.world?.delete();v.solid?.delete();}this.cache.clear();this.pairs.clear();}
 local(n,m,assets){
  const api=requirePocketEngine(),frames=pocketFrames(m.nodes,n.id),asset=n.body?null:assets[n.id];
  const body=n.body??(n.id==='turret'&&!asset?presetTurretBody(m.turret_layout,m.turret_count,m.axes.find(a=>a.letter==='T')?.config?.pivot??[0,0,0]):null);
  const signature=JSON.stringify([body,body?.kind==='turret'?frames:null]);const old=this.cache.get(n.id);
  if(old&&old.asset===asset&&old.signature===signature)return old;
  old?.world?.delete();old?.solid?.delete();const entry={asset,signature,solid:null,error:''};this.cache.set(n.id,entry);
  if(!body&&!asset){entry.error='No physical mesh (display placeholder)';return entry;}
  let geometry;
  try{
   let positions=[],indices=[];
   if(body){geometry=bodyGeometry(body,frames);positions=Array.from(geometry.getAttribute('position').array);indices=geometry.index?Array.from(geometry.index.array):Array.from({length:positions.length/3},(_,i)=>i);}
   else for(const face of asset.faces){const base=positions.length/3;for(const p of face.positions)positions.push(p[0],p[1],p[2]);for(const i of face.indices)indices.push(i+base);}
   if(positions.length>4_500_000)throw Error('Mesh exceeds collision vertex limit');
   if(!positions.length||!indices.length)throw Error('Empty physical mesh');
   const mesh=new api.Mesh({numProp:3,vertProperties:Float32Array.from(positions),triVerts:Uint32Array.from(indices)});mesh.merge();
   const solid=new api.Manifold(mesh);if(solid.status()!=='NoError'){const status=solid.status();solid.delete();throw Error('Non-closed/invalid mesh: '+status);}
   if(solid.volume()<=1e-8){solid.delete();throw Error('Mesh has no positive solid volume');}
   entry.solid=solid;entry.bounds=solid.boundingBox();
  }catch(e){entry.error=String(e.message??e);}finally{geometry?.dispose();}
  return entry;
 }
 check(m,assets={},options={}){
  const api=requirePocketEngine(),byId=new Map(m.nodes.map(n=>[n.id,n])),ignored=new Set(options.ignored??[]),entries=[],skipped=[],collisions=[],contacts=[];let tested=0,filtered=0,reused=0;
  const contactPairs=new Set((m.mounting_contacts??[]).map(([a,b])=>pairKey(a,b)));
  const relations=new Map((m.fixed_mates??[]).map(v=>[v.child,v.relation??'rigid']));
  const active=new Set(m.nodes.map(n=>n.id));for(const[id,v]of this.cache)if(!active.has(id)){v.world?.delete();v.solid?.delete();this.cache.delete(id);}
  for(const n of m.nodes){
   const ancestors=chain(n,byId);if(ancestors.some(a=>a.id==='cam-source-library')||waitingInSpindle(n))continue;
   if((/^station-\d+$/.test(n.id)||n.id.startsWith('parametric-pocket:'))&&!n.body&&!assets[n.id])continue;
   const local=this.local(n,m,assets);if(!local.solid){skipped.push({id:n.id,reason:local.error});continue;}
   const matrix=pose(n);if(!matrix.elements.every(Number.isFinite))throw Error('Invalid pose: '+n.id);
   const b=local.bounds,box=new Box3(new Vector3(...b.min),new Vector3(...b.max)).applyMatrix4(matrix);
   const group=ancestors.filter(a=>a.axis||relations.has(a.id)&&relations.get(a.id)!=='rigid').map(a=>a.id).reverse().join('/');
   entries.push({id:n.id,local,matrix,box,group});
  }
  for(const key of this.pairs.keys())if(JSON.parse(key).some(id=>!active.has(id)))this.pairs.delete(key);
  const transformed=e=>{
   const entry=e.local,key=e.matrix.elements.join(',');
   if(entry.worldPose!==key){entry.world?.delete();entry.world=entry.solid.transform(e.matrix.elements);entry.worldPose=key;}
   return entry.world;
  };
  try{
   for(let i=0;i<entries.length;i++)for(let j=i+1;j<entries.length;j++){
    const a=entries[i],b=entries[j],key=pairKey(a.id,b.id);
    if(ignored.has(key)||!options.includeFixed&&a.group===b.group){filtered++;continue;}
    if(!a.box.intersectsBox(b.box))continue;
    tested++;let intersection;
    try{const poseKey=a.matrix.elements.join(',')+'|'+b.matrix.elements.join(','),cached=this.pairs.get(key);let volume;
     if(cached&&cached.a===a.local&&cached.b===b.local&&cached.poseKey===poseKey){volume=cached.volume;reused++;}
     else{intersection=api.Manifold.intersection(transformed(a),transformed(b));if(intersection.status()!=='NoError')throw Error('Intersection failed');volume=intersection.volume();this.pairs.set(key,{a:a.local,b:b.local,poseKey,volume});}
     if(volume>0.01){const record={a:a.id,b:b.id,volume,key};if(contactPairs.has(key)&&!options.includeFixed)contacts.push(record);else collisions.push(record);}}
    catch(e){skipped.push({id:a.id+' / '+b.id,reason:String(e.message??e)});}
    finally{intersection?.delete();}
   }
  }finally{/* World solids are reused only while their exact geometry and pose are unchanged. */}
  return {collisions,contacts,skipped,solids:entries.length,tested,filtered,reused};
 }
}
