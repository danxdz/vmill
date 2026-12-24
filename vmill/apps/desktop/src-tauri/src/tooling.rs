//! Cutting point, tool activity and path evaluation.
use serde::{Serialize,Deserialize};
use vmill_machine::Machine;
use super::{cad,state::AppState,contracts::vec};
#[derive(Clone,Serialize,Deserialize)]pub(super) struct Cut{pub(super) point:[f64;3],pub(super) direction:[f64;3]}
#[derive(Serialize)]pub(super) struct Tip{pub(super) id:String,pub(super) point:[f64;3],pub(super) direction:[f64;3],pub(super) local_point:[f64;3],pub(super) local_direction:[f64;3],pub(super) active:bool}
pub(super) fn active_tool(m:&Machine,id:&str)->bool{
    let mut current=Some(id);while let Some(k)=current {if let Some(n)=k.strip_prefix("station-"){return n.parse::<u32>().ok()==Some(m.turret_active);}current=m.nodes.get(k).and_then(|n|n.parent.as_deref());}false
}
pub(super) fn tips(s:&AppState)->Result<Vec<Tip>,String>{s.cuts.iter().map(|(id,c)|{let p=s.machine().pose_of(id)?;Ok(Tip{id:id.clone(),point:vec(p.transform(cad::v(c.point))),direction:vec(p.rotation.apply(cad::v(c.direction))),local_point:c.point,local_direction:c.direction,active:s.active_cuts.as_ref().map_or_else(||active_tool(s.machine(),id),|ids|ids.contains(id)&&(!s.machine().nodes.keys().any(|n|n.starts_with("station-"))||active_tool(s.machine(),id)))})}).collect()}
pub(super) fn cut_path(s:&AppState)->Result<Vec<[f64;3]>,String>{
 let Some((id,cut))=s.cuts.iter().find(|(id,_)|s.active_cuts.as_ref().map_or_else(||active_tool(s.machine(),id),|ids|ids.contains(*id)&&active_tool(s.machine(),id))) else{return Ok(vec![])};
 let mut m=s.machine().clone();let mut out=vec![];
 if let Some(f)=s.program.first(){m.set_axis("X",f.from_x)?;m.set_axis("Z",f.from_z)?;out.push(vec(m.pose_of(id)?.transform(cad::v(cut.point))));}
 for seg in &s.program{m.set_axis("X",seg.to_x)?;m.set_axis("Z",seg.to_z)?;out.push(vec(m.pose_of(id)?.transform(cad::v(cut.point))));}Ok(out)
}
pub(super) fn dynamic(id:&str)->bool{["part-","station-","holder-","tool-"].iter().any(|prefix|id.strip_prefix(*prefix).and_then(|x|x.parse::<u32>().ok()).is_some())}
