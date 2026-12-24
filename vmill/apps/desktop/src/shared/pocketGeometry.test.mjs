import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {Mesh,MeshBasicMaterial,Raycaster,Vector3} from 'three';
import {initPocketEngine} from './pocketBoolean.mjs';
import {bodyGeometry,bodyMesh} from './parametricGeometry.mjs';
import {fromSnapshot} from '../../docs/data.mjs';
await initPocketEngine(await readFile(new URL('../vendor/manifold/manifold.wasm',import.meta.url)));
const layout={radius:75,axial:50,phase_deg:0,body_radius:100,body_depth:100,station_width:40,orientation:'radial',radial_radius:null,radial_axial:0,station_overrides:{},pocket_cut:true,pocket_diameter:30,pocket_depth:70};
const body=(patch={})=>({kind:'turret',size:[200,200,100],center:[0,0,0],rotation_deg:[0,0,0],count:8,layout:{...layout,...patch}});
function hit(g,p,d){const material=new MeshBasicMaterial(),mesh=new Mesh(g,material);mesh.updateMatrixWorld(true);const ray=new Raycaster(new Vector3(...p),new Vector3(...d));try{return ray.intersectObject(mesh)[0]?.point;}finally{material.dispose();}}
test('radial pockets remove material to the requested blind depth and leave the side wall',()=>{
 const g=bodyGeometry(body());try{const bottom=hit(g,[0,200,0],[0,-1,0]);assert.ok(bottom);assert.ok(Math.abs(bottom.y-30)<1e-4);const side=hit(g,[22,200,0],[0,-1,0]);assert.ok(Math.abs(side.y-100)<1e-4);assert.ok(g.getAttribute('normal').array.every(Number.isFinite));}finally{g.dispose();}
});
test('front-face pockets retain a blind bottom and the cut switch restores the solid',()=>{
 for(const cut of [false,true]){const g=bodyGeometry(body({orientation:'axial',pocket_cut:cut}));try{const p=hit(g,[0,75,200],[0,0,-1]);assert.ok(Math.abs(p.z-(cut?-20:50))<1e-4);}finally{g.dispose();}}
});
test('actual pocket offsets control the cut and source dimensions are unchanged',()=>{
 const b=body(),before=JSON.stringify(b);const g=bodyGeometry(b,[{position:[35,100,10],rotation_deg:[-90,0,0]}]);try{assert.ok(Math.abs(hit(g,[35,200,10],[0,-1,0]).y-30)<1e-4);assert.ok(Math.abs(hit(g,[0,200,0],[0,-1,0]).y-100)<1e-4);assert.equal(JSON.stringify(b),before);}finally{g.dispose();}
});
test('18 radial cutouts build a finite mesh shared by portable documentation',()=>{
 const b={...body({body_radius:175,body_depth:75,pocket_depth:70}),count:18};const g=bodyGeometry(b);try{assert.ok(g.index.count>18*6);assert.ok(g.getAttribute('position').array.every(Number.isFinite));}finally{g.dispose();}
 const geometry=bodyMesh(b);assert.ok(geometry.faces[0].indices.length>100);
 const n={id:'turret',parent:null,label:'Turret',hidden:false,body:b,world_position:[0,0,0],world_rotation:[[1,0,0],[0,1,0],[0,0,1]]};
 const doc=fromSnapshot({name:'Cut turret',nodes:[n],axes:[],tips:[]});assert.equal(doc.parts[0].geometry.type,'mesh');
});

test('body translation and rotation also carry the pocket bores',()=>{
 const b=body({orientation:'axial'});b.center=[12,30,44];b.rotation_deg=[0,90,0];
 const g=bodyGeometry(b);try{const p=hit(g,[200,105,44],[-1,0,0]);assert.ok(p);assert.ok(Math.abs(p.x+8)<1e-4);}finally{g.dispose();}
});

test('cut-wall normals face the cavity and blind bottoms face the opening',()=>{
 const g=bodyGeometry(body({orientation:'axial'}));try{
  const p=g.getAttribute('position'),n=g.getAttribute('normal');let walls=0,bottoms=0;
  for(let i=0;i<p.count;i++){
   const x=p.getX(i),y=p.getY(i)-75,z=p.getZ(i),r=Math.hypot(x,y);
   if(Math.abs(r-15)<.02&&z>=-20.02&&z<=50.02&&Math.abs(n.getZ(i))<.01){walls++;assert.ok(x*n.getX(i)+y*n.getY(i)<-14.9);}
   if(r<15.02&&Math.abs(z+20)<.02&&n.getZ(i)>.99)bottoms++;
  }
  assert.ok(walls>0);assert.ok(bottoms>0);
 }finally{g.dispose();}
});
