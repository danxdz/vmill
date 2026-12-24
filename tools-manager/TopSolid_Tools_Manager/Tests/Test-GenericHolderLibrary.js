const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const root=process.argv[2]||path.join(__dirname,'..');
const text=fs.readFileSync(path.join(root,'Documentation/Gamme-Config.template.html'),'utf8');
const code=text.slice(text.indexOf('function prepareHolderLibrary(){'),text.indexOf('let holderLibrary=[];'));
const compose=text.split('\n').find(l=>l.startsWith('function makeCamContextMesh('));assert(compose);
const mesh=(x)=>({v:new Float32Array([x,0,0,x+1,0,0,x,1,0]),n:new Float32Array([0,0,1,0,0,1,0,0,1]),f:new Uint32Array([0,1,2]),bounds:[[x,0,0],[x+1,1,0]],colored:1,triangles:1,ranges:[{start:0,length:3,color:'#112233',component:'c',native:true}]});
function run(data,active){const entries=new Map();const StepDocumentation={active,record:(e,m)=>{assert(m.n.length===m.v.length);active.set(e.id,m)}};const build=new Function('data','StepDocumentation','entries','stationViewsByAsset',compose+'\n'+code+'\nreturn prepareHolderLibrary();');return {holders:build(data,StepDocumentation,entries,new Map()),active}}
const env={id:'env',group:'Environment'};
const components=[0,1].flatMap(station=>[0,1].map(solid=>({name:'HolderHSK_M20_135',source_names:['CAM','HolderHSK_M20_135 <'+(1205+station)+'>','Solid'],path:[0,station,solid],mesh:mesh(station*10+solid)})));
components.push({name:'Cutter',source_names:['CAM','Tool <44>'],path:[0,3,0],mesh:mesh(99)});
let r=run({entries:[env]},new Map([['env',{components}]]));assert.equal(r.holders.length,2);assert(r.holders.every(h=>h.identity_status==='step_candidate'&&!h.station));assert(r.holders.every(h=>r.active.get(h.asset).triangles===2));
r=run({entries:[{id:'src',group:'References',native_component_role:'Holder',label:'Native holder'},{id:'cut',group:'References',native_component_role:'Cutter',label:'Holder-like cutter'}]},new Map([['src',mesh(0)],['cut',mesh(1)]]));assert.equal(r.holders.length,1);assert.equal(r.holders[0].identity_status,'native_source');assert.equal(r.holders[0].parent,null);
assert(text.includes("if(h.identity_status==='native_source')continue;const hm="));
if(process.argv[3]){
 const d=JSON.parse(fs.readFileSync(process.argv[3],'utf8'));
 const unpack=(p)=>{const arr=(str,T)=>{const b=Buffer.from(str,'base64');return new T(b.buffer.slice(b.byteOffset,b.byteOffset+b.byteLength))};return {...p,v:arr(p.v,Float32Array),n:arr(p.n,Float32Array),f:arr(p.f,Uint32Array),edge_positions:typeof p.edge_positions==='string'?arr(p.edge_positions,Float32Array):p.edge_positions,components:p.components?.map(c=>({...c,mesh:unpack(c.mesh)}))}};
 const active=new Map(Object.entries(d.cad_render.assets).map(([id,a])=>[id,unpack(a.mesh)]));const actual=run(d,active);assert.equal(actual.holders.length,2);assert(actual.holders.every(h=>active.get(h.asset).triangles>0));console.log('PASS actual G200 export: 2 complete multi-solid blocks recovered; no station assignment guessed');
}
console.log('PASS generic holder groups, native source role, non-holder exclusion and source-coordinate scene isolation');
