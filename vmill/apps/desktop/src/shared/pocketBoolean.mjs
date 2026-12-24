import {BufferGeometry,Float32BufferAttribute,Matrix4,Quaternion,Vector3,Mesh,MeshBasicMaterial,Raycaster,Box3} from 'three';
let api, pending, failure;
export function initPocketEngine(wasmBinary){
 if(!pending)pending=import('../vendor/manifold/manifold.js').then(async({default:Factory})=>{
  api=await Factory(wasmBinary?{wasmBinary}:{locateFile:()=>new URL('../vendor/manifold/manifold.wasm',import.meta.url).href});api.setup();return api;
 }).catch(e=>{failure=e;throw e;});
 return pending;
}
export function requirePocketEngine(){if(failure)throw failure;if(!api)throw initPocketEngine();return api;}
// Positions are in the turret component's local frame; +Z of a pocket points outwards.
export function cutPocketGeometry(geometry,frames,diameter,depth){
 const api=requirePocketEngine(),owned=[];
 const keep=m=>{owned.push(m);return m;};
 const p=geometry.getAttribute('position'),tri=geometry.index?.array??Uint32Array.from({length:p.count},(_,i)=>i);
 const input=new api.Mesh({numProp:3,vertProperties:Float32Array.from(p.array),triVerts:Uint32Array.from(tri)});input.merge();
 const material=new MeshBasicMaterial(),surface=new Mesh(geometry,material),ray=new Raycaster();
 const bounds=new Box3().setFromBufferAttribute(p),center=bounds.getCenter(new Vector3()),span=bounds.getSize(new Vector3()).length();
 surface.updateMatrixWorld(true);
 try{
  const solid=keep(new api.Manifold(input));if(solid.status()!=='NoError')throw Error('Invalid turret mesh: '+solid.status());
  const cutters=[];
  for(const frame of frames){
   const rotation=new Quaternion().setFromEuler(frame.euler),normal=new Vector3(0,0,1).applyQuaternion(rotation),origin=new Vector3(...frame.position);
   ray.set(origin.clone().addScaledVector(normal,origin.distanceTo(center)+span+1),normal.clone().negate());
   const hit=ray.intersectObject(surface,false)[0];if(!hit)continue;
   const cylinder=keep(api.Manifold.cylinder(depth+.02,diameter/2,diameter/2,48,false));
   const transform=new Matrix4().compose(hit.point.clone().addScaledVector(normal,-depth),rotation,new Vector3(1,1,1));
   cutters.push(keep(cylinder.transform(transform.elements)));
  }
  const result=cutters.length?keep(api.Manifold.difference([solid,...cutters])):solid;
  if(result.status()!=='NoError')throw Error('Pocket cut failed: '+result.status());
  // Normals calculated on the final solid are already in output coordinates.
  // Supplying normalIdx would apply cutter transforms/subtraction flips again.
  const smooth=keep(result.calculateNormals(0,35)),mesh=smooth.getMesh(),positions=[],normals=[];
  for(let i=0;i<mesh.vertProperties.length;i+=mesh.numProp){positions.push(...mesh.vertProperties.slice(i,i+3));normals.push(...mesh.vertProperties.slice(i+3,i+6));}
  const out=new BufferGeometry();out.setAttribute('position',new Float32BufferAttribute(positions,3));out.setAttribute('normal',new Float32BufferAttribute(normals,3));out.setIndex(Array.from(mesh.triVerts));return out;
 }finally{material.dispose();for(const m of owned.reverse())m.delete();}
}
