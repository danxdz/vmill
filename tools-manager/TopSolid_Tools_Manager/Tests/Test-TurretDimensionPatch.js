const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict'),path=require('node:path');
for(const name of ['Gamme-Config','Dossier']){
 const h=fs.readFileSync(path.join(__dirname,'../Documentation/'+name+'.template.html'),'utf8');
 const f=n=>{const a=h.indexOf('function '+n+'('),b=h.indexOf('\nfunction ',a+1);assert.ok(a>=0&&b>a,n);return h.slice(a,b)};
 const ctx=vm.createContext({StepDocumentation:{active:new Map([['a',{ranges:[{component:'s',opacity:1}]}]])},viewProjector:()=>p=>[p[0]*10,p[1]*10,p[2]],V:(a,b)=>a.map((x,i)=>x-b[i]),nativeStickoutDimension:()=>null});
 vm.runInContext(f('documentDimensionLayout'),ctx);
 const d={points:[{component:'s',point:[0,0,0]},{component:'s',point:[3,4,0]}],exact:true,offset:12};const t={asset:'a',view_dimensions:[d]};
 let z=ctx.documentDimensionLayout({},t,{},200,200)[0];assert.equal(z.text,'5.00 mm');d.axis='X';z=ctx.documentDimensionLayout({},t,{},200,200)[0];assert.equal(z.text,'ΔX 3.00 mm');assert.equal(z.A[1],z.B[1]);d.axis='Y';z=ctx.documentDimensionLayout({},t,{},200,200)[0];assert.equal(z.text,'ΔY 4.00 mm');assert.equal(z.A[0],z.B[0]);
 assert.ok(h.includes('t.inherited_camera_q'));assert.ok(h.includes("'turret-context:'+env.id"));assert.ok(h.includes("'PO carre")||h.includes('source_names||[]'));assert.ok(h.includes("e.group==='CamContext'?3000000:1500000"));
 console.log('PASS '+name+': explicit XYZ measurement, camera inheritance, separate turret preview, bounded context mesh');
}
