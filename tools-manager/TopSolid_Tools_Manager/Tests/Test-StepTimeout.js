const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict'),path=require('node:path');
(async()=>{
 for(const name of ['PartVeo-Render-Adapter.js','Gamme-Config.template.html','Dossier.template.html']){
  const s=fs.readFileSync(path.join(__dirname,'../Documentation/'+name),'utf8'),a=s.indexOf('  function cancelRead('),b=s.indexOf('\n  // Render-only copy',a);assert.ok(a>=0&&b>a);
  const ctx=vm.createContext({setTimeout,clearTimeout,Error,Promise});vm.runInContext('let worker,pendingCancel;'+s.slice(a,b)+'\nfunction install(w){worker=w} function ready(){return !!worker}',ctx);
  const fake=()=>({terminate(){this.dead=true},postMessage(){}});
  let w=fake();ctx.install(w);await assert.rejects(ctx.request({kind:'read'},[],5),/Délai/);assert.ok(w.dead);assert.equal(ctx.ready(),false);
  w=fake();ctx.install(w);const p=ctx.request({kind:'read'},[],1000);ctx.cancelRead();await assert.rejects(p,/ignorée/);assert.ok(w.dead);assert.equal(ctx.ready(),false);
  w=fake();ctx.install(w);const p2=ctx.request({kind:'read'},[],1000);w.onmessage({data:{ok:true,result:123}});assert.equal(await p2,123);assert.equal(ctx.ready(),true);assert.equal(w.dead,undefined);
  if(name.endsWith('.html')){assert.ok(s.includes('Ignorer cet aperçu STEP'));assert.ok(s.includes('control.skip=null'));assert.ok(s.includes('cacheBound(StepCache.get(k),null)'));}
  console.log('PASS '+name+': timeout, skip, worker restart and successful read');
 }
})().catch(err=>{console.error(err);process.exitCode=1});
