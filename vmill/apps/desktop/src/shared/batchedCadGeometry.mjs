import {BufferGeometry,Float32BufferAttribute,Color} from 'three';
// Object-mode display only: the original CAD faces remain available for picking/editing.
export function batchedCadGeometry(faces,colorForFace){
 const positions=[],normals=[],colors=[],indices=[];
 for(const face of faces){
  const base=positions.length/3,local=new BufferGeometry();
  local.setAttribute('position',new Float32BufferAttribute(face.positions.flat(),3));local.setIndex(face.indices);
  if(face.normals?.length===face.positions.length)local.setAttribute('normal',new Float32BufferAttribute(face.normals.flat(),3));
  else local.computeVertexNormals();
  const ns=local.getAttribute('normal'),color=new Color(colorForFace(face));
  for(let i=0;i<face.positions.length;i++){
   positions.push(...face.positions[i]);normals.push(ns.getX(i),ns.getY(i),ns.getZ(i));colors.push(color.r,color.g,color.b);
  }
  for(const index of face.indices)indices.push(base+index);
  local.dispose();
 }
 const geometry=new BufferGeometry();geometry.setAttribute('position',new Float32BufferAttribute(positions,3));
 geometry.setAttribute('normal',new Float32BufferAttribute(normals,3));geometry.setAttribute('color',new Float32BufferAttribute(colors,3));geometry.setIndex(indices);
 geometry.computeBoundingBox();geometry.computeBoundingSphere();return geometry;
}
