import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {HeightfieldStock} from '../apps/desktop/src/workbenches/simulation/heightfieldStock.mjs';
import {materialNC,materialStock} from '../apps/desktop/src/shared/materialExample.mjs';
const sample=(time,tip,motion=1,tool=1)=>({time,tip,motion,tool,radius:6,cut_length:30});
function demoSamples(){let a=sample(0,[-46,-30,8],0),out=[a],t=1;out.push(sample(t++,[-46,-30,-8]));for(let i=0;i<7;i++){if(i)out.push(sample(t++,[i%2?46:-46,-30+i*10,-8]));out.push(sample(t++,[i%2?-46:46,-30+i*10,-8]));}out.push(sample(t++,out.at(-1).tip.map((v,k)=>k===2?8:v),0));return out;}
function signedVolume(m){let v=0;for(let i=0;i<m.indices.length;i+=3){const a=m.positions.slice(m.indices[i]*3,m.indices[i]*3+3),b=m.positions.slice(m.indices[i+1]*3,m.indices[i+1]*3+3),c=m.positions.slice(m.indices[i+2]*3,m.indices[i+2]*3+3);v+=(a[0]*(b[1]*c[2]-b[2]*c[1])+a[1]*(b[2]*c[0]-b[0]*c[2])+a[2]*(b[0]*c[1]-b[1]*c[0]))/6;}return v;}
test('demo faces 8 mm from 80 x 60 stock and mesh volume agrees',()=>{const s=new HeightfieldStock(materialStock,demoSamples());const start=s.seek(0).mesh();assert.equal(start.after,96000);assert.ok(Math.abs(signedVolume(start)-96000)<1e-6);const end=s.seek(100).mesh();assert.equal(end.after,57600);assert.equal(end.before-end.after,38400);assert.ok(Math.abs(signedVolume(end)-end.after)<1e-6);assert.ok(end.positions.every(Number.isFinite));});
test('partial playback, seek and reset match fresh recomputation',()=>{const samples=demoSamples(),s=new HeightfieldStock(materialStock,samples);s.seek(3.5);const partial=s.mesh();assert.ok(partial.after<96000&&partial.after>57600);s.seek(100);s.seek(3.5);assert.deepEqual(s.mesh().positions,partial.positions);assert.equal(s.seek(0).mesh().after,96000);assert.equal(s.seek(100).mesh().after,57600);});
test('rapids and tool changes do not cut connecting paths',()=>{for(const samples of [[sample(0,[-50,0,-8]),sample(1,[50,0,-8],0)],[sample(0,[-50,0,-8]),sample(1,[50,0,-8],1,2)]])assert.equal(new HeightfieldStock(materialStock,samples).seek(1).mesh().after,96000);});
test('invalid resolution and undercuts fail explicitly',()=>{assert.throws(()=>new HeightfieldStock({...materialStock,cell:0},[]));assert.throws(()=>new HeightfieldStock(materialStock,[{...sample(0,[-1,0,-15]),cut_length:2},{...sample(1,[1,0,-15]),cut_length:2}]).seek(1),/Undercut/);});
test('the saved controller example matches startup NC',()=>{const doc=JSON.parse(readFileSync(new URL('../examples/material-removal.vmill-nc.json',import.meta.url)));assert.equal(doc.channels[0].source,materialNC);});

test('edited Z depths drive removal, and cutting above the stock removes nothing',()=>{
 const volume=z=>new HeightfieldStock(materialStock,[sample(0,[-50,0,z]),sample(1,[50,0,z])]).seek(1).mesh().after;
 assert.equal(volume(5),96000);assert.ok(volume(-4)>volume(-8));assert.ok(volume(-8)>volume(-12));
});
test('XYZ ramps use local cutter contact depth, including partial seek',()=>{
 const stock={size:[20,4,20],center:[10,0,-10],cell:.25};
 const samples=[{...sample(0,[0,0,0]),radius:1},{...sample(1,[20,0,-10]),radius:1}];
 const s=new HeightfieldStock(stock,samples).seek(1);
 const at=x=>s.heights[Math.floor(s.ny/2)*s.nx+Math.floor(x/s.dx)];
 assert.ok(at(2)>-2);assert.ok(at(18)<-8);assert.ok(at(18)>-10);
 const end=s.mesh();assert.ok(Math.abs(signedVolume(end)-end.after)<.01);
 const partial=s.seek(.5).mesh();assert.ok(partial.after>end.after);assert.deepEqual(partial.positions,new HeightfieldStock(stock,samples).seek(.5).mesh().positions);
});
test('vertical centre hole reaches the bottom and stays empty after reset/replay',()=>{
 const samples=[sample(0,[0,0,2]),sample(1,[0,0,-25])];
 const s=new HeightfieldStock(materialStock,samples).seek(1),m=s.mesh();
 assert.equal(s.heights[Math.floor(s.ny/2)*s.nx+Math.floor(s.nx/2)],-20);
 assert.ok(Math.abs(signedVolume(m)-m.after)<.01);s.seek(0);assert.equal(s.seek(1).mesh().after,m.after);
});

test('scanline sweeps match direct geometric disk/segment intersections',()=>{
 let seed=719;const random=()=>{seed=(Math.imul(seed,1664525)+1013904223)|0;return (seed>>>0)/4294967296;};
 const stock={size:[12,10,8],center:[0,0,-4],cell:.1};
 for(let trial=0;trial<60;trial++){
  const a=[random()*18-9,random()*16-8,-1-random()*6],b=[random()*18-9,random()*16-8,a[2]],radius=.1+random()*3;
  if(trial===0){b[0]=a[0];b[1]=a[1];}if(trial===1)b[0]=a[0];if(trial===2)b[1]=a[1];
  const samples=[{...sample(0,a),radius},{...sample(1,b),radius}],s=new HeightfieldStock(stock,samples).seek(1);
  const vx=b[0]-a[0],vy=b[1]-a[1],d=vx*vx+vy*vy;
  for(let y=0;y<s.ny;y++)for(let x=0;x<s.nx;x++){
   const px=s.x0+(x+.5)*s.dx,py=s.y0+(y+.5)*s.dy,q=d?Math.max(0,Math.min(1,((px-a[0])*vx+(py-a[1])*vy)/d)):0;
   const inside=(px-a[0]-vx*q)**2+(py-a[1]-vy*q)**2<=radius*radius;
   assert.equal(s.heights[y*s.nx+x],inside?a[2]:0,`trial ${trial}, cell ${x},${y}`);
  }
 }
});
test('0.01 mm grid on a small stock retains continuous Z and bounded volume error',()=>{
 const stock={size:[4,4,4],center:[0,0,-2],cell:.01},radius=.5,depth=1.23456789;
 const samples=[{...sample(0,[0,0,1]),radius},{...sample(1,[0,0,-depth]),radius}];
 const s=new HeightfieldStock(stock,samples).seek(1),m=s.mesh();assert.ok(Math.abs(s.heights[200*s.nx+200]+depth)<1e-12);
 assert.ok(Math.abs((m.before-m.after)-Math.PI*radius*radius*depth)<.01);
 assert.throws(()=>new HeightfieldStock({size:[80,60,20],center:[0,0,-10],cell:.001},[]),/resolution/);
});
