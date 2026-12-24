const fs=require('node:fs'),path=require('node:path'),vm=require('node:vm'),assert=require('node:assert/strict');
const S=require('../Documentation/PartVeo-Render-Adapter.js'),C=require('../Documentation/Step-Cache.js');
const m={v:new Float32Array([0,0,0,1,0,0,0,1,0]),n:new Float32Array([0,0,1,0,0,1,0,0,1]),f:new Uint32Array([0,1,2]),bounds:[[0,0,0],[1,1,0]],ranges:[{start:0,length:3,color:'#ff0000',component:'cad-0',native:true}],triangles:1,colored:1,edge_positions:[-1,0,0,1,0,0,0,0,0,0,1,0],edge_ranges:[{start:0,length:4,component:'cad-0'}],render_backend:'partveo-brep-normals-edges-1'};
const enc=a=>Buffer.from(a.buffer,a.byteOffset,a.byteLength).toString('base64'),dec=s=>Uint8Array.from(Buffer.from(s,'base64')).buffer;
let packed=C.pack(m,enc);assert.equal(C.unpack(packed,dec).edge_positions.length,12);assert.throws(()=>C.unpack({...packed,edge_ranges:[{start:1,length:4,component:'cad-0'}]},dec));assert.throws(()=>C.unpack({...packed,edge_positions:[NaN,0,0,0,0,0]},dec));
assert.equal(S.cadEdgePositions(m).length,12);assert.equal(S.cadEdgePositions(m,[{component:'cad-0',opacity:.1}]).length,0);assert.equal(S.cadEdgePositions(m,[{component:'cad-0',opacity:.1}],true).length,12);assert.equal(S.cadEdgePositions(m,[{component:'other'}]).length,0);
const cut=S.clipCadEdges(m,0,0,true);assert.equal(cut.edge_positions[0],0);assert.equal(cut.edge_positions[3],1);assert.equal(cut.edge_positions.length,12);
const html=fs.readFileSync(path.join(__dirname,'../Documentation/Gamme-Config.template.html'),'utf8');assert(!fs.readFileSync(path.join(__dirname,'../Documentation/PartVeo-Render-Adapter.js'),'utf8').includes('new T.EdgesGeometry'));
const tool={id:'tool',group:'Tools',mesh:{step_mesh:true,native_parts:m.ranges.map(r=>({...r,label:'Native face'}))}};
const tc=vm.createContext({toolRegions:new Map(),entries:new Map([['tool',tool]]),meshArrays:()=>({f:m.f}),partColors:{}});
for(const name of ['toolRegionInfo','partRanges']){const i=html.indexOf('function '+name+'('),j=html.indexOf('\nfunction ',i+10);vm.runInContext(html.slice(i,j),tc)}
assert.equal(tc.partRanges(tool,{}).every(r=>r.component==='cad-0'),true,'native tool material ranges retain CAD edge component identity');
let a=html.indexOf('const StepDocumentation=');let b=html.indexOf('\n})();',a)+7;
let reads=0;const fallback={...m,render_backend:undefined};
const context={Map,Blob,setTimeout,clearTimeout,StepCache:C,decode:dec,b64:enc,WorkshopStudio:{prepareStepBytes:S.prepareStepBytes,occtReady:()=>true,read:async()=>{reads++;return fallback}}};
const doc=vm.runInNewContext(html.slice(a,b)+';StepDocumentation',context);
const bytes=Buffer.from('same exact STEP bytes'),source={id:'a',step:'a.stp',step_data:bytes.toString('base64'),group:'Tools',label:'Tool'};
function data(hash){return {geometry_pipeline:'step_only',entries:[{...source}],cad_render:{schema:'tsm-cad-render/1',assets:{a:{sha256:hash,units:'mm',backend:m.render_backend,mesh:packed}}}}}
(async()=>{let d=data(C.sha256(bytes));await doc.load(d);assert.equal(reads,0);assert.match(d.entries[0].status,/PartVeo/);d=data('0'.repeat(64));await doc.load(d);assert.equal(reads,1);assert.match(d.entries[0].status,/OCCT/);
const setup=JSON.parse(fs.readFileSync(path.join(__dirname,'Fixtures/NativeSetup-live.json'),'utf8'));
a=html.indexOf('function nativeSetupForOperation');b=html.indexOf('\nfunction renderNativeSetup',a);const ctx={data:{native_setup:setup,cam_document_id:setup.cam_document_id}};const bind=vm.runInNewContext(html.slice(a,b)+';nativeSetupForOperation',ctx);const native=setup.operations[0];const op={native_point_usage:{document_id:setup.cam_document_id,operation_element_id:native.nc_operation_key.split('#')[1]}};assert.equal(bind(op).part_key,setup.parts[0].native_key);op.native_point_usage.document_id='foreign';assert.equal(bind(op),null);op.native_point_usage.document_id=setup.cam_document_id;setup.operations.push({...native});assert.equal(bind(op),null);
console.log('PASS CAD sharp edges, hidden/ghost filtering, clipping, cache validation, exact STEP hash binding and native operation identity binding');})().catch(e=>{console.error(e);process.exitCode=1});
