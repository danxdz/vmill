const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict'),path=require('node:path');
const fixture=JSON.parse(fs.readFileSync(path.join(__dirname,'Fixtures/NativeStickout-stock.json'),'utf8'));
for(const name of ['Dossier','Gamme-Config']){
 const html=fs.readFileSync(path.join(__dirname,'../Documentation/'+name+'.template.html'),'utf8'),data=structuredClone(fixture),entries=new Map([...data.entries,data.result_stock].map(e=>[e.id,e]));data.entries.push(data.result_stock);
 const ctx=vm.createContext({data,entries,MountingEngine:require('../Documentation/MountingEngine.js')});
 const a=html.indexOf('function nativeStickoutDimension('),b=html.indexOf('function appendStickout(',a);vm.runInContext(html.slice(a,b),ctx);
 assert.equal(data.tools.filter(t=>ctx.nativeStickoutDimension(t)).length,8);
 const t=data.tools.find(t=>t.native_stickout.value_mm===59),d=ctx.nativeStickoutDimension(t);assert.equal(d.points[0].point[2],-154);assert.equal(d.points[1].point[2],-95);assert.equal(d.exact,true);
 const spec={kind:'profile',asset:t.asset};const withView={...t,asset:'subset',view_spec:spec};const dim=ctx.nativeStickoutDimension(withView);assert.ok(dim);dim.label_offset=[.1,.2];assert.deepEqual(spec.native_stickout_label_offset,[.1,.2]);
 const local='tool-local-station:'+t.asset;entries.set(local,{id:local,group:'ToolLocalStation',tool_local_source_asset:t.asset,tool_local_cam_document_id:data.cam_document_id});
 const l={...t,asset:local,view_spec:{kind:'profile',asset:local}};assert.equal(ctx.nativeStickoutDimension(l).value_mm,59);l.view_spec.added_parts=[{asset:'foreign'}];assert.equal(ctx.nativeStickoutDimension(l),null);delete l.view_spec.added_parts;entries.get(local).tool_local_cam_document_id='OTHER';assert.equal(ctx.nativeStickoutDimension(l),null);
 t.native_stickout.anchors[0].transform[3]+=1;assert.equal(ctx.nativeStickoutDimension(t),null);
 assert.equal(ctx.nativeResultStocks().length,1);data.result_stock.result_stock_evidence.cam_document_id='OTHER';assert.equal(ctx.nativeResultStocks().length,0);
 assert.ok(html.includes('return {...t,asset:id};'));assert.ok(html.includes('point_source_asset:(!d.added_parts?.length'));
 console.log('PASS '+name+': native 59 mm anchors, 8 exact dimensions, 6 mismatches withheld, subset scope, draggable label, foreign stock rejected');
}
