const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict'),path=require('node:path');
const fixture=JSON.parse(fs.readFileSync(path.join(__dirname,'Fixtures/OperationPointGeometry-live.json'),'utf8'));
for(const name of ['Dossier','Gamme-Config']){
 const html=fs.readFileSync(path.join(__dirname,'../Documentation/'+name+'.template.html'),'utf8');
 const data=structuredClone(fixture),entries=new Map(data.entries.map(e=>[e.id,e]));
 const ctx=vm.createContext({data,entries,MountingEngine:require('../Documentation/MountingEngine.js'),cfg:{pages:{}},viewContexts:new Map(),defaultToolComponents:()=>({}),nativeMountedView:()=>null,stationView:()=>null,nativeStickout:()=>''});
 const fn=name=>{const a=html.indexOf('function '+name+'('),b=html.indexOf('\nfunction ',a+1);assert.ok(a>=0&&b>a,name);return html.slice(a,b)};
 vm.runInContext(['nativeCutPoints','operationNativePoints','operationGeometryPoints','setupPoints','preferredToolMount','workshopToolDefaults','workshopOperationDefaults','defaultViewComponents','pageViews'].map(fn).join('\n'),ctx);
 ctx.operationCorrectors=()=>[];ctx.availableOpPoints=()=>[];
 for(const o of data.operations){
  const points=ctx.operationGeometryPoints(o);assert.equal(points.length,o.native_point_usage.points.length);assert.ok(points.every(p=>p.active&&!p.preview));
  const t={asset:o.asset,operation:o},defaults=ctx.workshopOperationDefaults(t,o),views=ctx.pageViews('op:'+o.index,defaults);
  assert.equal(views.filter(v=>v.purpose==='active-point').length,points.length);
  for(const p of points){const selected=ctx.setupPoints({...t,selected_point:p.cam_native_key});assert.equal(selected.length,1);assert.equal(selected[0].id,p.id)}
 }
 const o=data.operations.find(o=>o.native_point_usage.points[0]?.geometry),original=structuredClone(o.native_point_usage),g=o.native_point_usage.points[0].geometry;
 g.source_document_id+='foreign';assert.equal(ctx.operationGeometryPoints(o).length,0);o.native_point_usage=structuredClone(original);
 o.native_point_usage.points[0].geometry.transform[0]*=2;assert.equal(ctx.operationGeometryPoints(o).length,0);o.native_point_usage=structuredClone(original);
 o.native_point_usage.points[0].geometry.compensation_mm[0]+=1;assert.equal(ctx.operationGeometryPoints(o).length,0);o.native_point_usage=structuredClone(original);
 o.native_point_usage.up_to_date=false;assert.equal(ctx.operationGeometryPoints(o)[0].active,false);o.native_point_usage=structuredClone(original);
 // Both source points on the spotting drill remain selectable when both have native usage evidence.
 const spot=data.operations.find(o=>o.native_point_usage.tool_element_id==='4053'),e=entries.get(spot.asset),catalog=ctx.nativeCutPoints(e).filter(p=>p.kind==='compensation');
 const first=spot.native_point_usage.points[0],other=catalog.find(p=>p.id!==first.geometry.source_point_key),second=structuredClone(first);
 second.key=data.cam_document_id+'#4057';second.element_id='4057';second.label='Point piloté 19 Haut';second.geometry.point_key=second.key;second.geometry.source_point_key=other.id;second.geometry.source_xyz_mm=other.xyz;
 second.geometry.cam_xyz_mm=ctx.MountingEngine.apply(second.geometry.transform,other.xyz);second.geometry.compensation_mm=second.geometry.cam_xyz_mm.map(x=>-x);
 spot.native_point_usage.points.push(second);assert.equal(ctx.operationGeometryPoints(spot).length,2);assert.equal(ctx.workshopOperationDefaults({asset:spot.asset,operation:spot},spot).filter(v=>v.point).length,2);
 const key='tool:existing',defaults=[{t:{asset:'a'},title:'Points',kind:'detail',purpose:'driven-points'}];ctx.cfg.pages[key]=[{id:'custom',title:'Keep my view',asset:'a'}];ctx.pageViews(key,defaults);assert.equal(ctx.cfg.pages[key][0].title,'Keep my view');assert.equal(ctx.cfg.pages[key].length,2);ctx.cfg.pages[key].pop();ctx.pageViews(key,defaults);assert.equal(ctx.cfg.pages[key].length,1);
 const restored=JSON.parse(JSON.stringify(ctx.cfg.pages));assert.ok(Object.values(restored).flat().some(v=>v.point));ctx.cfg.pages['tool:empty']=[];assert.equal(ctx.pageViews('tool:empty',defaults).length,0);
 console.log('PASS '+name+': 10 native bindings, selected views, both points, invalid geometry rejection, saved layouts');
}
