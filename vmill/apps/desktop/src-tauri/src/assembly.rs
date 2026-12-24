//! Explicit user-defined mate points and one-to-parent rigid mates.
//! Does not infer joints/collision safety from approximate mesh bounds.
use serde::{Serialize,Deserialize};
use std::collections::BTreeMap;
use vmill_core::{Vec3,Mat3,Pose};
use vmill_machine::{Machine,mates::fixed_mount};
use super::{state::AppState,contracts::finite};

#[derive(Clone,Debug,Serialize,Deserialize)]
pub(super) struct MatePoint {
    pub node:String,pub id:String,pub position:[f64;3],pub rotation_deg:[f64;3],pub interface:String,
}
#[derive(Clone,Debug,Serialize,Deserialize)]
pub(super) struct FixedMate {
    #[serde(default="rigid_kind")] pub relation:String,#[serde(default)] pub motion:[f64;6],#[serde(default)] pub roll_deg:f64,
    pub child:String,pub child_point:String,pub parent:String,pub parent_point:String,pub flip:bool,pub offset_mm:f64,
}
fn rigid_kind()->String{"rigid".into()}
pub(super) fn rigid(m:&FixedMate)->bool{m.relation=="rigid"}
fn accepted_role(r:&str)->bool {matches!(r,"generic"|"face"|"pin"|"socket"|"point"|"axis"|"plane")}
fn compatible(a:&str,b:&str)->bool { a=="generic"||b=="generic"||matches!(a,"point"|"axis"|"plane")||matches!(b,"point"|"axis"|"plane")||(a=="face"&&b=="face")||(a=="pin"&&b=="socket")||(a=="socket"&&b=="pin") }
fn valid_name(id:&str)->bool{ !id.is_empty() && id.len()<=48 && id.bytes().all(|b|b.is_ascii_alphanumeric()||b==b'-'||b==b'_') && id!="origin" }
fn local(p:&MatePoint)->Result<Pose,String>{finite(&p.position)?;finite(&p.rotation_deg)?;if p.position.iter().any(|v|v.abs()>100000.)||p.rotation_deg.iter().any(|v|v.abs()>3600.){return Err("Mate point outside editor bounds".into());}Ok(Pose{origin:Vec3(p.position[0],p.position[1],p.position[2]),rotation:Mat3::euler_deg(p.rotation_deg[0],p.rotation_deg[1],p.rotation_deg[2])?})}
fn connector(s:&BTreeMap<(String,String),MatePoint>,node:&str,id:&str)->Result<(Pose,String),String>{
 if id=="origin" {return Ok((Pose::ID,"generic".into()));}
 let p=s.get(&(node.to_string(),id.to_string())).ok_or_else(||format!("Mate point {node}/{id} is missing"))?;
 Ok((local(p)?,p.interface.clone()))
}
fn fixed_pose(points:&BTreeMap<(String,String),MatePoint>,mate:&FixedMate)->Result<Pose,String>{
 let (child,child_role)=connector(points,&mate.child,&mate.child_point)?;
 let (parent,parent_role)=connector(points,&mate.parent,&mate.parent_point)?;
 if !compatible(&child_role,&parent_role){return Err(format!("Incompatible mate interfaces: {child_role} / {parent_role}"));}
 let base=mate_base(parent,mate)?;let motion=motion_pose(mate)?;
 Ok(base.then(motion).then(vmill_machine::mates::inverse_pose(child)))
}
fn editable(m:&Machine,child:&str,parent:&str)->Result<(),String>{
 let n=m.nodes.get(child).ok_or("Unknown child")?;
 if n.parent.as_deref()!=Some(parent) {return Err("Fixed mates currently require the direct parent. Reparenting and cross-branch joints are a future feature".into());}
 if n.axis.is_some() || super::parametric::pocket(child) {return Err("Machine joints and generated pockets keep their own kinematic placement; connect their mounted components instead".into());}
 Ok(())
}
pub(super) fn check(m:&Machine,points:&BTreeMap<(String,String),MatePoint>,mates:&BTreeMap<String,FixedMate>)->Result<(),String>{
 for ((node,id),p) in points {
   if &p.node!=node||&p.id!=id||!m.nodes.contains_key(node)||!valid_name(id)||!accepted_role(&p.interface){return Err("Invalid saved mate point".into());}
   local(p)?;
 }
 for (id,mate) in mates {
  if id!=&mate.child {return Err("Invalid fixed mate key".into());}
  editable(m,&mate.child,&mate.parent)?;
  let expected=fixed_pose(points,mate)?;let got=m.nodes[&mate.child].mount;
  if (expected.origin-got.origin).len()>1e-5 || (0..3).any(|i|(0..3).any(|j|(expected.rotation.0[i][j]-got.rotation.0[i][j]).abs()>1e-5)) {return Err("Fixed mate and saved mount disagree".into());}
 }
 Ok(())
}
pub(super) fn add_point(s:&mut AppState,node:String,id:String,position:[f64;3],rotation_deg:[f64;3],interface:String)->Result<(),String>{
 if !s.machine().nodes.contains_key(&node)||!valid_name(&id)||!accepted_role(&interface){return Err("Invalid mate point name, component or interface".into());}
 let p=MatePoint{node:node.clone(),id:id.clone(),position,rotation_deg,interface};local(&p)?;
 if s.mate_points.contains_key(&(node.clone(),id.clone())) {return Err("Mate point already exists".into());}
 s.mate_points.insert((node,id),p);Ok(())
}
pub(super) fn delete_point(s:&mut AppState,node:&str,id:&str)->Result<(),String>{
 if s.fixed_mates.values().any(|m|(m.child==node&&m.child_point==id)||(m.parent==node&&m.parent_point==id)) {return Err("Detach the fixed mate before deleting its point".into());}
 s.mate_points.remove(&(node.to_owned(),id.to_owned())).ok_or("Mate point not found")?;Ok(())
}
pub(super) fn fix(s:&mut AppState,child:String,child_point:String,parent_point:String,flip:bool,offset_mm:f64)->Result<(),String>{
 let parent=s.machine().nodes.get(&child).ok_or("Unknown component")?.parent.clone().ok_or("Cannot mate a root")?;
 editable(s.machine(),&child,&parent)?;
 let mate=FixedMate{relation:"rigid".into(),motion:[0.;6],roll_deg:0.,child:child.clone(),child_point,parent,parent_point,flip,offset_mm};let pose=fixed_pose(&s.mate_points,&mate)?;
 let mut candidate=s.machine().clone();candidate.nodes.get_mut(&child).ok_or("Missing child")?.mount=pose;
 candidate.validate()?;
 let mut mates=s.fixed_mates.clone();mates.insert(child.clone(),mate);check(&candidate,&s.mate_points,&mates)?;
 s.machine=Some(candidate);s.fixed_mates=mates;s.program.clear();Ok(())
}
pub(super) fn auto(s:&mut AppState,child:String,tolerance_mm:f64)->Result<String,String>{
 if !tolerance_mm.is_finite() || tolerance_mm<=0. || tolerance_mm>100. {return Err("Auto-mate tolerance must be 0..100 mm".into());}
 let parent=s.machine().nodes.get(&child).ok_or("Unknown component")?.parent.clone().ok_or("Cannot mate root")?;editable(s.machine(),&child,&parent)?;
 let poses=s.machine().evaluate(&s.machine().axis_snapshot())?;
 let child_pose=*poses.get(&child).ok_or("Missing child world pose")?;
 let parent_pose=*poses.get(&parent).ok_or("Missing parent world pose")?;
 let candidates=|node:&str|{
   let mut list=vec![("origin".to_string(),Pose::ID,"generic".to_string())];
   list.extend(s.mate_points.values().filter(|p|p.node==node).filter_map(|p|local(p).ok().map(|pose|(p.id.clone(),pose,p.interface.clone()))));list
 };
 let mut best:Option<(f64,String,String)>=None;
 for (cid,cp,ck) in candidates(&child){for (pid,pp,pk) in candidates(&parent){
   if !compatible(&ck,&pk){continue;}
   let gap=(child_pose.transform(cp.origin)-parent_pose.transform(pp.origin)).len();
   if gap>tolerance_mm{continue;}
   if best.as_ref().is_none_or(|(dist,_,_)|gap<*dist){best=Some((gap,cid.clone(),pid));}
 }}
 let (_,cid,pid)=best.ok_or("No compatible nearby connector within tolerance. Move component nearer or use the explicit Mate button")?;
 fix(s,child,cid.clone(),pid.clone(),false,0.)?;
 Ok(format!("Mated {cid} to {pid}"))
}
// A single 3D face click produces a local connector centre and outward normal.
// The resulting fixed mate uses the same persistent data as manually authored mates.
fn cross(a:Vec3,b:Vec3)->Vec3{Vec3(a.1*b.2-a.2*b.1,a.2*b.0-a.0*b.2,a.0*b.1-a.1*b.0)}
fn degrees(r:f64)->f64{r*180.0/std::f64::consts::PI}
fn euler_of(m:Mat3)->[f64;3]{
    let sy=(-m.0[2][0]).clamp(-1.,1.);let y=sy.asin();
    let (x,z)=if y.cos().abs()>1e-7 {(m.0[2][1].atan2(m.0[2][2]),m.0[1][0].atan2(m.0[0][0]))}
    else {(0.,(-m.0[0][1]).atan2(m.0[1][1]))};
    [degrees(x),degrees(y),degrees(z)]
}
fn orient_normal(direction:[f64;3])->Result<[f64;3],String>{
    finite(&direction)?;
    let z=Vec3(direction[0],direction[1],direction[2]).normalized()?;
    let reference=if z.2.abs()<0.9{Vec3(0.,0.,1.)}else{Vec3(0.,1.,0.)};
    let x=cross(reference,z).normalized()?;let y=cross(z,x).normalized()?;
    Ok(euler_of(Mat3([[x.0,y.0,z.0],[x.1,y.1,z.1],[x.2,y.2,z.2]])))
}
fn free_name(points:&BTreeMap<(String,String),MatePoint>,node:&str,prefix:&str)->Result<String,String>{
    (1..=10000).map(|i|format!("{prefix}-{i}")).find(|id|!points.contains_key(&(node.to_string(),id.clone()))).ok_or("Too many mate points".into())
}
fn commit_mate(s:&mut AppState,points:BTreeMap<(String,String),MatePoint>,mate:FixedMate)->Result<(),String>{
    if s.fixed_mates.contains_key(&mate.child){return Err("Already attached. Release the old mate first".into());}
    editable(s.machine(),&mate.child,&mate.parent)?;
    let new_mount=fixed_pose(&points,&mate)?;
    let mut candidate=s.machine().clone();
    candidate.nodes.get_mut(&mate.child).ok_or("Missing child")?.mount=new_mount;
    candidate.validate()?;
    let mut mates=s.fixed_mates.clone();mates.insert(mate.child.clone(),mate);
    check(&candidate,&points,&mates)?;
    s.machine=Some(candidate);s.mate_points=points;s.fixed_mates=mates;s.program.clear();Ok(())
}
pub(super) fn attach_surfaces(s:&mut AppState,child:String,child_position:[f64;3],child_normal:[f64;3],parent_position:[f64;3],parent_normal:[f64;3])->Result<(),String>{
    let parent=s.machine().nodes.get(&child).ok_or("Unknown component")?.parent.clone().ok_or("Root component cannot attach")?;
    editable(s.machine(),&child,&parent)?;
    let mut points=s.mate_points.clone();
    let cid=free_name(&points,&child,"face")?;let pid=free_name(&points,&parent,"face")?;
    let c=MatePoint{node:child.clone(),id:cid.clone(),position:child_position,rotation_deg:orient_normal(child_normal)?,interface:"face".into()};
    let p=MatePoint{node:parent.clone(),id:pid.clone(),position:parent_position,rotation_deg:orient_normal(parent_normal)?,interface:"face".into()};
    local(&c)?;local(&p)?;
    points.insert((child.clone(),cid.clone()),c);points.insert((parent.clone(),pid.clone()),p);
    commit_mate(s,points,FixedMate{relation:"rigid".into(),motion:[0.;6],roll_deg:0.,child,child_point:cid,parent,parent_point:pid,flip:true,offset_mm:0.})
}
// Dragging near a parent offers 'Lock here': preserve the existing mount exactly
// rather than inventing a mating orientation from axis-aligned placeholder bounds.
pub(super) fn lock_current(s:&mut AppState,child:String)->Result<(),String>{
    let n=s.machine().nodes.get(&child).ok_or("Unknown component")?;
    let parent=n.parent.clone().ok_or("Root component cannot attach")?;editable(s.machine(),&child,&parent)?;
    let mount=n.mount;
    let mut points=s.mate_points.clone();let pid=free_name(&points,&parent,"lock")?;
    let point=MatePoint{node:parent.clone(),id:pid.clone(),position:[mount.origin.0,mount.origin.1,mount.origin.2],rotation_deg:euler_of(mount.rotation),interface:"generic".into()};
    local(&point)?;points.insert((parent.clone(),pid.clone()),point);
    // Do not round-trip the mount through Euler angles: locking must not move the part.
    let mate=FixedMate{relation:"rigid".into(),motion:[0.;6],roll_deg:0.,child:child.clone(),child_point:"origin".into(),parent,parent_point:pid,flip:false,offset_mm:0.};
    if s.fixed_mates.contains_key(&child){return Err("Already attached. Release the old mate first".into());}
    let expected=fixed_pose(&points,&mate)?;
    if (expected.origin-mount.origin).len()>1e-5 || (0..3).any(|i|(0..3).any(|j|(expected.rotation.0[i][j]-mount.rotation.0[i][j]).abs()>1e-5)){return Err("Cannot lock orientation without moving component".into());}
    let mut mates=s.fixed_mates.clone();mates.insert(child,mate);
    check(s.machine(),&points,&mates)?;s.mate_points=points;s.fixed_mates=mates;s.program.clear();Ok(())
}
pub(super) fn remove_child(s:&mut AppState,id:&str){s.fixed_mates.remove(id);s.mate_points.retain(|(node,_),_|node!=id);}
#[cfg(test)] mod tests{
 use super::*;
 use super::super::state::AppState;
 #[test] fn attach_and_lock_follow_parent(){
  let mut s=AppState::new();let m=s.machine_mut();m.add_node(vmill_machine::Node{id:"holder-1".into(),parent:Some("station-1".into()),mount:Pose::translated(Vec3(5.,0.,8.)),axis:None,geometry_uri:None}).unwrap();
  add_point(&mut s,"holder-1".into(),"shaft".into(),[5.,0.,0.],[0.,0.,0.],"pin".into()).unwrap();
  add_point(&mut s,"station-1".into(),"bore".into(),[10.,0.,2.],[0.,0.,0.],"socket".into()).unwrap();
  fix(&mut s,"holder-1".into(),"shaft".into(),"bore".into(),false,0.).unwrap();
  let saved=s.machine().nodes["holder-1"].mount;
  let initial=s.machine().pose_of("holder-1").unwrap();
  s.machine_mut().index_station(2).unwrap();
  assert_eq!(saved,s.machine().nodes["holder-1"].mount);
  assert_ne!(initial,s.machine().pose_of("holder-1").unwrap());
  check(s.machine(),&s.mate_points,&s.fixed_mates).unwrap();
  assert!(delete_point(&mut s,"holder-1","shaft").is_err());
 }
 #[test] fn proximity_auto_mate_only_when_near(){
  let mut s=AppState::new();s.machine_mut().add_node(vmill_machine::Node{id:"part-1".into(),parent:Some("chuck".into()),mount:Pose::translated(Vec3(0.,0.,4.)),axis:None,geometry_uri:None}).unwrap();
  assert!(auto(&mut s,"part-1".into(),2.).is_err());assert!(s.fixed_mates.is_empty());
  assert!(auto(&mut s,"part-1".into(),5.).is_ok());assert!(s.fixed_mates.contains_key("part-1"));
  assert_eq!(s.machine().nodes["part-1"].mount,Pose::ID);
 }
 #[test] fn click_face_to_face_is_atomic_and_follows_turret(){
  let mut s=AppState::new();s.machine_mut().add_node(vmill_machine::Node{id:"holder-1".into(),parent:Some("station-1".into()),mount:Pose::translated(Vec3(100.,0.,0.)),axis:None,geometry_uri:None}).unwrap();
  attach_surfaces(&mut s,"holder-1".into(),[0.,0.,10.],[0.,0.,-1.],[5.,0.,0.],[0.,0.,1.]).unwrap();
  assert_eq!(s.fixed_mates.len(),1);
  let mount=s.machine().nodes["holder-1"].mount;
  let parent= s.machine().pose_of("station-1").unwrap();let before=s.machine().pose_of("holder-1").unwrap();
  let point=mount.transform(Vec3(0.,0.,10.));assert!((point-Vec3(5.,0.,0.)).len()<1e-7);
  s.machine_mut().index_station(2).unwrap();assert_ne!(before,s.machine().pose_of("holder-1").unwrap());assert_ne!(parent,s.machine().pose_of("station-1").unwrap());
  check(s.machine(),&s.mate_points,&s.fixed_mates).unwrap();
 }
 #[test] fn lock_current_keeps_exact_mount_and_rejects_invalid(){
  let mut s=AppState::new();s.machine_mut().add_node(vmill_machine::Node{id:"tool-1".into(),parent:Some("station-1".into()),mount:Pose{origin:Vec3(1.,2.,3.),rotation:Mat3::euler_deg(13.,42.,17.).unwrap()},axis:None,geometry_uri:None}).unwrap();
  let saved=s.machine().nodes["tool-1"].mount;
  lock_current(&mut s,"tool-1".into()).unwrap();assert_eq!(saved,s.machine().nodes["tool-1"].mount);
  assert!(attach_surfaces(&mut s,"tool-1".into(),[0.;3],[0.,0.,1.],[0.;3],[0.,0.,-1.]).is_err());
  assert_eq!(s.fixed_mates.len(),1);assert_eq!(s.mate_points.len(),1);
  check(s.machine(),&s.mate_points,&s.fixed_mates).unwrap();
 }
 #[test] fn invalid_face_does_not_change_state(){
  let mut s=AppState::new();s.machine_mut().add_node(vmill_machine::Node{id:"part-1".into(),parent:Some("chuck".into()),mount:Pose::ID,axis:None,geometry_uri:None}).unwrap();
  assert!(attach_surfaces(&mut s,"part-1".into(),[0.;3],[0.;3],[0.;3],[0.,0.,1.]).is_err());
  assert!(s.fixed_mates.is_empty()&&s.mate_points.is_empty());
 }
 #[test] fn wrong_parent_and_role_rejected_without_mutation(){
  let mut s=AppState::new();let m=s.machine_mut();m.add_node(vmill_machine::Node{id:"part-1".into(),parent:Some("chuck".into()),mount:Pose::ID,axis:None,geometry_uri:None}).unwrap();
  add_point(&mut s,"part-1".into(),"pin".into(),[0.;3],[0.;3],"pin".into()).unwrap();
  add_point(&mut s,"chuck".into(),"socket".into(),[0.;3],[0.;3],"pin".into()).unwrap();
  assert!(fix(&mut s,"part-1".into(),"pin".into(),"socket".into(),false,0.).is_err());
  assert!(!s.fixed_mates.contains_key("part-1"));
 }
}

fn mate_base(parent:Pose,m:&FixedMate)->Result<Pose,String>{
 if !m.roll_deg.is_finite()||m.roll_deg.abs()>3600.{return Err("Invalid connector roll".into());}
 Ok(fixed_mount(Pose::ID,parent,m.flip,m.offset_mm)?.then(Pose{origin:Vec3::ZERO,rotation:Mat3::euler_deg(0.,0.,m.roll_deg)?}))
}
fn allowed(kind:&str)->Result<[bool;6],String>{match kind{
 "rigid"=>Ok([false;6]),"planar"=>Ok([true,true,false,false,false,true]),"concentric"=>Ok([false,false,true,false,false,true]),"point"=>Ok([false,false,false,true,true,true]),_=>Err("Unknown connection relation".into())}}
fn motion_pose(m:&FixedMate)->Result<Pose,String>{let mask=allowed(&m.relation)?;for(i,v)in m.motion.iter().enumerate(){if !v.is_finite()||v.abs()>100000.||!mask[i]&&v.abs()>1e-8{return Err("Invalid constrained motion".into());}}Ok(Pose{origin:Vec3(m.motion[0],m.motion[1],m.motion[2]),rotation:Mat3::euler_deg(m.motion[3],m.motion[4],m.motion[5])?})}
pub(super) fn project_mount(points:&BTreeMap<(String,String),MatePoint>,m:&mut FixedMate,desired:Pose)->Result<Pose,String>{
 if rigid(m){return Err("Rigid connection: release it before moving the component".into());}
 let(child,_)=connector(points,&m.child,&m.child_point)?;let(parent,_)=connector(points,&m.parent,&m.parent_point)?;
 let relative=vmill_machine::mates::inverse_pose(mate_base(parent,m)?).then(desired).then(child);let angles=euler_of(relative.rotation);
 let raw=[relative.origin.0,relative.origin.1,relative.origin.2,angles[0],angles[1],angles[2]];let mask=allowed(&m.relation)?;
 for i in 0..6{m.motion[i]=if mask[i]{raw[i]}else{0.};}fixed_pose(points,m)
}
#[derive(Clone,Debug,Deserialize)]
pub(super) struct Endpoint{pub node:String,#[serde(default)]pub reference:Option<String>,#[serde(default)]pub point:Option<[f64;3]>,#[serde(default)]pub direction:Option<[f64;3]>}
fn endpoint(s:&AppState,e:&Endpoint)->Result<(Pose,bool),String>{
 if !s.machine().nodes.contains_key(&e.node){return Err("Reference component missing".into());}
 if let Some(key)=&e.reference{
  if key=="mount-origin"{return Ok((Pose::ID,true));}
  if key=="body-axis"{let b=s.node_settings.get(&e.node).and_then(|n|n.body.as_ref()).ok_or("No configured body axis")?;return Ok((Pose{origin:Vec3(b.center[0],b.center[1],b.center[2]),rotation:Mat3::euler_deg(b.rotation_deg[0],b.rotation_deg[1],b.rotation_deg[2])?},true));}
  if key=="joint-axis"{let n=&s.machine().nodes[&e.node];let axis=n.axis.as_ref().ok_or("No joint axis")?;let a=&s.machine().axes[axis];let unit=match &a.joint{vmill_machine::JointType::Linear{unit,..}|vmill_machine::JointType::Rotary{unit}=>*unit};let r=orient_normal([unit.0,unit.1,unit.2])?;return Ok((Pose{origin:s.machine().pivot(axis),rotation:Mat3::euler_deg(r[0],r[1],r[2])?},true));}

  if let Some(id)=key.strip_prefix("connector:"){return Ok((connector(&s.mate_points,&e.node,id)?.0,true));}
  let r=s.assets.get(&e.node).ok_or("No CAD source for this reference")?.display.reference(key)?;
  return Ok((Pose{origin:r.point,rotation:if let Some(d)=r.direction{{let a=orient_normal([d.0,d.1,d.2])?;Mat3::euler_deg(a[0],a[1],a[2])?}}else{Mat3::ID}},r.direction.is_some()));
 }
 let p=e.point.ok_or("Pick a reference first")?;finite(&p)?;
 let rotation=if let Some(d)=e.direction{let a=orient_normal(d)?;Mat3::euler_deg(a[0],a[1],a[2])?}else{Mat3::ID};
 if p.iter().any(|v|v.abs()>100000.){return Err("Reference outside editor bounds".into());}
 Ok((Pose{origin:Vec3(p[0],p[1],p[2]),rotation},e.direction.is_some()))
}
pub(super) fn save_reference(s:&mut AppState,e:Endpoint,id:String,kind:String)->Result<(),String>{
 let(pose,directed)=endpoint(s,&e)?;if matches!(kind.as_str(),"axis"|"plane")&&!directed{return Err("This reference has no direction".into());}
 add_point(s,e.node,id,[pose.origin.0,pose.origin.1,pose.origin.2],euler_of(pose.rotation),kind)
}
pub(super) fn connect(s:&mut AppState,source:Endpoint,target:Endpoint,relation:String,persistent:bool,flip:bool,offset:f64,roll:f64)->Result<(),String>{
 if s.is_locked(&source.node){return Err("Unlock the moving component first".into());}
 let(cp,cd)=endpoint(s,&source)?;let(pp,pd)=endpoint(s,&target)?;
 if matches!(relation.as_str(),"planar"|"concentric")&&(!cd||!pd){return Err("This relation needs two directional references".into());}allowed(&relation)?;
 if source.node==target.node{return Err("Select references on two different components".into());}
 let mut candidate=s.machine().clone();let poses=candidate.evaluate(&candidate.axis_snapshot())?;
 let original_parent=candidate.nodes[&source.node].parent.clone();let previous=vmill_machine::mates::inverse_pose(poses[&target.node]).then(poses[&source.node]);
 let n=candidate.nodes.get_mut(&source.node).ok_or("Missing moving component")?;
 if n.parent.is_none()||n.axis.is_some()||super::parametric::pocket(&source.node){return Err("Select a mounted component, not a root, machine joint or generated pocket".into());}
 n.parent=Some(target.node.clone());n.mount=previous;candidate.validate_graph()?;editable(&candidate,&source.node,&target.node)?;
 let mut points=s.mate_points.clone();let cid=free_name(&points,&source.node,"connect")?;let pid=free_name(&points,&target.node,"connect")?;
 points.insert((source.node.clone(),cid.clone()),MatePoint{node:source.node.clone(),id:cid.clone(),position:[cp.origin.0,cp.origin.1,cp.origin.2],rotation_deg:euler_of(cp.rotation),interface:"generic".into()});
 points.insert((target.node.clone(),pid.clone()),MatePoint{node:target.node.clone(),id:pid.clone(),position:[pp.origin.0,pp.origin.1,pp.origin.2],rotation_deg:euler_of(pp.rotation),interface:"generic".into()});
 let mut mate=FixedMate{relation,motion:[0.;6],roll_deg:roll,child:source.node.clone(),child_point:cid,parent:target.node.clone(),parent_point:pid,flip,offset_mm:offset};
 let mount=if !persistent&&(!cd||!pd){
 let target=super::cad::Reference{point:pp.origin+pp.rotation.apply(Vec3(0.,0.,offset)),direction:if pd{Some(pp.rotation.apply(Vec3(0.,0.,1.)))}else{None}};
 let child=super::cad::Reference{point:cp.origin,direction:if cd{Some(cp.rotation.apply(Vec3(0.,0.,1.)))}else{None}};
 super::cad::align(previous,child,target,flip,roll)?
 }else if rigid(&mate){fixed_pose(&points,&mate)?}else{project_mount(&points,&mut mate,previous)?};
 if !persistent{let parent=original_parent.ok_or("Moving component has no parent")?;let n=candidate.nodes.get_mut(&source.node).unwrap();n.parent=Some(parent.clone());n.mount=vmill_machine::mates::inverse_pose(poses[&parent]).then(poses[&target.node]).then(mount);}else{candidate.nodes.get_mut(&source.node).unwrap().mount=mount;}candidate.validate()?;
 let mut mates=s.fixed_mates.clone();mates.remove(&source.node);if persistent{mates.insert(source.node.clone(),mate);}
 check(&candidate,&points,&mates)?;s.machine=Some(candidate);s.fixed_mates=mates;if persistent{s.mate_points=points;}s.program.clear();Ok(())
}

#[cfg(test)]mod connection_regressions{
 use super::*;use super::super::{state::AppState,project};
 fn state()->AppState{let mut s=AppState::new();s.machine_mut().add_node(vmill_machine::Node{id:"part-99".into(),parent:Some("chuck".into()),axis:None,geometry_uri:None,mount:Pose{origin:Vec3(3.,4.,5.),rotation:Mat3::euler_deg(10.,20.,30.).unwrap()}}).unwrap();s}
 fn reference(node:&str)->Endpoint{Endpoint{node:node.into(),reference:None,point:Some([0.;3]),direction:Some([0.,0.,1.])}}
 fn attach(s:&mut AppState,kind:&str){connect(s,reference("part-99"),reference("chuck"),kind.into(),true,false,0.,0.).unwrap();}
 fn close(a:Pose,b:Pose){assert!((a.origin-b.origin).len()<1e-7);for i in 0..3{for j in 0..3{assert!((a.rotation.0[i][j]-b.rotation.0[i][j]).abs()<1e-7);}}}
 #[test]fn planar_motion_keeps_two_slides_and_normal_rotation(){let mut s=state();attach(&mut s,"planar");let mut m=s.fixed_mates["part-99"].clone();let desired=Pose{origin:Vec3(9.,8.,7.),rotation:Mat3::euler_deg(50.,60.,70.).unwrap()};let p=project_mount(&s.mate_points,&mut m,desired).unwrap();close(p,Pose{origin:Vec3(9.,8.,0.),rotation:Mat3::euler_deg(0.,0.,70.).unwrap()});}
 #[test]fn concentric_motion_keeps_axis_slide_and_rotation(){let mut s=state();attach(&mut s,"concentric");let mut m=s.fixed_mates["part-99"].clone();let p=project_mount(&s.mate_points,&mut m,Pose{origin:Vec3(9.,8.,7.),rotation:Mat3::euler_deg(50.,60.,70.).unwrap()}).unwrap();close(p,Pose{origin:Vec3(0.,0.,7.),rotation:Mat3::euler_deg(0.,0.,70.).unwrap()});}
 #[test]fn point_connection_keeps_rotation_but_not_translation(){let mut s=state();attach(&mut s,"point");let mut m=s.fixed_mates["part-99"].clone();let rotation=Mat3::euler_deg(15.,25.,35.).unwrap();let p=project_mount(&s.mate_points,&mut m,Pose{origin:Vec3(9.,8.,7.),rotation}).unwrap();close(p,Pose{origin:Vec3::ZERO,rotation});}
 #[test]fn rigid_connection_removes_motion_and_old_records_reopen(){let mut s=state();attach(&mut s,"rigid");let mut m=s.fixed_mates["part-99"].clone();assert!(project_mount(&s.mate_points,&mut m,Pose::ID).is_err());let mut value:serde_json::Value=serde_json::from_str(&project::export(&s).unwrap()).unwrap();for m in value["fixed_mates"].as_array_mut().unwrap(){let o=m.as_object_mut().unwrap();o.remove("relation");o.remove("motion");o.remove("roll_deg");}let mut next=AppState::new();project::import(&mut next,&serde_json::to_string(&value).unwrap()).unwrap();assert!(rigid(&next.fixed_mates["part-99"]));}
 #[test]fn position_only_from_points_preserves_rotation_and_creates_no_mate(){let mut s=state();let before=s.machine().nodes["part-99"].mount;let mut a=reference("part-99");a.direction=None;let mut b=reference("chuck");b.direction=None;b.point=Some([10.,20.,30.]);connect(&mut s,a,b,"rigid".into(),false,false,0.,0.).unwrap();close(s.machine().nodes["part-99"].mount,Pose{origin:Vec3(10.,20.,30.),rotation:before.rotation});assert!(s.fixed_mates.is_empty()&&s.mate_points.is_empty());}
 #[test]fn cross_branch_connection_follows_turret_and_reopens(){let mut s=state();connect(&mut s,reference("part-99"),reference("station-2"),"concentric".into(),true,false,0.,0.).unwrap();assert_eq!(s.machine().nodes["part-99"].parent.as_deref(),Some("station-2"));let before=s.machine().pose_of("part-99").unwrap();s.machine_mut().index_station(3).unwrap();assert_ne!(before.origin,s.machine().pose_of("part-99").unwrap().origin);let text=project::export(&s).unwrap();let mut next=AppState::new();project::import(&mut next,&text).unwrap();close(next.machine().pose_of("part-99").unwrap(),s.machine().pose_of("part-99").unwrap());assert_eq!(next.fixed_mates["part-99"].relation,"concentric");}
 #[test]fn cycles_and_invalid_reference_leave_the_existing_assembly_unchanged(){let mut s=state();s.machine_mut().add_node(vmill_machine::Node{id:"nested-child".into(),parent:Some("part-99".into()),axis:None,geometry_uri:None,mount:Pose::ID}).unwrap();let text=project::export(&s).unwrap();assert!(connect(&mut s,reference("part-99"),reference("nested-child"),"rigid".into(),true,false,0.,0.).is_err());assert_eq!(project::export(&s).unwrap(),text);let mut bad=reference("chuck");bad.direction=Some([0.;3]);assert!(connect(&mut s,reference("part-99"),bad,"planar".into(),true,false,0.,0.).is_err());assert_eq!(project::export(&s).unwrap(),text);}
 #[test]fn named_axis_and_point_references_can_be_reused(){let mut s=state();let mut e=reference("chuck");e.direction=Some([0.,1.,0.]);save_reference(&mut s,e,"axis-1".into(),"axis".into()).unwrap();let(p,_) = connector(&s.mate_points,"chuck","axis-1").unwrap();assert!((p.rotation.apply(Vec3(0.,0.,1.))-Vec3(0.,1.,0.)).len()<1e-8);let mut target=reference("chuck");target.reference=Some("connector:axis-1".into());connect(&mut s,reference("part-99"),target,"concentric".into(),true,false,0.,0.).unwrap();check(s.machine(),&s.mate_points,&s.fixed_mates).unwrap();}
 #[test]fn new_turret_defaults_to_30_by_70_holes_and_saved_off_remains_off(){let mut s=state();assert!(s.machine().turret_layout.pocket_cut);assert_eq!(s.machine().turret_layout.pocket_diameter,30.);assert_eq!(s.machine().turret_layout.pocket_depth,70.);s.machine_mut().turret_layout.pocket_cut=false;let mut next=AppState::new();project::import(&mut next,&project::export(&s).unwrap()).unwrap();assert!(!next.machine().turret_layout.pocket_cut);}
}

#[cfg(test)]mod preset_connection_reopen{
 use super::*;use super::super::{state::AppState,project};
 fn e(node:&str)->Endpoint{Endpoint{node:node.into(),reference:Some("mount-origin".into()),point:None,direction:None}}
 #[test]fn explicit_connection_can_reparent_a_non_joint_preset_and_reopen(){let mut s=AppState::new();connect(&mut s,e("headstock"),e("station-2"),"rigid".into(),true,false,0.,0.).unwrap();let mut next=AppState::new();project::import(&mut next,&project::export(&s).unwrap()).unwrap();assert_eq!(next.machine().nodes["headstock"].parent.as_deref(),Some("station-2"));}
 #[test]fn placement_only_preserves_the_original_parent(){let mut s=AppState::new();let parent=s.machine().nodes["chuck"].parent.clone();connect(&mut s,e("chuck"),e("station-2"),"rigid".into(),false,false,0.,0.).unwrap();assert_eq!(s.machine().nodes["chuck"].parent,parent);let mut next=AppState::new();project::import(&mut next,&project::export(&s).unwrap()).unwrap();}
}
