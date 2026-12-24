const WorkshopStudio = (()=>{
  const LIMIT=1500000, params={linearUnit:'millimeter',linearDeflectionType:'absolute_value',linearDeflection:.025,angularDeflection:.15};
  let T,renderer,scene,pmrem,environment,key,fill,ground,model,cam,worker,pendingCancel,depStatus='';
  const finite=a=>a&&Array.from(a).every(Number.isFinite);
  function color(c){return Array.isArray(c)&&c.length===3&&c.every(x=>Number.isFinite(x)&&x>=0&&x<=1)?'#'+c.map(x=>Math.round(255*(x<=.0031308?12.92*x:1.055*Math.pow(x,1/2.4)-.055)).toString(16).padStart(2,'0')).join(''):null}
  function convert(result,ref){
    if(!result?.success||!Array.isArray(result.meshes)||!result.meshes.length)throw Error('STEP vide ou import échoué');
    const v=[],n=[],f=[],ranges=[];let allNormals=true,colored=0;
    const lo=[Infinity,Infinity,Infinity],hi=[-Infinity,-Infinity,-Infinity];
    for(const [meshIndex,m] of result.meshes.entries()){const p=m.attributes?.position?.array,normal=m.attributes?.normal?.array,idx=m.index?.array;if(!p?.length||p.length%3||!idx?.length||idx.length%3||!finite(p)||!finite(idx)||idx.some(x=>!Number.isInteger(x)||x<0||x>=p.length/3))throw Error('Maillage OCCT invalide');if(v.length+p.length>LIMIT*3||f.length+idx.length>LIMIT)throw Error('Limite de maillage dépassée');const base=v.length/3,start=f.length;for(let i=0;i<p.length;i++){v.push(p[i]);lo[i%3]=Math.min(lo[i%3],p[i]);hi[i%3]=Math.max(hi[i%3],p[i]);}if(normal?.length===p.length&&finite(normal)){for(const x of normal)n.push(x)}else{allNormals=false;for(let i=0;i<p.length;i++)n.push(0)}for(const x of idx)f.push(base+x);
      const fallback=color(m.color), per=new Array(idx.length/3).fill(fallback);for(const face of m.brep_faces||[]){if(!Number.isInteger(face.first)||!Number.isInteger(face.last)||face.first<0||face.last<face.first||face.last>=per.length)throw Error('Plage de face OCCT invalide');const c=color(face.color);if(c)for(let i=face.first;i<=face.last;i++)per[i]=c;}
      for(let i=0;i<per.length;){let j=i+1;while(j<per.length&&per[j]===per[i])j++;if(per[i])colored+=j-i;ranges.push({start:start+i*3,length:(j-i)*3,color:per[i]||'#9a9fa4',native:!!per[i],component:'mesh-'+meshIndex,componentLabel:m.name||'Composant '+(meshIndex+1)});i=j}
    }
    let error=null;if(ref){if(!ref.bounds||ref.bounds.length!==2)throw Error('Enveloppe source absente');error=Math.max(...lo.map((x,i)=>Math.abs(x-ref.bounds[0][i])),...hi.map((x,i)=>Math.abs(x-ref.bounds[1][i])));if(!Number.isFinite(error)||error>.15)throw Error('STEP hors repère source : écart '+error.toFixed(3)+' mm (limite 0,15 mm)');}
    return {v:new Float32Array(v),n:allNormals?new Float32Array(n):null,f:new Uint32Array(f),ranges,bounds:[lo,hi],error,colored,triangles:f.length/3};
  }
  async function loadThree(three,room){
    if(renderer)return;const u=URL.createObjectURL(new Blob([await three.text()],{type:'text/javascript'}));let ru;try{T=await import(u);let source=await room.text();if(!source.includes('./three.module.min.js'))throw Error('RoomEnvironment PartVeo attendu');source=source.replaceAll('./three.module.min.js',u);ru=URL.createObjectURL(new Blob([source],{type:'text/javascript'}));const {RoomEnvironment}=await import(ru);
      renderer=new T.WebGLRenderer({antialias:true,alpha:true,preserveDrawingBuffer:true});renderer.setPixelRatio(1);renderer.outputColorSpace=T.SRGBColorSpace;renderer.toneMapping=T.ACESFilmicToneMapping;renderer.toneMappingExposure=1;renderer.shadowMap.enabled=true;renderer.shadowMap.type=T.VSMShadowMap;
      scene=new T.Scene();pmrem=new T.PMREMGenerator(renderer);const roomScene=new RoomEnvironment(renderer);environment=pmrem.fromScene(roomScene,.04);roomScene.dispose?.();scene.environment=environment.texture;scene.background=new T.Color(0xffffff);
      cam=new T.OrthographicCamera(-1,1,1,-1,.01,1e6);model=new T.Group();model.rotation.x=-Math.PI/2;scene.add(model);
      key=new T.DirectionalLight(0xfff6ec,2.2);key.castShadow=true;key.shadow.mapSize.set(2048,2048);key.shadow.bias=-.0004;key.shadow.normalBias=.02;key.shadow.radius=14;key.shadow.blurSamples=20;scene.add(key,key.target);fill=new T.DirectionalLight(0xdfe8ff,.35);scene.add(fill);
      ground=new T.Mesh(new T.PlaneGeometry(1,1),new T.ShadowMaterial({opacity:.32}));ground.rotation.x=-Math.PI/2;ground.receiveShadow=true;scene.add(ground);
    }catch(e){renderer?.dispose();renderer=null;throw e}finally{URL.revokeObjectURL(u);if(ru)URL.revokeObjectURL(ru)}
  }
  async function loadOcct(js,wasm){if(worker)return;const jsText=await js.text(),binary=await wasm.arrayBuffer();const source=`let occt;self.onmessage=async e=>{try{if(e.data.kind==='init'){${jsText}\n;occt=await occtimportjs({wasmBinary:e.data.binary});self.postMessage({ok:true});}else{const r=occt.ReadStepFile(new Uint8Array(e.data.buffer),e.data.params);self.postMessage({ok:true,result:r});}}catch(x){self.postMessage({ok:false,error:String(x.message||x)})}};`;const u=URL.createObjectURL(new Blob([source],{type:'text/javascript'}));try{worker=new Worker(u);await request({kind:'init',binary},[binary]);}catch(e){worker?.terminate();worker=null;throw e}finally{URL.revokeObjectURL(u)}}
  function cancelRead(reason='Conversion STEP ignorée'){if(pendingCancel)pendingCancel(reason);else if(worker){worker.terminate();worker=null;}}
  function request(msg,transfer=[],ms=60000){return new Promise((resolve,reject)=>{const w=worker;if(!w||pendingCancel){reject(Error('Worker OCCT indisponible ou occupé'));return}let timer;const cleanup=()=>{clearTimeout(timer);w.onmessage=null;w.onerror=null;w.onmessageerror=null;pendingCancel=null};const abort=reason=>{cleanup();w.terminate();if(worker===w)worker=null;reject(Error(reason))};pendingCancel=abort;timer=setTimeout(()=>abort('Délai OCCT dépassé'),ms);w.onmessage=e=>{cleanup();e.data.ok?resolve(e.data.result):reject(Error(e.data.error))};w.onerror=e=>abort(e.message||'Worker OCCT indisponible');w.onmessageerror=()=>abort('Réponse OCCT illisible');try{w.postMessage(msg,transfer)}catch(e){abort(e.message||'Envoi OCCT impossible')}})}
  // Render-only copy: avoid the OCCT Flex scanner's long-string limit. Never edit original STEP bytes.
  function prepareStepBytes(input){
    const bytes=new Uint8Array(input), text=new TextDecoder('iso-8859-1').decode(bytes), edits=[], stationRows=[];
    const props=/(?:^|[\r\n])#\d+\s*=\s*DESCRIPTIVE_REPRESENTATION_ITEM\s*\(\s*'(?:[^']|'')*'\s*,\s*('(?:[^']|'')*')\s*\)\s*;/gi;
    const unescapeXml=s=>s.replace(/&(?:lt|gt|amp|quot|apos);/g,x=>({'&lt;':'<','&gt;':'>','&amp;':'&','&quot;':'"','&apos;':"'"})[x]);
    for(const match of text.matchAll(props)){
      const token=match[1], start=token.indexOf('<?xml'), tag='TopSolid.Cam.NC.VerifyExtern.Vericut.AddIn';
      if(start<0||!token.includes('<'+tag+'>')||!token.includes('</'+tag+'>'))continue;
      const xml=token.slice(start,-1).replaceAll("''","'");
      if(xml.length>2000000||/<!DOCTYPE|<!ENTITY/i.test(xml))continue;
      for(const row of xml.matchAll(/<Data>([\s\S]*?)<\/Data>/g)){
        const d=unescapeXml(row[1]).split('\t');
        if(d.length>=6&&['$ToolComponent','$Tool','$WorkStation'].includes(d[0]))stationRows.push(d.slice(0,8));
      }
      if(token.length>16000){const offset=match.index+match[0].indexOf(token);edits.push([offset,offset+token.length,"'TSM: Vericut metadata retained in original STEP; omitted from render copy'"]);}
    }
    // The STEP product name is sometimes just "3". Restore the explicit native
    // product label only for names also published as turret ToolComponent metadata.
    const holderNames=new Set(stationRows.filter(r=>r[0]==='$ToolComponent').map(r=>/^T\d+ - (.+)@\d+$/.exec(r[3])?.[1]).filter(Boolean));
    for(const m of text.matchAll(/(?:^|[\r\n])#\d+\s*=\s*PRODUCT\s*\(\s*'([^'\r\n]+)'\s*,\s*'(\d+)'\s*,\s*'([^'\r\n]+)'/gi)){
      if(m[1]!==m[3]||!holderNames.has(m[1])||!(/^[\x20-\x7e]+$/.test(m[1])))continue;
      const needle="'"+m[2]+"'",offset=m.index+m[0].indexOf(needle,m[0].indexOf("'"+m[1]+"'")+m[1].length+2);
      edits.push([offset,offset+needle.length,"'"+m[1]+"'"]);
    }
    if(!edits.length)return {buffer:bytes,stationRows,edits:0};
    edits.sort((a,b)=>a[0]-b[0]);const enc=new TextEncoder(), chunks=[];let pos=0,n=0;
    for(const [a,b,replacement] of edits){if(a<pos||b<a||b>bytes.length)throw Error('Overlapping STEP metadata edits');const first=bytes.subarray(pos,a),second=enc.encode(replacement);chunks.push(first,second);n+=first.length+second.length;pos=b;}
    chunks.push(bytes.subarray(pos));n+=bytes.length-pos;const copy=new Uint8Array(n);let cursor=0;for(const c of chunks){copy.set(c,cursor);cursor+=c.length;}
    return {buffer:copy,stationRows,edits:edits.length};
  }
  function combineStation(holder,tools,engine){
    const parts=[{mesh:holder,m:null},...tools], v=[],n=[],f=[],ranges=[],edge_positions=[],edge_ranges=[];let colored=0;
    for(const [partIndex,{mesh,m,asset}] of parts.entries()){
      if(!mesh.n||mesh.n.length!==mesh.v.length||m&&!engine.valid(m))throw Error('Invalid station geometry');
      if(v.length+mesh.v.length>LIMIT*3||f.length+mesh.f.length>LIMIT)throw Error('Station mesh limit');
      const base=v.length/3,start=f.length;
      for(let i=0;i<mesh.v.length;i+=3){const p=mesh.v.subarray(i,i+3),normal=mesh.n.subarray(i,i+3);const q=m?engine.apply(m,p):p;const d=m?[0,1,2].map(j=>m[j*4]*normal[0]+m[j*4+1]*normal[1]+m[j*4+2]*normal[2]):normal;v.push(...q);n.push(...d);}
      for(const x of mesh.f)f.push(base+x);for(const r of mesh.ranges)ranges.push({...r,start:start+r.start,component:'station-'+partIndex,componentLabel:partIndex===0?'Bloc machine':'Outil monté '+partIndex+' (P non attribué)',tool_asset:partIndex?asset||null:null,tool_assets:partIndex?asset?[asset]:[]:tools.flatMap(t=>t.asset?[t.asset]:[])});colored+=mesh.colored;const edgeStart=edge_positions.length/3;for(let i=0;i<(mesh.edge_positions||[]).length;i+=3){const p=mesh.edge_positions.slice(i,i+3);edge_positions.push(...(m?engine.apply(m,p):p))}for(const r of mesh.edge_ranges||[])edge_ranges.push({...r,start:edgeStart+r.start,component:'station-'+partIndex});
    }
    const lo=[Infinity,Infinity,Infinity],hi=[-Infinity,-Infinity,-Infinity];for(let i=0;i<v.length;i++){lo[i%3]=Math.min(lo[i%3],v[i]);hi[i%3]=Math.max(hi[i%3],v[i]);}
    return {v:new Float32Array(v),n:new Float32Array(n),f:new Uint32Array(f),ranges,edge_positions,edge_ranges,bounds:[lo,hi],triangles:f.length/3,colored};
  }
  // Candidate station-level view only. Native XML identifies the station and holder type;
  // component placement must be uniquely compatible with ALL native tool origins. No P1/P2 assignment.
  function buildStationPreviews(data,active,engine){
    const evidence=data.mounting, out=[], envs=data.entries.filter(e=>e.group==='Environment');
    if(evidence?.cam_document_id!==data.cam_document_id||envs.length!==1)return out;
    const env=active.get(envs[0].id),rows=env?.stationRows||[],components=env?.components||[];
    if(!rows.length||!components.length)return out;
    const specs=rows.filter(r=>r[0]==='$ToolComponent');
    for(const spec of specs){
      const station=/^T(\d+) - /.exec(spec[1])?.[1], holder=/^T(\d+) - (.+)@(\d+)$/.exec(spec[3]),rowId=String(spec[5]??'').trim();
      // The Vericut row ID is a foreign key, not the logical T number (e.g. T101 may have row 1).
      // Join by the explicit XML foreign key and verify the full station label independently.
      if(!station||!holder||holder[1]!==station||!/^\d+$/.test(rowId)||specs.filter(x=>String(x[5]??'').trim()===rowId).length!==1)continue;
      const stationRows=rows.filter(r=>r[0]==='$WorkStation'&&String(r[5]??'').trim()===rowId);
      if(stationRows.length!==1||stationRows[0][1]!=='T'+station||rows.filter(r=>r[0]==='$WorkStation'&&r[1]==='T'+station).length!==1)continue;
      const native=evidence.tools.filter(t=>/^T(\d+)(?:-P\d+)?$/.exec(t.logical_position)?.[1]===station&&t.role==='turret');
      const xmlTools=rows.filter(r=>r[0]==='$Tool'&&String(r[5]??'').trim()===rowId);
      if(!native.length||native.length!==xmlTools.length||native.length>4)continue;
      const sourceIds=[...new Set(native.map(t=>t.source_document_id))];if(sourceIds.some(x=>!x))continue;
      const tools=[],assets=[];let fail=false;
      for(const source of sourceIds){
        const instances=native.filter(t=>t.source_document_id===source);
        if(evidence.tools.some(t=>t.source_document_id===source&&!instances.includes(t))){fail=true;break;}
        const es=instances.map(t=>data.entries.filter(e=>e.group==='Tools'&&e.native_element_id===t.element_id&&e.source_document_id===source));
        if(es.some(a=>a.length!==1)){fail=true;break;}
        const list=es.map(a=>a[0]),toolName=e=>e.label.includes(' | ')?e.label.split(' | ').slice(1).join(' | '):e.label,name=toolName(list[0]),mesh=active.get(list[0].id);
        if(!name||!mesh||list.some(e=>toolName(e)!==name||e.step!==list[0].step)||xmlTools.filter(r=>r[1]==='T'+station+'_'+name).length!==instances.length){fail=true;break;}
        const occ=evidence.occurrences.filter(o=>o.native_key?.startsWith(data.cam_document_id+'#')&&o.definition_key?.startsWith(source+'#')&&o.source_key===o.definition_key&&o.name?.replace(/\s+<\d+>$/,'')===name&&o.parent_key?.startsWith(data.cam_document_id+'#')&&engine.valid(o.definition_transform)&&engine.valid(o.source_transform)&&o.definition_transform.every((x,i)=>Math.abs(x-o.source_transform[i])<1e-6));
        if(occ.length!==instances.length||new Set(occ.map(o=>o.parent_key)).size!==occ.length||new Set(occ.map(o=>JSON.stringify(o.definition_transform))).size!==occ.length){fail=true;break;}
        for(const o of occ)tools.push({mesh,m:o.definition_transform,occurrence:o.native_key,asset:list.length===1?list[0].id:null});assets.push(...list.map(e=>e.id));
      }
      if(fail||tools.length!==native.length)continue;
      const candidates=components.filter(c=>(c.name===holder[2]||(c.source_names||[]).includes(holder[2]))&&c.mesh?.n&&tools.every(t=>{const p=engine.apply(t.m,[0,0,0]);if(!p.every((x,i)=>x>=c.mesh.bounds[0][i]-5&&x<=c.mesh.bounds[1][i]+5))return false;const lo=[Infinity,Infinity,Infinity],hi=[-Infinity,-Infinity,-Infinity];for(let i=0;i<t.mesh.v.length;i+=3){const q=engine.apply(t.m,t.mesh.v.subarray(i,i+3));for(let j=0;j<3;j++){lo[j]=Math.min(lo[j],q[j]);hi[j]=Math.max(hi[j],q[j]);}}return lo.every((x,j)=>Math.min(hi[j],c.mesh.bounds[1][j])-Math.max(x,c.mesh.bounds[0][j])>1);}));
      if(candidates.length!==1)continue;
      try{const mesh=combineStation(candidates[0].mesh,tools,engine);for(const r of mesh.ranges)if(!r.tool_asset)r.tool_assets=[...assets];out.push({station:'T'+station,holderName:holder[2],nativeHolderId:holder[3],assets,slots:tools.map((t,i)=>({component:"station-"+(i+1),asset:t.asset,source_to_cam:[...t.m]})),occurrences:tools.map(t=>t.occurrence),componentPath:candidates[0].path,mesh,status:'station_geometric_candidate'});}catch(e){continue;}
    }
    // A STEP occurrence must never be assigned to two different stations.
    return out.filter(x=>out.filter(y=>JSON.stringify(y.componentPath)===JSON.stringify(x.componentPath)).length===1);
  }

  // Recover XCAF colors lost for multiple solids in one product. Geometry is
  // retained from the original read; isolated reads supply colors only after
  // exact position/index equality and a unique mesh match.
  function solidColorCopies(input,limit=16){
    const bytes=new Uint8Array(input),text=new TextDecoder('iso-8859-1').decode(bytes),solids=new Set([...text.matchAll(/#(\d+)\s*=\s*(?:MANIFOLD_SOLID_BREP|BREP_WITH_VOIDS)\s*\(/gi)].map(m=>m[1])),copies=[];
    const re=/(#\d+\s*=\s*ADVANCED_BREP_SHAPE_REPRESENTATION\s*\(\s*'(?:[^']|'')*'\s*,\s*\()((?:\s*#\d+\s*,?)+)(\)\s*,\s*#\d+\s*\)\s*;)/gi;
    for(const m of text.matchAll(re)){const ids=[...m[2].matchAll(/#(\d+)/g)].map(x=>x[1]);if(ids.length<2||new Set(ids).size!==ids.length||!ids.every(id=>solids.has(id)))continue;for(const id of ids){if(copies.length>=limit)return copies;const start=m.index+m[1].length,end=start+m[2].length,replacement=new TextEncoder().encode('#'+id),copy=new Uint8Array(bytes.length-(end-start)+replacement.length);copy.set(bytes.subarray(0,start));copy.set(replacement,start);copy.set(bytes.subarray(end),start+replacement.length);copies.push({solid:id,buffer:copy})}}
    return copies;
  }
  function sameStepMesh(a,b){const ap=a?.attributes?.position?.array,bp=b?.attributes?.position?.array,ai=a?.index?.array,bi=b?.index?.array;return ap?.length>0&&ap.length===bp?.length&&ai?.length>0&&ai.length===bi?.length&&ap.every((v,i)=>v===bp[i])&&ai.every((v,i)=>v===bi[i])}
  async function recoverStepColors(result,prepared,read,options={}){
    const missing=(result.meshes||[]).filter(m=>!color(m.color));if(!missing.length)return result;
    const report={reads:0,recovered:0,errors:[]};result.colorRecovery=report;
    for(const copy of solidColorCopies(prepared.buffer,options.limit??16)){
      if(options.continue&&!options.continue()){report.incomplete=true;break;}
      try{report.reads++;const isolated=await read(copy.buffer);if(!isolated?.success)throw Error('Isolated solid color read failed');for(const candidate of isolated.meshes||[]){if(!color(candidate.color))continue;const matches=(result.meshes||[]).filter(m=>sameStepMesh(m,candidate));if(matches.length!==1)continue;const m=matches[0];if(color(m.color))continue;m.color=[...candidate.color];if(!m.name&&candidate.name)m.name=candidate.name;report.recovered++}}
      catch(err){report.errors.push(String(err.message||err))}
      if(missing.every(m=>color(m.color)))break;
    }
    if(options.limit!==undefined&&report.reads>=options.limit&&missing.some(m=>!color(m.color)))report.incomplete=true;
    if(report.errors.length)report.incomplete=true;
    return result;
  }

  function convertedStep(result,prepared,ref,split=false){const full=convert(result,ref);full.stationRows=prepared.stationRows;full.metadataEdits=prepared.edits;if(split){let node=result.root,path=[];while(node?.children?.length===1&&!node.meshes?.length){node=node.children[0];path.push(0)}const collect=n=>[...(n.meshes||[]),...(n.children||[]).flatMap(collect)];const children=node?.children||[];if(children.length>1&&children.length<=64&&!node.meshes?.length){const groups=children.map((n,i)=>({name:n.name||'Composant',path:[...path,i],indices:collect(n)}));const flat=groups.flatMap(g=>g.indices);if(flat.length===result.meshes.length&&new Set(flat).size===flat.length&&flat.every(i=>Number.isInteger(i)&&i>=0&&i<result.meshes.length))full.components=groups.map(g=>({...g,mesh:convert({success:true,meshes:g.indices.map(i=>result.meshes[i])},null)}));}}return full}
  async function read(file,ref,split=false,progress=()=>{}){if(!worker)throw Error('Charger OCCT JS et WASM');const prepared=prepareStepBytes(await file.arrayBuffer()),buffer=prepared.buffer.slice().buffer;progress('Maillage OCCT');const result=await request({kind:'read',buffer,params},[buffer]);const deadline=Date.now()+20000;let count=0;await recoverStepColors(result,prepared,async bytes=>{const buffer=bytes.buffer;progress('Couleurs STEP '+(++count));return request({kind:'read',buffer,params},[buffer],Math.max(1,deadline-Date.now()))},{limit:4,continue:()=>!!worker&&Date.now()<deadline});const mesh=convertedStep(result,prepared,ref,split);mesh.colorRecovery=result.colorRecovery;if(mesh.colorRecovery?.incomplete)progress('Couleurs partielles · géométrie conservée');return mesh}
  /* Documentary mesh cut, not a B-Rep section. Original STEP is never modified. */
  function clipMesh(m,axis,at,positive=true){
    if(!m?.n||![0,1,2].includes(axis)||!Number.isFinite(at))throw Error('Plan de coupe invalide');
    const v=[],n=[],f=[],ranges=[],vertices=new Map(),intersections=new Map(),lo=[Infinity,Infinity,Infinity],hi=[-Infinity,-Infinity,-Infinity],sign=positive?1:-1;let colored=0;
    function add(p,q){const id=v.length/3,mag=Math.hypot(...q)||1;for(let j=0;j<3;j++){v.push(p[j]);n.push(q[j]/mag);lo[j]=Math.min(lo[j],p[j]);hi[j]=Math.max(hi[j],p[j])}return id}
    const distance=i=>sign*(m.v[3*i+axis]-at),vertex=i=>{if(!vertices.has(i))vertices.set(i,add(m.v.subarray(i*3,i*3+3),m.n.subarray(i*3,i*3+3)));return vertices.get(i)};
    function cross(a,b,da,db){if(Math.abs(da)<1e-10)return vertex(a);if(Math.abs(db)<1e-10)return vertex(b);const key=a<b?a+':'+b:b+':'+a;if(intersections.has(key))return intersections.get(key);const t=da/(da-db),p=[],q=[];for(let j=0;j<3;j++){p.push(m.v[a*3+j]+t*(m.v[b*3+j]-m.v[a*3+j]));q.push(m.n[a*3+j]+t*(m.n[b*3+j]-m.n[a*3+j]))}p[axis]=at;const id=add(p,q);intersections.set(key,id);return id}
    for(const range of m.ranges){const start=f.length;for(let i=range.start;i<range.start+range.length;i+=3){const ids=[m.f[i],m.f[i+1],m.f[i+2]],ds=ids.map(distance);if(ds.every(d=>d<0))continue;const poly=[];for(let j=0;j<3;j++){const k=(j+1)%3,a=ids[j],b=ids[k],da=ds[j],db=ds[k];if(da>=0)poly.push(vertex(a));if((da>=0)!==(db>=0))poly.push(cross(a,b,da,db))}const clean=poly.filter((x,j)=>j===0||x!==poly[j-1]);if(clean.length>1&&clean[0]===clean.at(-1))clean.pop();for(let j=1;j+1<clean.length;j++){const a=clean[0],b=clean[j],c=clean[j+1];if(a!==b&&b!==c&&c!==a)f.push(a,b,c)}}if(f.length>start){ranges.push({...range,start,length:f.length-start});if(range.native)colored+=(f.length-start)/3}}
    if(!f.length)return null;return {v:new Float32Array(v),n:new Float32Array(n),f:new Uint32Array(f),ranges,bounds:[lo,hi],triangles:f.length/3,colored,...clipCadEdges(m,axis,at,positive)};
  }
  function cadEdgePositions(m,ranges=m.ranges,includeGhost=false){const visible=new Set(ranges.filter(r=>includeGhost?(r.opacity??1)>0:(r.opacity??1)>=.5).map(r=>r.component));const points=[];for(const r of m.edge_ranges||[])if(visible.has(r.component))for(let i=r.start*3;i<(r.start+r.length)*3;i++)points.push(m.edge_positions[i]);return new Float32Array(points)}
  function clipCadEdges(m,axis,at,positive=true){const points=[],ranges=[],sign=positive?1:-1;for(const r of m.edge_ranges||[]){const start=points.length/3;for(let i=r.start*3;i<(r.start+r.length)*3;i+=6){let a=m.edge_positions.slice(i,i+3),b=m.edge_positions.slice(i+3,i+6),da=sign*(a[axis]-at),db=sign*(b[axis]-at);if(da<0&&db<0)continue;if((da>=0)!==(db>=0)){const t=da/(da-db),p=a.map((x,j)=>x+t*(b[j]-x));if(da<0)a=p;else b=p}points.push(...a,...b)}if(points.length/3>start)ranges.push({...r,start,length:points.length/3-start})}return {edge_positions:points,edge_ranges:ranges,render_backend:m.render_backend}}
  function outlineIndices(f,ranges,includeGhost=false){const solid=ranges.filter(a=>includeGhost?(a.opacity??1)>0:(a.opacity??1)>=.5);const out=new Uint32Array(solid.reduce((n,a)=>n+a.length,0));let at=0;for(const a of solid){out.set(f.subarray(a.start,a.start+a.length),at);at+=a.length}return out}
  function finishPreset(options={}){const presets={technical:[.08,.82,.55,1],matte:[.45,.65,.85,1],studio:[1,.26,1.25,1],polished:[1,.12,1.35,1]};const p=presets[options.finish]||presets.matte;const clamp=(v,d,min,max)=>Number.isFinite(v)?Math.max(min,Math.min(max,v)):d;return {metalness:clamp(options.metalness,p[0],0,1),roughness:clamp(options.roughness,p[1],.05,1),envMapIntensity:p[2],exposure:clamp(options.exposure,p[3],.3,2)}}
  let lastKey=null;function draw(g,w,h,v,f,r,center,span,z,pan,ranges,step,keyId,options={}){if(!renderer)throw Error('Three.js non chargé');if(renderer.getContext().isContextLost())throw Error('Contexte WebGL perdu');const mapped=ranges.map(a=>({start:a.start,length:a.length,color:a.o.color,opacity:a.o.opacity,component:a.component}));const use=step?{...step,ranges:mapped.length&&mapped.reduce((n,a)=>n+a.length,0)===step.f.length?mapped:step.ranges}:{v,f,n:null,ranges:mapped};const finish=finishPreset(options);renderer.toneMappingExposure=finish.exposure;const signature=JSON.stringify([use.ranges,finish.metalness,finish.roughness,finish.envMapIntensity,options.ghostEdges===true]);if(lastKey?.id!==keyId||lastKey?.data!==(step||v)||lastKey?.signature!==signature){for(const ch of [...model.children]){model.remove(ch);ch.geometry.dispose();for(const m of (Array.isArray(ch.material)?ch.material:[ch.material]))m.dispose()}const geo=new T.BufferGeometry();geo.setAttribute('position',new T.BufferAttribute(use.v,3));geo.setIndex(new T.BufferAttribute(use.f,1));if(use.n)geo.setAttribute('normal',new T.BufferAttribute(use.n,3));else geo.computeVertexNormals();const mats=use.ranges.map(a=>new T.MeshPhysicalMaterial({color:a.color,metalness:finish.metalness,roughness:finish.roughness,envMapIntensity:finish.envMapIntensity,side:T.DoubleSide,transparent:(a.opacity??1)<1,opacity:a.opacity??1,depthWrite:(a.opacity??1)>=1,polygonOffset:true,polygonOffsetFactor:1,polygonOffsetUnits:1}));use.ranges.forEach((a,i)=>geo.addGroup(a.start,a.length,i));const mesh=new T.Mesh(geo,mats);mesh.castShadow=true;mesh.receiveShadow=false;model.add(mesh);lastKey={id:keyId,data:step||v,signature};}
    const mesh=model.children.find(ch=>ch.isMesh);let outline=model.children.find(ch=>ch.userData.workshopEdges);if(options.edges===true&&!outline&&mesh){const points=cadEdgePositions(use,use.ranges,options.ghostEdges===true);if(points.length){const edges=new T.BufferGeometry();edges.setAttribute('position',new T.BufferAttribute(points,3));outline=new T.LineSegments(edges,new T.LineBasicMaterial({color:0x30363c,transparent:true,opacity:.65}));outline.userData.workshopEdges=true;model.add(outline);}}if(outline)outline.visible=options.edges===true;renderer.shadowMap.enabled=options.shadows!==false;key.castShadow=options.shadows!==false;ground.visible=options.shadows!==false;
    const box=new T.Box3().setFromObject(model),s=Math.max(span,1),mid=box.getCenter(new T.Vector3()),toWorld=(x,y,z)=>new T.Vector3(x,z,-y),right=toWorld(r[0],r[3],r[6]),up=toWorld(r[1],r[4],r[7]),toward=toWorld(r[2],r[5],r[8]),sc=1.05*Math.min(w,h)*z/span,target=toWorld(...center).addScaledVector(right,-pan[0]/sc).addScaledVector(up,pan[1]/sc);cam.position.copy(target).addScaledVector(toward,s*4);cam.up.copy(up);cam.lookAt(target);cam.left=-w/(2*sc);cam.right=w/(2*sc);cam.top=h/(2*sc);cam.bottom=-h/(2*sc);cam.near=s/1000;cam.far=s*12;cam.updateProjectionMatrix();
    key.position.copy(mid).add(new T.Vector3(s*1.4,s*3.6,s*1.6));key.target.position.copy(mid);const sh=key.shadow.camera;sh.left=sh.bottom=-s*2.2;sh.right=sh.top=s*2.2;sh.near=s*.5;sh.far=s*8;sh.updateProjectionMatrix();fill.position.copy(mid).add(new T.Vector3(-s*2.5,s*1.2,-s*1.5));ground.scale.setScalar(s*12);ground.position.set(mid.x,box.min.y-s*.0001,mid.z);renderer.setSize(w,h,false);renderer.render(scene,cam);g.clearRect(0,0,w,h);g.drawImage(renderer.domElement,0,0,w,h);
  }
  return {solidColorCopies,sameStepMesh,recoverStepColors,finishPreset,convert,convertedStep,clipMesh,cadEdgePositions,clipCadEdges,outlineIndices,loadThree,loadOcct,cancelRead,read,draw,params,prepareStepBytes,buildStationPreviews,ready:()=>!!renderer,occtReady:()=>!!worker};
})();
if(typeof module!=='undefined'&&module.exports)module.exports=WorkshopStudio;
