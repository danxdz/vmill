//! Station frames and bolt-circle layout, independent of rendering and CAD assets.
use std::collections::BTreeMap;
use vmill_core::{Pose,Vec3};
use super::Machine;
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum StationOrientation { #[default] Axial, Radial }
impl StationOrientation {
 pub fn as_str(self)->&'static str {match self {Self::Axial=>"axial",Self::Radial=>"radial"}}
 pub fn parse(s:&str)->Result<Self,String>{match s {"axial"=>Ok(Self::Axial),"radial"=>Ok(Self::Radial),_=>Err("Unknown station orientation".into())}}
}
/// Bolt-circle coordinates in the turret's zero-position local XY plane.
#[derive(Clone, Debug, PartialEq)]
pub struct TurretLayout { pub pocket_cut:bool, pub pocket_diameter:f64, pub pocket_depth:f64, pub radius:f64, pub axial:f64, pub phase_deg:f64, pub body_radius:f64, pub body_depth:f64, pub station_width:f64, pub orientation:StationOrientation, pub radial_radius:Option<f64>, pub radial_axial:f64, pub station_overrides:BTreeMap<u32,StationOrientation> }
impl Default for TurretLayout { fn default()->Self { Self{pocket_cut:true,pocket_diameter:30.,pocket_depth:70.,radius:53.,axial:20.,phase_deg:0.,body_radius:65.,body_depth:30.,station_width:24.,orientation:StationOrientation::Axial,radial_radius:None,radial_axial:0.,station_overrides:BTreeMap::new()} } }
impl TurretLayout {
 pub fn validate(&self)->Result<(),String>{
   if !self.pocket_diameter.is_finite() || !(1.0..=500.0).contains(&self.pocket_diameter) || !self.pocket_depth.is_finite() || !(0.1..=1500.0).contains(&self.pocket_depth){return Err("Pocket diameter must be 1..500 mm and depth 0.1..1500 mm".into());}
   if ![self.radius,self.axial,self.phase_deg,self.body_radius,self.body_depth,self.station_width].iter().all(|v|v.is_finite()) || !(0.0..=1000.0).contains(&self.radius) || self.axial.abs()>1000. || self.phase_deg.abs()>360. || self.body_radius<1. || self.body_radius<self.radius || self.body_radius>1500. || !(1.0..=1000.0).contains(&self.body_depth) || !(1.0..=500.0).contains(&self.station_width) {return Err("Invalid turret layout: radius 0..1000 mm, axial ±1000 mm, phase ±360°".into());} if !self.radial_axial.is_finite() || self.radial_axial.abs()>1000. || self.radial_radius.is_some_and(|r| !r.is_finite() || !(0.0..=1500.0).contains(&r)) {return Err("Invalid radial station radius/axial offset".into());} Ok(())
 }
 pub fn validate_for_count(&self,count:u32)->Result<(),String>{
   self.validate()?;
   if count!=0 && !(2..=32).contains(&count) || self.station_overrides.keys().any(|n|*n==0||*n>count){return Err("Invalid turret station count or override".into());} Ok(())
 }
 pub fn orientation_at(&self,station:u32)->StationOrientation {self.station_overrides.get(&station).copied().unwrap_or(self.orientation)}
 pub fn station_radius(&self,station:u32)->f64 {match self.orientation_at(station){StationOrientation::Axial=>self.radius,StationOrientation::Radial=>self.radial_radius.unwrap_or(self.body_radius)}}
}
impl TurretLayout {
 /// Zero-index station frame for any carrier, independent of legacy T or node IDs.
 pub fn station_pose(&self,count:u32,station:u32,pivot:Vec3)->Result<Pose,String>{
   self.validate_for_count(count)?;
   if station==0||station>count||!pivot.finite(){return Err("Invalid turret station or pivot".into());}
   let r=vmill_core::Mat3::euler_deg(0.,0.,self.phase_deg+360.*(station-1) as f64/count as f64)?;
   let orientation=self.orientation_at(station);
   let axial=match orientation {StationOrientation::Axial=>self.axial,StationOrientation::Radial=>self.radial_axial};
   let tilt=match orientation {StationOrientation::Axial=>vmill_core::Mat3::ID,StationOrientation::Radial=>vmill_core::Mat3::euler_deg(-90.,0.,0.)?};
   Ok(Pose{rotation:r.multiply(tilt),origin:pivot+r.apply(Vec3(0.,self.station_radius(station),axial))})
 }
 pub fn index_angle(count:u32,station:u32)->Result<f64,String>{
   if !(2..=32).contains(&count)||station==0||station>count{return Err("Invalid turret station".into());}
   Ok(-360.*(station-1) as f64/count as f64)
 }
}
impl Machine {
 /// Compatibility adapter for the desktop's original single turret.
 pub fn station_pose(&self,station:u32)->Result<Pose,String>{
   self.turret_layout.station_pose(self.turret_station_count,station,self.pivot("T"))
 }
 /// Reposition station roots, retaining holder/tool local offsets and assets.
 pub fn refresh_station_mounts(&mut self)->Result<(),String>{
   for i in 1..=self.turret_station_count {let p=self.station_pose(i)?; if let Some(n)=self.nodes.get_mut(&format!("station-{i}")){n.mount=p;}} Ok(())
 }
}
#[cfg(test)] mod tests {
 use super::*;
 fn near(a:Vec3,b:Vec3){assert!((a-b).len()<1e-8,"{a:?} != {b:?}");}
 #[test] fn all_counts_and_modes_index_to_common_frame(){
  for count in 2..=32 {for orientation in [StationOrientation::Axial,StationOrientation::Radial] {
    let mut m=Machine::default();m.turret_station_count=count;m.turret_layout.orientation=orientation;m.turret_layout.phase_deg=17.;m.rotary_pivots.insert("T".into(),Vec3(9.,-5.,2.));
    let p0=m.station_pose(1).unwrap();let pivot=m.pivot("T");
    for i in 1..=count {let p=m.station_pose(i).unwrap();let r=vmill_core::Mat3::euler_deg(0.,0.,-360.*(i-1) as f64/count as f64).unwrap();near(pivot+r.apply(p.origin-pivot),p0.origin);near(r.apply(p.rotation.apply(Vec3(0.,0.,1.))),p0.rotation.apply(Vec3(0.,0.,1.)));}
  }}
 }
 #[test] fn mixed_frames_have_distinct_normal_and_position(){let mut m=Machine::default();m.turret_station_count=8;m.turret_layout.station_overrides.insert(3,StationOrientation::Radial);let p=m.station_pose(3).unwrap();near(p.origin,Vec3(-65.,0.,0.));near(p.rotation.apply(Vec3(0.,0.,1.)),Vec3(-1.,0.,0.));near(m.station_pose(1).unwrap().rotation.apply(Vec3(0.,0.,1.)),Vec3(0.,0.,1.));}
 #[test] fn rejects_invalid_override(){let mut m=Machine::default();m.turret_station_count=8;m.turret_layout.station_overrides.insert(9,StationOrientation::Radial);assert!(m.station_pose(1).is_err());}
 #[test] fn refresh_keeps_holder_local_mount(){let mut m=Machine::default();m.turret_station_count=8;let holder=Pose::translated(Vec3(1.,2.,3.));m.add_node(super::super::Node{id:"station-1".into(),parent:None,mount:m.station_pose(1).unwrap(),axis:None,geometry_uri:None}).unwrap();m.add_node(super::super::Node{id:"holder-1".into(),parent:Some("station-1".into()),mount:holder,axis:None,geometry_uri:Some("holder.step".into())}).unwrap();m.turret_layout.orientation=StationOrientation::Radial;m.refresh_station_mounts().unwrap();assert_eq!(m.nodes["holder-1"].mount,holder);assert_eq!(m.nodes["station-1"].mount,m.station_pose(1).unwrap());}
}

#[cfg(test)]mod centered_pot_tests{
 use super::*;
 #[test]fn zero_radius_is_valid_but_negative_radius_and_empty_body_are_not(){
  for orientation in [StationOrientation::Axial,StationOrientation::Radial]{
   let mut l=TurretLayout{radius:0.,radial_radius:Some(0.),orientation,..Default::default()};
   for n in 1..=8{let p=l.station_pose(8,n,Vec3::ZERO).unwrap();assert!(p.origin.0.abs()<1e-8&&p.origin.1.abs()<1e-8);}
   l.radius=-1.;assert!(l.validate().is_err());l.radius=0.;l.radial_radius=Some(-1.);assert!(l.validate().is_err());l.radial_radius=Some(0.);l.body_radius=0.;assert!(l.validate().is_err());
  }
 }
}
