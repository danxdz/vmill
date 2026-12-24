import test from 'node:test';import assert from 'node:assert/strict';
import {jogStep} from '../apps/desktop/src/shared/jogMotion.mjs';
const axis={position:0,min:-100,max:100,config:{kind:'linear',physical_per_program:1}};
test('jog moves in bounded increments and respects common override',()=>{assert.equal(jogStep(axis,90,.02,1),1);assert.equal(jogStep(axis,90,.02,.5),.5);assert.equal(jogStep(axis,90,.02,2),2);assert.equal(jogStep(axis,90,10,1),5);});
test('retargeting reverses the sweep and stops exactly at target',()=>{const a={...axis,position:10};assert.equal(jogStep(a,-20,.02,1),9);assert.equal(jogStep(a,10.25,.02,1),10.25);assert.equal(jogStep(a,10,.02,1),10);assert.throws(()=>jogStep(a,101,.02,1));});
test('diameter programming and rotary velocity use physical units',()=>{assert.equal(jogStep({...axis,config:{kind:'linear',physical_per_program:.5}},90,.02,1),2);assert.equal(jogStep({...axis,config:{kind:'rotary'}},90,.02,1),1.8);});
