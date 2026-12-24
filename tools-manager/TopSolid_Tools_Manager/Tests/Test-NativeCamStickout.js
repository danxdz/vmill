const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict'),path=require('node:path');
for(const name of ['Dossier','Gamme-Config']){
 const html=fs.readFileSync(path.join(__dirname,'../Documentation/'+name+'.template.html'),'utf8'),f=JSON.parse(fs.readFileSync(path.join(__dirname,'Fixtures/NativeCamStickout.json'),'utf8'));
 const entries=new Map([...f.entries,...f.cam_assets].map(e=>[e.id,e])),data={cam_document_id:f.cam_document_id};const ctx=vm.createContext({data,entries,MountingEngine:require('../Documentation/MountingEngine.js')});
 vm.runInContext(html.slice(html.indexOf('function camGeometryTool('),html.indexOf('function nativeStickout(t)')),ctx);
 for(const a of f.cam_assets){const t={asset:a.id,native_cam_stickout:a.native_cam_stickout};let d=ctx.nativeCamStickoutDimension(t);assert.ok(d,a.id);assert.equal(d.value_mm,a.native_cam_stickout.value_mm);assert.equal(d.exact,true);const g=t.native_cam_stickout,original=g.cam_document_id;g.cam_document_id='OTHER';assert.equal(ctx.nativeCamStickoutDimension(t),null);g.cam_document_id=original;g.anchors[0].transform[3]+=1;assert.equal(ctx.nativeCamStickoutDimension(t),null);g.anchors[0].transform[3]-=1;assert.ok(ctx.nativeCamStickoutDimension(t));}
 assert.equal(f.cam_assets.find(a=>a.native_cam_stickout.asset==='tool-004').native_cam_stickout.value_mm,33);
 console.log('PASS '+name+': six native CAM dimensions, T26 33 mm, foreign CAM and modified transforms rejected');
}
