const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict'),path=require('node:path');
const code=fs.readFileSync(path.join(__dirname,'../Documentation/DrawingEditor.js'),'utf8');
class Element{
 constructor(tag){this.tagName=tag;this.children=[];this.style={};this.dataset={};this.classList={toggle(){}};this.clientWidth=1000;this.listeners={}}
 append(...nodes){this.children.push(...nodes)}
 setAttribute(k,v){this[k]=v;if(k.startsWith('data-'))this.dataset[k.slice(5)]=v}
 getAttribute(k){return this[k]}
 replaceChildren(...nodes){this.children=nodes}
 querySelectorAll(selector){return selector==='[data-mode]'?this.children.filter(x=>x.dataset?.mode!=null):[]}
 querySelector(){return null}
 addEventListener(k,fn){this.listeners[k]=fn}
 getScreenCTM(){return {inverse:()=>({})}}
 setPointerCapture(){}
}
const context={console,btoa:s=>Buffer.from(s,'binary').toString('base64'),unescape,encodeURIComponent,DOMPoint:class{constructor(x,y){this.x=x;this.y=y}matrixTransform(){return this}},document:{createElement:t=>new Element(t),createElementNS:(_,t)=>new Element(t)}};
vm.runInNewContext(code,context);const D=context.WorkshopDraft;
const view={image:'data:image/svg+xml;base64,'+Buffer.from('<svg xmlns="http://www.w3.org/2000/svg"/>').toString('base64'),drawing:{width:1000,height:650,origin:[100,300],scale:10,points:[{id:'p0',xy:[0,0]},{id:'p1',xy:[3,4]}],edges:[{id:'line1',kind:'LINE',points:[[0,0],[3,4]]},{id:'circle',kind:'CIRCLE',center:[10,0],radius:2,points:[[12,0],[10,2],[8,0],[10,-2],[12,0]]}]}};
assert.deepEqual(Array.from(D.model(view,D.pixel(view,[3,4]))),[3,4]);
for(const [kind,value] of [['aligned',5],['horizontal',3],['vertical',4]]){
 const d={kind,points:[[0,0],[3,4]],label:[150,200]};assert.equal(D.geometry(view,d).value,value);d.label=[220,180];assert.equal(D.geometry(view,d).value,value,'moving label cannot change measurement');
}
assert.equal(D.geometry(view,{kind:'diameter',center:[10,0],radius:2,label:[240,280]}).value,4);
assert.equal(D.geometry(view,{kind:'radius',center:[10,0],radius:2,label:[240,280]}).value,2);
assert.ok(Math.abs(D.geometry(view,{kind:'angle',lines:[[[0,0],[1,0]],[[0,0],[1,1]]],label:[200,250]}).value-45)<1e-8);
assert.equal(D.geometry(view,{kind:'angle',lines:[[[0,0],[1,0]],[[0,1],[1,1]]],label:[200,250]}),null);
assert.equal(D.nearest(view,[130,260],'aligned').id,'p1');
assert.equal(D.nearest(view,[220,300],'diameter').id,'circle');
assert.equal(D.nearest(view,[800,600],'diameter'),null);
assert.equal(D.nearest(view,[115,280],'angle').id,'line1');
assert.equal(D.valid({...view,drawing:{...view.drawing,scale:NaN}}),false);
const state={},other={},changes=[];const box=D.editor(view,state,()=>changes.push(1)),bar=box.children[0],svg=box.children[1],button=name=>bar.children.find(b=>b.textContent===name);
const event=(x,y,target={closest:()=>null})=>({button:0,clientX:x,clientY:y,target,pointerId:1,preventDefault(){}});
button('Alignée').onclick();svg.onpointerdown(event(100,300));svg.onpointerdown(event(130,260));svg.onpointerdown(event(200,200));
assert.equal(state.dimensions.length,1);assert.equal(D.geometry(view,state.dimensions[0]).value,5);
const label={closest:()=>({dataset:{label:'0'}})};
svg.onpointerdown(event(200,200,label));svg.onpointermove(event(240,230,label));svg.onpointerup();
assert.deepEqual(Array.from(state.dimensions[0].label),[240,230]);
button('Annuler').onclick();assert.deepEqual(Array.from(state.dimensions[0].label),[200,200]);
button('Rétablir').onclick();assert.deepEqual(Array.from(state.dimensions[0].label),[240,230]);
const saved=JSON.parse(JSON.stringify(state));assert.equal(D.geometry(view,saved.dimensions[0]).value,5);
const composed=D.composed(view,saved.dimensions),text=Buffer.from(composed.image.split(',')[1],'base64').toString();
assert.ok(text.includes('5.00 mm'));assert.ok(text.includes('x="240"'));assert.ok(text.includes(view.image));
D.editor(view,other,()=>{});assert.equal(other.dimensions.length,0,'separate page view state');
svg.onkeydown({...event(0,0,label),key:'Delete'});assert.equal(state.dimensions.length,0);assert.equal(saved.dimensions.length,1);
assert.ok(changes.length>3);
const html=fs.readFileSync(path.join(__dirname,'../Documentation/Gamme-Config.template.html'),'utf8');
assert.ok(html.includes('WorkshopDraft.editor(raw,drawingState(d)'));
assert.ok(html.includes('WorkshopDraft.composed(v,d.drafting?.[d.cad_view]?.dimensions)'));
assert.ok(html.includes("head.append(button('+ Plan / coupe CAO'"));
assert.ok(html.includes("if(pickMode==='measure')hit=pickCadVertex"));
const mesh={ranges:[{component:'body'}]},tool={asset:'a',view_dimensions:[{exact:true,points:[{component:'body',point:[0,0,0]},{component:'body',point:[3,4,0]}],offset:22}]};
const three=vm.createContext({StepDocumentation:{active:new Map([['a',mesh]])},viewProjector:()=>p=>p,V:(a,b)=>a.map((x,i)=>x-b[i]),cadAsset:()=>({vertices_3d:[[0,0,0],[1,2,-1]]}),pickDocumentMesh:(_,__,x,y)=>({component:'body',label:'Body',point:[x,y,0]})});
const begin=html.indexOf('function documentDimensionLayout('),finish=html.indexOf('\nfunction drawDocumentDimensions(',begin);
vm.runInContext(html.slice(begin,finish),three);
const layout=three.documentDimensionLayout({},tool,{},1000,650);assert.equal(layout[0].text,'5.00 mm');
tool.view_dimensions[0].label_offset=[.1,.2];const moved=three.documentDimensionLayout({},tool,{},1000,650);assert.equal(moved[0].text,'5.00 mm');assert.equal(moved[0].label[0],66.5);
assert.equal(three.pickCadVertex(tool,{}, {},1000,650,0,0,null).provenance,'cad-vertex');
assert.equal(three.pickCadVertex(tool,{}, {},1000,650,20,20,null),null);
// Exercise the real save/publication functions, not a second serializer.
async function roundtrip(){
 const source={id:'a',step_data:'QQ=='},requestData={entries:[source],cad_views:{schema:'tsm-cad-views/1',assets:{a:{sha256:'old',views:{stale:view}}}}},descriptor={asset:'a'},generated={sha256:'new',units:'mm',bounds_mm:[[0,0,0],[1,1,1]],vertices_3d:[[0,0,0]],view};
 let requests=0;
 const engine=vm.createContext({cadAsset:()=>requestData.cad_views.assets.a.sha256==='new'?requestData.cad_views.assets.a:null,data:requestData,entries:new Map([['a',source]]),WorkshopDraft:D,fetch:async()=>{requests++;return {ok:true,json:async()=>generated}},StepCache:{sha256:()=> 'new'},decode:()=>new ArrayBuffer(0),cfgRender(){}});
 const from=html.indexOf('async function generateCadView('),to=html.indexOf('\nfunction drawingState(',from);vm.runInContext(html.slice(from,to),engine);
 await engine.generateCadView(descriptor,'section','Z',.5,true,false,{});assert.equal(requestData.cad_views.assets.a.views.stale,undefined,'never rebind stale geometry to a new source hash');assert.equal(requestData.cad_views.assets.a.sha256,'new');
 await engine.generateCadView(descriptor,'section','Z',.5,true,false,{});assert.equal(requests,1,'same hash and section reuse completed view without HTTP');
 await engine.generateCadView(descriptor,'section','Z',.6,true,false,{});assert.equal(requests,2,'a different cut plane must compute a new view');
 let savedBlob;
 const draft={asset:'a',id:'v1',title:'Section',width:100,height:400,cad_view:'cut-Z',drafting:{'cut-Z':saved}},data={geometry_pipeline:'step_only',entries:[{id:'a',step:'geometry/a.step',mesh:{triangles:1}}],cad_views:{schema:'tsm-cad-views/1',assets:{a:{views:{'cut-Z':view}}}},gamme_config:{pages:{'op:1':[draft]}}};
 const save=vm.createContext({data,setupCameraStates:{},excelViews:{},miniStates:{},savedViews:[],mmConfirmed:true,rawPage:'<script type="application/json" id="dossier-data">{}</script>',Blob,configDownload:(_,blob)=>savedBlob=blob});
 const start=html.indexOf('function configSave(){'),end=html.indexOf('\n',start);vm.runInContext(html.slice(start,end),save);save.configSave();
 const savedHtml=await savedBlob.text(),restored=JSON.parse(savedHtml.match(/id="dossier-data">([\s\S]*?)<\/script>/)[1]);
 assert.equal(restored.entries[0].mesh,null);assert.equal(restored.gamme_config.pages['op:1'][0].drafting['cut-Z'].dimensions[0].label[0],240);
 assert.equal(restored.cad_views.assets.a.views['cut-Z'].image,view.image);
 const publication=vm.createContext({data:{project:'Project',cam:'CAM'},publicationOptions:()=>({selected:{},paper:'A4',orientation:'landscape'}),publicationPages:()=>[{key:'op:1',preferred:true,title:'Operation',category:'Operations',lines:[]}],cfg:{pages:{'op:1':[draft]}},customViewTool:()=>({}),cadView:d=>D.composed(view,d.drafting['cut-Z'].dimensions),pubEscape:s=>String(s||'').replace(/&/g,'&amp;').replace(/"/g,'&quot;'),setTimeout});
 const a=html.indexOf('async function publicationDocument(){'),b=html.indexOf('\n',a);vm.runInContext(html.slice(a,b),publication);const doc=await publication.publicationDocument();
 const src=doc.match(/<img src="([^"]+)"/)[1];assert.ok(Buffer.from(src.split(',')[1],'base64').toString().includes('5.00 mm'));
 console.log('PASS actual prepared-HTML save round trip and publication preserve edited CAD dimension vectors');
}
roundtrip().catch(e=>{console.error(e);process.exitCode=1});
console.log('PASS CAD-mm values, six dimension types, exact pick snapping, place/drag/undo/redo/delete, per-view state and portable SVG composition');
