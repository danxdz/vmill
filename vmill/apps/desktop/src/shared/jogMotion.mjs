export function jogStep(axis,target,elapsed,override){
 if(!Number.isFinite(target)||target<axis.min||target>axis.max)throw Error('Jog target outside travel');
 const rate=axis.config.kind==='rotary'?90:50/axis.config.physical_per_program;
 const step=rate*override*Math.max(0,Math.min(.1,elapsed));
 return axis.position+Math.sign(target-axis.position)*Math.min(Math.abs(target-axis.position),step);
}
