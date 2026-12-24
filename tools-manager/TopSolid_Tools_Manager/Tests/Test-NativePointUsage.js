const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict'),path=require('node:path');
for(const name of ['Dossier','Gamme-Config']){
 const html=fs.readFileSync(path.join(__dirname,'../Documentation/'+name+'.template.html'),'utf8');
 const a=html.indexOf('function operationNativePoints('),b=html.indexOf('function operationCorrectors(',a);
 const u={schema:'tsm-operation-driven-points/1',document_id:'REV',operation_element_id:'10',tool_element_id:'5',complete:true,up_to_date:true,points:[{key:'REV#20',element_id:'20',tool_element_id:'5',label:'Point 18 Bout',motion_records:3},{key:'REV#21',element_id:'21',tool_element_id:'5',label:'Point 19 Haut',motion_records:2}]};
 const data={cam_document_id:'REV',operations:[{index:'8',name:'Chamfer',asset:'tool-a',native_point_usage:u}]};
 const ctx=vm.createContext({data});vm.runInContext(html.slice(a,b),ctx);
 assert.equal(ctx.operationNativePoints(data.operations[0]).length,2);
 assert.equal(ctx.nativeToolPointLines({asset:'tool-a'}).length,2);
 assert.equal(ctx.nativeToolPointLines({asset:'other'}).length,0);
 u.points.push({key:'FOREIGN#20',element_id:'20',tool_element_id:'5',label:'Foreign',motion_records:1});
 assert.equal(ctx.operationNativePoints(data.operations[0]).length,2);
 u.document_id='OTHER';assert.equal(ctx.operationNativePoints(data.operations[0]).length,0);
 assert.ok(html.includes('renderNativePointUsage(cell,o)'));
 assert.ok(html.includes('liaison au marqueur 3D source non établie'));
 console.log('PASS '+name+': both native points retained, correct tool/operation scope, foreign identities rejected, source-marker limitation visible');
}
