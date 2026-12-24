import test from 'node:test';
import assert from 'node:assert/strict';
import {bindMachineAxes,machineSample} from '../apps/desktop/src/shared/controllerMachine.mjs';
const axis=(letter,kind='linear',position=0,min=-100,max=100)=>({letter,position,min,max,config:{kind}});
const machine={profile:'lathe-turret',axes:[axis('X'),axis('Z'),axis('C','rotary')]};
const setup={channels:[{id:1,axes:['X','Y','Z'].map(name=>({name,target:'',min:-200,max:200,position:0,rotary:false}))}]};
test('exact bindings connect X/Z while a mill Y remains explicitly unbound on a lathe',()=>{const r=bindMachineAxes(setup,machine);assert.deepEqual(r.channels[0].axes.map(a=>a.target),['X','','Z']);assert.equal(setup.channels[0].axes[0].target,'');});
test('native imports and explicit targets are not inferred or overwritten',()=>{assert.equal(bindMachineAxes(setup,{...machine,profile:'native-cam'}),setup);const s={channels:[{axes:[{...setup.channels[0].axes[0],target:'Z'}]}]};assert.equal(bindMachineAxes(s,machine).channels[0].axes[0].target,'Z');assert.throws(()=>machineSample({...machine,profile:'native-cam'}),/verified/);});
test('shared axes and rotary mismatches remain disconnected',()=>{const r=bindMachineAxes({channels:[setup.channels[0],{id:2,axes:[{name:'X',target:'',rotary:false},{name:'C',target:'',rotary:false}]}]},machine);assert.deepEqual(r.channels[1].axes.map(a=>a.target),['','']);});
test('machine sample starts at current coordinates, moves only available linear axes and returns',()=>{const r=machineSample({...machine,axes:[axis('X','linear',-100,-300,450),axis('Z','linear',-95,-425,400),axis('C','rotary',-360,-360,360)]});assert.match(r.channels[0].source,/G1 X-90.0000 Z-85.0000 F600/);assert.match(r.channels[0].source,/G1 X-100.0000 Z-95.0000/);assert.equal(r.channels[0].axes[2].position,-360);assert.ok(!r.channels[0].source.includes('Y'));});
test('sample stays within narrow travel and moves away from an end stop',()=>{const r=machineSample({profile:'mill-xyz',axes:[axis('X','linear',0,0,1)]});assert.match(r.channels[0].source,/G1 X1.0000 F600/);const q=machineSample({profile:'mill-xyz',axes:[axis('X','linear',1,0,1)]});assert.match(q.channels[0].source,/G1 X0.0000 F600/);});

test('native CTX example clears Z before X and refuses unvalidated displaced starts',()=>{const ctx={profile:'ctx400',name:'CTX400 · Native geometry',axes:[axis('X','linear',372,152,372),axis('Z','linear',757,122,757),axis('C','rotary')]};const text=machineSample(ctx).channels[0].source;assert.match(text,/G1 Z350 F1200\nG1 X322 F600\nG1 X372\nG1 Z757/);assert.throws(()=>machineSample({...ctx,axes:ctx.axes.map(a=>a.letter==='X'?{...a,position:322}:a)}),/Return X/);});


test('fresh cycle starts at live bound axes without changing work offsets or saved setup',async()=>{
 const {setupAtMachinePosition}=await import('../apps/desktop/src/shared/controllerMachine.mjs');
 const saved={channels:[{id:1,source:'G21 G90 G94\nG1 Z150 F6000\nG1 Z250\nM30',axes:[{name:'Z',target:'Z',position:757,min:122,max:757,rotary:false}],offsets:{G54:{Z:130}}}]};
 const live={profile:'ctx400',axes:[axis('Z','linear',250,122,757)]};
 const r=setupAtMachinePosition(saved,live);
 assert.equal(r.channels[0].axes[0].position,250);
 assert.equal(saved.channels[0].axes[0].position,757);
 assert.deepEqual(r.channels[0].offsets,{G54:{Z:130}});
 assert.equal(r.channels[0].source,saved.channels[0].source);
 const explicit={channels:[{axes:[{name:'Z',target:'X',position:0,rotary:false}]}]};
 assert.equal(setupAtMachinePosition(explicit,machine).channels[0].axes[0].target,'X');
 assert.equal(setupAtMachinePosition(saved,{...live,profile:'native-cam'}),saved);
});
