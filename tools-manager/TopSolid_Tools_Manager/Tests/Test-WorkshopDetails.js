const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict'),path=require('node:path');
const html=fs.readFileSync(path.join(__dirname,'../Documentation/Gamme-Config.template.html'),'utf8'),data=JSON.parse(fs.readFileSync(path.join(__dirname,'Fixtures/WorkshopDetails-export.json'),'utf8'));
const ctx=vm.createContext({Intl,data,entries:new Map(),nativeCutPoints:()=>[]});
vm.runInContext(html.slice(html.indexOf('function legacyToolComponents('),html.indexOf('function linkedHolder(')),ctx);
vm.runInContext(html.slice(html.indexOf('function operationNativePoints('),html.indexOf('function operationCorrectors(')),ctx);
ctx.operationCorrectors=o=>o.correctors||[];
vm.runInContext(html.slice(html.indexOf('function appendStickout('),html.indexOf('function publicationPages(')),ctx);ctx.nativeStickoutDimension=()=>null;ctx.camGeometryTool=t=>t;
assert.equal(ctx.toolOwnIdentity(data.tools.find(t=>t.t==='1')).reference,'C15557610');
const t26=data.tools.find(t=>t.t==='26'),components=ctx.toolComponents(t26);
assert.equal(components.find(c=>c.role==='Holder').pn,'A63.140.06');
assert.equal(components.find(c=>c.role==='Holder').manufacturer,'HAIMER');
assert.equal(components.find(c=>c.role==='Body').manufacturer,'FRAISA');
assert.equal(components.find(c=>c.role==='Body').pn,'C15557300');
assert.equal(ctx.toolOwnIdentity(t26).reference,''); // Component refs never become assembly refs.
assert.equal(data.tools.reduce((n,t)=>n+ctx.toolComponents(t).length,0),31);
assert.equal(ctx.detailNumber({}),null);assert.equal(ctx.detailNumber(''),null);assert.equal(ctx.detailNumber('6,8'),6.8);assert.equal(ctx.detailNumber(0),0);
assert.equal(ctx.detailText('TopSolid.Cam.NC.Kernel.Automating.ElementExId'),'');
assert.equal(ctx.detailText(false),'Non');
assert.ok(ctx.toolGeometryRows(data.tools.find(t=>t.t==='6')).some(([name,value])=>name==='Longueur de goujure'&&value==='35 mm'));
assert.equal(data.operations.filter(o=>ctx.operationPointKnown(o)).length,10);
const stale=JSON.parse(JSON.stringify(data.operations[0]));stale.native_point_usage.up_to_date=false;assert.equal(ctx.operationPointKnown(stale),false);
// Render actual captured identities with a small DOM stand-in, including a used and unused tool.
function node(tag,text){return {tag,text:text||'',children:[],append(...children){this.children.push(...children)},setAttribute(){},replaceChildren(){this.children=[]}}}
Object.assign(ctx,{el:node,rowLabel:t=>'T'+t.t,nativeStickout:t=>t.source_stickout||'',renderToolNativePointUsage:()=>{},renderPageViews:()=>{},workshopToolDefaults:()=>[],button:(text)=>node('button',text)});
function textContent(n){return n.text+' '+n.children.map(textContent).join(' ')}
for(const t of [t26,data.tools.find(t=>t.t==='1')]){const root=node('div');ctx.renderOrganizedTool(root,t);const text=textContent(root);assert.ok(text.includes('Composition · références et fabricants'));assert.ok(text.includes('FRAISA'));assert.ok(!text.includes('[object Object]'));if(t.t==='1')assert.ok(text.includes('C15557610'))}
console.log('PASS captured 14-tool/31-component metadata, source reference scope, holder/body identity, missing numeric values, geometry, all operation points and organized tool rendering');
