/* Workshop drafting. CAD mm are authoritative; SVG coordinates only place labels.
   Workflow follows the local PartVeo drawing editor: pick, place, drag, save. */
(function(root){
'use strict';
const NS='http://www.w3.org/2000/svg',finite=p=>Array.isArray(p)&&p.length===2&&p.every(Number.isFinite),dist=(a,b)=>Math.hypot(a[0]-b[0],a[1]-b[1]),esc=s=>String(s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&apos;'}[c]));
function pixel(v,p){const t=v.drawing;return [t.origin[0]+p[0]*t.scale,t.origin[1]-p[1]*t.scale]}
function model(v,p){const t=v.drawing;return [(p[0]-t.origin[0])/t.scale,(t.origin[1]-p[1])/t.scale]}
function valid(v){const t=v?.drawing;return !!(t&&Number.isFinite(t.scale)&&t.scale>0&&finite(t.origin)&&Array.isArray(t.points)&&t.points.length<=100000&&t.points.every(p=>finite(p.xy))&&Array.isArray(t.edges)&&t.edges.length<=30000&&t.edges.every(e=>Array.isArray(e.points)&&e.points.length>=2&&e.points.length<=4096&&e.points.every(finite)&&(!('radius' in e)||(finite(e.center)&&Number.isFinite(e.radius)&&e.radius>0)))&&t.width===1000&&t.height===650)}
function nearest(v,p,mode,tolerance=15){
 if(!valid(v))return null;let best=null,dd=tolerance;
 const choose=(q,result)=>{const d=dist(q,p);if(d<dd){dd=d;best=result}};
 if(!['diameter','radius','angle'].includes(mode)){for(const point of v.drawing.points)if(finite(point.xy))choose(pixel(v,point.xy),{kind:'point',xy:[...point.xy],id:point.id});}
 else for(const e of v.drawing.edges){if(e.hidden||(mode==='angle'?e.kind!=='LINE':!finite(e.center)||!Number.isFinite(e.radius)))continue;for(let i=1;i<e.points.length;i++){const a=pixel(v,e.points[i-1]),b=pixel(v,e.points[i]),u=[b[0]-a[0],b[1]-a[1]],l=u[0]**2+u[1]**2;if(l<1e-12)continue;const t=Math.max(0,Math.min(1,((p[0]-a[0])*u[0]+(p[1]-a[1])*u[1])/l));choose([a[0]+u[0]*t,a[1]+u[1]*t],{kind:'edge',id:e.id,edge:e})}}
 return best;
}
function geometry(v,d){
 if(!valid(v)||!finite(d.label))return null;
 const label=d.label,parts=[],arrows=[];let value,unit=' mm';
 const add=(a,b)=>parts.push([a,b]),arrow=(p,u)=>arrows.push([p,u]);
 if(['aligned','horizontal','vertical'].includes(d.kind)){
  if(d.points?.length!==2||!d.points.every(finite))return null;const [a,b]=d.points.map(p=>pixel(v,p));
  let A,B,u;
  if(d.kind==='horizontal'){value=Math.abs(d.points[1][0]-d.points[0][0]);A=[a[0],label[1]];B=[b[0],label[1]];u=[Math.sign(B[0]-A[0])||1,0]}
  else if(d.kind==='vertical'){value=Math.abs(d.points[1][1]-d.points[0][1]);A=[label[0],a[1]];B=[label[0],b[1]];u=[0,Math.sign(B[1]-A[1])||1]}
  else{value=dist(...d.points);const length=dist(a,b);if(length<1e-8)return null;u=[(b[0]-a[0])/length,(b[1]-a[1])/length];const n=[-u[1],u[0]],shift=(label[0]-(a[0]+b[0])/2)*n[0]+(label[1]-(a[1]+b[1])/2)*n[1];A=a.map((x,i)=>x+n[i]*shift);B=b.map((x,i)=>x+n[i]*shift)}
  if(value<1e-8)return null;add(a,A);add(b,B);add(A,B);arrow(A,u);arrow(B,u.map(n=>-n));
 }else if(d.kind==='diameter'||d.kind==='radius'){
  if(!finite(d.center)||!Number.isFinite(d.radius)||d.radius<=0)return null;const c=pixel(v,d.center),r=d.radius*v.drawing.scale,len=dist(c,label),u=len>1e-6?label.map((x,i)=>(x-c[i])/len):[1,0],a=c.map((x,i)=>x+u[i]*r);
  if(d.kind==='diameter'){const b=c.map((x,i)=>x-u[i]*r);add(b,len>r?label:a);arrow(b,u);arrow(a,u.map(x=>-x));value=2*d.radius;unit=' mm';}
  else{add(c,len>r?label:a);arrow(a,u.map(x=>-x));value=d.radius;}
 }else if(d.kind==='angle'){
  if(d.lines?.length!==2)return null;const [[a,b],[c,e]]=d.lines.map(line=>line.map(p=>pixel(v,p))),u=[b[0]-a[0],b[1]-a[1]],w=[e[0]-c[0],e[1]-c[1]],den=u[0]*w[1]-u[1]*w[0];if(Math.abs(den)<1e-8)return null;
  const t=((c[0]-a[0])*w[1]-(c[1]-a[1])*w[0])/den,o=[a[0]+t*u[0],a[1]+t*u[1]],to=label.map((x,i)=>x-o[i]);
  const rays=[u,w].map(ray=>{const l=Math.hypot(...ray),sign=ray[0]*to[0]+ray[1]*to[1]>=0?1:-1;return ray.map(x=>x/l*sign)}),aa=Math.atan2(rays[0][1],rays[0][0]),bb=Math.atan2(rays[1][1],rays[1][0]);let delta=(bb-aa+Math.PI*3)%(Math.PI*2)-Math.PI;
  value=Math.abs(delta)*180/Math.PI;unit='°';const r=Math.max(20,dist(o,label)-12),arc=[];for(let i=0;i<=40;i++)arc.push([o[0]+r*Math.cos(aa+delta*i/40),o[1]+r*Math.sin(aa+delta*i/40)]);parts.push(arc);for(const ray of rays)add(o,o.map((x,i)=>x+ray[i]*(r+8)));arrow(arc[0],[-Math.sin(aa)*Math.sign(delta),Math.cos(aa)*Math.sign(delta)]);const end=aa+delta;arrow(arc.at(-1),[Math.sin(end)*Math.sign(delta),-Math.cos(end)*Math.sign(delta)]);
 }else return null;
 const text=(d.kind==='diameter'?'Ø ':d.kind==='radius'?'R ':'')+value.toFixed(d.precision===3?3:2)+unit;
 return {parts,arrows,label,text,value};
}
function markup(v,dimensions){let html='';for(const [i,d] of dimensions.entries()){const g=geometry(v,d);if(!g)continue;html+='<g data-dimension="'+i+'" stroke="#176e91" fill="none" stroke-width="1.3">';for(const line of g.parts)html+='<path d="M '+line.map(p=>p.join(' ')).join(' L ')+'"/>';for(const [p,u] of g.arrows){const n=[-u[1],u[0]];html+='<path fill="#176e91" d="M '+p.join(' ')+' L '+p.map((x,j)=>x+u[j]*8+n[j]*3).join(' ')+' L '+p.map((x,j)=>x+u[j]*8-n[j]*3).join(' ')+' Z"/>'}html+='<text data-label="'+i+'" tabindex="0" role="button" aria-label="Déplacer la cote '+esc(g.text)+'" x="'+g.label[0]+'" y="'+g.label[1]+'" text-anchor="middle" dominant-baseline="central" font-family="Arial" font-size="16" fill="#176e91" stroke="white" stroke-width="5" paint-order="stroke" style="cursor:move">'+esc(g.text)+'</text></g>'}return html}
function composed(v,dimensions){if(!valid(v)||!dimensions?.length)return v;const svg='<svg xmlns="'+NS+'" xmlns:xlink="http://www.w3.org/1999/xlink" width="1000" height="650" viewBox="0 0 1000 650"><image width="1000" height="650" href="'+esc(v.image)+'"/>'+markup(v,dimensions)+'</svg>';return {...v,image:'data:image/svg+xml;base64,'+btoa(unescape(encodeURIComponent(svg)))};}
function editor(v,state,onchange){
 const box=document.createElement('div'),bar=document.createElement('div'),status=document.createElement('div');box.className='drawing-editor';bar.className='page-editor-head';bar.style.flexWrap='wrap';status.className='muted';status.setAttribute('role','status');state.dimensions??=[];
 const svg=document.createElementNS(NS,'svg');svg.setAttribute('viewBox','0 0 1000 650');svg.style.cssText='display:block;width:100%;height:auto;max-height:650px;background:white;border:1px solid #d5dfe6;touch-action:none';svg.setAttribute('aria-label','Plan CAO coté interactif');const image=document.createElementNS(NS,'image');image.setAttribute('href',v.image);image.setAttribute('width','1000');image.setAttribute('height','650');const dims=document.createElementNS(NS,'g'),hint=document.createElementNS(NS,'g');svg.append(image,dims,hint);
 let mode='',picks=[],drag=null,selected=-1,viewBox=[0,0,1000,650],undo=[],redo=[];
 const checkpoint=()=>{undo.push(JSON.stringify(state.dimensions));if(undo.length>40)undo.shift();redo=[]};
 const paint=()=>{dims.innerHTML=markup(v,state.dimensions);for(const label of dims.querySelectorAll('text'))if(Number(label.dataset.label)===selected)label.setAttribute('fill','#b45b09');onchange()};
 const help=()=>status.textContent=mode?(picks.length?'Choisir le point suivant, puis cliquer pour placer la cote.':'Sélectionner '+(['diameter','radius'].includes(mode)?'un arc ou cercle CAO.':mode==='angle'?'deux arêtes droites.':'deux sommets ou centres CAO.')):'Glisser une cote pour la déplacer · flèches : ajuster · Suppr : retirer · molette : zoom · Maj-glisser : déplacer la vue.';
 const btn=(name,fn)=>{const b=document.createElement('button');b.textContent=name;b.onclick=fn;bar.append(b);return b};
 for(const [id,title] of [['','Sélection'],['aligned','Alignée'],['horizontal','Horizontale'],['vertical','Verticale'],['diameter','Ø Diamètre'],['radius','Rayon'],['angle','Angle']]){const b=btn(title,()=>{mode=id;picks=[];hint.replaceChildren();help();for(const x of bar.querySelectorAll('[data-mode]'))x.classList.toggle('active',x.dataset.mode===id)});b.dataset.mode=id;}
 const remove=()=>{if(selected<0)return;checkpoint();state.dimensions.splice(selected,1);selected=-1;paint()};btn('Supprimer cote',remove);btn('Annuler',()=>{if(!undo.length)return;redo.push(JSON.stringify(state.dimensions));state.dimensions=JSON.parse(undo.pop());selected=-1;paint()});btn('Rétablir',()=>{if(!redo.length)return;undo.push(JSON.stringify(state.dimensions));state.dimensions=JSON.parse(redo.pop());selected=-1;paint()});btn('Cadrer',()=>{viewBox=[0,0,1000,650];svg.setAttribute('viewBox',viewBox.join(' '))});
 const point=ev=>{const m=svg.getScreenCTM();if(!m)return [0,0];const p=new DOMPoint(ev.clientX,ev.clientY).matrixTransform(m.inverse());return [p.x,p.y]};
 const show=p=>{const found=nearest(v,p,mode,15*viewBox[2]/1000);hint.replaceChildren();if(found){const q=found.xy?pixel(v,found.xy):p,c=document.createElementNS(NS,'circle');c.setAttribute('cx',q[0]);c.setAttribute('cy',q[1]);c.setAttribute('r','6');c.setAttribute('fill','#f5aa18');c.setAttribute('stroke','#8f5500');c.style.pointerEvents='none';hint.append(c)}return found};
 svg.onpointerdown=ev=>{if(ev.button!==0&&ev.button!==1)return;const p=point(ev),label=ev.target.closest?.('[data-label]');if(label){selected=Number(label.dataset.label);checkpoint();drag={label:selected,at:p,original:[...state.dimensions[selected].label]};svg.setPointerCapture(ev.pointerId);ev.preventDefault();return}if(ev.shiftKey||ev.button===1){drag={pan:true,at:p,box:[...viewBox]};svg.setPointerCapture(ev.pointerId);return}if(!mode){selected=-1;paint();return}
  const need=['diameter','radius'].includes(mode)?1:2;if(picks.length===need){if(state.dimensions.length>=50){status.textContent='Limite : 50 cotes par vue.';return}const d={kind:mode,label:p};if(mode==='diameter'||mode==='radius'){d.center=[...picks[0].edge.center];d.radius=picks[0].edge.radius;d.edge=picks[0].id}else if(mode==='angle')d.lines=picks.map(q=>[q.edge.points[0],q.edge.points.at(-1)]);else d.points=picks.map(q=>q.xy);if(!geometry(v,d)){status.textContent='Sélection dégénérée : choisir une autre géométrie.';picks=[];return}checkpoint();state.dimensions.push(d);selected=state.dimensions.length-1;picks=[];paint();help();return}
  const found=show(p);if(!found){status.textContent='Aucun sommet, centre ou arc CAO à proximité.';return}if(picks.some(q=>q.id===found.id)){status.textContent='Choisir une autre référence.';return}picks.push(found);status.textContent=picks.length===need?'Cliquer pour placer le texte de la cote.':'Première référence choisie. Choisir la seconde.';
 };
 svg.onpointermove=ev=>{const p=point(ev);if(drag?.pan){const dx=(ev.movementX||0)*viewBox[2]/Math.max(svg.clientWidth,1),dy=(ev.movementY||0)*viewBox[2]/Math.max(svg.clientWidth,1);viewBox[0]-=dx;viewBox[1]-=dy;svg.setAttribute('viewBox',viewBox.join(' '));return}if(drag){state.dimensions[drag.label].label=p.map((x,i)=>Math.max(-2000,Math.min(3000,drag.original[i]+x-drag.at[i])));paint();return}if(mode)show(p)};
 svg.onpointerup=svg.onpointercancel=svg.onlostpointercapture=()=>{drag=null};
 svg.onkeydown=ev=>{const n=ev.target.closest?.('[data-label]');if(ev.key==='Escape'){mode='';picks=[];hint.replaceChildren();help()}if(!n)return;selected=Number(n.dataset.label);if(ev.key==='Delete'||ev.key==='Backspace'){ev.preventDefault();remove();return}const delta={ArrowLeft:[-1,0],ArrowRight:[1,0],ArrowUp:[0,-1],ArrowDown:[0,1]}[ev.key];if(delta){ev.preventDefault();checkpoint();const d=state.dimensions[selected];d.label=d.label.map((x,i)=>x+delta[i]*(ev.shiftKey?10:1));paint();dims.querySelector('[data-label="'+selected+'"]')?.focus()}};
 svg.addEventListener('wheel',ev=>{ev.preventDefault();const p=point(ev),factor=Math.exp(Math.max(-.25,Math.min(.25,ev.deltaY*.001))),width=Math.max(150,Math.min(3000,viewBox[2]*factor)),ratio=width/viewBox[2];viewBox=[p[0]+(viewBox[0]-p[0])*ratio,p[1]+(viewBox[1]-p[1])*ratio,width,width*.65];svg.setAttribute('viewBox',viewBox.join(' '))},{passive:false});
 box.append(bar,svg,status);help();paint();return box;
}
root.WorkshopDraft={valid,pixel,model,nearest,geometry,markup,composed,editor};
})(typeof globalThis==='undefined'?window:globalThis);
