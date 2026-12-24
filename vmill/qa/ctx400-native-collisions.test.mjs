import {readFile,writeFile} from 'node:fs/promises';import {existsSync} from 'node:fs';import assert from 'node:assert/strict';
const root=new URL('../',import.meta.url);
const local=new URL(root+'qa/ctx400-native-example-audit.json');
// The generated native audit stays local (it is excluded from Git).
if(!existsSync(local)){console.log('SKIPPED: qa/ctx400-native-example-audit.json is missing');process.exit(0);}
const {initPocketEngine}=await import(root+'apps/desktop/src/shared/pocketBoolean.mjs');
const {CollisionScene}=await import(root+'apps/desktop/src/shared/collisionGeometry.mjs');
await initPocketEngine(await readFile(new URL(root+'apps/desktop/src/vendor/manifold/manifold.wasm')));
const data=JSON.parse(await readFile(local,'utf8'));
const scene=new CollisionScene(),reports=[];
try{
 for(const [i,m] of data.poses.entries()){
  const result=scene.check(m,data.assets);const row={index:i,axes:m.axes.filter(a=>['X','Z'].includes(a.letter)).map(a=>[a.letter,a.position]),collisions:result.collisions,contacts:result.contacts,skipped:result.skipped};reports.push(row);console.log(JSON.stringify({...row,skipped:row.skipped.length}));
 }
 await writeFile(new URL(root+'qa/ctx400-native-collision-report.json'),JSON.stringify(reports,null,2));
 for(const r of reports.slice(0,13))assert.equal(r.collisions.length,0,'Unexpected overlap on corrected example path at '+JSON.stringify(r.axes));
 assert.ok(reports[13].collisions.some(c=>[c.a,c.b].includes('cross')&&[c.a,c.b].includes('tailstock')),'Known diagonal-path interference must stay detectable');
 assert.ok(reports[14].collisions.length>0,'Known inward-limit collision must stay detectable');
 let checked=0;const template=data.poses[0];
 for(const f of data.controller_frames){const byId=new Map(f.nodes.map(n=>[n.id,n]));const machine={...template,nodes:template.nodes.map(n=>({...n,...byId.get(n.id)}))};const r=scene.check(machine,data.assets);assert.equal(r.collisions.length,0,'Unexpected interference at controller time '+f.time);checked++;}
 await writeFile(new URL(root+'qa/ctx400-controller-collision-result.json'),JSON.stringify({frames:checked,duration:data.duration,unexpected_pairs:0,source_mounting_contacts:reports[0].contacts,method:'Actual Rust controller frames and Manifold closed-mesh intersections; sampled, not continuous collision detection'},null,2));
 console.log('PASS '+checked+' actual Rust controller frames, '+data.duration.toFixed(3)+' s nominal feed duration');
 const full=scene.check(data.poses[0],data.assets,{includeFixed:true});assert.ok(full.collisions.some(c=>[c.a,c.b].includes('base')&&[c.a,c.b].includes('spindle')),'Mounting contact must be present in full inspection');
 for(const report of reports)assert.ok(report.skipped.every(s=>!data.assets[s.id]),'Native source must not be silently unchecked');
 console.log('PASS corrected example, diagonal/limit collision controls, mounting-contact full inspection, all six native assets checked');
}finally{scene.dispose();}
