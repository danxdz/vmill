// Render cadence does not define simulated time. Delayed frames catch up.
export function playbackTime(start,wallStart,now,rate,end){
 return Math.min(end,start+Math.max(0,now-wallStart)*rate/1000);
}
export function frameAt(frames,time){
 if(!frames.length)throw Error('Empty controller timeline');
 const t=Math.max(frames[0].time,Math.min(time,frames.at(-1).time));
 let lo=0,hi=frames.length-1;
 while(lo<hi){const mid=Math.ceil((lo+hi)/2);if(frames[mid].time<=t)lo=mid;else hi=mid-1;}
 const a=frames[lo],b=frames[Math.min(lo+1,frames.length-1)];
 const ratio=b.time>a.time?(t-a.time)/(b.time-a.time):0;
 const positions=Object.fromEntries(Object.entries(a.positions).map(([k,v])=>[k,v+((b.positions[k]??v)-v)*ratio]));
 return {index:lo,time:t,positions};
}

// Tool events use the preceding discrete frame, never interpolated tool numbers.
export function toolSelections(channels,bindings){return channels.map(c=>({channel:c.id,slot:c.tool,tip:c.tool===0?null:(bindings[`${c.id}:${c.tool}`]??null)}));}

export function machineFrame(positions,indexAxes=[]){
 const indexed=new Set(indexAxes);return {positions:Object.fromEntries(Object.entries(positions).filter(([k])=>!indexed.has(k))),indexing:Object.fromEntries(Object.entries(positions).filter(([k])=>indexed.has(k)))};
}

// Never skip a timeline boundary after a delayed IPC/render frame.
export function nextPlaybackTime(frames,time,elapsed,rate){
 const next=frames.find(f=>f.time>time+1e-9)?.time??frames.at(-1)?.time??time;
 return Math.min(next,time+Math.max(0,Math.min(.05,elapsed))*rate);
}

// Carry elapsed time across IPC/render work; collision checks still bound each step.
export class MotionBudget{
 constructor(){this.seconds=0;}
 add(elapsed){if(Number.isFinite(elapsed))this.seconds+=Math.max(0,elapsed);}
 take(rate,checked,maxSeconds=Infinity){
  const seconds=Math.min(this.seconds,Math.max(0,maxSeconds),checked?.002/Math.max(1,rate):.05);
  if(seconds<1e-9)return 0;
  this.seconds-=seconds;return seconds;
 }
}


// Active playback wall time only: initial positioning and pauses are excluded.
export class PlaybackTiming{
 constructor(now,sourceTime){this.started=now;this.lastSource=sourceTime;this.simulated=0;this.expected=0;}
 sample(now,sourceTime,rate){
  const delta=Math.max(0,sourceTime-this.lastSource);this.lastSource=sourceTime;
  this.simulated+=delta;this.expected+=delta/rate;
  const wall=Math.max(0,(now-this.started)/1000);
  return {simulated_seconds:this.simulated,expected_seconds:this.expected,wall_seconds:wall,ratio:wall>0?this.expected/wall:0};
 }
}

// Collapse only constant-velocity samples within one unchanged controller state.
// Retain block/tool/feed/WCS transitions, corners, dwell boundaries and endpoints.
// Physical motion and collision spacing are still bounded by the Rust controller.
export function compactPlaybackFrames(frames){
 const result=[],states=new WeakMap();
 const state=f=>{if(!states.has(f))states.set(f,JSON.stringify(f.channels));return states.get(f);};
 function redundant(a,b,c){
  const ab=b.time-a.time,bc=c.time-b.time;
  if(!(ab>0&&bc>0)||state(a)!==state(b)||state(b)!==state(c))return false;
  const keys=Object.keys(a.positions);
  if(keys.length!==Object.keys(b.positions).length||keys.length!==Object.keys(c.positions).length)return false;
  return keys.every(k=>{
   const x=a.positions[k],y=b.positions[k],z=c.positions[k];
   if(![x,y,z].every(Number.isFinite))return false;
   const v1=(y-x)/ab,v2=(z-y)/bc;
   return Math.abs(v1-v2)<=1e-9+1e-10*Math.max(Math.abs(v1),Math.abs(v2));
  });
 }
 for(const frame of frames){
  while(result.length>=2&&redundant(result.at(-2),result.at(-1),frame))result.pop();
  result.push(frame);
 }
 return result;
}
