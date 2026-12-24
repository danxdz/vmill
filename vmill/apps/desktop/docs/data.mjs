import {bodyMesh,presetTurretBody,pocketFrames} from '../src/shared/parametricGeometry.mjs';
/** VMill Docs interchange v1. All distances are mm. No geometry is inferred from NC. */
const finite = n => typeof n === 'number' && Number.isFinite(n);
const vec3 = v => Array.isArray(v) && v.length === 3 && v.every(finite);
const string = (x, max=200) => typeof x === 'string' && x.length <= max;
const categories = new Set(['workpiece','fixture','holder','tool','machine','chuck','other']);
const toCategory = id => /^(tool-|tool-tip|cutting)/i.test(id)?'tool':/holder|mount/i.test(id)?'holder':/chuck|spindle/i.test(id)?'chuck':/workpiece|\bpart\b|stock/i.test(id)?'workpiece':/fixture|vise|clamp/i.test(id)?'fixture':/base|slide|column|turret|station|table|rotary/i.test(id)?'machine':'other';
const toPrimitive = category => category==='tool'?'tool':category==='holder'?'holder':category==='workpiece'?'cylinder':category==='chuck'?'chuck':category==='fixture'?'fixture':'box';
const matrixFromNode = n => {const r=n.world_rotation,p=n.world_position;return [r[0][0],r[0][1],r[0][2],p[0],r[1][0],r[1][1],r[1][2],p[1],r[2][0],r[2][1],r[2][2],p[2],0,0,0,1]};
function meshFromAsset(asset){
  if(!asset||!Array.isArray(asset.faces))return null;
  const faces=asset.faces.filter(f=>Array.isArray(f.positions)&&Array.isArray(f.indices)&&f.positions.length>=3&&f.indices.length>=3)
    .map(f=>({...{positions:f.positions, indices:f.indices}, ...(/^#[0-9a-f]{6}$/i.test(f.color??'')?{color:f.color}:{}), ...(Array.isArray(f.normals) && f.normals.length===f.positions.length ? {normals:f.normals} : {})}));
  return faces.length?{type:'mesh',faces}:null;
}
export function fromSnapshot(machine,assets={},options={}){
 if(!machine||!Array.isArray(machine.nodes))throw new Error('VMill snapshot with nodes required');
 const byId=new Map(machine.nodes.map(n=>[n.id,n]));
 const hidden=n=>{const seen=new Set();while(n){if(n.hidden||seen.has(n.id))return true;seen.add(n.id);n=byId.get(n.parent);}return false;};
 const parts=machine.nodes.filter(n=>!hidden(n)&&!((/^station-\d+$/.test(n.id)||n.id.startsWith('parametric-pocket:'))&&!n.body&&!assets[n.id]&&(byId.get(n.parent)?.body?.layout.pocket_cut||n.parent==='turret'&&machine.turret_layout?.pocket_cut))&&vec3(n.world_position)&&Array.isArray(n.world_rotation)&&n.world_rotation.length===3&&n.world_rotation.every(vec3)).map(n=>{
  const category=toCategory(n.id);const frames=pocketFrames(machine.nodes,n.id);const actual=n.body?bodyMesh(n.body,frames):n.id==='turret'&&!assets[n.id]&&machine.turret_layout?.pocket_cut?bodyMesh(presetTurretBody(machine.turret_layout,machine.turret_count,machine.axes?.find(a=>a.letter==='T')?.config?.pivot??[0,0,0]),frames):meshFromAsset(assets[n.id]);const geometry=actual??{type:toPrimitive(category),size:category==='tool'?[8,8,65]:category==='holder'?[65,25,25]:category==='workpiece'?[50,50,95]:category==='chuck'?[95,95,35]:[40,40,30]};
  return {id:n.id,name:n.label||n.id,category,parent:n.parent,matrix:matrixFromNode(n),geometry,placeholder:!actual,...(/^#[0-9a-f]{6}$/i.test(n.color??'')?{color:n.color}:{})};
 });
 return normalize({schema:'vmill-docs-1',meta:{title:options.title||machine.name||'Machine documentation',reference:options.reference||'',revision:options.revision||'',author:options.author||'',note:'VMill machine snapshot. Placeholder shapes are illustrative; imported CAD meshes and configured parametric bodies retain their geometry.',units:'mm',source:'VMill snapshot'},parts,operations:options.operations||[],controlPoints:(machine.tips||[]).filter(t=>vec3(t.point)&&vec3(t.direction)).map(t=>({id:t.id,name:t.id,component:t.id,position:t.point,direction:t.direction,diameterMm:null})),axes:(machine.axes||[]).map(a=>({name:a.letter,position:a.position,unit:a.config?.kind==='rotary'?'°':'mm'}))});
}
/** Limits prevent pathological documents and make accidental mismatched exports obvious. */
export function normalize(doc){
 if(!doc||doc.schema!=='vmill-docs-1')throw new Error('Expected schema vmill-docs-1');
 if(!doc.meta||!string(doc.meta.title,250))throw new Error('Document title missing');
 if(!Array.isArray(doc.parts)||doc.parts.length>600)throw new Error('Document exceeds 600 components');
 if(!Array.isArray(doc.operations)||doc.operations.length>2000)throw new Error('Document exceeds 2000 operations');
 if(!Array.isArray(doc.controlPoints||[])||(doc.controlPoints||[]).length>3000)throw new Error('Too many control points');
 const ids=new Set();let vertices=0;
 for(const p of doc.parts){
  if(!string(p.id,120)||ids.has(p.id))throw new Error('Missing/duplicate component ID');ids.add(p.id);
  if(p.color!==undefined&&!/^#[0-9a-f]{6}$/i.test(p.color))throw new Error(`Invalid component color ${p.id}`);
  if(!string(p.name,250)||!categories.has(p.category))throw new Error(`Invalid component ${p.id}`);
  if(!Array.isArray(p.matrix)||p.matrix.length!==16||!p.matrix.every(finite))throw new Error(`Invalid pose ${p.id}`);
  const g=p.geometry;
  if(!g||!string(g.type,40))throw new Error(`Missing geometry for ${p.id}`);
  if(g.type==='mesh'){
   if(!Array.isArray(g.faces)||g.faces.length>25000)throw new Error(`Bad CAD mesh on ${p.id}`);
   for(const f of g.faces){
    if(f.color!==undefined&&!/^#[0-9a-f]{6}$/i.test(f.color))throw new Error(`Invalid face color ${p.id}`);
    if(!Array.isArray(f.positions)||!Array.isArray(f.indices)||f.positions.some(v=>!vec3(v))||f.indices.some(i=>!Number.isInteger(i)||i<0||i>=f.positions.length)||f.indices.length%3!==0||(f.normals!==undefined&&(!Array.isArray(f.normals)||f.normals.length!==f.positions.length||f.normals.some(v=>!vec3(v)))))throw new Error(`Invalid face triangles on ${p.id}`);
    vertices+=f.positions.length;
   }
  } else if(!['box','cylinder','tool','holder','chuck','fixture'].includes(g.type)||!vec3(g.size)||g.size.some(x=>x<=0||x>50000))throw new Error(`Invalid primitive for ${p.id}`);
 }
 if(vertices>1_500_000)throw new Error('Document exceeds 1.5 million face vertices');
 const opids=new Set();
 for(const o of doc.operations){if(!string(o.id,120)||opids.has(o.id)||!string(o.title,250)||!string(o.setup||'',120))throw new Error('Invalid operation');opids.add(o.id);if(o.component&&!ids.has(o.component))throw new Error(`Operation ${o.id} references unknown component ${o.component}`);}
 for(const cp of doc.controlPoints||[]){if(!string(cp.id,160)||!vec3(cp.position)||!vec3(cp.direction))throw new Error('Invalid control point');if(cp.diameterMm!==null&&cp.diameterMm!==undefined&&(!finite(cp.diameterMm)||cp.diameterMm<0))throw new Error('Invalid control-point diameter');}
 return {schema:doc.schema,meta:{reference:'',revision:'',author:'',note:'',units:'mm',...doc.meta},parts:doc.parts,operations:doc.operations,controlPoints:doc.controlPoints||[],axes:doc.axes||[]};
}
