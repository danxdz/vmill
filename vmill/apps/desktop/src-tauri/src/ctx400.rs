//! Simplified editable CTX400-style machine; envelope dimensions are design defaults.
use std::collections::BTreeMap;
use vmill_core::{Mat3,Pose,Vec3};
use vmill_machine::{Machine,Node,Axis,JointType,Spindle,Fixture,Workpiece,ToolCarrier,IndexedTurret,Channel};
use super::{parametric::Body,state::NodeSettings};
pub(super) fn machine()->Result<Machine,String>{
 let mut m=Machine{name:"CTX400 · Parametric".into(),turret_station_count:12,turret_active:1,..Default::default()};
 // X/Z/Z2 travel and home read from the open native CTX400. X is physical, not inferred diameter programming.
 for(letter,min,max,home,unit)in [("X",152.,372.,372.,Vec3(1.,0.,0.)),("Z",122.,757.,757.,Vec3(0.,0.,1.)),("Z2",0.,855.,855.,Vec3(0.,0.,1.))]{m.add_axis(Axis{letter:letter.into(),min,max,home,position:home,joint:JointType::Linear{unit,physical_per_program:1.}})?;}
 for(letter,min,max)in [("C",-360000.,360000.),("T",-330.,0.)]{m.add_axis(Axis{letter:letter.into(),min,max,home:0.,position:0.,joint:JointType::Rotary{unit:Vec3(0.,0.,1.)}})?;}
 m.continuous_axes.insert("C".into());
 let mut add=|id:&str,parent:Option<&str>,p:[f64;3],r:[f64;3],axis:Option<&str>|m.add_node(Node{id:id.into(),parent:parent.map(str::to_owned),axis:axis.map(str::to_owned),geometry_uri:None,mount:Pose{origin:Vec3(p[0],p[1],p[2]),rotation:Mat3::euler_deg(r[0],r[1],r[2])?}});
 add("base",None,[0.,0.,0.],[0.,0.,45.],None)?;
 for id in ["slant-bed","back-casing","right-casing","bed-rail"]{add(id,Some("base"),[0.,0.,0.],[0.,0.,0.],None)?;}
 add("headstock",Some("base"),[0.,0.,0.],[0.,0.,0.],None)?;
 add("spindle",Some("headstock"),[0.,0.,0.],[0.,0.,0.],Some("C"))?;
 add("chuck",Some("spindle"),[0.,0.,100.],[0.,0.,0.],None)?;
 for i in 0..3{let angle=i as f64*120.;let a=angle.to_radians();add(&format!("chuck-jaw-{}",i+1),Some("chuck"),[50.*a.cos(),50.*a.sin(),35.],[0.,0.,angle],None)?;}
 add("workpiece",Some("chuck"),[0.,0.,30.],[0.,0.,0.],None)?;
 add("saddle",Some("base"),[0.,-130.,0.],[0.,0.,0.],Some("Z"))?;
 add("cross",Some("saddle"),[0.,100.,0.],[0.,0.,0.],Some("X"))?;
 add("turret-support",Some("cross"),[0.,30.,65.],[0.,0.,0.],None)?;
 // Local +Z points toward the spindle; native turret axis is world -Z.
 add("turret-frame",Some("turret-support"),[0.,0.,0.],[0.,180.,0.],None)?;
 add("turret",Some("turret-frame"),[0.,0.,0.],[0.,0.,0.],Some("T"))?;
 add("tailstock",Some("base"),[0.,0.,0.],[0.,0.,0.],Some("Z2"))?;
 add("tailstock-quill",Some("tailstock"),[0.,0.,0.],[0.,0.,0.],None)?;
 m.turret_layout=vmill_machine::TurretLayout{radius:170.,body_radius:205.,body_depth:88.,axial:88.,phase_deg:-90.,station_width:60.,..Default::default()};
 m.resources.spindles.insert("main".into(),Spindle{node:"spindle".into(),axis:Some("C".into()),..Default::default()});
 m.resources.fixtures.insert("chuck".into(),Fixture{node:"chuck".into(),spindle:Some("main".into())});
 m.resources.workpieces.insert("part".into(),Workpiece{node:"workpiece".into(),fixture:"chuck".into()});
 m.resources.carriers.insert("upper".into(),ToolCarrier{node:"turret".into(),indexing_axis:Some("T".into()),turret:Some(IndexedTurret{station_count:12,layout:m.turret_layout.clone()}),..Default::default()});
 m.resources.channels.insert("channel-1".into(),Channel{axes:["X","Z","Z2","C","T"].map(str::to_owned).into(),carriers:["upper".into()].into(),spindles:["main".into()].into()});
 super::state::sync_pockets(&mut m)?;m.validate()?;Ok(m)
}
pub(super) fn settings(m:&Machine)->BTreeMap<String,NodeSettings>{
 let mut out=BTreeMap::new();
 out.insert("base".into(),NodeSettings{label:"Machine bed".into(),color:Some("#788791".into()),body:Some(Body{pocket_origin:None,constraints:vec![],profile:vec![],kind:"box".into(),size:[1500.00000000,220.00000000,2200.00000000],center:[-414.36457378,-858.42763236,432.50000000],rotation_deg:[0.00000000,0.00000000,-45.00000000],count:12,layout:(&m.turret_layout).into()}),..Default::default()});
 out.insert("back-casing".into(),NodeSettings{label:"Rear casing".into(),color:Some("#b4bdc3".into()),body:Some(Body{pocket_origin:None,constraints:vec![],profile:vec![],kind:"box".into(),size:[140.00000000,1450.00000000,2200.00000000],center:[501.33870786,-904.38957314,432.50000000],rotation_deg:[0.00000000,0.00000000,-45.00000000],count:12,layout:(&m.turret_layout).into()}),..Default::default()});
 out.insert("headstock".into(),NodeSettings{label:"Headstock casing".into(),color:Some("#b6bfc5".into()),body:Some(Body{pocket_origin:None,constraints:vec![],profile:vec![[-0.50000000,0.11224184],[0.00847328,-0.50000000],[0.50000000,0.09183685],[0.16101622,0.50000000],[-0.00158439,0.48446682],[-0.19634750,0.40679512],[-0.28046664,0.34918784],[-0.38495041,0.25012410]],kind:"prism".into(),size:[2085.97000000,1732.42000000,567.50000000],center:[20.69500000,-600.52000000,-383.75000000],rotation_deg:[0.00000000,0.00000000,0.00000000],count:12,layout:(&m.turret_layout).into()}),..Default::default()});
 out.insert("right-casing".into(),NodeSettings{label:"Right end casing".into(),color:Some("#b6bfc5".into()),body:Some(Body{pocket_origin:None,constraints:vec![],profile:vec![[-0.50000000,0.11224184],[0.00847328,-0.50000000],[0.50000000,0.09183685],[0.16101622,0.50000000],[-0.00158439,0.48446682],[-0.19634750,0.40679512],[-0.28046664,0.34918784],[-0.38495041,0.25012410]],kind:"prism".into(),size:[2085.97000000,1732.42000000,132.50000000],center:[20.69500000,-600.52000000,1466.25000000],rotation_deg:[0.00000000,0.00000000,0.00000000],count:12,layout:(&m.turret_layout).into()}),..Default::default()});
 out.insert("slant-bed".into(),NodeSettings{label:"Slanted bed".into(),color:Some("#9daab3".into()),body:Some(Body{pocket_origin:None,constraints:vec![],profile:vec![[-0.50000000,0.49534884],[0.01073986,-0.50000000],[0.50000000,0.45348837],[0.47613365,0.50000000],[-0.49761337,0.50000000]],kind:"prism".into(),size:[1777.66644790,912.16774773,1500.00000000],center:[75.66042559,-755.89714909,650.00000000],rotation_deg:[0.00000000,0.00000000,0.00000000],count:12,layout:(&m.turret_layout).into()}),..Default::default()});
 out.insert("bed-rail".into(),NodeSettings{label:"Z guide rail".into(),color:Some("#84939d".into()),body:Some(Body{pocket_origin:None,constraints:vec![],profile:vec![],kind:"box".into(),size:[900.00000000,45.00000000,1700.00000000],center:[300.00000000,-330.00000000,600.00000000],rotation_deg:[0.00000000,0.00000000,0.00000000],count:12,layout:(&m.turret_layout).into()}),..Default::default()});
 out.insert("spindle".into(),NodeSettings{label:"Spindle C".into(),color:Some("#a2adb5".into()),body:Some(Body{pocket_origin:None,constraints:vec![],profile:vec![],kind:"cylinder".into(),size:[175.00000000,175.00000000,100.00000000],center:[0.00000000,0.00000000,27.00000000],rotation_deg:[0.00000000,0.00000000,0.00000000],count:12,layout:(&m.turret_layout).into()}),..Default::default()});
 out.insert("chuck".into(),NodeSettings{label:"Chuck".into(),color:Some("#aab4bc".into()),body:Some(Body{pocket_origin:None,constraints:vec![],profile:vec![],kind:"cylinder".into(),size:[165.00000000,165.00000000,60.00000000],center:[0.00000000,0.00000000,0.00000000],rotation_deg:[0.00000000,0.00000000,0.00000000],count:12,layout:(&m.turret_layout).into()}),..Default::default()});
 out.insert("workpiece".into(),NodeSettings{label:"Workpiece / stock".into(),color:Some("#d7bb76".into()),body:Some(Body{pocket_origin:None,constraints:vec![],profile:vec![],kind:"cylinder".into(),size:[65.00000000,65.00000000,160.00000000],center:[0.00000000,0.00000000,80.00000000],rotation_deg:[0.00000000,0.00000000,0.00000000],count:12,layout:(&m.turret_layout).into()}),..Default::default()});
 out.insert("saddle".into(),NodeSettings{label:"Z slide".into(),color:Some("#9cabb4".into()),body:Some(Body{pocket_origin:None,constraints:vec![],profile:vec![],kind:"box".into(),size:[680.0,70.0,540.0],center:[343.0,-130.0,315.0],rotation_deg:[0.00000000,0.00000000,0.00000000],count:12,layout:(&m.turret_layout).into()}),..Default::default()});
 out.insert("cross".into(),NodeSettings{label:"X slide".into(),color:Some("#b4bec5".into()),body:Some(Body{pocket_origin:None,constraints:vec![],profile:vec![[-0.50000000,-0.50000000],[0.50000000,-0.50000000],[0.50000000,0.50000000],[-0.17948718,0.50000000],[-0.50000000,-0.39743590]],kind:"prism".into(),size:[480.0,280.0,280.0],center:[140.0,-50.0,210.0],rotation_deg:[0.00000000,0.00000000,0.00000000],count:12,layout:(&m.turret_layout).into()}),..Default::default()});
 out.insert("turret".into(),NodeSettings{label:"Turret".into(),color:Some("#b4bdc3".into()),body:Some(Body{pocket_origin:None,constraints:vec![],profile:vec![],kind:"turret".into(),size:[410.00000000,410.00000000,88.00000000],center:[0.00000000,0.00000000,44.00000000],rotation_deg:[0.00000000,0.00000000,0.00000000],count:12,layout:(&m.turret_layout).into()}),..Default::default()});
 out.insert("tailstock".into(),NodeSettings{label:"Tailstock Z2".into(),color:Some("#aab7bf".into()),body:Some(Body{pocket_origin:None,constraints:vec![],profile:vec![[-0.50000000,-0.50000000],[0.37063655,-0.50000000],[0.50000000,0.24798021],[0.50000000,0.43248276],[0.38819302,0.50000000],[0.30045175,0.49421281],[-0.50000000,-0.11800714]],kind:"prism".into(),size:[280.0,400.0,260.0],center:[-150.0,-80.0,190.0],rotation_deg:[0.00000000,0.00000000,0.00000000],count:12,layout:(&m.turret_layout).into()}),..Default::default()});
 out.insert("tailstock-quill".into(),NodeSettings{label:"Tailstock quill".into(),color:Some("#a8b4bc".into()),body:Some(Body{pocket_origin:None,constraints:vec![],profile:vec![],kind:"cylinder".into(),size:[70.0,70.0,160.0],center:[0.0,0.0,120.0],rotation_deg:[0.00000000,0.00000000,0.00000000],count:12,layout:(&m.turret_layout).into()}),..Default::default()});
 out.insert("chuck-jaw-1".into(),NodeSettings{label:"Chuck jaw 1".into(),color:Some("#7e8b94".into()),body:Some(Body{pocket_origin:None,constraints:vec![],profile:vec![],kind:"box".into(),size:[55.00000000,30.00000000,40.00000000],center:[0.00000000,0.00000000,0.00000000],rotation_deg:[0.00000000,0.00000000,0.00000000],count:12,layout:(&m.turret_layout).into()}),..Default::default()});
 out.insert("chuck-jaw-2".into(),NodeSettings{label:"Chuck jaw 2".into(),color:Some("#7e8b94".into()),body:Some(Body{pocket_origin:None,constraints:vec![],profile:vec![],kind:"box".into(),size:[55.00000000,30.00000000,40.00000000],center:[0.00000000,0.00000000,0.00000000],rotation_deg:[0.00000000,0.00000000,0.00000000],count:12,layout:(&m.turret_layout).into()}),..Default::default()});
 out.insert("chuck-jaw-3".into(),NodeSettings{label:"Chuck jaw 3".into(),color:Some("#7e8b94".into()),body:Some(Body{pocket_origin:None,constraints:vec![],profile:vec![],kind:"box".into(),size:[55.00000000,30.00000000,40.00000000],center:[0.00000000,0.00000000,0.00000000],rotation_deg:[0.00000000,0.00000000,0.00000000],count:12,layout:(&m.turret_layout).into()}),..Default::default()});
 out.insert("turret-support".into(),NodeSettings{label:"Turret support datum".into(),..Default::default()});
 out.insert("turret-frame".into(),NodeSettings{label:"Turret orientation".into(),..Default::default()});out
}
#[cfg(test)]mod tests{
 use super::*;
 #[test]fn ctx400_axes_indexing_and_project_are_independent(){
  let mut s=super::super::state::AppState::new_for("ctx400").unwrap();assert_eq!(s.machine().turret_station_count,12);assert_eq!(s.machine().axes.len(),5);let chuck=s.machine().pose_of("chuck").unwrap();let turret=s.machine().pose_of("turret").unwrap();assert!((turret.origin-Mat3::euler_deg(0.,0.,45.).unwrap().apply(Vec3(372.,0.,822.))).len()<1e-8);
  s.machine_mut().jog("Z",-100.).unwrap();s.machine_mut().jog("X",-50.).unwrap();let now=s.machine().pose_of("turret").unwrap();assert!((now.origin-Mat3::euler_deg(0.,0.,45.).unwrap().apply(Vec3(322.,0.,722.))).len()<1e-8);assert_eq!(s.machine().pose_of("chuck").unwrap(),chuck);
  s.machine_mut().jog("Z2",-50.).unwrap();assert_eq!(s.machine().pose_of("turret").unwrap(),now);s.machine_mut().index_station(4).unwrap();assert_eq!(s.machine().axes["T"].position,-90.);assert_eq!(s.machine().pose_of("chuck").unwrap(),chuck);
  let text=super::super::project::export(&s).unwrap();let mut reopened=super::super::state::AppState::new();super::super::project::import(&mut reopened,&text).unwrap();assert_eq!(reopened.profile,"ctx400");let a=reopened.machine().pose_of("turret").unwrap();let b=s.machine().pose_of("turret").unwrap();assert!((a.origin-b.origin).len()<1e-8);for i in 0..3{for j in 0..3{assert!((a.rotation.0[i][j]-b.rotation.0[i][j]).abs()<1e-8);}}assert_eq!(reopened.node_settings["turret"].body.as_ref().unwrap().count,12);
 }
 #[test]fn write_portable_ctx400_example(){let s=super::super::state::AppState::new_for("ctx400").unwrap();let text=super::super::project::export(&s).unwrap();let mut next=super::super::state::AppState::new();super::super::project::import(&mut next,&text).unwrap();if let Ok(path)=std::env::var("VMILL_WRITE_CTX400_EXAMPLE"){
 let mut p:serde_json::Value=serde_json::from_str(&text).unwrap();p["controller_setup"]=serde_json::json!({"channels":[{"id":1,"tool_change":"direct","source":"G21 G90\nG1 X322 Z657 F600\nG1 X372 Z757\nM30","axes":[{"name":"X","target":"X","min":152,"max":372,"position":372,"rotary":false},{"name":"Z","target":"Z","min":122,"max":757,"position":757,"rotary":false},{"name":"C","target":"C","min":-360000,"max":360000,"position":0,"rotary":true}],"tools":[],"offsets":{}}],"files":{},"macros":{},"max_seconds":60});
 std::fs::write(path,serde_json::to_string_pretty(&p).unwrap()).unwrap();}}
}

#[cfg(test)]mod geometry_audit{
 #[test]fn export_geometry_audit(){if let Ok(path)=std::env::var("VMILL_CTX_AUDIT"){let mut s=crate::state::AppState::new_for("ctx400").unwrap();let mut poses=Vec::new();for(x,z)in[(372.,757.),(152.,757.),(372.,122.),(152.,122.)]{s.machine_mut().set_axis("X",x).unwrap();s.machine_mut().set_axis("Z",z).unwrap();poses.push(crate::contracts::snapshot(&s).unwrap());}std::fs::write(path,serde_json::to_string(&poses).unwrap()).unwrap();}}
}


#[derive(serde::Deserialize)]
struct NativeBundle { sources:BTreeMap<String,super::cad::Source> }
fn native_bundle()->&'static NativeBundle {
 static BUNDLE:std::sync::OnceLock<NativeBundle>=std::sync::OnceLock::new();
 BUNDLE.get_or_init(||serde_json::from_str(include_str!("../../../../examples/ctx400-native-sources.json")).expect("validated bundled CTX sources"))
}
/// Native B-Reps on the same editable machine graph. Keep procedural recipes for deliberate geometry replacement.
pub(super) fn native_state()->Result<super::state::AppState,String>{
 use super::cad::CadProvider;
 let mut state=super::state::AppState::new_for("ctx400")?;
 state.machine_mut().name="CTX400 · Native geometry".into();
 // Twelve native Ø30 seats alternate between 155 and 185 mm pitch radii.
 {let m=state.machine_mut();m.turret_layout.radius=155.;m.turret_layout.body_radius=194.;m.turret_layout.pocket_depth=58.;super::state::sync_pockets(m)?;}
 for number in 1..=12 {if number%2==0{state.node_settings.entry(format!("station-{number}")).or_default().pocket_offset=Some(super::parametric::PocketPose{position:[0.,30.,0.],rotation_deg:[0.,0.,0.]});}}
 {let settings=state.node_settings.clone();super::parametric::apply_pocket_offsets(state.machine_mut(),&settings)?;}
 for id in ["base","back-casing","headstock","right-casing","slant-bed","bed-rail","saddle","cross","spindle","tailstock","tailstock-quill","turret"]{state.node_settings.get_mut(id).ok_or("Missing CTX node")?.body=None;}
 for (id,source) in &native_bundle().sources {
  let display=super::cad::OcctProvider.import(source)?;
  state.machine_mut().nodes.get_mut(id).ok_or("Missing native CTX binding")?.geometry_uri=Some(source.name.clone());
  state.assets.insert(id.clone(),super::cad::Asset{source:source.clone(),display});
 }
 // Empty construction nodes carry joints only. They are not surrogate physical boxes.
 for id in ["back-casing","right-casing","slant-bed","bed-rail"]{state.node_settings.get_mut(id).unwrap().label=format!("{} datum",id);}
 state.machine().validate()?;Ok(state)
}
/// Source-specific bearing and slide-guide interfaces, never arbitrary ignored collisions.
/// Editing a member's geometry, topology, or local mount invalidates its contact classification.
pub(super) fn mounting_contacts(state:&super::state::AppState)->Vec<[String;2]>{
 if state.profile!="ctx400"{return vec![];}
 let Ok(expected)=machine() else{return vec![];};
 let axis_unchanged=|letter:&str|{
  let (Some(a),Some(b))=(state.machine().axes.get(letter),expected.axes.get(letter)) else{return false;};
  if a.min!=b.min||a.max!=b.max||a.home!=b.home||state.machine().pivot(letter)!=expected.pivot(letter){return false;}
  match (&a.joint,&b.joint){(JointType::Linear{unit:u,physical_per_program:s},JointType::Linear{unit:v,physical_per_program:t})=>u==v&&s==t,(JointType::Rotary{unit:u},JointType::Rotary{unit:v})=>u==v,_=>false}
 };
 let unchanged=|id:&str|state.assets.get(id).zip(native_bundle().sources.get(id)).is_some_and(|(a,b)|a.source.step==b.step)
  &&state.node_settings.get(id).is_some_and(|s|s.body.is_none())
  &&state.machine().nodes.get(id).zip(expected.nodes.get(id)).is_some_and(|(a,b)|a.mount==b.mount&&a.parent==b.parent&&a.axis==b.axis&&a.axis.as_ref().is_none_or(|letter|axis_unchanged(letter)));
 [("base","spindle"),("base","tailstock")].into_iter().filter(|(a,b)|unchanged(a)&&unchanged(b)).map(|(a,b)|[a.into(),b.into()]).collect()
}
#[cfg(test)]mod native_tests{
 use super::*;
 #[test]fn native_ctx_sources_roundtrip_and_motion(){
  // The portable CAD runtime is not in Git; every other error must still fail.
  let mut s=match native_state(){Err(e) if e.contains("STEP runtime unavailable")=>{eprintln!("SKIPPED: {e}");return;},state=>state.unwrap()};assert_eq!(s.assets.len(),6);assert!(s.node_settings["turret"].body.is_none());assert_eq!(s.assets["tailstock-quill"].display.solid_count,3);
  assert_eq!(mounting_contacts(&s).len(),2);
  for i in 1..=12{let pocket=s.machine().nodes[&format!("station-{i}")].mount.origin;let radius=(pocket.0*pocket.0+pocket.1*pocket.1).sqrt();assert!((radius-if i%2==0{185.}else{155.}).abs()<1e-8);assert!((pocket.2-88.).abs()<1e-8);}
  let mut inverted=s.clone();inverted.machine_mut().invert_axis("Z2").unwrap();assert_eq!(mounting_contacts(&inverted).len(),1);
  let chuck=s.machine().pose_of("chuck").unwrap();s.machine_mut().jog("X",-50.).unwrap();s.machine_mut().jog("Z",-100.).unwrap();assert_eq!(s.machine().pose_of("chuck").unwrap(),chuck);
  let text=super::super::project::export(&s).unwrap();let mut reopened=super::super::state::AppState::new();super::super::project::import(&mut reopened,&text).unwrap();assert_eq!(mounting_contacts(&reopened).len(),2);assert_eq!(reopened.assets["cross"].source.step,s.assets["cross"].source.step);
  reopened.machine_mut().nodes.get_mut("spindle").unwrap().mount.origin.0+=1.;assert_eq!(mounting_contacts(&reopened).len(),1);
  reopened.assets.get_mut("base").unwrap().source.step.push(' ');assert!(mounting_contacts(&reopened).is_empty());
 }
 #[test]fn write_native_ctx_example_and_audit(){
  if let Ok(path)=std::env::var("VMILL_CTX_NATIVE_EXAMPLE"){
   let mut s=native_state().unwrap();let mut p:serde_json::Value=serde_json::from_str(&super::super::project::export(&s).unwrap()).unwrap();
   p["controller_setup"]=serde_json::json!({"channels":[{"id":1,"tool_change":"direct","source":"G21 G90\nG1 Z350 F1200\nG1 X322 F600\nG1 X372\nG1 Z757 F1200\nM30","axes":[{"name":"X","target":"X","min":152,"max":372,"position":372,"rotary":false},{"name":"Z","target":"Z","min":122,"max":757,"position":757,"rotary":false},{"name":"C","target":"C","min":-360000,"max":360000,"position":0,"rotary":true}],"tools":[],"offsets":{}}],"files":{},"macros":{},"max_seconds":120});
   std::fs::write(path,serde_json::to_string_pretty(&p).unwrap()).unwrap();
   if let Ok(path)=std::env::var("VMILL_CTX_NATIVE_AUDIT"){
    let mut poses=Vec::new();
    for (x,z) in [(372.,757.),(372.,650.),(372.,550.),(372.,450.),(372.,350.),(347.,350.),(322.,350.),(347.,350.),(372.,350.),(372.,450.),(372.,550.),(372.,650.),(372.,757.),(322.,657.),(152.,122.)]{s.machine_mut().set_axis("X",x).unwrap();s.machine_mut().set_axis("Z",z).unwrap();poses.push(super::super::contracts::snapshot(&s).unwrap());}
    let request:vmill_controller::Request=serde_json::from_value(p["controller_setup"].clone()).unwrap();let report=vmill_controller::simulate(&request).unwrap();assert!(report.complete);assert!(report.duration>40.&&report.duration<60.);
    let mut frames=Vec::new();for frame in &report.frames{for(id,value)in &frame.positions{s.machine_mut().set_axis(id,*value).unwrap();}let snapshot=super::super::contracts::snapshot(&s).unwrap();let world:Vec<_>=snapshot.nodes.into_iter().map(|n|serde_json::json!({"id":n.id,"world_position":n.world_position,"world_rotation":n.world_rotation})).collect();frames.push(serde_json::json!({"time":frame.time,"positions":frame.positions,"nodes":world}));}
    let displays:BTreeMap<_,_>=s.assets.iter().map(|(id,a)|(id.clone(),a.display.clone())).collect();std::fs::write(path,serde_json::json!({"poses":poses,"assets":displays,"controller_frames":frames,"duration":report.duration}).to_string()).unwrap();
   }
  }
 }
}

pub(super) fn editable_source_turret(state:&super::state::AppState,m:&Machine,settings:&mut BTreeMap<String,NodeSettings>){
 if state.profile!="ctx400"||!state.assets.get("turret").zip(native_bundle().sources.get("turret")).is_some_and(|(a,b)|a.source.step==b.step){return;}
 if let Some(s)=settings.get_mut("turret"){if s.body.is_none(){s.body=Some(Body{pocket_origin:None,constraints:vec![],profile:vec![],kind:"turret".into(),size:[m.turret_layout.body_radius*2.,m.turret_layout.body_radius*2.,m.turret_layout.body_depth],center:[0.,0.,m.turret_layout.body_depth/2.],rotation_deg:[0.,0.,0.],count:m.turret_station_count,layout:(&m.turret_layout).into()});}}
}
