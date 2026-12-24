/* STEP-only source hydration. Original STEP is embedded by the native exporter.
   No local fetch, external network, or GLB/STL reconstruction. */
const StepDocumentation=(()=>{
  const embedded=id=>{const node=document.getElementById(id);if(!node)throw Error('Dépendance intégrée manquante : '+id);return new Blob([decode(node.textContent.trim())],{type:'application/octet-stream'})};
  const active=new Map();
  async function ensureOcct(){if(!WorkshopStudio.occtReady())await WorkshopStudio.loadOcct(embedded('pv-occ-b64'),embedded('pv-wasm-b64'))}
  async function ensureThree(){if(!WorkshopStudio.ready())await WorkshopStudio.loadThree(embedded('pv-three-b64'),embedded('pv-room-b64'))}
  function record(e,m){
    if(!m.n||m.n.length!==m.v.length)throw Error('Normales CAO absentes');
    e.mesh={v:b64(m.v),f:b64(m.f),n:b64(m.n),vertices:m.v.length/3,triangles:m.triangles,bounds:m.bounds,native_parts:m.ranges.map((r,i)=>({...r,label:r.native?'Couleur STEP '+r.color:'Couleur non fournie',opacity:r.opacity??1})),native_colored_triangles:m.colored,native_color_source:'STEP natif / OCCT',step_mesh:true};
    e.status='STEP → OCCT · '+m.triangles+' triangles';e.color_detail='Couleurs STEP : '+m.colored+'/'+m.triangles+' triangles · couleurs manquantes : gris neutre';active.set(e.id,m);
  }
  async function load(data,report=()=>{}){
    if(data.geometry_pipeline!=='step_only')return;
    const sources=new Map(), failures=[];const todo=data.entries.filter(e=>e.step);data.step_cache??={};let hits=0,converted=0;
    for(const e of todo)e.mesh=null;
    for(const [i,e] of todo.entries()){
      try{const source=e.step_data?e:data.entries.find(x=>x.id===e.step_source_asset&&x.step===e.step&&x.step_data);if(!source)throw Error('STEP non intégré (limite ou source absente)');const split=['Environment','References'].includes(e.group),identity=source.id+':'+split;let m=sources.get(identity);
      if(!m){const bytes=decode(source.step_data),k=await StepCache.key(bytes,split);let packed=k&&(data.step_cache[k]||await StepCache.get(k));if(packed){try{m=StepCache.unpack(packed,decode);hits++;}catch(_){m=null;packed=null}}
      if(!m){report('Conversion STEP '+(i+1)+'/'+todo.length+' · '+e.label);await ensureOcct();m=await WorkshopStudio.read(new Blob([bytes]),null,split);if(!m.n)throw Error('Normales CAO absentes');converted++;packed=StepCache.pack(m,b64);if(k)await StepCache.put(k,packed)}
      if(k)data.step_cache[k]=packed;sources.set(identity,m)}record(e,m);
      }catch(err){e.status='STEP non visualisé';e.detail=[e.detail,err.message].filter(Boolean).join(' | ');failures.push(e.label+': '+err.message)}
    }
    if(failures.length){data.warnings??=[];data.warnings.push(...failures.map(x=>'OCCT : '+x))}
    data.step_cache_stats={hits,converted,failures:failures.length};report(hits+' cache · '+converted+' conversions');
  }
  return {active,load,ensureThree,ensureOcct,record};
})();
