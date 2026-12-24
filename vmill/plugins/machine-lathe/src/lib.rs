//! Slant-bed lathe preset as ordinary plugin data using the generic machine graph.
use vmill_core::{Mat3,Pose,Vec3};
use vmill_machine::{Machine,Axis,JointType,Node};
use vmill_plugin_api::{PluginDescriptor,PluginKind,API_MAJOR};
pub fn descriptor()->PluginDescriptor{PluginDescriptor{id:"machine.lathe-slant45",kind:PluginKind::Machine,api_major:API_MAJOR,version:"0.6.0",description:"X diameter/Z longitudinal slant-bed lathe with indexed turret"}}
pub fn create_legacy()->Machine{
  let mut m=Machine{name:"VMill Slant-Bed Lathe (concept)".into(),turret_station_count:8,turret_active:1,..Machine::default()};
  for (letter,min,max,joint) in [
    ("X",-120.,180.,JointType::Linear{unit:Vec3(0.,1.,0.),physical_per_program:0.5}),
    ("Z",-170.,160.,JointType::Linear{unit:Vec3(1.,0.,0.),physical_per_program:1.0}),
    ("T",-315.,0.,JointType::Rotary{unit:Vec3(0.,0.,1.)})
  ] {m.add_axis(Axis{letter:letter.into(),min,max,home:0.,position:0.,joint}).unwrap();}
  let mut add=|id:&str,parent:Option<&str>,origin:Vec3,rotation:Mat3,axis:Option<&str>|{
    m.add_node(Node{id:id.into(),parent:parent.map(str::to_owned),mount:Pose{origin,rotation},axis:axis.map(str::to_owned),geometry_uri:None}).unwrap();
  };
  add("base",None,Vec3::ZERO,Mat3::ID,None);
  add("headstock",Some("base"),Vec3(-267.,-80.,162.),Mat3::ID,None);
  add("spindle",Some("headstock"),Vec3(96.,0.,0.),Mat3::euler_deg(0.,90.,0.).unwrap(),None);
  add("chuck",Some("spindle"),Vec3(0.,0.,46.),Mat3::ID,None);
  add("saddle",Some("base"),Vec3(120.,50.,101.),Mat3::euler_deg(45.,0.,0.).unwrap(),Some("Z"));
  add("cross",Some("saddle"),Vec3(0.,0.,45.),Mat3::ID,Some("X"));
  add("turret-support",Some("cross"),Vec3(70.,20.5,60.4),Mat3::ID,None);
  add("turret-frame",Some("turret-support"),Vec3(-20.,-16.25,29.7),Mat3::euler_deg(180.,90.,0.).unwrap(),None);
  add("turret",Some("turret-frame"),Vec3(0.,0.,30.),Mat3::ID,Some("T"));
  m
}
/// Representative industrial envelope, not a specific OEM machine model.
pub fn create()->Machine {
 let mut m=create_legacy();
 m.industrial=true;
 m.name="VMill Industrial Slant-Bed Lathe".into();
 for n in m.nodes.values_mut(){n.mount.origin=n.mount.origin*2.5;}
 for a in m.axes.values_mut(){if matches!(&a.joint,JointType::Linear{..}){a.min*=2.5;a.max*=2.5;a.home*=2.5;}}
 m.turret_layout=vmill_machine::TurretLayout{radius:132.5,axial:50.,phase_deg:0.,body_radius:175.,body_depth:75.,station_width:70.,..vmill_machine::TurretLayout::default()};
 m
}
#[cfg(test)]mod tests{use super::*;
 #[test]fn preset_is_valid(){let m=create();assert!(m.validate().is_ok());assert_eq!(m.turret_station_count,8);}
 #[test]fn z_jog_moves_turret_not_chuck(){let mut m=create();let fixed=m.pose_of("chuck").unwrap();let p=m.pose_of("turret").unwrap();m.jog("Z",10.).unwrap();assert!((m.pose_of("turret").unwrap().origin.0-p.origin.0-10.).abs()<1e-9);assert_eq!(m.pose_of("chuck").unwrap(),fixed);}
 #[test]fn x_diameter_changes_radial_by_half(){let mut m=create();let p=m.pose_of("turret").unwrap().origin;m.jog("X",10.).unwrap();let delta=m.pose_of("turret").unwrap().origin-p;assert!((delta.len()-5.).abs()<1e-8);}
 #[test]fn turret_faces_chuck_and_home_station_is_on_centerline(){let m=create();let t=m.pose_of("turret").unwrap();let chuck=m.pose_of("chuck").unwrap();let support=m.pose_of("turret-support").unwrap();let dir=t.rotation.apply(Vec3(0.,0.,1.));let station=t.transform(m.station_pose(1).unwrap().origin);assert!((dir-Vec3(-1.,0.,0.)).len()<1e-8);assert!(support.origin.0>t.origin.0);assert!((station.1-chuck.origin.1).abs()<0.5);assert!((station.2-chuck.origin.2).abs()<0.5);}
 #[test]fn industrial_envelope_and_pitch(){let m=create();assert!(m.industrial);assert_eq!(m.turret_layout.body_radius,175.);let pitch=2.*m.turret_layout.radius*(std::f64::consts::PI/8.).sin();assert!(pitch>100.);assert_eq!(m.axes["Z"].max-m.axes["Z"].min,825.);assert!(!create_legacy().industrial);}
 #[test]fn indexing_does_not_change_linear_axes(){let mut m=create();m.index_station(3).unwrap();assert_eq!(m.axes["T"].position,-90.);assert_eq!(m.axes["X"].position,0.);assert_eq!(m.axes["Z"].position,0.);}
}

mod profiles;
pub use profiles::{create_c_axis,create_milling_head,with_c_axis};
