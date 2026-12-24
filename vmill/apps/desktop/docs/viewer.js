import * as THREE from 'three';
import { RoomEnvironment } from 'three/addons/environments/RoomEnvironment.js';
import { freeControls } from './freecontrols.js';

/* Packaged into a classic IIFE by Vite: safe to open locally, no fetch or CDN. */
const documentData = window.__VMILL_DOCUMENT__;
const q = (id) => document.getElementById(id);
const text = (id, value) => {const e=q(id);if(e)e.textContent=String(value??'—');};
const finite = n => typeof n==='number'&&Number.isFinite(n);
const fmt = (v, suffix='') => v===undefined||v===null||v===''?'—':typeof v==='number'?`${v.toLocaleString(undefined,{maximumFractionDigits:3})}${suffix}`:String(v);
const state={operation:null,selected:null,setup:'All',search:'',exploded:false,showPoints:true,visible:{workpiece:true,fixture:true,holder:true,tool:true,machine:true,chuck:true,other:true},camera:'iso'};
const meta=documentData.meta;
text('document-title',meta.title);text('document-ref',meta.reference||'—');text('document-revision',meta.revision||'—');text('document-origin',meta.source||'VMill');text('doc-note',meta.note||'');text('footer-units',meta.units||'mm');
q('print-title').textContent=`${meta.title} · ${meta.reference||'Document'}`;
const children=documentData.parts;const componentById=new Map(children.map(p=>[p.id,p]));
const opById=new Map(documentData.operations.map(p=>[p.id,p]));
const scene=new THREE.Scene();
const host=q('canvas');let renderer,camera,controls,clock=0,raycaster=new THREE.Raycaster(),selectionBox=null,pointObjects=[],mouseDown=null;
const root=new THREE.Group();scene.add(root);const objectById=new Map();const originalMatrices=new Map();
const materials={
 workpiece: new THREE.MeshPhysicalMaterial({color:'#c7cfd5',metalness:.91,roughness:.27,clearcoat:.10,clearcoatRoughness:.35,side:THREE.DoubleSide}),
 tool: new THREE.MeshPhysicalMaterial({color:'#d5b77c',metalness:.86,roughness:.27,clearcoat:.14,side:THREE.DoubleSide}),
 holder: new THREE.MeshStandardMaterial({color:'#4b6477',metalness:.81,roughness:.33,side:THREE.DoubleSide}),
 chuck: new THREE.MeshStandardMaterial({color:'#8093a1',metalness:.92,roughness:.28,side:THREE.DoubleSide}),
 fixture: new THREE.MeshStandardMaterial({color:'#607487',metalness:.72,roughness:.44,side:THREE.DoubleSide}),
 machine:new THREE.MeshStandardMaterial({color:'#3c5164',metalness:.48,roughness:.51,side:THREE.DoubleSide}),
 other: new THREE.MeshStandardMaterial({color:'#95a9b5',metalness:.45,roughness:.48,side:THREE.DoubleSide})
};
function material(category){return materials[category]||materials.other;}
function studioEnvironment(){
 // The same photo-studio light rig used by PartVeo Render, prefiltered for
 // stable reflections on brushed metal, carbide and painted surfaces.
 const pmrem=new THREE.PMREMGenerator(renderer);
 const room=new RoomEnvironment(renderer);
 const result=pmrem.fromScene(room,.04);
 scene.environment=result.texture;
 room.dispose();pmrem.dispose();
}
function makeCyl(radius,length,mat,segments=64){const m=new THREE.Mesh(new THREE.CylinderGeometry(radius,radius,length,segments),mat);m.rotation.x=Math.PI/2;return m;}
function addMesh(parent,mesh,id){mesh.castShadow=true;mesh.receiveShadow=true;mesh.userData.partId=id;parent.add(mesh);return mesh;}
function buildGeometry(part){
 const g=new THREE.Group();const type=part.geometry.type,sz=part.geometry.size||[40,40,40],base=material(part.category),mat=part.color?base.clone():base;if(part.color)mat.color.set(part.color);
 if(type==='mesh'){
  for(const f of part.geometry.faces){
   if(!f.indices.length||!f.positions.length)continue;
   const b=new THREE.BufferGeometry();b.setAttribute('position',new THREE.Float32BufferAttribute(f.positions.flat(),3));b.setIndex(f.indices);if(f.normals?.length===f.positions.length) b.setAttribute('normal',new THREE.Float32BufferAttribute(f.normals.flat(),3));
   else b.computeVertexNormals();
   const faceMat=!part.color&&f.color?mat.clone():mat;if(faceMat!==mat)faceMat.color.set(f.color);
   addMesh(g,new THREE.Mesh(b,faceMat),part.id);
  }
 } else if(type==='box')addMesh(g,new THREE.Mesh(new THREE.BoxGeometry(...sz),mat),part.id);
 else if(type==='cylinder')addMesh(g,makeCyl(sz[0]/2,sz[2],mat),part.id);
 else if(type==='fixture'){
  addMesh(g,makeCyl(sz[0]/2,sz[2],mat),part.id);
  const ring=new THREE.Mesh(new THREE.TorusGeometry(sz[0]*.37,Math.max(1,sz[2]*.08),10,64),material('chuck'));ring.position.z=sz[2]*.47;addMesh(g,ring,part.id);
 }else if(type==='chuck'){
  const r=sz[0]/2,h=sz[2];addMesh(g,makeCyl(r,h,mat),part.id);
  for(let k=0;k<3;k++){
   const angle=k*2*Math.PI/3,rr=r*.53;
   const jaw=new THREE.Mesh(new THREE.BoxGeometry(r*.30,r*.22,h*.44),material('fixture'));
   jaw.position.set(Math.cos(angle)*rr,Math.sin(angle)*rr,h*.48);jaw.rotation.z=angle;addMesh(g,jaw,part.id);
  }
  const disc=makeCyl(r*.89,1.5,material('holder'));disc.position.z=h*.48;addMesh(g,disc,part.id);
 }else if(type==='holder'){
  const b=new THREE.Mesh(new THREE.BoxGeometry(...sz),mat);addMesh(g,b,part.id);
  const nose=new THREE.Mesh(new THREE.BoxGeometry(sz[0]*.23,sz[1]*.70,sz[2]*.72),material('chuck'));nose.position.x=-sz[0]*.44;addMesh(g,nose,part.id);
 }else if(type==='tool'){
  const b=new THREE.Mesh(new THREE.BoxGeometry(...sz),mat);b.rotation.z=Math.PI/5;addMesh(g,b,part.id);
  const edge=new THREE.Mesh(new THREE.ConeGeometry(sz[0]*.52,sz[2]*.37,3),new THREE.MeshStandardMaterial({color:'#e4ddc9',metalness:.80,roughness:.2}));edge.rotation.z=Math.PI/2;edge.position.x=-sz[0]*.5;addMesh(g,edge,part.id);
 }
 return g;
}
function makeModels(){
 for(const p of children){
  const group=buildGeometry(p);
  const m=new THREE.Matrix4().set(...p.matrix);group.matrixAutoUpdate=false;group.matrix.copy(m);group.updateMatrixWorld(true);
  root.add(group);objectById.set(p.id,group);originalMatrices.set(p.id,m.clone());
 }
}
function fitBounds(filterIds=null){
 const b=new THREE.Box3();for(const p of children){if(filterIds&&!filterIds.has(p.id))continue;const obj=objectById.get(p.id);if(!obj||!obj.visible)continue;obj.updateMatrixWorld(true);b.expandByObject(obj);}
 if(b.isEmpty())return new THREE.Box3(new THREE.Vector3(-80,-80,-70),new THREE.Vector3(80,80,120));return b;
}
function resize(){if(!renderer)return;const w=Math.max(50,host.clientWidth),h=Math.max(50,host.clientHeight);renderer.setSize(w,h,false);camera.aspect=w/h;camera.updateProjectionMatrix();}
function frame(parts=null,preserveOrientation=false){if(!camera||!controls)return;const bounds=fitBounds(parts);const target=bounds.getCenter(new THREE.Vector3()),diag=Math.max(bounds.getSize(new THREE.Vector3()).length(),60);
 const dir=preserveOrientation?camera.position.clone().sub(controls.target):state.camera==='front'?new THREE.Vector3(1,-.01,.1):state.camera==='top'?new THREE.Vector3(0,-.00001,1):new THREE.Vector3(1,-1.30,.85);
 if(dir.lengthSq()<1e-10)dir.set(1,-1,.8);
 dir.normalize();camera.position.copy(target).addScaledVector(dir,diag*1.12);
 if(!preserveOrientation)camera.up.set(0,0,1);
 controls.target.copy(target);camera.near=Math.max(.08,diag/5000);camera.far=Math.max(5000,diag*40);camera.updateProjectionMatrix();camera.lookAt(target);camera.updateMatrixWorld(true);
 controls.minDistance=Math.max(.05,diag*.012);controls.maxDistance=diag*20;controls.update();}
function applyExplode(){
 const box=fitBounds();const center=box.getCenter(new THREE.Vector3()),diag=Math.max(30,box.getSize(new THREE.Vector3()).length());
 for(const part of children){const object=objectById.get(part.id),m=originalMatrices.get(part.id).clone();if(state.exploded){const p=new THREE.Vector3().setFromMatrixPosition(m);const dir=p.clone().sub(center);if(dir.length()<.05)dir.set(1,.4,.2);dir.normalize();p.addScaledVector(dir,diag*.10);m.setPosition(p);}object.matrix.copy(m);object.updateMatrixWorld(true);}
 updatePointMarkers();highlight();}
function updateVisibility(){for(const part of children){objectById.get(part.id).visible=!!state.visible[part.category];}highlight();}
function highlight(){
 if(selectionBox){scene.remove(selectionBox);selectionBox.geometry.dispose();selectionBox.material.dispose();selectionBox=null;}
 const target=objectById.get(state.selected);if(target&&target.visible){selectionBox=new THREE.BoxHelper(target,0x83e8f4);selectionBox.material.depthTest=false;scene.add(selectionBox);}
}
function updatePointMarkers(){
 for(const o of pointObjects){scene.remove(o);o.traverse(x=>{x.geometry?.dispose();x.material?.dispose();});}pointObjects=[];
 if(!state.showPoints)return;
 const op=opById.get(state.operation),wanted=op?.controlPoint;
 for(const c of documentData.controlPoints.filter(c=>!wanted||c.id===wanted)){
  const origin=new THREE.Vector3(...c.position),v=new THREE.Vector3(...c.direction).normalize();if(v.length()<.1)v.set(0,0,1);
  const radius=Math.min(8,Math.max(2.5,(c.diameterMm||4)*1.5));const grp=new THREE.Group();
  const a=new THREE.Mesh(new THREE.SphereGeometry(radius,20,12),new THREE.MeshBasicMaterial({color:0x60e7f2,transparent:true,opacity:.87,depthTest:false}));a.position.copy(origin);grp.add(a);
  const arrow=new THREE.ArrowHelper(v,origin,Math.max(18,radius*6),0xf8c07a,7,5);grp.add(arrow);scene.add(grp);pointObjects.push(grp);
 }
}
function selectedOperation(){return opById.get(state.operation)||null;}
function setOperation(id){
 if(id&&!opById.has(id))return;
 state.operation=id;const op=selectedOperation();state.selected=op?.component||state.selected;
 drawOperationList();drawDetails();updatePointMarkers();highlight();
 if(op?.component&&objectById.has(op.component)){
  const obj=objectById.get(op.component);obj.updateWorldMatrix(true,true);const b=new THREE.Box3().setFromObject(obj);const p=b.getCenter(new THREE.Vector3());if(controls){const t=controls.target.clone().lerp(p,.5),delta=t.sub(controls.target);controls.target.add(delta);camera.position.add(delta);camera.lookAt(controls.target);}
 }
}
function drawFilters(){const setups=[...new Set(documentData.operations.map(o=>o.setup||'General'))];const root=q('setup-filters');root.replaceChildren();for(const setup of ['All',...setups]){const b=document.createElement('button');b.textContent=setup;b.className=`filter${state.setup===setup?' active':''}`;b.addEventListener('click',()=>{state.setup=setup;drawFilters();drawOperationList()});root.append(b);}}
function drawOperationList(){
 const root=q('operation-list');root.replaceChildren();let last=null,count=0;
 const all=documentData.operations.filter(o=>(state.setup==='All'||o.setup===state.setup)&&`${o.title} ${o.id} ${o.tool||''}`.toLowerCase().includes(state.search.toLowerCase()));
 for(const op of all){count++;if(op.setup!==last){last=op.setup;const heading=document.createElement('div');heading.className='setup-title';heading.textContent=op.setup||'General';root.append(heading);}
  const b=document.createElement('button');b.className=`operation${op.id===state.operation?' selected':''}`;b.setAttribute('aria-current',op.id===state.operation?'true':'false');
  const num=document.createElement('span');num.className='op-num';num.textContent=String(op.sequence??'–').padStart(2,'0');
  const info=document.createElement('span');info.className='op-info';const title=document.createElement('strong');title.textContent=op.title;
  const sub=document.createElement('small');sub.textContent=`${op.tool||'No tool'} · ${op.method||'Operation'}`;info.append(title,sub);b.append(num,info);b.addEventListener('click',()=>setOperation(op.id));root.append(b);
 }
 if(!count){const empty=document.createElement('p');empty.className='empty-ops';empty.textContent=documentData.operations.length?'No operations match the filter.':'No CAM operations were supplied. This is a machine and geometry review, not a generated machining process.';root.append(empty);}
}
function field(label,value){const row=document.createElement('div');row.className='kv';const a=document.createElement('span');a.textContent=label;const b=document.createElement('b');b.textContent=fmt(value);row.append(a,b);return row;}
function drawDetails(){
 const op=selectedOperation(),part=componentById.get(state.selected);
 text('selected-title',op?.title||part?.name||'Machine overview');text('selected-kind',op?.method||part?.category||'3D documentation');
 text('detail-tool',op?.toolName||part?.name||'No operation selected');text('detail-tool-number',op?.tool||'Component');
 text('detail-point',op?.controlPoint||'—');text('detail-diameter',op?.diameterMm===undefined||op.diameterMm===null?'Not specified':`Ø ${fmt(op.diameterMm)} mm`);
 text('operation-note',op?.note||'Click a component or select an operation to inspect the assembly.');
 const list=q('properties');list.replaceChildren();
 list.append(field('Setup',op?.setup||'—'),field('Sequence',op?.sequence??'—'),field('Speed',op?.speed||'—'),field('Feed',op?.feed||'—'));
 q('tool-panel').hidden=false;
 text('object-caption',part?`${part.category.toUpperCase()} · ${part.id}${part.placeholder?' · illustrative geometry':''}`:'Click geometry to select');
}
function download(uri,filename){const a=document.createElement('a');a.href=uri;a.download=filename;a.click();}
function downloadPNG(){if(!renderer)return;const oldRatio=renderer.getPixelRatio();const w=host.clientWidth,h=host.clientHeight;const target=Math.min(2,4096/Math.max(w,h));try{renderer.setPixelRatio(Math.max(1,target));resize();renderer.render(scene,camera);download(renderer.domElement.toDataURL('image/png'),`${(meta.reference||'vmill').replace(/[^a-z0-9_-]/gi,'_')}-${state.operation||'overview'}.png`);}finally{renderer.setPixelRatio(oldRatio);resize();}}
function csvCell(s){let v=String(s??'');if(/^[=+\-@\t\r]/.test(v))v="'"+v;return '"'+v.replace(/"/g,'""')+'"';}
function downloadCSV(){const rows=[['Setup','Sequence','Operation','Tool','Point','Diameter mm','Speed','Feed','Notes'],...documentData.operations.map(o=>[o.setup,o.sequence,o.title,o.tool,o.controlPoint,o.diameterMm,o.speed,o.feed,o.note])];const csv='\ufeff'+rows.map(row=>row.map(csvCell).join(',')).join('\r\n');download(URL.createObjectURL(new Blob([csv],{type:'text/csv;charset=utf-8'})),`${meta.reference||'vmill'}-operations.csv`);}
function initRenderer(){
 renderer=new THREE.WebGLRenderer({antialias:true,alpha:true,preserveDrawingBuffer:true,powerPreference:'high-performance'});renderer.setPixelRatio(Math.min(window.devicePixelRatio||1,2));renderer.outputColorSpace=THREE.SRGBColorSpace;renderer.toneMapping=THREE.ACESFilmicToneMapping;renderer.toneMappingExposure=1.06;
 renderer.shadowMap.enabled=true;renderer.shadowMap.type=THREE.VSMShadowMap;host.appendChild(renderer.domElement);
 camera=new THREE.PerspectiveCamera(42,1,.1,6000);camera.up.set(0,0,1);
 controls=freeControls(camera,renderer.domElement,{
  pick:(ndc,cam)=>{raycaster.setFromCamera(ndc,cam);const hits=raycaster.intersectObjects([...objectById.values()].filter(o=>o.visible),true);return hits.length?hits[0].point.clone():null;},
  onRotate:()=>{state.camera='free';for(const k of ['iso','front','top'])q('camera-'+k).classList.remove('active');}
 });
 controls.minDistance=.2;controls.maxDistance=20000;
 studioEnvironment();scene.add(new THREE.AmbientLight(0xc8e1ff,.32));const key=new THREE.DirectionalLight(0xfff6ec,2.2);key.position.set(170,-130,250);key.castShadow=true;key.shadow.mapSize.set(2048,2048);key.shadow.camera.left=-500;key.shadow.camera.right=500;key.shadow.camera.top=500;key.shadow.camera.bottom=-500;key.shadow.camera.near=5;key.shadow.camera.far=1500;key.shadow.bias=-.00035;key.shadow.normalBias=.02;key.shadow.radius=14;key.shadow.blurSamples=20;scene.add(key);
 const fill=new THREE.DirectionalLight(0xc3e6ff,.7);fill.position.set(-180,220,150);scene.add(fill);const rim=new THREE.DirectionalLight(0xffe7c4,.45);rim.position.set(30,130,220);scene.add(rim);
 makeModels();const bounds=fitBounds(),floorZ=bounds.min.z-2;const floor=new THREE.Mesh(new THREE.PlaneGeometry(2000,2000),new THREE.ShadowMaterial({opacity:.22}));floor.position.z=floorZ;floor.receiveShadow=true;scene.add(floor);
 frame();resize();new ResizeObserver(resize).observe(host);
 renderer.domElement.addEventListener('dblclick',e=>{e.preventDefault();frame(null,true);});
 renderer.domElement.addEventListener('pointerdown',e=>{mouseDown={x:e.clientX,y:e.clientY}});
 renderer.domElement.addEventListener('pointerup',e=>{
  if(!mouseDown||Math.hypot(e.clientX-mouseDown.x,e.clientY-mouseDown.y)>5){mouseDown=null;return;}mouseDown=null;
  const r=renderer.domElement.getBoundingClientRect();const pt=new THREE.Vector2((e.clientX-r.left)/r.width*2-1,-((e.clientY-r.top)/r.height*2-1));raycaster.setFromCamera(pt,camera);
  const hits=raycaster.intersectObjects([...objectById.values()],true);const partId=hits.find(h=>h.object.userData.partId)?.object.userData.partId;
  if(partId){state.selected=partId;state.operation=null;drawOperationList();drawDetails();updatePointMarkers();highlight();}
 });
 function loop(){requestAnimationFrame(loop);clock++;controls.update();selectionBox?.update();renderer.render(scene,camera)}loop();
}
q('search').addEventListener('input',e=>{state.search=e.target.value.trim();drawOperationList()});
for(const v of ['iso','front','top'])q('camera-'+v).addEventListener('click',()=>{state.camera=v;for(const k of ['iso','front','top'])q('camera-'+k).classList.toggle('active',k===v);frame()});
q('camera-fit').addEventListener('click',()=>frame(null,true));
q('toggle-explode').addEventListener('click',()=>{state.exploded=!state.exploded;q('toggle-explode').classList.toggle('active',state.exploded);applyExplode()});
q('toggle-points').addEventListener('change',e=>{state.showPoints=e.target.checked;updatePointMarkers()});
for(const c of Object.keys(state.visible)){const box=q('layer-'+c);if(box)box.addEventListener('change',e=>{state.visible[c]=e.target.checked;updateVisibility()})}
q('btn-png').addEventListener('click',downloadPNG);q('btn-csv').addEventListener('click',downloadCSV);q('btn-print').addEventListener('click',()=>{renderer?.render(scene,camera);window.print()});
window.addEventListener('keydown',e=>{if(/INPUT|TEXTAREA|SELECT/.test(document.activeElement?.tagName||''))return;if(e.key==='f')frame();if(e.key==='ArrowRight'||e.key==='ArrowLeft'){if(!documentData.operations.length)return;const i=documentData.operations.findIndex(o=>o.id===state.operation);const n=(i+(e.key==='ArrowRight'?1:-1)+documentData.operations.length)%documentData.operations.length;setOperation(documentData.operations[n].id);}});
try{if(!documentData.parts.length)q('no-geometry').classList.add('show');else initRenderer();drawFilters();drawOperationList();if(documentData.operations.length)setOperation(documentData.operations[0].id);else drawDetails();}
catch(err){const el=q('error');el.style.display='block';el.textContent=`3D viewer could not start: ${err.message||err}`;console.error(err)}
