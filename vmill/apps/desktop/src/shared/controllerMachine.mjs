import {materialSetup} from './materialExample.mjs';
// Exact-name bindings only. Imported CAM machines require their validated adapter.
export function bindMachineAxes(setup,machine){
 if(machine.profile==='native-cam')return setup;
 const used=new Set(setup.channels.flatMap(c=>c.axes.map(a=>a.target).filter(Boolean)));
 return {...setup,channels:setup.channels.map(c=>({...c,tool_change:c.tool_change??(machine.turret_count>0?'direct':'m6'),axes:c.axes.map(a=>{
  if(a.target)return a;
  const m=machine.axes.find(m=>m.letter===a.name&&m.letter!=='T'&&(m.config.kind==='rotary')===a.rotary);
  if(!m||used.has(m.letter))return a;used.add(m.letter);
  return {...a,target:m.letter,min:m.min,max:m.max};
 })}))};
}
// A fresh NC cycle starts at the physical machine pose, not a saved preview pose.
// Program work offsets and explicit axis bindings stay unchanged.
export function setupAtMachinePosition(setup,machine){
 if(machine.profile==='native-cam')return setup;
 const bound=bindMachineAxes(setup,machine);
 return {...bound,channels:bound.channels.map(c=>({...c,axes:c.axes.map(a=>{
  const physical=machine.axes.find(m=>m.letter===a.target&&(m.config.kind==='rotary')===a.rotary);
  return physical?{...a,position:physical.position,min:physical.min,max:physical.max}:a;
 })}))};
}

export function machineSample(machine){
 if(machine.profile==='mill-demo')return materialSetup(machine);
 if(machine.profile==='native-cam')throw Error('Native CAM needs a verified controller setup');
 const axes=machine.axes.filter(a=>/^[XYZABC]$/.test(a.letter));
 const linear=axes.filter(a=>a.config.kind==='linear'&&a.min<a.max);
 if(!linear.length)throw Error('No linear machine axes');
 const start=linear.map(a=>`${a.letter}${a.position.toFixed(4)}`).join(' ');
 const end=linear.map(a=>{const right=a.max-a.position,left=a.position-a.min;const delta=(right>=left?1:-1)*Math.min(10,Math.max(right,left));return `${a.letter}${(a.position+delta).toFixed(4)}`;}).join(' ');
 let source=`G21 G90\nG1 ${end} F600\nG1 ${start}\nM30`;
 if(machine.profile==='ctx400'&&machine.name==='CTX400 · Native geometry'){
  const x=axes.find(a=>a.letter==='X'),z=axes.find(a=>a.letter==='Z');
  if(!x||!z||x.position!==372||z.position!==757||x.min!==152||x.max!==372||z.min!==122||z.max!==757)throw Error('Return X to 372 and Z to 757 before loading the CTX example');
  source='G21 G90\nG1 Z350 F1200\nG1 X322 F600\nG1 X372\nG1 Z757 F1200\nM30';
 }
 return {channels:[{id:1,tool_change:machine.turret_count>0?'direct':'m6',source,axes:axes.map(a=>({name:a.letter,target:a.letter,min:a.min,max:a.max,position:a.position,rotary:a.config.kind==='rotary'})),tools:[],offsets:{}}],files:{},macros:{},max_seconds:120};
}
