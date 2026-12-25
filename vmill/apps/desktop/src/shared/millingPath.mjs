// Rust checks the path against stored machine positions. Points stay in the native
// part pose; the overlay follows the component that carries the part (table B/C).
const vector=p=>Array.isArray(p)&&p.length===3&&p.every(Number.isFinite);
// A complete program hides the part. While an operation plays, show only its path.
export function millingScenePath(data,playing=''){
 const path=data?.milling_path;
 if(!path||typeof path.group!=='string'||!Array.isArray(path.segments))return null;
 const chosen=playing?(path.operations??[]).indexOf(playing):-1;
 const valid=path.segments.filter(s=>vector(s.from)&&vector(s.to)),segments=chosen<0?valid:valid.filter(s=>s.operation===chosen);
 return {segments,markers:[],group:path.group,fine:true,unresolved:path.segments.length-valid.length,reason:valid.length?'':'No verified milling path',preview_only:true};
}
export function placementOf(nodes,group){
 const n=group?nodes?.find(n=>n.id===group):null;if(!n)return null;
 const r=n.world_rotation,p=n.world_position;
 return [r[0][0],r[0][1],r[0][2],p[0],r[1][0],r[1][1],r[1][2],p[1],r[2][0],r[2][1],r[2][2],p[2],0,0,0,1];
}
