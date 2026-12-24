// Recovered VMill Manifold stock concept, isolated from the legacy viewer.
// Fixed +Z cutter axis; coordinates stay XYZ, with no machine-to-Three remap.
// A convex sweep of two polygonal flat cutters replaces sampled cylinder unions.
export async function cutStock(api, stock, points, progress=()=>{}) {
 if(!stock||!Array.isArray(stock.size)||!Array.isArray(stock.center)||stock.size.length!==3||stock.center.length!==3||!stock.size.every(v=>Number.isFinite(v)&&v>0&&v<=10000)||!stock.center.every(Number.isFinite))throw Error('Invalid stock box');
 if(!Array.isArray(points)||points.length>100000)throw Error('Stock path limit');
 const sides=48;
 let solid=api.Manifold.cube(stock.size,true);
 const translated=solid.translate(stock.center);solid.delete();solid=translated;
 const before=solid.volume();let operations=0;
 try{
  for(let i=1;i<points.length;i++){
   const a=points[i-1],b=points[i];
   if(a.tool!==b.tool||b.motion===0||!(b.radius>0)||!(b.cut_length>0))continue;
   if(![...a.tip,...b.tip,b.radius,b.cut_length].every(Number.isFinite))throw Error('Invalid cutting geometry');
   if(a.tip.every((v,k)=>Math.abs(v-b.tip[k])<1e-10))continue;
   // Cylinders start at the actual tip and extend toward the holder along +Z.
   let cylinder,first,last,sweep,next;
   try{
    cylinder=api.Manifold.cylinder(b.cut_length,b.radius,b.radius,sides,false);
    first=cylinder.translate(a.tip);last=cylinder.translate(b.tip);
    sweep=api.Manifold.hull([first,last]);next=solid.subtract(sweep);
    if(next.status()!=='NoError')throw Error('Stock Boolean failed: '+next.status());
    solid.delete();solid=next;next=null;operations++;
   }finally{cylinder?.delete();first?.delete();last?.delete();sweep?.delete();next?.delete();}
   if(i%50===0){progress(i/points.length);await new Promise(resolve=>setTimeout(resolve,0));}
  }
  const mesh=solid.getMesh();const positions=[];
  for(let i=0;i<mesh.vertProperties.length;i+=mesh.numProp)positions.push(mesh.vertProperties[i],mesh.vertProperties[i+1],mesh.vertProperties[i+2]);
  return {positions,indices:Array.from(mesh.triVerts),before,after:solid.volume(),operations};
 }finally{solid.delete();}
}
