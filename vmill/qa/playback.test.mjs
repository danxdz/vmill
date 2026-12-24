import test from 'node:test';
import assert from 'node:assert/strict';
import {frameAt,playbackTime} from '../apps/desktop/src/shared/playback.mjs';
const frames=[{time:0,positions:{X:0,Z:5}},{time:1,positions:{X:10,Z:5}},{time:3,positions:{X:10,Z:25}}];
test('1x tracks elapsed wall time and catches up after a slow IPC response',()=>{assert.equal(playbackTime(2,1000,1500,1,100),2.5);assert.equal(playbackTime(2,1000,2600,1,100),3.6);});
test('playback multipliers change elapsed simulation time, with end clamping',()=>{assert.equal(playbackTime(0,0,1000,.5,20),.5);assert.equal(playbackTime(0,0,1000,10,20),10);assert.equal(playbackTime(0,0,4000,10,20),20);});
test('interpolation moves smoothly between timestamped positions',()=>{assert.deepEqual(frameAt(frames,.25),{index:0,time:.25,positions:{X:2.5,Z:5}});assert.deepEqual(frameAt(frames,2),{index:1,time:2,positions:{X:10,Z:15}});});
test('corners and final positions are retained at their timestamps',()=>{assert.deepEqual(frameAt(frames,1).positions,{X:10,Z:5});assert.equal(frameAt(frames,99).index,2);assert.deepEqual(frameAt(frames,99).positions,{X:10,Z:25});assert.equal(frameAt(frames,-10).time,0);});
test('single-frame programs and stopped axes stay stationary',()=>{assert.deepEqual(frameAt([frames[0]],5).positions,{X:0,Z:5});assert.throws(()=>frameAt([],0),/Empty/);});

test('tool changes remain discrete at timestamps when scrubbing or fast-forwarding',async()=>{const {toolSelections}=await import('../apps/desktop/src/shared/playback.mjs');const frames=[{time:0,positions:{X:0},channels:[{id:1,tool:1}]},{time:1,positions:{X:10},channels:[{id:1,tool:2}]}];const bindings={'1:1':'tool-3','1:2':'tool-1'};assert.equal(toolSelections(frames[frameAt(frames,.99).index].channels,bindings)[0].tip,'tool-3');assert.equal(toolSelections(frames[frameAt(frames,1).index].channels,bindings)[0].tip,'tool-1');assert.equal(toolSelections([{id:1,tool:0}],bindings)[0].tip,null);});


test('indexing angles interpolate separately from controller axes',async()=>{
 const {machineFrame}=await import('../apps/desktop/src/shared/playback.mjs');
 const frames=[{time:0,positions:{X:10,Z:20,T:0}},{time:.5,positions:{X:10,Z:20,T:-90}}];
 const sample=frameAt(frames,.25);assert.deepEqual(machineFrame(sample.positions,['T']),{positions:{X:10,Z:20},indexing:{T:-45}});
});

test('bounded playback preserves each NC corner after long stalls',async()=>{
 const {nextPlaybackTime}=await import('../apps/desktop/src/shared/playback.mjs');
 assert.equal(nextPlaybackTime(frames,.99,20,10),1);
 assert.equal(nextPlaybackTime(frames,0,20,1),.05);
 assert.equal(nextPlaybackTime(frames,2.99,.05,10),3);
 assert.equal(nextPlaybackTime(frames,3,.05,10),3);
});


test('motion budget drains a full second through bounded checked steps instead of one per refresh',async()=>{
 const {MotionBudget}=await import('../apps/desktop/src/shared/playback.mjs');const budget=new MotionBudget();let total=0,calls=0;
 for(let tick=0;tick<60;tick++){budget.add(1/60);for(let n=0;n<128;n++){const dt=budget.take(1,true);if(!dt)break;assert.ok(dt<=.002);total+=dt;calls++;}}
 assert.ok(Math.abs(total-1)<1e-6);assert.ok(calls>480);
 // The old single-step refresh loop advanced at most 0.12 s in this wall second.
 assert.ok(total>60*.002*8);
});
test('motion budget retains stall time, preserves per-step limits and starts fresh after pause',async()=>{
 const {MotionBudget}=await import('../apps/desktop/src/shared/playback.mjs');const budget=new MotionBudget();
 for(let n=0;n<10;n++)budget.add(10);assert.equal(budget.seconds,100);
 assert.equal(budget.take(10,true),.0002);assert.equal(budget.take(1,false),.05);
 assert.equal(new MotionBudget().take(1,false),0);
 const slow=new MotionBudget();slow.add(.01);assert.equal(slow.take(.25,true),.002);
});


test('dense APT blocks preserve elapsed time and override without dropping corners',async()=>{
 const {MotionBudget,nextPlaybackTime}=await import('../apps/desktop/src/shared/playback.mjs');
 const dense=Array.from({length:1001},(_,i)=>({time:i/1000,positions:{Z:i/1000}}));
 for(const rate of [.5,1,10]){
  const budget=new MotionBudget();let cursor=0,corners=0;
  for(let tick=0;tick<Math.round(60/rate);tick++){
   budget.add(1/60);
   for(let n=0;n<1000;n++){
    const boundary=nextPlaybackTime(dense,cursor,.05,rate);
    const elapsed=budget.take(rate,false,(boundary-cursor)/rate);if(!elapsed)break;
    cursor=nextPlaybackTime(dense,cursor,elapsed,rate);
    if(Math.abs(cursor*1000-Math.round(cursor*1000))<1e-7)corners++;
   }
  }
  assert.ok(Math.abs(cursor-1)<1e-7,`rate ${rate}: only ${cursor} s advanced`);
  assert.equal(corners,1000);
 }
});


test('slow rendering does not discard wall time or change programmed feed',async()=>{
 const {MotionBudget}=await import('../apps/desktop/src/shared/playback.mjs');const budget=new MotionBudget();budget.add(.4);
 let elapsed=0;for(let i=0;i<20;i++){const dt=budget.take(1,false);if(!dt)break;assert.ok(dt<=.05);elapsed+=dt;}
 assert.ok(Math.abs(elapsed-.4)<1e-8);
});


test('playback timing compares physical feed time with actual active wall time',async()=>{
 const {PlaybackTiming}=await import('../apps/desktop/src/shared/playback.mjs');
 const clock=new PlaybackTiming(1000,30);
 assert.deepEqual(clock.sample(11000,40,1),{simulated_seconds:10,expected_seconds:10,wall_seconds:10,ratio:1});
 const slow=new PlaybackTiming(0,0).sample(12500,10,1);assert.equal(slow.ratio,.8);
 const twice=new PlaybackTiming(0,0).sample(5000,10,2);assert.equal(twice.ratio,1);assert.equal(twice.expected_seconds,5);
 const stall=new PlaybackTiming(0,0);stall.sample(1000,0,1);assert.equal(stall.sample(11000,10,1).wall_seconds,11);
});


test('controller frame compaction preserves interpolation and all state transitions',async()=>{
 const {compactPlaybackFrames}=await import('../apps/desktop/src/shared/playback.mjs');
 const dense=[];
 for(let i=0;i<=350;i++)dense.push({time:i*.02,positions:{Z:757-i*2,X:372},channels:[{id:1,line:2,tool:0,feed:6000,wcs:'G54',motion:1}]});
 const compact=compactPlaybackFrames(dense);
 assert.equal(compact.length,2);
 for(let i=0;i<=700;i++)assert.ok(Math.abs(frameAt(dense,i*.01).positions.Z-frameAt(compact,i*.01).positions.Z)<1e-8);
 assert.equal(dense.length,351);assert.equal(compact[0],dense[0]);assert.equal(compact.at(-1),dense.at(-1));
 for(const field of ['line','tool','feed','wcs','motion']){
  const changed=dense.map((f,i)=>({...f,channels:[{...f.channels[0],[field]:i<100?f.channels[0][field]:'changed'}]}));
  const kept=compactPlaybackFrames(changed);
  assert.ok(kept.includes(changed[99]));assert.ok(kept.includes(changed[100]),field);
 }
});
test('compaction retains corners, speed changes, dwells and duplicate timestamps',async()=>{
 const {compactPlaybackFrames}=await import('../apps/desktop/src/shared/playback.mjs');
 const frames=[0,1,2,2,1,0].map((z,i)=>({time:i,positions:{Z:z},channels:[]}));
 const kept=compactPlaybackFrames(frames);
 assert.ok(kept.includes(frames[2]));assert.ok(kept.includes(frames[3]));
 const velocity=[0,1,3].map((z,i)=>({time:i,positions:{Z:z},channels:[]}));
 assert.equal(compactPlaybackFrames(velocity).length,3);
 const duplicate=[{time:0,positions:{Z:0},channels:[]},{time:0,positions:{Z:1},channels:[]},{time:1,positions:{Z:2},channels:[]}];
 assert.equal(compactPlaybackFrames(duplicate).length,3);
});
