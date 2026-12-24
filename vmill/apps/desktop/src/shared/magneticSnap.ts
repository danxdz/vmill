import type {Triple} from '../types';
export type Bounds = {min:Triple;max:Triple};
/** Single nearest parent AABB face, only where the other two dimensions overlap.
 * Approximate preview mating, not STEP topology, collision detection or a constraint. */
export function magneticCorrection(moving:Bounds,target:Bounds,tolerance:number):Triple{
 const out:Triple=[0,0,0];let best=tolerance,bestAxis=-1,bestGap=0;
 if(!Number.isFinite(tolerance)||tolerance<=0)return out;
 for(let axis=0;axis<3;axis++){
  if([0,1,2].some(k=>k!==axis&&Math.min(moving.max[k],target.max[k])-Math.max(moving.min[k],target.min[k])<=0))continue;
  for(const gap of [target.min[axis]-moving.max[axis],target.max[axis]-moving.min[axis]]){
   if(Number.isFinite(gap)&&Math.abs(gap)<best){best=Math.abs(gap);bestAxis=axis;bestGap=gap;}
  }
 }
 if(bestAxis>=0)out[bestAxis]=bestGap;return out;
}
