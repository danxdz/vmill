import type { Triple } from './types';
export type MountKind = 'position' | 'rotation';
type Matrix = [Triple,Triple,Triple];
const RAD=Math.PI/180;
function rotation([x,y,z]:Triple):Matrix {
 const [a,b,c]=[x*RAD,y*RAD,z*RAD];
 const [sx,cx,sy,cy,sz,cz]=[Math.sin(a),Math.cos(a),Math.sin(b),Math.cos(b),Math.sin(c),Math.cos(c)];
 return [[cz*cy,cz*sy*sx-sz*cx,cz*sy*cx+sz*sx],[sz*cy,sz*sy*sx+cz*cx,sz*sy*cx-cz*sx],[-sy,cy*sx,cy*cx]];
}
function toEuler(m:Matrix):Triple {
 const cy=Math.hypot(m[0][0],m[1][0]);
 const x=cy>1e-9?Math.atan2(m[2][1],m[2][2]):Math.atan2(-m[1][2],m[1][1]);
 const y=Math.atan2(-m[2][0],cy);
 const z=cy>1e-9?Math.atan2(m[1][0],m[0][0]):0;
 return [x/RAD,y/RAD,z/RAD];
}
// Nudge along parent-frame axes, not the selected object's moving NC joint.
// Compose rotations as matrices so a 90-degree Euler pose is still editable.
export function nudgeMount(position:Triple,rotationDeg:Triple,kind:MountKind,axis:number,delta:number):{position:Triple;rotation:Triple} {
 if(!Number.isInteger(axis)||axis<0||axis>2||![...position,...rotationDeg,delta].every(Number.isFinite))throw Error('Invalid mount adjustment');
 if(kind==='position') {
  const p=[...position] as Triple;p[axis]+=delta;return {position:p,rotation:[...rotationDeg]};
 }
 const increment:Triple=[0,0,0];increment[axis]=delta;
 const a=rotation(increment),b=rotation(rotationDeg);
 const m=a.map(row=>[0,1,2].map(i=>row[0]*b[0][i]+row[1]*b[1][i]+row[2]*b[2][i])) as Matrix;
 return {position:[...position],rotation:toEuler(m)};
}
