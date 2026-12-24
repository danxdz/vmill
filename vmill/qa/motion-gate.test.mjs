import test from 'node:test';
import assert from 'node:assert/strict';
import {MotionCheckGate} from '../apps/desktop/src/shared/motionCheckGate.ts';
test('a slow collision result prevents motion from advancing to later poses',async()=>{
 const gate=new MotionCheckGate(),pose={};let steps=0;
 const motion=(async()=>{steps++;if(!await gate.wait(pose))return;steps++;})();
 await new Promise(resolve=>setTimeout(resolve,30));assert.equal(steps,1);
 gate.finish(pose,false);await motion;assert.equal(steps,1);
});
test('a checked pose cannot release a different motion pose',async()=>{
 const gate=new MotionCheckGate(),a={},b={};let released=false;
 const result=gate.wait(a).then(ok=>{released=true;return ok});gate.finish(b,true);
 await Promise.resolve();assert.equal(released,false);gate.finish(a,true);assert.equal(await result,true);
});
test('worker invalidation or disposal releases all waiters with a stopped result',async()=>{
 const gate=new MotionCheckGate(),a={},b={};const waits=[gate.wait(a),gate.wait(a),gate.wait(b)];gate.cancel();assert.deepEqual(await Promise.all(waits),[false,false,false]);
});
