import test from 'node:test';import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {gridFeatureEdges} from '../apps/desktop/src/workbenches/simulation/gridFeatureEdges.mjs';
const require=createRequire(new URL('../apps/desktop/package.json',import.meta.url));const {BoxGeometry}=require('three');
test('closed stock cube has twelve feature edges without triangle diagonals',()=>{
 const g=new BoxGeometry(2,2,2),p=[],idx=[];
 // Stock emits each face as the canonical [a,b,c,a,c,d] quad packet.
 for(let face=0;face<6;face++){const base=p.length/3;for(const corner of [0,2,3,1]){const i=(face*4+corner)*3;p.push(...g.attributes.position.array.slice(i,i+3));}idx.push(base,base+1,base+2,base,base+2,base+3);}
 const edges=gridFeatureEdges(new Float32Array(p),new Uint32Array(idx));assert.equal(edges.length,12*6);g.dispose();
});
test('flat grid tiles have no artificial perimeter or internal partition outlines',()=>{
 const p=new Float32Array([0,0,0,1,0,0,1,1,0,0,1,0,1,0,0,2,0,0,2,1,0,1,1,0]);
 assert.equal(gridFeatureEdges(p,new Uint32Array([0,1,2,0,2,3,4,5,6,4,6,7])).length,0);
});
