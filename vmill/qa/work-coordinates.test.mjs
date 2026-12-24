import test from 'node:test';import assert from 'node:assert/strict';
import {offsetByTarget,setWorkOffset,workPosition} from '../apps/desktop/src/shared/workCoordinates.mjs';
const setup={channels:[{axes:[{name:'X',target:'X1'},{name:'Z',target:'Z1'}],offsets:{G54:{X:100,Z:200},G55:{X:30}}}]};
test('work coordinates use machine datum minus selected offset, never home/travel',()=>{assert.equal(workPosition(372,100),272);assert.deepEqual(offsetByTarget(setup,'G54'),{X1:100,Z1:200});assert.deepEqual(offsetByTarget(setup,'G55'),{X1:30,Z1:0});});
test('offset edits update aliased controller axes and preserve other setups',()=>{const before=JSON.stringify(setup),next=setWorkOffset(setup,'G54','X1',372);assert.equal(next.channels[0].offsets.G54.X,372);assert.equal(workPosition(372,372),0);assert.equal(next.channels[0].offsets.G54.Z,200);assert.equal(JSON.stringify(setup),before);assert.throws(()=>setWorkOffset(setup,'G53','X1',0));assert.throws(()=>setWorkOffset(setup,'G54','bad',0));});
