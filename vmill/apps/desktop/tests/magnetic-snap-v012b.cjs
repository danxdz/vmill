const assert=require('node:assert/strict');const {magneticCorrection:snap}=require(require('node:path').resolve(process.argv[2]));
const box=(min,max)=>({min,max});const parent=box([0,0,0],[10,10,10]);
const checks=[
 ['near positive X face',box([15,1,1],[20,9,9]),[-5,0,0]],
 ['near negative X face',box([-10,1,1],[-4,9,9]),[4,0,0]],
 ['small overlap corrected',box([8,1,1],[16,9,9]),[2,0,0]],
 ['intentional large gap preserved',box([25,1,1],[30,9,9]),[0,0,0]],
 ['no overlap on transverse plane',box([13,14,1],[17,18,9]),[0,0,0]],
 ['near Z face',box([1,1,13],[9,9,18]),[0,0,-3]],
 ['already mated',box([10,1,1],[20,9,9]),[0,0,0]],
];for(const [name,b,want] of checks){assert.deepEqual(snap(b,parent,8),want);console.log('PASS '+name)};assert.deepEqual(snap(checks[0][1],parent,0),[0,0,0]);console.log('PASS disabled tolerance');console.log(`${checks.length+1} snap checks passed`);
