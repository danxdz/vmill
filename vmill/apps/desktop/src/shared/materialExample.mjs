export const materialStock={size:[80,60,20],center:[0,0,-10],cell:.25};
export const materialTool={slot:1,radius:6,length:0,cut_length:30,tip:'tool-demo'};
// Every cut is programmed NC; this is a demonstration path, not adaptive CAM.
export const materialNC=[
 '; BLANK 80 X 60, TOP Z0, BOTTOM Z-20', '; T1 D12 FLAT END MILL', 'G21 G17 G90 G94','T1','S3000 M3','; FACE TO Z-8','G0 X-46 Y-30 Z8','G1 Z-8 F600',
 ...Array.from({length:7},(_,i)=>[i?`G1 Y${-30+i*10} F2400`:null,`G1 X${i%2?-46:46} F2400`]).flat().filter(Boolean),
 '; HELICAL CENTRE HOLE D20, PITCH 2, THROUGH Z-20','G0 Z8','G0 X4 Y0','G1 Z-8 F600',
 // Seven full helical turns, 2 mm pitch, reaching through the 20 mm blank.
 ...Array.from({length:7},(_,i)=>`G3 X4 Y0 Z${-10-i*2} I-4 J0 F1200`),
 '; CLEAN HOLE WALL','G3 X4 Y0 I-4 J0','; POCKET D44 AT Z-14','G1 Z-14 F600',
 // Widen a circular pocket, then clear a linked trochoidal extension.
 ...[8,12,16].flatMap(r=>[`G1 X${r} Y0 F1800`,`G3 X${r} Y0 I${-r} J0`]),
 '; TROCHOIDAL EXTENSION INTO REMAINING MATERIAL', 'G1 X21 Y0 F1800',
 ...Array.from({length:5},(_,i)=>{const x=18+i*2;return [`G1 X${x+3} Y0 F1800`,`G3 X${x+3} Y0 I-3 J0`];}).flat(),
 'G0 Z8','M5','M30'
].join('\n');
export function materialSetup(machine){return {channels:[{id:1,source:materialNC,tool_change:'direct',axes:machine.axes.map(a=>({name:a.letter,target:a.letter,min:a.min,max:a.max,position:a.position,rotary:false})),tools:[materialTool],offsets:{}}],files:{},macros:{},max_seconds:120};}
