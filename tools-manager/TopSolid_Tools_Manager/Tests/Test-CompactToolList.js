const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict'),path=require('node:path');
for(const name of ['Gamme-Config','Dossier']){
 const html=fs.readFileSync(path.join(__dirname,'../Documentation/'+name+'.template.html'),'utf8');
 const fn=n=>{const a=html.indexOf('function '+n+'('),b=html.indexOf('\nfunction ',a+1);assert.ok(a>=0&&b>a,n);return html.slice(a,b)};
 const ctx=vm.createContext({stationView:t=>t.station,nativeMountedView:t=>t.native,entries:new Map(),nativeCutPoints:()=>[],nativeStickout:t=>t.stick||''});
 vm.runInContext(['preferredToolMount','workshopToolDefaults','candidateHolderForFrame'].map(fn).join('\n'),ctx);
 const station={asset:'station'},native={asset:'native'},candidate={asset:'candidate',candidate:true};
 assert.equal(ctx.preferredToolMount({station,native}),station);assert.equal(ctx.preferredToolMount({station:candidate,native}),native);assert.equal(ctx.preferredToolMount({station:candidate}),candidate);assert.equal(ctx.preferredToolMount({}),undefined);
 const views=ctx.workshopToolDefaults({asset:'t',station:candidate,stick:'20 mm'});assert.deepEqual(Array.from(views,x=>x.kind),['iso','profile']);assert.match(views[1].title,/20 mm/);
 const engine={valid:m=>m===true,apply:(_,p)=>Array.from(p)},tool={v:Float32Array.from([-2,-2,-2,2,2,2])},h={mesh:{n:[1],bounds:[[-1,-1,-1],[3,3,3]]}},far={mesh:{n:[1],bounds:[[20,20,20],[30,30,30]]}};
 assert.equal(ctx.candidateHolderForFrame([h,far],true,tool,engine),h);assert.equal(ctx.candidateHolderForFrame([h,h],true,tool,engine),null);assert.equal(ctx.candidateHolderForFrame([far],true,tool,engine),null);assert.equal(ctx.candidateHolderForFrame([h],false,tool,engine),null);
 assert.ok(html.includes("[[false,'ISO'],[true,'Détail']]"));assert.ok(html.includes('Bloc non résolu'));assert.ok(html.includes('preview_thumbnail:true'));assert.ok(html.includes('prepareSingleToolStation(e,t,m,cs[0].definition_transform)'));assert.ok(html.includes("t.view_spec?.kind==='profile'?nativeStickoutDimension(t):null"));
 console.log('PASS '+name+': two compact tool previews, profile retained in detail, native precedence and unique source block candidate only');
}
