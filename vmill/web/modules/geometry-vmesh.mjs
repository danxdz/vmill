export function validateVmesh(data){
 if(!data||!Array.isArray(data.vertices)||!Array.isArray(data.triangles))throw Error('Invalid converted display mesh');
 if(!data.vertices.length||!data.triangles.length||data.vertices.length>2_000_000||data.triangles.length>4_000_000)throw Error('Mesh empty or too large');
 if(!data.vertices.every(v=>Array.isArray(v)&&v.length===3&&v.every(n=>typeof n==='number'&&Number.isFinite(n)&&Math.abs(n)<1e8)))throw Error('Nonfinite vertex');
 if(!data.triangles.every(t=>Array.isArray(t)&&t.length===3&&t.every(i=>Number.isInteger(i)&&i>=0&&i<data.vertices.length)))throw Error('Invalid mesh triangle');
 return data;
}
export const vmeshGeometryModule=Object.freeze({
 id:'geometry.vmesh',apiVersion:1,kind:'geometry',version:'0.6.0',
 description:'Converted STEP display meshes; NOT analytic B-rep and no stable CAD face IDs',
 capabilities:['display-mesh','vmesh-import'],
 assets(assets){return assets;},validate:validateVmesh
});
