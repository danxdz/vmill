// Overlay geometry depends on native part frames, not on tool/slide movement.
export function nativePlacementKey(machine,data){
 const groups=[...new Set((data?.trajectories?.motion_frames?.origins??[]).map(o=>o.group))];
 const nodes=new Map((machine?.nodes??[]).map(n=>[n.id,n]));
 return JSON.stringify([machine?.profile,groups.map(id=>{const n=nodes.get(id);return[id,n?.world_position,n?.world_rotation];})]);
}
