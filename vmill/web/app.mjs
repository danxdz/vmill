import {createLathe,getComponent,getPose,setMount,pt,add,sub,mul,jog,setAngle,setTurretTilt,setStationCount,indexTurret,setStationType,validate,parseNC,stationAngle} from './core.mjs';
import {LatheRenderer,CanvasLatheRenderer} from './render.mjs';
import {modules,machineModule,ncModule,displayAssets} from './modules/services.mjs';
import {validateVmesh} from './modules/geometry-vmesh.mjs';
const $=id=>document.getElementById(id);
const esc=s=>String(s??'').replace(/[&<>"']/g,ch=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[ch]));
const f=n=>Number(n).toFixed(3);
const NC=`%\nO0001 (VISUAL MOTION ONLY)\nG21 G90\nG0 X60 Z80\nG1 Z10 F240\nG1 X35 F160\nG1 Z-45 F190\nG0 X90\nG0 Z95\nM30\n%`;
const past=[],future=[];
function remember(before){past.push(structuredClone(before));if(past.length>60)past.shift();future.length=0;syncUndo();}
function syncUndo(){const a=$('btnUndo'),b=$('btnRedo');if(a)a.disabled=!past.length;if(b)b.disabled=!future.length;}
function swapMachine(next){machine=next;stopPlay();program=null;currentPath=[];progress=0;drawTree();jogUI();inspector();updateReadout();$('seek').value='0';$('timeLabel').textContent='0 / 0 moves';}
let machine=machineModule.create(),selected='turretDisk',meshAssets={},renderer,program=null,progress=0,playing=false,last=0,lastDraw=0,currentPath=[],mouse=null,toastExpiry=0,mountMode=false;const factoryMachine=machineModule.create();
function toast(msg,error=false){const t=$('toast');t.textContent=msg;t.className='toast show'+(error?' error':'');toastExpiry=performance.now()+2300;}
function download(name,text){const u=URL.createObjectURL(new Blob([text],{type:'application/json'}));const a=document.createElement('a');a.href=u;a.download=name;a.click();setTimeout(()=>URL.revokeObjectURL(u),1000);}
function selectedComponent(){return selected.startsWith('station')?getComponent(machine,'turretDisk'):getComponent(machine,selected);}
function sel(id){selected=id;drawTree();inspector();}
const overview=[['base','▤',0],['slant','◩',0],['headstock','▥',0],['chuck','◉',1],['stock','◌',1],['saddle','↔',0],['cross','⇅',1],['turretBase','▰',1],['turretDisk','◉',2]];
function drawTree(){const tree=$('tree');let h='',group='';for(const [id,icon,depth] of overview){const next=['base','slant'].includes(id)?'FRAME':['headstock','chuck','stock'].includes(id)?'SPINDLE & STOCK':'SLIDES & TURRET';if(next!==group){group=next;h+=`<div class="treeGroupLabel">${group}</div>`;}const c=getComponent(machine,id);h+=`<button data-object="${id}" class="${selected===id?'selected':''}" style="padding-left:${9+depth*11}px"><span class="ico">${icon}</span>${esc(c.name)}${id==='saddle'?'<small>Z</small>':id==='cross'?'<small>X Ø</small>':id==='turretDisk'?`<small>T${String(machine.turret.activeStation).padStart(2,'0')}</small>`:''}</button>`;}tree.innerHTML=h;for(const b of tree.querySelectorAll('[data-object]'))b.onclick=()=>sel(b.dataset.object);}
function jogUI(){const root=$('jog');root.innerHTML=['Z','X'].map(letter=>`<div class="jogAxis"><div class="jogLabel"><span>${letter}${letter==='X'?' <small style="font-size:10px;font-weight:normal;color:#88a3b0">Ø</small>':''}</span><output id="out${letter}">${f(machine.axes[letter].value)}</output></div><div class="jogButtons">${[-10,-1,1,10].map(n=>`<button data-axis="${letter}" data-delta="${n}">${n>0?'+':''}${n}</button>`).join('')}</div></div>`).join('');for(const b of root.querySelectorAll('[data-axis]'))b.onclick=()=>{stopPlay();try{const before=structuredClone(machine);machineModule.jog(machine,b.dataset.axis,Number(b.dataset.delta));remember(before);updateReadout();}catch(e){toast(e.message,true)}};}
function updateReadout(){for(const letter of ['X','Z']){const out=$('out'+letter);if(out)out.textContent=f(machine.axes[letter].value);}const t=machine.turret;$('readout').textContent=`X Ø ${f(machine.axes.X.value)}\nZ   ${f(machine.axes.Z.value)}\nT${String(t.activeStation).padStart(2,'0')} / ${t.stationCount}`;}
function section(title,body){return `<section class="propertySection"><h3>${title}</h3>${body}</section>`;}
function field(label,value,id,{min,max,step,unit='',type='number',disabled=false}={}){return `<div class="field"><label>${label}<small>${unit}</small></label><input data-edit="${id}" type="${type}" value="${esc(value)}" ${min===undefined?'':`min="${min}"`} ${max===undefined?'':`max="${max}"`} ${step===undefined?'':`step="${step}"`}${disabled?' disabled':''}/></div>`;}
function number2(labelA,idA,valueA,labelB,idB,valueB,opts){return `<div class="miniGrid">${field(labelA,valueA,idA,opts)}${field(labelB,valueB,idB,opts)}</div>`;}
function inspector(){const root=$('properties');let html='';let tag='OBJECT';const c=selectedComponent();if(selected==='base'||selected==='slant'){
 tag='MACHINE';html+=section('Machine geometry',field('Bed inclination',machine.bedAngle,'bedAngle',{min:20,max:65,step:1,unit:'degrees'})+'<p class="info">The X slide follows this plane. Its 0.5 mm physical travel per 1 mm programmed X is preserved.</p>'+field('Machine name',machine.name,'machineName',{type:'text'}));
 html+=section('Coordinate convention','<p class="info"><b>Z</b>: horizontal spindle axis<br/><b>X</b>: 45° radial slide, diameter programmed<br/>The turret index is independent of G-code X/Z.</p>');
 }else if(selected==='saddle'||selected==='cross'){
 tag='LINEAR AXIS';const letter=selected==='saddle'?'Z':'X',a=machine.axes[letter];
 html+=section(`${letter}-axis travel`,field('Current NC position',a.value,'axisValue',{min:a.min,max:a.max,step:1,unit:'mm'})+number2('Travel minimum','axisMin',a.min,'Travel maximum','axisMax',a.max,{step:1,unit:'mm'})+'<p class="info">'+(letter==='X'?'The cross-slide travels physically along the inclined bed. X is diameter programmed.':'Z moves parallel to the spindle centerline.')+'</p>');
 html+=section('Kinematics',`<p class="info">Axis direction (world): <b>${letter==='Z'?'[1, 0, 0]':`[0, ${Math.cos(machine.bedAngle*Math.PI/180).toFixed(3)}, ${Math.sin(machine.bedAngle*Math.PI/180).toFixed(3)}]`}</b></p>`);
 }else if(['turretDisk','turretFrame','turretBase'].includes(selected)){
 tag='TURRET';const t=machine.turret;html+=section('Turret configuration',field('Turret head inclination',machine.turretTilt,'turretTilt',{min:0,max:180,step:5,unit:'degrees'})+`<div class="field"><label>Station count</label><select id="stationCount">${[6,8,10,12].map(n=>`<option value="${n}" ${n===t.stationCount?'selected':''}>${n} stations</option>`).join('')}</select></div><div class="field"><label>Active station</label><div class="stationGrid">${t.stations.map(s=>`<button class="${s.number===t.activeStation?'on':''}" data-index="${s.number}" title="Station ${s.number} (${s.type})">${s.number}</button>`).join('')}</div></div><div class="miniGrid"><button id="prevStation">◂ Previous</button><button id="nextStation">Next ▸</button></div>`);
 const active=t.stations[t.activeStation-1];html+=section(`Station ${active.number.toString().padStart(2,'0')} · Placeholder`,`<div class="field"><label>Assigned visual type</label><select id="stationType">${['empty','od','id','groove','drill'].map(x=>`<option ${active.type===x?'selected':''} value="${x}">${x==='id'?'ID boring':x==='od'?'OD turning':x==='empty'?'Empty':x.charAt(0).toUpperCase()+x.slice(1)}</option>`).join('')}</select></div><p class="info">No tool cutting geometry, offsets or compensation yet. The indexing angle and station references are editable machine data.</p>`);
 }else if(selected.startsWith('station')){
 tag='STATION';html+=section('Station',`<p class="info">Edit station assignments from the <b>Indexed turret</b> object.</p><button id="goTurret">Open turret configuration</button>`);
 }else{
 tag='COMPONENT';html+=section('Component',`<div class="field"><label>Name</label><input id="componentName" value="${esc(c.name)}"/></div><p class="info">Parent: ${esc(c.parent||'Machine origin')}<br/>Geometry: ${esc(c.geom?.type)}. Machine reference coordinates are in millimetres.</p>`);
 if(['headstock','spindle','stock','turretBase'].includes(selected))html+=section('Geometry attachment',`<p class="info">Replace this schematic object with a converted STEP mesh (<b>.vmesh.json</b>). Exact STEP B-rep is not interpreted by the browser.</p><button id="replaceMesh">Import converted STEP mesh</button>${selected==='stock'?`<button id="useSample" class="block quiet">${machine.useRealStep?'Use cylinder instead':'Use your STEP sample'}</button>`:''}`);

 }
 if(['saddle','cross','turretDisk','turretFrame'].includes(selected))html+=section('Replace part geometry',`<p class="info">Import an offline-converted STEP mesh (.vmesh.json). The machine axis and attachment transformations remain unchanged.</p><button id="replaceMesh">Choose converted mesh</button>`);
 // The inspector always exposes the same local mount fields regardless of object type.
 // Machine construction is independent from live jog values or NC interpolation.
 if(c){const local=c.pos,rotation=c.rot,locked=['slant','saddle'].includes(c.id);
 const mount=section('Mount · parent coordinates',
  `<div class="field"><label>Position XYZ <small>mm</small></label><div class="mountFields">${['X','Y','Z'].map((axis,i)=>field(axis,local[i],`mountPos${i}`,{step:.5,unit:''})).join('')}</div></div>`+
  `<div class="field"><label>Rotation XYZ <small>degrees</small></label><div class="mountFields">${['RX','RY','RZ'].map((axis,i)=>field(axis,rotation[i],`mountRot${i}`,{step:5,unit:'',disabled:locked})).join('')}</div></div>`+
  `<div class="mountActions"><button id="mountMoveBtn">${mountMode?'Move handles: ON':'Move in 3D'}</button><button id="resetMount">Reset mount</button></div>`+
  `<p class="mountTip">${locked?'X slide and bed angle are linked: use the Bed inclination setting for their rotations. ':'Drag the colored X/Y/Z handles in the 3D view or type exact local values. '}NC jog is separate.</p>`);
 html=mount+html;}
 html+=section('Scope','<p class="info">Visual setup prototype. No collision or machine-safe NC verification.</p>');root.innerHTML=html;$('typeLabel').textContent=tag;
 for(const e of root.querySelectorAll('[data-edit]'))e.onchange=ev=>{const k=e.dataset.edit,v=e.type==='text'?e.value:Number(e.value);const old=structuredClone(machine);try{if(k==='bedAngle')setAngle(machine,v);else if(k==='turretTilt')setTurretTilt(machine,v);else if(k==='machineName')machine.name=v;else if(k==='axisValue'){jog(machine,selected==='saddle'?'Z':'X',v-machine.axes[selected==='saddle'?'Z':'X'].value)}else if(k==='axisMin'||k==='axisMax'){const a=machine.axes[selected==='saddle'?'Z':'X'];a[k==='axisMin'?'min':'max']=v;}else if(k.startsWith('mount')){setMount(machine,c.id,k.startsWith('mountPos')?'pos':'rot',Number(k.slice(-1)),v);if(program)currentPath=pathFor(program);}
 else if(k.startsWith('off')){const off=machine.objectOffsets[selected]||[0,0,0];off[Number(k.slice(3))]=v;machine.objectOffsets[selected]=off;}const errs=validate(machine);if(errs.length)throw Error(errs[0]);remember(old);drawTree();jogUI();inspector();updateReadout();}catch(error){machine=old;toast(error.message,true);inspector();}};
 const count=$('stationCount');if(count)count.onchange=ev=>{try{const old=structuredClone(machine);setStationCount(machine,Number(count.value));remember(old);drawTree();inspector();updateReadout();}catch(e){toast(e.message,true);inspector();}};
 for(const b of root.querySelectorAll('[data-index]'))b.onclick=()=>{const old=structuredClone(machine);indexTurret(machine,Number(b.dataset.index));remember(old);drawTree();inspector();updateReadout();};
 const prev=$('prevStation'),next=$('nextStation');if(prev)prev.onclick=()=>{const old=structuredClone(machine);indexTurret(machine,(machine.turret.activeStation-2+machine.turret.stationCount)%machine.turret.stationCount+1);remember(old);drawTree();inspector();updateReadout();};if(next)next.onclick=()=>{const old=structuredClone(machine);indexTurret(machine,machine.turret.activeStation%machine.turret.stationCount+1);remember(old);drawTree();inspector();updateReadout();};
 const typ=$('stationType');if(typ)typ.onchange=()=>{const old=structuredClone(machine);setStationType(machine,machine.turret.activeStation,typ.value);remember(old);toast('Station assignment updated');};
 if($('mountMoveBtn'))$('mountMoveBtn').onclick=()=>setMountMode(!mountMode);
 if($('resetMount'))$('resetMount').onclick=()=>{
  const original=getComponent(factoryMachine,c.id);if(!original)return;
  const previous=structuredClone(machine);
  try{for(let i=0;i<3;i++)setMount(machine,c.id,'pos',i,original.pos[i]);
   if(!['slant','saddle'].includes(c.id))for(let i=0;i<3;i++)setMount(machine,c.id,'rot',i,original.rot[i]);
   delete machine.objectOffsets[c.id];if(program)currentPath=pathFor(program);remember(previous);inspector();toast('Mount restored');}
  catch(e){machine=previous;toast(e.message,true);inspector();}
 };
 if($('goTurret'))$('goTurret').onclick=()=>sel('turretDisk');if($('replaceMesh'))$('replaceMesh').onclick=()=>{$('meshInput').dataset.target=selected;$('meshInput').click()};if($('useSample'))$('useSample').onclick=()=>{if(!meshAssets.stock)return toast('Sample STEP mesh unavailable',true);machine.useRealStep=!machine.useRealStep;inspector();};if($('componentName'))$('componentName').onchange=e=>{const old=structuredClone(machine);c.name=e.target.value.trim()||c.id;remember(old);drawTree();};if($('resetOffset'))$('resetOffset').onclick=()=>{const old=structuredClone(machine);delete machine.objectOffsets[selected];remember(old);inspector();};
 }
function setMountMode(enabled){mountMode=!!enabled;$('btnMountMode').classList.toggle('active',mountMode);$('canvas').classList.toggle('mountActive',mountMode);inspector();}
function stoppedFrame(){return program&&progress>0?Math.min(Math.floor(progress),program.moves.length-1):0;}
function stopPlay(){playing=false;$('btnPlay').textContent='▶';}
function setFrame(t){if(!program)return;progress=Math.max(0,Math.min(program.moves.length,t));const full=Math.floor(progress),u=progress-full;const cur=program.moves[full]||null;const current=full>=program.moves.length?(program.moves.at(-1)?.end||program.initial):cur?{X:cur.start.X+(cur.end.X-cur.start.X)*u,Z:cur.start.Z+(cur.end.Z-cur.start.Z)*u}:program.initial;machine.axes.X.value=current.X;machine.axes.Z.value=current.Z;$('seek').value=String(Math.round(progress/program.moves.length*1000)||0);$('timeLabel').textContent=`${Math.min(Math.ceil(progress),program.moves.length)} / ${program.moves.length} moves`;updateReadout();}
function startParse(){try{program=ncModule.parse($('nc').value,machine);stopPlay();progress=0;if(!program.moves.length)throw Error('Program contains no X/Z motion to preview');currentPath=pathFor(program);setFrame(0);$('ncStatus').textContent=`Validated ${program.moves.length} moves. Only G0/G1 motions simulated. No collision verification.`;toast('G-code parsed: '+program.moves.length+' moves');}catch(e){program=null;currentPath=[];stopPlay();$('ncStatus').textContent=e.message;toast(e.message,true);}}
function stationRef(m){const t=m.turret,angle=(-135+(t.activeStation-1)*360/t.stationCount)*Math.PI/180;return pt(getPose(m,'turretDisk'),[Math.cos(angle)*60,Math.sin(angle)*60,56]);}
function pathFor(prog){const tmp=structuredClone(machine),path=[];for(const s of [prog.initial,...prog.moves.map(m=>m.end)]){tmp.axes.X.value=s.X;tmp.axes.Z.value=s.Z;path.push(stationRef(tmp));}return path;}
function attachControls(){syncUndo();$('btnUndo').onclick=()=>{if(!past.length)return;future.push(structuredClone(machine));swapMachine(past.pop());syncUndo();toast('Undone');};$('btnRedo').onclick=()=>{if(!future.length)return;past.push(structuredClone(machine));swapMachine(future.pop());syncUndo();toast('Redone');};
 $('btnResetMachine').onclick=()=>{if(!confirm('Restore factory lathe configuration? You can undo this action.'))return;const old=structuredClone(machine);swapMachine(machineModule.create());remember(old);toast('Factory machine restored');};
 window.addEventListener('keydown',e=>{if((e.ctrlKey||e.metaKey)&&e.key.toLowerCase()==='z'&&!['INPUT','TEXTAREA'].includes(document.activeElement?.tagName)){e.preventDefault();$('btnUndo').click();}if((e.ctrlKey||e.metaKey)&&e.key.toLowerCase()==='y'&&!['INPUT','TEXTAREA'].includes(document.activeElement?.tagName)){e.preventDefault();$('btnRedo').click();}});
 $('btnMountMode').onclick=()=>setMountMode(!mountMode);for(const b of document.querySelectorAll('[data-view]'))b.onclick=()=>{renderer.viewPreset(b.dataset.view);document.querySelectorAll('[data-view]').forEach(x=>x.classList.toggle('active',x===b));};$('btnFit').onclick=()=>renderer.viewPreset('iso');$('btnHome').onclick=()=>{stopPlay();const old=structuredClone(machine);for(const a of Object.values(machine.axes))a.value=a.home;remember(old);progress=0;updateReadout();jogUI();};
 $('btnNC').onclick=()=>{$('ncPanel').hidden=!$('ncPanel').hidden;};$('btnOpenNC').onclick=()=>$('ncFile').click();$('ncFile').onchange=async e=>{const file=e.target.files?.[0];if(file){$('nc').value=await file.text();program=null;currentPath=[];stopPlay();$('ncStatus').textContent='Imported '+file.name+'; validate before playback.';}e.target.value='';};$('btnSample').onclick=()=>{$('nc').value=NC;program=null;currentPath=[];$('ncStatus').textContent='Example loaded. Parse & validate motion before playback.';};$('btnParse').onclick=startParse;
 $('btnPlay').onclick=()=>{if(!program)startParse();if(!program)return;if(progress>=program.moves.length)setFrame(0);playing=!playing;$('btnPlay').textContent=playing?'❚❚':'▶';};$('btnStep').onclick=()=>{if(!program)startParse();if(!program)return;stopPlay();setFrame(Math.floor(progress)+1);};$('btnReset').onclick=()=>{stopPlay();if(program)setFrame(0);else{$('btnHome').click();}};
 $('seek').oninput=e=>{if(!program)return;stopPlay();setFrame(program.moves.length*Number(e.target.value)/1000);};
 $('btnSave').onclick=()=>download('vmill-project-v07.json',JSON.stringify({format:'vmill.project/0.7',schema:1,machine,meshAssets,ncSource:$('nc').value,modules:{geometry:modules.activeId('geometry'),machine:machineModule.id,nc:ncModule.id}},null,2));$('btnOpen').onclick=()=>$('openFile').click();$('openFile').onchange=async e=>{const file=e.target.files?.[0];if(!file)return;try{const data=JSON.parse(await file.text()),errors=machineModule.validate(data.machine);if(errors.length)throw Error(errors.join('; '));const old=structuredClone(machine);machine=data.machine;meshAssets=data.meshAssets||{};for(const v of Object.values(meshAssets))validateVmesh(v);renderer.buffers.clear();if(typeof data.ncSource==='string')$('nc').value=data.ncSource;remember(old);if(data.modules?.geometry && modules.get(data.modules.geometry))modules.use('geometry',data.modules.geometry);renderModules();program=null;currentPath=[];stopPlay();drawTree();jogUI();inspector();updateReadout();toast('Configuration loaded');}catch(err){toast(err.message,true);}e.target.value='';};
 const input=document.createElement('input');input.type='file';input.accept='.json,.vmesh.json';input.hidden=true;input.id='meshInput';document.body.appendChild(input);input.onchange=async e=>{const file=e.target.files?.[0];if(!file)return;try{const v=validateVmesh(JSON.parse(await file.text()));const id=e.target.dataset.target,component=getComponent(machine,id);if(!component)throw Error('Select a machine component');meshAssets[id]=v;component.geom={type:'mesh',meshKey:id};renderer.buffers.delete('mesh:'+id);toast('Converted mesh assigned to '+component.name);inspector();}catch(err){toast(err.message,true)}e.target.value='';};
 $('canvas').addEventListener('pointerdown',e=>{
  const h=mountMode?renderer.mountHit(machine,selected,e.offsetX,e.offsetY):null;
  const c=selectedComponent();
  if(h&&c){stopPlay();mouse={x:e.clientX,y:e.clientY,sx:e.offsetX,sy:e.offsetY,moved:0,drag:h,startX:e.clientX,startY:e.clientY,id:c.id,startValue:c.pos[h.index],before:structuredClone(machine)};}
  else mouse={x:e.clientX,y:e.clientY,sx:e.offsetX,sy:e.offsetY,moved:0};
  $('canvas').setPointerCapture(e.pointerId);
 });
 $('canvas').addEventListener('pointermove',e=>{if(!mouse)return;
  const dx=e.clientX-mouse.x,dy=e.clientY-mouse.y;
  mouse.moved+=Math.abs(dx)+Math.abs(dy);
  if(mouse.drag){const {dir,pixelsPerMm,index}=mouse.drag;
   const pixels=(e.clientX-mouse.startX)*dir[0]+(e.clientY-mouse.startY)*dir[1];
   const mm=Math.round((mouse.startValue+pixels/pixelsPerMm)*10)/10;
   try{setMount(machine,mouse.id,'pos',index,mm);const box=$(`[data-edit="mountPos${index}"]`);if(box)box.value=String(mm);if(program)currentPath=pathFor(program);}catch(err){toast(err.message,true);}
  }else if(mouse.moved>3)renderer.orbit(dx,dy);
  mouse.x=e.clientX;mouse.y=e.clientY;
 });
 $('canvas').addEventListener('pointerup',e=>{if(mouse?.drag){if(mouse.moved>2){if(mouse.before)remember(mouse.before);toast('Mount moved · save to keep');}inspector();}
  else if(mouse&&mouse.moved<5){const id=renderer.pick(e.offsetX,e.offsetY);if(id)sel(id);}mouse=null;
 });
 $('canvas').addEventListener('pointercancel',()=>{mouse=null;});
 $('canvas').addEventListener('wheel',e=>{e.preventDefault();renderer.zoom(e.deltaY)},{passive:false});
}
function frame(t){const dt=Math.min(.12,Math.max(0,(t-last)/1000));last=t;if(playing&&program){const i=Math.floor(progress),move=program.moves[i];if(!move){stopPlay();}else{const dx=move.end.X-move.start.X,dz=move.end.Z-move.start.Z,dist=Math.hypot(dx*.5,dz),sec=Math.max(.6,Math.min(3,dist/(move.mode==='G0'?240:110)*.65));setFrame(progress+dt/sec);if(progress>=program.moves.length)stopPlay();}}
 try{if(!(renderer instanceof CanvasLatheRenderer)||t-lastDraw>=34){lastDraw=t;renderer.draw(machine,displayAssets(meshAssets),selected);if(program)renderer.drawPath(currentPath);if(mountMode)renderer.drawGizmo(machine,selected);}}catch(err){if(!$('toast').classList.contains('error'))toast('Render: '+err.message,true);}if(toastExpiry&&t>toastExpiry){$('toast').classList.remove('show');toastExpiry=0;}requestAnimationFrame(frame)}
function renderModules(){
 const list=$('moduleList');if(!list)return;
 list.innerHTML=modules.list().map(m=>`<article class="moduleItem"><div><b>${esc(m.id)}</b><span class="moduleType">${esc(m.kind)}</span></div><p>${esc(m.description)}</p><small>${esc(m.capabilities.join(' · '))}</small></article>`).join('');
 $('geometrySelect').value=modules.activeId('geometry');
}
function attachModuleDialog(){
 const dialog=$('modulesDialog');$('btnModules').onclick=()=>{renderModules();dialog.showModal();};
 $('btnCloseModules').onclick=()=>dialog.close();
 $('geometrySelect').onchange=e=>{try{modules.use('geometry',e.target.value);renderer.buffers.clear();renderModules();toast('Geometry provider: '+modules.activeId('geometry'));}catch(err){toast(err.message,true);renderModules();}};
}
async function init(){try{renderer=new LatheRenderer($('canvas'));}catch(e){renderer=new CanvasLatheRenderer($('canvas'));} $('renderMode').textContent=renderer.mode||'WEBGL2 · 3D';attachModuleDialog();renderModules();$('nc').value=NC;attachControls();drawTree();jogUI();inspector();updateReadout();try{const bundled=globalThis.__vmillSampleMesh;if(bundled)meshAssets.stock=validateVmesh(bundled);else {const resp=await fetch('./assets/lathe-session-day1.vmesh.json');if(resp.ok)meshAssets.stock=await resp.json();}}catch(err){console.warn('STEP visual asset:',err.message)}requestAnimationFrame(frame);}
init().catch(e=>{document.body.innerHTML=`<div style="color:#f9c9b9;padding:30px">VMill could not start: ${esc(e.message)}. WebGL2 must be enabled.</div>`;});
