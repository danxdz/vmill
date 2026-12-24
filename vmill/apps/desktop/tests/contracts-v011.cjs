const assert=require('node:assert/strict');
const path=require('node:path');
const {validateSnapshot}=require(path.resolve(process.argv[2]));
const triple=[0,0,0];
const make=()=>({contract_version:6,name:'test',axes:[{letter:'T',position:0,min:-180,max:0,home:0,config:{letter:'T',kind:'rotary',unit:[0,0,1],pivot:[0,0,0],min:-180,max:0,home:0,physical_per_program:1}}],nodes:[{id:'turret',parent:null,axis:'T',geometry_uri:null,position:triple,rotation_deg:triple,world_position:triple,world_rotation:[[1,0,0],[0,1,0],[0,0,1]]},...Array.from({length:2},(_,i)=>({id:`station-${i+1}`,parent:"turret",axis:null,geometry_uri:null,position:triple,rotation_deg:triple,world_position:triple,world_rotation:[[1,0,0],[0,1,0],[0,0,1]]}))],turret_count:2,turret_active:1,nc_moves:0,tips:[],cut_path:[],mate_points:[],fixed_mates:[],geometry_scale:2.5,turret_layout:{radius:132.5,axial:50,phase_deg:0,body_radius:175,body_depth:75,station_width:70,orientation:'axial',radial_radius:null,radial_axial:0,station_overrides:{2:'radial'}},station_markers:[{number:1,position:[0,132.5,50],rotation_deg:triple},{number:2,position:[0,-175,0],rotation_deg:[-90,0,180]}]});
const tests=[
 ['valid mixed snapshot',v=>assert.equal(validateSnapshot(v),v)],
 ['unversioned backend',v=>{delete v.contract_version;assert.throws(()=>validateSnapshot(v),/version mismatch/)}],
 ['stale backend',v=>{v.contract_version=4;assert.throws(()=>validateSnapshot(v),/version mismatch/)}],
 ['missing axis config',v=>{delete v.axes[0].config;assert.throws(()=>validateSnapshot(v),/axis.T.config/)}],
 ['missing pivot',v=>{delete v.axes[0].config.pivot;assert.throws(()=>validateSnapshot(v),/pivot/)}],
 ['invalid orientation',v=>{v.turret_layout.orientation='other';assert.throws(()=>validateSnapshot(v),/orientation/)}],
 ['invalid override',v=>{v.turret_layout.station_overrides['3']='radial';assert.throws(()=>validateSnapshot(v),/override index/)}],
 ['nonfinite position',v=>{v.nodes[0].position=[0,NaN,0];assert.throws(()=>validateSnapshot(v),/position/)}],
 ['cyclic node tree',v=>{v.nodes[0].parent='turret';assert.throws(()=>validateSnapshot(v),/cyclic/)}],
 ['unknown axis',v=>{v.nodes[0].axis='B';assert.throws(()=>validateSnapshot(v),/unknown node axis/)}],
 ['incomplete markers',v=>{v.station_markers.pop();assert.throws(()=>validateSnapshot(v),/marker count/)}],
 ['missing generated pocket',v=>{v.nodes.pop();assert.throws(()=>validateSnapshot(v),/generated pocket tree/)}],
 ['missing mate fields',v=>{delete v.mate_points;assert.throws(()=>validateSnapshot(v),/mate_points/)}],
 ['invalid mate node',v=>{v.mate_points.push({node:'ghost',id:'point-1',position:triple,rotation_deg:triple,interface:'pin'});assert.throws(()=>validateSnapshot(v),/mate point identity/)}],
 ['unknown mate reference',v=>{v.fixed_mates.push({child:'station-1',parent:'turret',child_point:'other',parent_point:'origin',offset_mm:0,flip:false});assert.throws(()=>validateSnapshot(v),/fixed mate reference/)}],
 ['duplicate markers',v=>{v.station_markers[1].number=1;assert.throws(()=>validateSnapshot(v),/station number/)}],
];
for(const [name,run] of tests){run(make());console.log('PASS',name)}console.log(`${tests.length} contract checks passed`);
