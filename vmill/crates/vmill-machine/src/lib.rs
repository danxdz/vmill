//! Parent-child machine joints. One transform graph works for mill, lathe and mill-turn.
use std::collections::{BTreeMap,BTreeSet};
use vmill_core::{Pose,Vec3};
#[derive(Clone, Debug)]
pub enum JointType { Linear {unit:Vec3, physical_per_program:f64}, Rotary {unit:Vec3} }
#[derive(Clone, Debug)]
pub struct Axis {pub letter:String,pub min:f64,pub max:f64,pub home:f64,pub position:f64,pub joint:JointType}
#[derive(Clone, Debug)]
pub struct Node {pub id:String,pub parent:Option<String>,pub mount:Pose,pub axis:Option<String>,pub geometry_uri:Option<String>}
mod graph;
pub mod mates;
mod resources;
mod turret;
pub use graph::{AxisSnapshot, PoseSnapshot};
pub use resources::{MachineResources, IndexedTurret, Spindle, SpindleMode, SpinDirection, ToolCarrier, ToolInstance, Fixture, Workpiece, Channel};
pub use turret::{StationOrientation, TurretLayout};
#[derive(Clone, Debug,Default)]
pub struct Machine {pub name:String,pub nodes:BTreeMap<String,Node>,pub axes:BTreeMap<String,Axis>,pub turret_station_count:u32,pub turret_active:u32,pub rotary_pivots:BTreeMap<String,Vec3>,pub turret_layout:TurretLayout,pub industrial:bool,
 pub continuous_axes:BTreeSet<String>,
 pub resources:MachineResources,
}
impl Machine {
 pub fn invert_axis(&mut self,letter:&str)->Result<(),String>{
   let mut candidate=self.clone();let a=candidate.axes.get_mut(letter).ok_or("Unknown axis")?;
   match &mut a.joint{JointType::Linear{unit,..}|JointType::Rotary{unit}=>*unit=*unit* -1.}
   let min=a.min;a.min= -a.max;a.max= -min;a.home= -a.home;a.position= -a.position;
   candidate.validate()?;*self=candidate;Ok(())
 }
 pub fn add_node(&mut self,node:Node)->Result<(),String>{
   if self.nodes.contains_key(&node.id) {return Err(format!("duplicate node {}",node.id));}
   self.nodes.insert(node.id.clone(),node);Ok(())
 }
 pub fn add_axis(&mut self,axis:Axis)->Result<(),String>{
   if self.axes.contains_key(&axis.letter){return Err(format!("duplicate axis {}",axis.letter));}
   self.axes.insert(axis.letter.clone(),axis);Ok(())
 }
 pub fn set_axis(&mut self,letter:&str,value:f64)->Result<(),String>{
   self.set_axes([(letter,value)])
 }
 pub fn jog(&mut self,letter:&str,delta:f64)->Result<(),String>{
   if !delta.is_finite(){return Err("invalid jog".into());}
   let value=self.axes.get(letter).ok_or_else(||format!("unknown axis {letter}"))?.position+delta;
   self.set_axis(letter,value)
 }
 pub fn index_station(&mut self,station:u32)->Result<(),String>{
   if station==0||station>self.turret_station_count||self.turret_station_count<2{return Err("turret station outside range".into());}
   let sign=match self.axes.get("T").map(|a|&a.joint){Some(JointType::Rotary{unit})=>unit.2.signum(),_=>1.};
   let angle=TurretLayout::index_angle(self.turret_station_count,station)?*sign;
   self.set_axis("T",angle)?; self.turret_active=station;Ok(())
 }
 pub fn geometry_scale(&self)->f64 {if self.industrial {2.5} else {1.0}}
 pub fn pivot(&self,letter:&str)->Vec3 { self.rotary_pivots.get(letter).copied().unwrap_or(Vec3::ZERO) }
 pub fn validate(&self)->Result<(),String>{
   self.turret_layout.validate_for_count(self.turret_station_count)?;
   self.validate_graph()?;
   self.resources.validate(self)?;
   Ok(())
 }
 pub fn mount(&mut self,id:&str,pos:Vec3)->Result<(),String>{if !pos.finite()||pos.len()>100000.0{return Err("invalid local mount".into());} let n=self.nodes.get_mut(id).ok_or_else(||format!("unknown node {id}"))?;n.mount.origin=pos;Ok(())}
}
#[cfg(test)]mod tests {use super::*;
 fn sample()->Machine{let mut m=Machine::default();m.add_node(Node{id:"root".into(),parent:None,mount:Pose::ID,axis:None,geometry_uri:None}).unwrap();m.add_axis(Axis{letter:"X".into(),min:-100.,max:100.,home:0.,position:0.,joint:JointType::Linear{unit:Vec3(1.,0.,0.),physical_per_program:0.5}}).unwrap();m.add_node(Node{id:"slide".into(),parent:Some("root".into()),mount:Pose::ID,axis:Some("X".into()),geometry_uri:None}).unwrap();m}
 #[test]fn lathe_diameter_moves_half_radius(){let mut m=sample();m.jog("X",20.).unwrap();assert!((m.pose_of("slide").unwrap().origin.0-10.).abs()<1e-9);}
 #[test]fn rejects_outside_limits_without_mutating(){let mut m=sample();assert!(m.set_axis("X",200.).is_err());assert_eq!(m.axes["X"].position,0.);}
 #[test]fn child_follows_parent_mount(){let mut m=sample();m.mount("root",Vec3(40.,0.,0.)).unwrap();assert_eq!(m.pose_of("slide").unwrap().origin.0,40.);}
 #[test]fn offset_rotary_pivot_is_fixed(){let mut m=sample();m.add_axis(Axis{letter:"T".into(),min:-360.,max:360.,home:0.,position:90.,joint:JointType::Rotary{unit:Vec3(0.,0.,1.)}}).unwrap();m.add_node(Node{id:"rotor".into(),parent:Some("slide".into()),mount:Pose::ID,axis:Some("T".into()),geometry_uri:None}).unwrap();let c=Vec3(12.,18.,5.);m.rotary_pivots.insert("T".into(),c);assert!((m.pose_of("rotor").unwrap().transform(c)-c).len()<1e-9);assert!((m.pose_of("rotor").unwrap().transform(c+Vec3(10.,0.,0.))-(c+Vec3(0.,10.,0.))).len()<1e-9);}
 #[test]fn station_pattern_indexes_to_fixed_point(){let mut m=sample();m.turret_station_count=8;m.turret_layout=TurretLayout{radius:75.,axial:12.,phase_deg:25.,body_radius:100.,..TurretLayout::default()};m.rotary_pivots.insert("T".into(),Vec3(8.,9.,10.));let first=m.station_pose(1).unwrap().origin;for i in 1..=8 {let c=m.pivot("T");let r=vmill_core::Mat3::euler_deg(0.,0.,-360.*(i-1) as f64/8.).unwrap();assert!((c+r.apply(m.station_pose(i).unwrap().origin-c)-first).len()<1e-8);}}
 #[test]fn rejects_invalid_home(){let mut m=sample();m.axes.get_mut("X").unwrap().home=200.;assert!(m.validate().is_err());}
 #[test]fn rejects_cycle(){let mut m=sample();m.nodes.get_mut("root").unwrap().parent=Some("slide".into());assert!(m.validate().is_err());}
}
