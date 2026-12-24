//! Editable simplified machine bodies; native motion graph and source CAD remain intact.
use serde::{Deserialize,Serialize};
use std::collections::{BTreeMap,BTreeSet};
use vmill_core::{Mat3,Pose,Vec3};
use vmill_machine::{Machine,Node};
use super::{state::NodeSettings,contracts::LayoutRecord};
#[derive(Clone,Debug,Serialize,Deserialize)]
pub(super) struct Body {#[serde(default)] pub pocket_origin:Option<PocketPose>,#[serde(default)] pub constraints:Vec<super::sketch::Constraint>,#[serde(default)] pub profile:Vec<[f64;2]>,pub kind:String,pub size:[f64;3],pub center:[f64;3],pub rotation_deg:[f64;3],pub count:u32,pub layout:LayoutRecord}
#[derive(Clone,Debug,Serialize,Deserialize)]
pub(super) struct PocketPose {pub position:[f64;3],pub rotation_deg:[f64;3]}
impl PocketPose {pub fn pose(&self)->Result<Pose,String>{if self.position.iter().chain(self.rotation_deg.iter()).any(|x|!x.is_finite()||x.abs()>100000.){return Err("Invalid pocket frame".into());}Ok(Pose{origin:Vec3(self.position[0],self.position[1],self.position[2]),rotation:Mat3::euler_deg(self.rotation_deg[0],self.rotation_deg[1],self.rotation_deg[2])?})}}
pub(super) fn inverse(p:Pose)->Pose{let a=p.rotation.0;let r=Mat3([[a[0][0],a[1][0],a[2][0]],[a[0][1],a[1][1],a[2][1]],[a[0][2],a[1][2],a[2][2]]]);Pose{origin:r.apply(p.origin)*-1.,rotation:r}}
pub(super) fn pocket(id:&str)->bool{id.starts_with("station-")||derived(id)}
pub(super) fn base_pocket(m:&Machine,settings:&BTreeMap<String,NodeSettings>,id:&str)->Result<Pose,String>{
 if let Some(n)=id.strip_prefix("station-"){let n:u32=n.parse().map_err(|_|"Invalid pocket number")?;let p=m.station_pose(n)?;if let Some(b)=settings.get("turret").and_then(|s|s.body.as_ref()){if let Some(reference)=&b.pocket_origin{let body=PocketPose{position:b.center,rotation_deg:b.rotation_deg}.pose()?;return Ok(body.then(inverse(reference.pose()?)).then(p));}}return Ok(p);}
 let key=id.strip_prefix("parametric-pocket:").ok_or("Not a generated pocket")?;let(owner,n)=key.rsplit_once(':').ok_or("Invalid pocket ID")?;let n:u32=n.parse().map_err(|_|"Invalid pocket number")?;let b=settings.get(owner).and_then(|s|s.body.as_ref()).ok_or("Missing turret body")?;let l:vmill_machine::TurretLayout=b.layout.clone().try_into()?;
 Ok(PocketPose{position:b.center,rotation_deg:b.rotation_deg}.pose()?.then(l.station_pose(b.count,n,Vec3::ZERO)?))
}
pub(super) fn apply_pocket_offsets(m:&mut Machine,settings:&BTreeMap<String,NodeSettings>)->Result<(),String>{
 for(id,s)in settings{if s.pocket_offset.is_some()&&!pocket(id){return Err("Pocket offset attached to a non-pocket component".into());}}
 let ids:Vec<String>=m.nodes.keys().filter(|id|pocket(id)).cloned().collect();
 for id in ids{let mut p=base_pocket(m,settings,&id)?;if let Some(o)=settings.get(&id).and_then(|s|s.pocket_offset.as_ref()){p=p.then(o.pose()?);}m.nodes.get_mut(&id).unwrap().mount=p;}Ok(())
}
pub(super) fn set_pocket_mount(m:&mut Machine,settings:&mut BTreeMap<String,NodeSettings>,id:&str,desired:Pose)->Result<(),String>{let base=base_pocket(m,settings,id)?;let delta=inverse(base).then(desired);settings.entry(id.into()).or_default().pocket_offset=Some(PocketPose{position:super::contracts::vec(delta.origin),rotation_deg:super::contracts::euler_deg(delta.rotation)});m.nodes.get_mut(id).ok_or("Unknown pocket")?.mount=desired;Ok(())}
pub(super) fn derived(id:&str)->bool{id.starts_with("parametric-pocket:")}
pub(super) fn validate(b:&Body)->Result<(),String>{
 if !matches!(b.kind.as_str(),"box"|"cylinder"|"turret"|"prism")||b.size.iter().any(|v|!v.is_finite()||*v<0.1||*v>10000.)||b.center.iter().any(|v|!v.is_finite()||v.abs()>100000.)||b.rotation_deg.iter().any(|v|!v.is_finite()||v.abs()>3600.){return Err("Invalid parametric body dimensions or pose".into());}
 if let Some(origin)=&b.pocket_origin{origin.pose()?;}
 if b.kind=="prism"{
  let points:Vec<[f64;2]>=b.profile.iter().map(|p|[p[0]*b.size[0],p[1]*b.size[1]]).collect();super::sketch::validate(&points,&b.constraints)?;
  if !(3..=64).contains(&b.profile.len())||b.profile.iter().flatten().any(|v|!v.is_finite()||v.abs()>0.500001){return Err("Section needs 3..64 points within its width and height".into());}
  let n=b.profile.len();
  let orient=|a:[f64;2],c:[f64;2],d:[f64;2]|(c[0]-a[0])*(d[1]-a[1])-(c[1]-a[1])*(d[0]-a[0]);
  for i in 0..n{let a=b.profile[i];let c=b.profile[(i+1)%n];if (a[0]-c[0]).hypot(a[1]-c[1])<1e-8{return Err("Duplicate section point".into());}
   for j in i+1..n{if j==i+1||(i==0&&j==n-1){continue;}let d=b.profile[j];let e=b.profile[(j+1)%n];let x=orient(a,c,d);let y=orient(a,c,e);let z=orient(d,e,a);let w=orient(d,e,c);
    let bounds=(0..2).all(|k|a[k].min(c[k])<=d[k].max(e[k])+1e-10&&d[k].min(e[k])<=a[k].max(c[k])+1e-10);
    if bounds&&x*y<=1e-16&&z*w<=1e-16{return Err("Section outline crosses itself".into());}
   }
  }
  let area:f64=(0..b.profile.len()).map(|i|{let a=b.profile[i];let c=b.profile[(i+1)%b.profile.len()];a[0]*c[1]-c[0]*a[1]}).sum();if area.abs()<0.000001{return Err("Empty section profile".into());}
 }
 let l:vmill_machine::TurretLayout=b.layout.clone().try_into()?;
 if b.kind=="turret"{if !(2..=32).contains(&b.count){return Err("Turret needs 2..32 pockets".into());}l.validate_for_count(b.count)?;}
 Ok(())
}
pub(super) fn sync(m:&mut Machine,settings:&BTreeMap<String,NodeSettings>)->Result<(),String>{
 let mut wanted=BTreeMap::new();
 for(id,s)in settings{if let Some(b)=&s.body{validate(b)?;if !m.nodes.contains_key(id)||derived(id){return Err("Invalid parametric owner".into());}if b.kind!="turret"{continue;}
  if id=="turret" && m.resources.carriers.contains_key("upper") && m.axes.contains_key("T") {
   let previous_count=m.turret_station_count;m.turret_layout=b.layout.clone().try_into()?;m.turret_station_count=b.count;
   let a=m.axes.get_mut("T").unwrap();let reverse=matches!(&a.joint,vmill_machine::JointType::Rotary{unit} if unit.2<0.);let end=360.-360./b.count as f64;
   a.min=if reverse{0.}else{-end};a.max=if reverse{end}else{0.};a.home=0.;if a.position<a.min||a.position>a.max{a.position=0.;}
   super::state::sync_pockets(m)?;if previous_count!=b.count{m.index_station(m.turret_active.clamp(1,b.count))?;}continue;
  }
 let l:vmill_machine::TurretLayout=b.layout.clone().try_into()?;let body=Pose{origin:Vec3(b.center[0],b.center[1],b.center[2]),rotation:Mat3::euler_deg(b.rotation_deg[0],b.rotation_deg[1],b.rotation_deg[2])?};
  for i in 1..=b.count{let key=format!("parametric-pocket:{id}:{i}");let local=l.station_pose(b.count,i,Vec3::ZERO)?;let mount=Pose{origin:body.origin+body.rotation.apply(local.origin),rotation:body.rotation.multiply(local.rotation)};wanted.insert(key.clone(),Node{id:key,parent:Some(id.clone()),axis:None,geometry_uri:None,mount});}
 }}
 let stale:BTreeSet<_>=m.nodes.keys().filter(|id|derived(id)&&!wanted.contains_key(*id)).cloned().collect();
 if m.nodes.values().any(|n|n.parent.as_ref().is_some_and(|p|stale.contains(p))&&!stale.contains(&n.id)){return Err("A removed pocket is occupied; detach its components first".into());}
 for id in stale{m.nodes.remove(&id);}
 if m.nodes.len()+wanted.keys().filter(|id|!m.nodes.contains_key(*id)).count()>1000{return Err("Machine component limit".into());}
 for(id,n)in wanted{m.nodes.insert(id,n);}
 apply_pocket_offsets(m,settings)?;m.validate()
}
#[cfg(test)]mod tests{
 use super::*;
 #[test]fn pocket_pattern_moves_with_axis_and_rejects_occupied_reduction(){
  let mut m=super::super::state::desktop_lathe(true).unwrap();m.add_node(Node{id:"part-90".into(),parent:Some("turret".into()),axis:None,geometry_uri:None,mount:Pose::ID}).unwrap();let mut s=BTreeMap::new();let b=Body{pocket_origin:None,constraints:vec![],profile:vec![],kind:"turret".into(),size:[100.,100.,40.],center:[2.,3.,4.],rotation_deg:[0.,0.,0.],count:8,layout:(&m.turret_layout).into()};s.insert("part-90".into(),NodeSettings{body:Some(b),..Default::default()});sync(&mut m,&s).unwrap();let id="parametric-pocket:part-90:8";let before=m.pose_of(id).unwrap();m.jog("X",10.).unwrap();assert_ne!(before.origin,m.pose_of(id).unwrap().origin);
  m.add_node(Node{id:"part-99".into(),parent:Some(id.into()),axis:None,geometry_uri:None,mount:Pose::ID}).unwrap();s.get_mut("part-90").unwrap().body.as_mut().unwrap().count=6;assert!(sync(&mut m,&s).is_err());assert!(m.nodes.contains_key(id));
 }
 #[test]fn ordinary_project_reopens_configured_turret_and_pockets(){
  let mut s=super::super::state::AppState::new();let b=Body{pocket_origin:None,constraints:vec![],profile:vec![],kind:"turret".into(),size:[100.,100.,40.],center:[0.,0.,0.],rotation_deg:[0.,0.,0.],count:12,layout:(&s.machine().turret_layout).into()};s.node_settings.insert("turret".into(),NodeSettings{body:Some(b),..Default::default()});let settings=s.node_settings.clone();sync(s.machine_mut(),&settings).unwrap();assert_eq!(s.machine().turret_station_count,12);assert!(s.machine().nodes.contains_key("station-12"));assert!(!s.machine().nodes.keys().any(|id|derived(id)));
  let text=super::super::project::export(&s).unwrap();let mut restored=super::super::state::AppState::new();super::super::project::import(&mut restored,&text).unwrap();assert_eq!(restored.node_settings["turret"].body.as_ref().unwrap().count,12);assert_eq!(restored.machine().turret_station_count,12);
 }

 #[test]fn shaped_sections_reject_crossings_and_keep_concave_contours(){
  let m=super::super::ctx400::machine().unwrap();let settings=super::super::ctx400::settings(&m);for b in settings.values().filter_map(|s|s.body.as_ref()){validate(b).unwrap();}
  let mut b=settings["headstock"].body.clone().unwrap();b.profile=vec![[-0.5,-0.5],[0.5,0.5],[-0.5,0.5],[0.5,-0.25]];assert!(validate(&b).is_err());
  b.profile=vec![[-0.5,-0.5],[0.5,-0.5],[0.5,0.5],[0.0,0.0],[-0.5,0.5]];validate(&b).unwrap();
 }

}

#[cfg(test)]mod pose_regressions{
 use super::*;use super::super::{state::AppState,project};
 fn close(a:Pose,b:Pose){assert!((a.origin-b.origin).len()<1e-7);for i in 0..3{for j in 0..3{assert!((a.rotation.0[i][j]-b.rotation.0[i][j]).abs()<1e-7);}}}
 #[test]fn radial_turret_free_angle_and_offsets_survive_rebuild_and_reopen(){
  let mut s=AppState::new_for("ctx400").unwrap();s.machine_mut().turret_layout.orientation=vmill_machine::StationOrientation::Radial;
  let layout=(&s.machine().turret_layout).into();s.node_settings.get_mut("turret").unwrap().body.as_mut().unwrap().layout=layout;
  let settings=s.node_settings.clone();sync(s.machine_mut(),&settings).unwrap();s.machine_mut().set_axis("T",-17.5).unwrap();
  let original=s.machine().nodes["station-3"].mount;let desired=original.then(Pose{origin:Vec3(7.,-3.,12.),rotation:Mat3::euler_deg(5.,10.,15.).unwrap()});
  let mut settings=s.node_settings.clone();set_pocket_mount(s.machine_mut(),&mut settings,"station-3",desired).unwrap();s.node_settings=settings;
  s.machine_mut().nodes.get_mut("turret").unwrap().mount=Pose{origin:Vec3(10.,20.,30.),rotation:Mat3::euler_deg(15.,25.,35.).unwrap()};
  let before=s.machine().pose_of("station-3").unwrap();let chuck=s.machine().pose_of("chuck").unwrap();
  for _ in 0..2{let settings=s.node_settings.clone();sync(s.machine_mut(),&settings).unwrap();assert_eq!(s.machine().axes["T"].position,-17.5);close(s.machine().pose_of("station-3").unwrap(),before);}
  let text=project::export(&s).unwrap();let mut reopened=AppState::new();project::import(&mut reopened,&text).unwrap();assert_eq!(reopened.machine().axes["T"].position,-17.5);close(reopened.machine().pose_of("station-3").unwrap(),before);close(reopened.machine().pose_of("chuck").unwrap(),chuck);
  reopened.machine_mut().set_axis("T",-25.).unwrap();assert_ne!(reopened.machine().pose_of("station-3").unwrap().origin,before.origin);close(reopened.machine().pose_of("chuck").unwrap(),chuck);
 }
 #[test]fn turret_geometry_center_moves_its_pots_by_the_same_delta(){
  let mut s=AppState::new_for("ctx400").unwrap();let b=s.node_settings.get_mut("turret").unwrap().body.as_mut().unwrap();b.pocket_origin=Some(PocketPose{position:b.center,rotation_deg:b.rotation_deg});
  let settings=s.node_settings.clone();sync(s.machine_mut(),&settings).unwrap();let before=s.machine().nodes["station-1"].mount;
  s.node_settings.get_mut("turret").unwrap().body.as_mut().unwrap().center[0]+=40.;let settings=s.node_settings.clone();sync(s.machine_mut(),&settings).unwrap();let after=s.machine().nodes["station-1"].mount;assert!(((after.origin-before.origin)-Vec3(40.,0.,0.)).len()<1e-8);
 }
 #[test]fn constrained_section_roundtrips_and_invalid_dimensions_are_rejected(){
  let mut s=AppState::new_for("ctx400").unwrap();let b=s.node_settings.get_mut("headstock").unwrap().body.as_mut().unwrap();b.profile=vec![[-0.5,-0.5],[0.5,-0.5],[0.5,0.5],[-0.5,0.5]];let value=b.size[0];b.constraints=vec![super::super::sketch::Constraint::Horizontal{a:0,b:1},super::super::sketch::Constraint::Length{a:0,b:1,value}];validate(b).unwrap();
  let text=project::export(&s).unwrap();let mut next=AppState::new();project::import(&mut next,&text).unwrap();let b=next.node_settings.get_mut("headstock").unwrap().body.as_mut().unwrap();assert_eq!(b.constraints.len(),2);b.size[0]+=5.;assert!(validate(b).is_err());
 }
}

#[cfg(test)]mod centered_pot_regression{
 use super::*;use super::super::{state::AppState,project};
 #[test]fn pots_center_in_body_depth_then_keep_signed_offset_after_reopen(){
  let mut s=AppState::new_for("ctx400").unwrap();
  for radial in [false,true]{for offset in [0.,-15.,20.]{
   let b=s.node_settings.get_mut("turret").unwrap().body.as_mut().unwrap();
   b.pocket_origin=Some(PocketPose{position:b.center,rotation_deg:b.rotation_deg});
   b.layout.orientation=if radial{"radial"}else{"axial"}.into();b.layout.axial=b.center[2]+offset;b.layout.radial_axial=b.center[2]+offset;
   let settings=s.node_settings.clone();sync(s.machine_mut(),&settings).unwrap();
   for n in 1..=s.machine().turret_station_count{let p=s.machine().nodes[&format!("station-{n}")].mount;assert!((p.origin.2-(44.+offset)).abs()<1e-8);}
   let text=project::export(&s).unwrap();let mut reopened=AppState::new();project::import(&mut reopened,&text).unwrap();
   assert!((reopened.machine().nodes["station-1"].mount.origin.2-(44.+offset)).abs()<1e-8);
  }}
 }
}

#[cfg(test)]mod pocket_cut_settings_regression{
 use super::*;use super::super::{state::AppState,project};
 #[test]fn cut_settings_roundtrip_and_old_projects_keep_defaults(){
  let mut s=AppState::new_for("ctx400").unwrap();
  {let b=s.node_settings.get_mut("turret").unwrap().body.as_mut().unwrap();b.layout.pocket_cut=true;b.layout.pocket_diameter=40.;b.layout.pocket_depth=70.;}
  let settings=s.node_settings.clone();sync(s.machine_mut(),&settings).unwrap();
  let text=project::export(&s).unwrap();let mut reopened=AppState::new();project::import(&mut reopened,&text).unwrap();
  assert!(reopened.machine().turret_layout.pocket_cut);assert_eq!(reopened.machine().turret_layout.pocket_diameter,40.);assert_eq!(reopened.machine().turret_layout.pocket_depth,70.);
  let mut old:serde_json::Value=serde_json::from_str(&text).unwrap();
  for l in [old.get_mut("turret_layout").unwrap()]{let o=l.as_object_mut().unwrap();o.remove("pocket_cut");o.remove("pocket_diameter");o.remove("pocket_depth");}
  for setting in old["node_settings"].as_object_mut().unwrap().values_mut(){if let Some(l)=setting.get_mut("body").and_then(|b|b.get_mut("layout")).and_then(|l|l.as_object_mut()){l.remove("pocket_cut");l.remove("pocket_diameter");l.remove("pocket_depth");}}
  let mut legacy=AppState::new();project::import(&mut legacy,&serde_json::to_string(&old).unwrap()).unwrap();assert!(!legacy.machine().turret_layout.pocket_cut);assert_eq!(legacy.machine().turret_layout.pocket_diameter,30.);assert_eq!(legacy.machine().turret_layout.pocket_depth,70.);
  let mut layout=legacy.machine().turret_layout.clone();layout.pocket_depth=0.;assert!(layout.validate().is_err());layout.pocket_depth=70.;layout.pocket_diameter=f64::NAN;assert!(layout.validate().is_err());
 }
}
