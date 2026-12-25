//! VMill Desktop: single Rust authority for machine kinematics and NC motion.
//! Preview only. No CNC controller connection, collision guarantees, or NC export.
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]
use serde::Serialize;
use tauri::{State,Emitter};
use vmill_core::{Mat3, Pose, Vec3};
use vmill_machine::{Machine,Node};
use tooling::dynamic;
#[cfg(test)] use vmill_machine::StationOrientation;
use std::collections::BTreeMap;
mod cad;
mod state;
mod parametric;
mod sketch;
mod ctx400;
mod face_feature;
mod contracts;
mod project;
mod legacy_browser;
mod legacy_primitives;
mod native_cam;
mod native_update;
mod native_apt;
mod native_motion;
mod native_playback;
mod native_milling;
mod recovered_controller;
mod material_demo;
mod stock_removal;
mod topsolid_export;
mod tooling;
mod assembly;
mod kits;
use state::*;
use contracts::*;
use project::*;
use tooling::*;
use cad::{CadProvider,OcctProvider,Asset,Source,Display};
use vmill_nc::{parse, Motion};

#[tauri::command]
async fn import_topsolid_cam(app:tauri::AppHandle,s:State<'_,SharedState>)->Result<MachineSnapshot,String>{
    let output=app.clone();
    let source=tauri::async_runtime::spawn_blocking(move||topsolid_export::export_current(None,move|line|{let _=output.emit("topsolid-import-output",line);})).await.map_err(|e|e.to_string())??;
    let _=app.emit("topsolid-import-output","Importing STEP geometry and native machine data…");
    let next=tauri::async_runtime::spawn_blocking(move||{let mut next=AppState::default();native_cam::import(&mut next,&source)?;Ok::<_,String>(next)}).await.map_err(|e|e.to_string())??;
    let view=snapshot(&next)?;*lock(&s)?=next;Ok(view)
}
#[tauri::command]
async fn update_topsolid_cam(app:tauri::AppHandle,s:State<'_,SharedState>)->Result<MachineSnapshot,String>{
    let previous=lock(&s)?.clone();
    let saved=native_cam::export(&previous)?;
    let expected=previous.cam_package.as_ref().and_then(|p|p["cam_document_id"].as_str()).ok_or("Saved native CAM identity missing")?.to_owned();
    let output=app.clone();
    let source=tauri::async_runtime::spawn_blocking(move||topsolid_export::export_current(Some(&expected),move|line|{let _=output.emit("topsolid-import-output",line);})).await.map_err(|e|e.to_string())??;
    let _=app.emit("topsolid-import-output","Comparing native changes and preserving VMill edits...");
    let(next,report)=tauri::async_runtime::spawn_blocking(move||native_update::refresh(&previous,&source,&OcctProvider)).await.map_err(|e|e.to_string())??;
    let view=snapshot(&next)?;
    let mut current=lock(&s)?;
    if native_cam::export(&current)?!=saved{return Err("Project changed while updating. Update cancelled; current project retained.".into());}
    *current=next;drop(current);
    let _=app.emit("topsolid-import-output",report.line());Ok(view)
}
#[tauri::command]
fn topsolid_import_log()->Result<String,String>{topsolid_export::import_log()}
#[tauri::command]
fn cam_transfer_details(s:State<'_,SharedState>)->Result<serde_json::Value,String>{
    let a=lock(&s)?;let p=a.cam_package.as_ref().ok_or("No native CAM package open")?;
    let nc_files:Vec<_>=p["nc"]["files"].as_array().into_iter().flatten().map(|f|serde_json::json!({"key":f["key"],"name":f["name"],"controller":f["controller"]})).collect();
    Ok(serde_json::json!({"cam":p["cam"],"cam_document_id":p["cam_document_id"],"tools":p["tools"],"operations":p["operations"],"geometry":p["geometry"],"native_setup":p["native_setup"],"asset_nodes":p["asset_nodes"],"assets":p["assets"].as_array().into_iter().flatten().map(|a|serde_json::json!({"id":a["id"],"label":a["label"],"group":a["group"],"source_document_id":a["source_document_id"]})).collect::<Vec<_>>(),"evidence":p["evidence"],"mounting":p["mounting"],"trajectories":p["trajectories"],"apt_mapping":native_apt::analyze(p),"native_motion":native_motion::analyze(p),"milling_path":native_milling::path(p),"nc":{"status":p["nc"]["status"],"controller":p["nc"]["controller"],"files":nc_files}}))
}
#[tauri::command]
fn machine_snapshot(s: State<'_, SharedState>) -> Result<MachineSnapshot, String> { snapshot(&*lock(&s)?) }
#[tauri::command]
fn jog_axis(s: State<'_, SharedState>, letter:String, delta:f64) -> Result<MachineSnapshot,String> {
    finite(&[delta])?;
    let mut a = lock(&s)?;a.machine_mut().jog(&letter,delta)?;a.program.clear();snapshot(&a)
}
fn tools_index_axis(m:&vmill_machine::Machine,letter:&str)->bool{m.resources.carriers.values().any(|c|c.turret.is_some()&&c.indexing_axis.as_deref()==Some(letter))}
#[tauri::command]
fn set_axis(s: State<'_, SharedState>, letter:String, value:f64) -> Result<MachineSnapshot,String> {
    finite(&[value])?;
    let mut a=lock(&s)?;a.machine_mut().set_axis(&letter,value)?;if tools_index_axis(a.machine(),&letter){a.active_cuts=Some(std::collections::BTreeSet::new());}a.program.clear();snapshot(&a)
}
#[tauri::command]
fn invert_axis(s:State<'_,SharedState>,letter:String)->Result<MachineSnapshot,String>{let mut a=lock(&s)?;a.machine_mut().invert_axis(&letter)?;a.program.clear();snapshot(&a)}
#[tauri::command]
fn index_turret(s: State<'_, SharedState>, station:u32) -> Result<MachineSnapshot,String> {
    let mut a=lock(&s)?;a.machine_mut().index_station(station)?;a.active_cuts=None;a.program.clear();snapshot(&a)
}
#[tauri::command]
fn set_station_count(s: State<'_, SharedState>, count:u32) -> Result<MachineSnapshot,String> {
    if !(2..=32).contains(&count) { return Err("station count must be 2..32".into()); }
    let mut a=lock(&s)?;
    if !a.machine().axes.contains_key("T") {return Err("Selected machine has no indexed turret".into());}
    let mut m=a.machine().clone();let mut settings=a.node_settings.clone();m.turret_station_count=count;if count!=a.machine().turret_station_count{ctx400::editable_source_turret(&a,&m,&mut settings);}m.turret_layout.station_overrides.retain(|n,_|*n<=count);
    let axis=m.axes.get_mut("T").ok_or("turret axis missing")?;
    let reversed=matches!(&axis.joint,vmill_machine::JointType::Rotary{unit} if unit.2<0.);let end=360.-360./count as f64;axis.min=if reversed{0.}else{-end};axis.max=if reversed{end}else{0.};axis.position=0.0;axis.home=0.0;
    sync_pockets(&mut m)?;let active=m.turret_active.min(count);m.index_station(active)?;m.validate()?;if let Some(b)=settings.get_mut("turret").and_then(|s|s.body.as_mut()){if b.kind=="turret"{b.count=count;b.layout=(&m.turret_layout).into();}}
    parametric::apply_pocket_offsets(&mut m,&settings)?;m.validate()?;settings.retain(|id,_|m.nodes.contains_key(id));a.node_settings=settings;a.machine=Some(m);a.program.clear();snapshot(&a)
}
#[tauri::command]
fn configure_axis(s:State<'_,SharedState>,config:AxisConfig)->Result<MachineSnapshot,String>{
 let mut a=lock(&s)?;let mut m=a.machine().clone();apply_axis_config(&mut m,&config)?;
 if config.letter=="T"{sync_pockets(&mut m)?;parametric::apply_pocket_offsets(&mut m,&a.node_settings)?;}
 m.validate()?;a.machine=Some(m);a.program.clear();snapshot(&a)
}
#[tauri::command]
fn configure_turret(s:State<'_,SharedState>,layout:LayoutRecord)->Result<MachineSnapshot,String>{
 let mut a=lock(&s)?;if !a.machine().axes.contains_key("T"){return Err("Selected machine has no indexed turret".into());}let mut m=a.machine().clone();let mut settings=a.node_settings.clone();m.turret_layout=layout.try_into()?;if serde_json::to_string(&LayoutRecord::from(&m.turret_layout)).ok()!=serde_json::to_string(&LayoutRecord::from(&a.machine().turret_layout)).ok(){ctx400::editable_source_turret(&a,&m,&mut settings);}sync_pockets(&mut m)?;if let Some(b)=settings.get_mut("turret").and_then(|s|s.body.as_mut()){if b.kind=="turret"{b.layout=(&m.turret_layout).into();}}parametric::apply_pocket_offsets(&mut m,&settings)?;m.validate()?;a.node_settings=settings;a.machine=Some(m);a.program.clear();snapshot(&a)
}
#[tauri::command]
fn update_mount(s: State<'_,SharedState>,id:String,position:[f64;3],rotation_deg:[f64;3]) -> Result<MachineSnapshot,String> {
    finite(&position)?;finite(&rotation_deg)?;
    if position.iter().any(|v| v.abs()>100000.0) || rotation_deg.iter().any(|v|v.abs()>3600.0) {
        return Err("mount outside editor bounds".into());
    }
    let mut a=lock(&s)?;
    if a.is_locked(&id){return Err("Component locked in object tree".into());}
    if a.fixed_mates.get(&id).is_some_and(assembly::rigid){return Err("This component has a rigid mate. Release it before moving it".into());}
    let mut m=a.machine().clone();let mut settings=a.node_settings.clone();let mut pose=Pose{origin:Vec3(position[0],position[1],position[2]),rotation:Mat3::euler_deg(rotation_deg[0],rotation_deg[1],rotation_deg[2])?};let mut mates=a.fixed_mates.clone();if let Some(mate)=mates.get_mut(&id){pose=assembly::project_mount(&a.mate_points,mate,pose)?;}
    if parametric::pocket(&id){parametric::set_pocket_mount(&mut m,&mut settings,&id,pose)?;}else{m.nodes.get_mut(&id).ok_or_else(||format!("unknown component {id}"))?.mount=pose;}
    m.validate()?;assembly::check(&m,&a.mate_points,&mates)?;a.machine=Some(m);a.fixed_mates=mates;a.node_settings=settings;a.program.clear();snapshot(&a)
}
#[tauri::command]
fn reset_machine(s:State<'_,SharedState>) -> Result<MachineSnapshot,String> {
    let mut a=lock(&s)?;if a.cam_package.is_some(){let homes:Vec<_>=a.machine().axes.values().map(|v|(v.letter.clone(),v.home)).collect();for(id,home)in homes{a.machine_mut().set_axis(&id,home)?;}return snapshot(&a);}
    let profile=a.profile.clone();let native=profile=="ctx400"&&!a.assets.is_empty();*a=if native{ctx400::native_state()?}else{AppState::new_for(&profile)?};snapshot(&a)
}

#[tauri::command]
fn new_machine(s:State<'_,SharedState>,profile:String)->Result<MachineSnapshot,String>{
    let next=if profile=="ctx400"{ctx400::native_state()?}else{AppState::new_for(&profile)?};
    let mut a=lock(&s)?;*a=next;snapshot(&a)
}
#[tauri::command]
fn configure_body(s:State<'_,SharedState>,id:String,mut body:Option<parametric::Body>)->Result<MachineSnapshot,String>{
 let mut a=lock(&s)?;if !a.machine().nodes.contains_key(&id)||parametric::derived(&id){return Err("Select a machine component".into());}
 if a.is_locked(&id){return Err("Unlock the component before changing its geometry".into());}
 if id=="turret"{if let Some(b)=&mut body{if b.kind=="turret"&&b.pocket_origin.is_none(){let old=a.node_settings.get(&id).and_then(|s|s.body.as_ref());b.pocket_origin=Some(parametric::PocketPose{position:old.map_or(b.center,|v|v.center),rotation_deg:old.map_or(b.rotation_deg,|v|v.rotation_deg)});}}}
 let mut settings=a.node_settings.clone();settings.entry(id).or_default().body=body;
 let mut m=a.machine().clone();parametric::sync(&mut m,&settings)?;assembly::check(&m,&a.mate_points,&a.fixed_mates)?;
 settings.retain(|id,_|m.nodes.contains_key(id));a.machine=Some(m);a.node_settings=settings;a.program.clear();snapshot(&a)
}
#[tauri::command]
fn set_node_settings(s:State<'_,SharedState>,id:String,label:Option<String>,hidden:Option<bool>,locked:Option<bool>,color:Option<String>)->Result<MachineSnapshot,String>{
    let mut a=lock(&s)?;
    if !a.machine().nodes.contains_key(&id){return Err("Unknown component".into());}
    let mut setting=a.node_settings.get(&id).cloned().unwrap_or_default();
    if let Some(v)=label {
        if v.len()>72 || v.chars().any(char::is_control){return Err("Label too long or invalid".into());}
        setting.label=v.trim().to_string();
    }
    if let Some(v)=color {if !v.is_empty() && !state::valid_color(&v){return Err("Invalid component color".into());}setting.color=if v.is_empty(){None}else{Some(v)};}
    // Collisions count only the tool in the spindle, so only the path may choose it.
    if hidden.is_some() && id.starts_with("spindle-tool:"){return Err("The path chooses the tool in the spindle. Use Tools in the toolbar to hide it.".into());}
    if let Some(v)=hidden {setting.hidden=v;}
    if let Some(v)=locked {setting.locked=v;}
    if setting.label.is_empty() && !setting.hidden && !setting.locked && setting.color.is_none() && setting.body.is_none() {a.node_settings.remove(&id);}
    else {a.node_settings.insert(id,setting);}
    snapshot(&a)
}
#[tauri::command]
fn reparent_component(s:State<'_,SharedState>,id:String,parent:String)->Result<MachineSnapshot,String>{
    let mut a=lock(&s)?;
    if a.is_locked(&id)||a.fixed_mates.contains_key(&id){return Err("Unlock and detach component before moving it".into());}
    if !id.starts_with("part-") || !dynamic(&id){return Err("Only free components may be dragged to another parent".into());}
    let mut m=a.machine().clone();
    let n=m.nodes.get(&id).ok_or("Component not found")?.clone();
    let target=m.nodes.get(&parent).ok_or("Target not found")?;
    if target.id==id{return Err("Cannot parent an object to itself".into());}
    let local_world=m.pose_of(&id)?;let new_parent=m.pose_of(&parent)?;
    let r=new_parent.rotation.0;let rt=Mat3([[r[0][0],r[1][0],r[2][0]],[r[0][1],r[1][1],r[2][1]],[r[0][2],r[1][2],r[2][2]]]);
    let new_mount=Pose{origin:rt.apply(local_world.origin-new_parent.origin),rotation:rt.multiply(local_world.rotation)};
    let part=m.nodes.get_mut(&n.id).ok_or("Missing component")?;
    part.parent=Some(parent);part.mount=new_mount;
    m.validate()?;assembly::check(&m,&a.mate_points,&a.fixed_mates)?;
    a.machine=Some(m);a.program.clear();snapshot(&a)
}
#[tauri::command]
fn duplicate_component(s:State<'_,SharedState>,id:String)->Result<MachineSnapshot,String>{
    let mut a=lock(&s)?;
    if !id.starts_with("part-")||!dynamic(&id){return Err("Only independent components can be duplicated. Use component kits for holder/tool sets".into());}
    if a.machine().nodes.values().any(|n|n.parent.as_deref()==Some(&id)) {return Err("Save the multi-part assembly as a kit instead".into());}
    let mut m=a.machine().clone();
    let mut copy=m.nodes.get(&id).ok_or("Component not found")?.clone();
    let n=(1..=999).find(|i|!m.nodes.contains_key(&format!("part-{i}"))).ok_or("Component limit")?;
    copy.id=format!("part-{n}");copy.mount.origin=copy.mount.origin+Vec3(15.,0.,0.);
    m.add_node(copy.clone())?;m.validate()?;
    if let Some(asset)=a.assets.get(&id).cloned(){a.assets.insert(copy.id.clone(),asset);}
    if let Some(label)=a.node_settings.get(&id).cloned(){a.node_settings.insert(copy.id.clone(),super_label_copy(label));}
    for p in a.mate_points.values().filter(|p|p.node==id).cloned().collect::<Vec<_>>(){let mut q=p.clone();q.node=copy.id.clone();a.mate_points.insert((q.node.clone(),q.id.clone()),q);}
    a.machine=Some(m);snapshot(&a)
}
fn super_label_copy(mut setting:NodeSettings)->NodeSettings {if !setting.label.is_empty(){setting.label=format!("{} copy",setting.label).chars().take(72).collect();}setting.locked=false;setting}
#[tauri::command]
fn export_component_kit(s:State<'_,SharedState>,root:String)->Result<String,String>{kits::export(&*lock(&s)?,&root)}
#[tauri::command]
fn import_component_kit(s:State<'_,SharedState>,parent:String,json:String)->Result<MachineSnapshot,String>{
    let mut a=lock(&s)?;let next=kits::import(&a,&parent,&json)?;*a=next;snapshot(&a)
}
#[derive(Serialize)]
struct NcMove { line:usize, mode:&'static str, from_x:f64,from_z:f64,to_x:f64,to_z:f64,feed:f64 }
#[derive(Serialize)]
struct LoadedProgram { machine: MachineSnapshot, moves:Vec<NcMove> }
fn loaded_program(s:&AppState) -> Result<LoadedProgram,String> {
    let moves=s.program.iter().map(|n|NcMove{line:n.line,mode:match n.mode{Motion::Rapid=>"rapid",Motion::Feed=>"feed"},from_x:n.from_x,from_z:n.from_z,to_x:n.to_x,to_z:n.to_z,feed:n.feed}).collect();
    Ok(LoadedProgram {machine:snapshot(s)?,moves})
}
#[tauri::command]
fn load_nc(s:State<'_,SharedState>,source:String) -> Result<LoadedProgram,String> {
    if source.len()>128_000 { return Err("NC program exceeds 128 KB preview limit".into()); }
    let mut a=lock(&s)?;
    if a.cam_package.is_some(){return Err("Native CAM NC playback requires validated controller, channel, tool and work-offset mapping".into());}
    let p=parse(&source,a.machine())?;
    // Validate before replacing last successfully loaded program.
    let hx=a.machine().axes.get("X").ok_or("X axis missing")?.home;
    let hz=a.machine().axes.get("Z").ok_or("Z axis missing")?.home;
    let _=(hx,hz); // Program home is the first positioning target, not a pose mutation.
    a.program=p.segments;
    loaded_program(&a)
}
#[derive(serde::Serialize)]struct SweepFrame{machine:MachineSnapshot,reached:bool}
#[tauri::command]
fn sweep_axes(s:State<'_,SharedState>,targets:std::collections::BTreeMap<String,f64>,elapsed_seconds:f64,speed:f64)->Result<SweepFrame,String>{
 let mut a=lock(&s)?;let(machine,reached)=recovered_controller::motion_step(a.machine(),&targets,elapsed_seconds,speed,true)?;
 let machine=recovered_controller::commit_motion(&mut a,machine,Some(Default::default()))?;Ok(SweepFrame{machine,reached})
}
#[tauri::command]
fn seek_nc(s:State<'_,SharedState>,index:usize,elapsed_seconds:Option<f64>,speed:Option<f64>) -> Result<MachineSnapshot,String> {
    let mut a=lock(&s)?;
    if a.cam_package.is_some(){return Err("Native CAM NC playback mapping not validated".into());}
    if index>a.program.len() { return Err("NC index outside loaded program".into()); }
    let (x,z)=if index==0 {
        (a.machine().axes["X"].home,a.machine().axes["Z"].home)
    } else {let seg=&a.program[index-1];(seg.to_x,seg.to_z)};
    let targets=std::collections::BTreeMap::from([("X".into(),x),("Z".into(),z)]);
    let(machine,_)=recovered_controller::motion_step(a.machine(),&targets,elapsed_seconds.unwrap_or(1./60.),speed.unwrap_or(1.),true)?;
    a.machine=Some(machine);snapshot(&a)
}
#[tauri::command]
fn export_project(s:State<'_,SharedState>) -> Result<String,String> { export(&*lock(&s)?) }
#[tauri::command]
async fn import_project(s:State<'_,SharedState>,json:String) -> Result<MachineSnapshot,String> {
    let loaded=tauri::async_runtime::spawn_blocking(move||{let mut next=AppState::new();import(&mut next,&json)?;Ok::<AppState,String>(next)}).await.map_err(|e|e.to_string())??;
    let mut a=lock(&s)?;*a=loaded;snapshot(&a)
}

#[tauri::command] fn geometry_assets(s:State<'_,SharedState>)->Result<BTreeMap<String,Display>,String>{let a=lock(&s)?;Ok(a.assets.iter().map(|(k,v)|(k.clone(),v.display.clone())).collect())}
#[tauri::command] async fn import_step(s:State<'_,SharedState>,id:String,name:String,step:String)->Result<MachineSnapshot,String>{
 let source=Source{name,step};let asset=tauri::async_runtime::spawn_blocking(move||{let display=OcctProvider.import(&source)?;Ok::<Asset,String>(Asset{source,display})}).await.map_err(|e|e.to_string())??;
 let mut a=lock(&s)?;if a.is_locked(&id){return Err("Unlock component before importing STEP".into());}if a.assets.iter().filter(|(k,_)|*k!=&id).map(|(_,v)|v.source.step.len()).sum::<usize>()+asset.source.step.len()>60_000_000{return Err("Project CAD source limit is 60 MB".into());}let n=a.machine_mut().nodes.get_mut(&id).ok_or("Component missing")?;n.geometry_uri=Some(asset.source.name.clone());a.assets.insert(id.clone(),asset);a.cuts.remove(&id);if let Some(active)=&mut a.active_cuts{active.remove(&id);}snapshot(&a)
}
#[tauri::command] fn clear_geometry(s:State<'_,SharedState>,id:String)->Result<MachineSnapshot,String>{let mut a=lock(&s)?;if a.is_locked(&id){return Err("Unlock component first".into());}a.machine_mut().nodes.get_mut(&id).ok_or("Missing component")?.geometry_uri=None;a.assets.remove(&id);a.cuts.remove(&id);if let Some(active)=&mut a.active_cuts{active.remove(&id);}snapshot(&a)}
fn make_node(m:&mut Machine,id:String,parent:String,mount:Pose)->Result<(),String>{m.add_node(Node{id,parent:Some(parent),mount,axis:None,geometry_uri:None})}
#[tauri::command] fn add_component(s:State<'_,SharedState>,parent:String,kind:String,station:u32)->Result<MachineSnapshot,String>{
 let mut a=lock(&s)?;let mut m=a.machine().clone();
 match kind.as_str(){
 "part"=>{if !m.nodes.contains_key(&parent){return Err("Missing parent".into());}let i=(1..1000).find(|i|!m.nodes.contains_key(&format!("part-{i}"))).ok_or("Component limit")?;make_node(&mut m,format!("part-{i}"),parent,Pose::ID)?;},
 "holder"|"tool"=>{if station==0||station>m.turret_station_count{return Err("Invalid station".into());}let sn=format!("station-{station}");let hn=format!("holder-{station}");let tn=format!("tool-{station}");
 if !m.nodes.contains_key(&sn){let pose=m.station_pose(station)?;make_node(&mut m,sn.clone(),"turret".into(),pose)?;}
 if !m.nodes.contains_key(&hn){make_node(&mut m,hn.clone(),sn,Pose::ID)?;}
 if kind=="tool"&&!m.nodes.contains_key(&tn){make_node(&mut m,tn,hn,Pose::ID)?;}
 },_=>return Err("Unknown component kind".into())}
 m.validate()?;a.machine=Some(m);snapshot(&a)
}
#[tauri::command]fn remove_component(s:State<'_,SharedState>,id:String)->Result<MachineSnapshot,String>{let mut a=lock(&s)?;if !dynamic(&id)||id.starts_with("station-"){return Err("Preset nodes and generated pockets cannot be removed individually".into());}if a.is_locked(&id){return Err("Unlock component before removing it".into());}if a.machine().nodes.values().any(|n|n.parent.as_deref()==Some(id.as_str())){return Err("Remove children first".into());}a.machine_mut().nodes.remove(&id).ok_or("Missing component")?;assembly::remove_child(&mut a,&id);a.assets.remove(&id);a.cuts.remove(&id);if let Some(active)=&mut a.active_cuts{active.remove(&id);}a.node_settings.remove(&id);snapshot(&a)}
#[tauri::command]fn align_component(s:State<'_,SharedState>,id:String,source_ref:String,target_ref:String,reverse:bool,roll:f64)->Result<MachineSnapshot,String>{
 let mut a=lock(&s)?;if a.is_locked(&id){return Err("Unlock component first".into());}if a.fixed_mates.contains_key(&id){return Err("Detach the mate before aligning its mount".into());}if id.starts_with("station-"){return Err("Use the turret pattern editor to position generated pockets".into());}let n=a.machine().nodes.get(&id).ok_or("Missing component")?;if n.axis.is_some(){return Err("Use mount controls for moving joints".into());}let parent=n.parent.as_ref().ok_or("Root has no parent")?;
 let source=a.assets.get(&id).ok_or("Import child STEP first")?.display.reference(&source_ref)?;
 let target=if target_ref=="mount-origin"{cad::Reference{point:Vec3::ZERO,direction:Some(Vec3(0.,0.,1.))}}else{a.assets.get(parent).ok_or("Import parent STEP or select mount origin")?.display.reference(&target_ref)?};
 let mount=cad::align(n.mount,source,target,reverse,roll)?;a.machine_mut().nodes.get_mut(&id).ok_or("Missing component")?.mount=mount;snapshot(&a)
}
#[tauri::command]fn set_cut(s:State<'_,SharedState>,id:String,point:[f64;3],direction:[f64;3],point_ref:Option<String>,direction_ref:Option<String>)->Result<MachineSnapshot,String>{
 let mut a=lock(&s)?;if !id.starts_with("tool-")||!a.machine().nodes.contains_key(&id){return Err("Select a tool component".into());}
 let p=if let Some(r)=point_ref{a.assets.get(&id).ok_or("No tool CAD")?.display.reference(&r)?.point}else{cad::v(point)};
 let d=if let Some(r)=direction_ref{a.assets.get(&id).ok_or("No tool CAD")?.display.reference(&r)?.direction.ok_or("Reference has no direction")?}else{cad::v(direction)};
 if !p.finite(){return Err("Invalid cut point".into());}a.cuts.insert(id,Cut{point:vec(p),direction:vec(d.normalized()?)});snapshot(&a)
}

#[derive(Serialize)] struct ReferenceInfo{point:[f64;3],direction:Option<[f64;3]>}
#[tauri::command]fn inspect_reference(s:State<'_,SharedState>,id:String,reference:String)->Result<ReferenceInfo,String>{let a=lock(&s)?;let r=a.assets.get(&id).ok_or("No CAD asset")?.display.reference(&reference)?;Ok(ReferenceInfo{point:vec(r.point),direction:r.direction.map(vec)})}
fn demo_sources()->Result<(Asset,Asset),String>{
 let root=std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("..").join("cad/examples");
 let load=|name:&str|->Result<Asset,String>{let source=Source{name:name.into(),step:std::fs::read_to_string(root.join(name)).map_err(|e|e.to_string())?};let display=OcctProvider.import(&source)?;Ok(Asset{source,display})};
 Ok((load("holder.step")?,load("tool.step")?))
}
#[tauri::command]async fn load_demo_assembly(s:State<'_,SharedState>)->Result<MachineSnapshot,String>{
 let (holder,tool)=tauri::async_runtime::spawn_blocking(demo_sources).await.map_err(|e|e.to_string())??;
 let mut a=lock(&s)?;let mut m=a.machine().clone();if m.nodes.values().any(|n|n.parent.as_deref()==Some("station-1")){return Err("Demo requires empty pocket 1. Remove its components first.".into());}
 let hm=cad::align(Pose::ID,holder.display.reference("F2")?,cad::Reference{point:Vec3::ZERO,direction:Some(Vec3(0.,0.,1.))},true,0.)?;
 let tm=cad::align(Pose::ID,tool.display.reference("F1+F2")?,holder.display.reference("F6+F7")?,false,0.)?;
 let point=vec(tool.display.reference("F4")?.point);if (cad::v(point)-Vec3(0.,0.,60.)).len()>0.01||(tm.origin-Vec3(0.,0.,12.)).len()>0.01{return Err("Demo topology IDs changed; use manual mounting workflow".into());}

 make_node(&mut m,"holder-1".into(),"station-1".into(),hm)?;make_node(&mut m,"tool-1".into(),"holder-1".into(),tm)?;
 m.nodes.get_mut("holder-1").unwrap().geometry_uri=Some(holder.source.name.clone());m.nodes.get_mut("tool-1").unwrap().geometry_uri=Some(tool.source.name.clone());m.index_station(1)?;m.validate()?;
 a.machine=Some(m);a.assets.insert("holder-1".into(),holder);a.assets.insert("tool-1".into(),tool);a.cuts.insert("tool-1".into(),Cut{point,direction:[0.,0.,1.]});snapshot(&a)
}

#[tauri::command] fn add_mate_point(s:State<'_,SharedState>,node:String,id:String,position:[f64;3],rotation_deg:[f64;3],interface:String)->Result<MachineSnapshot,String>{let mut a=lock(&s)?;assembly::add_point(&mut a,node,id,position,rotation_deg,interface)?;snapshot(&a)}
#[tauri::command] fn delete_mate_point(s:State<'_,SharedState>,node:String,id:String)->Result<MachineSnapshot,String>{let mut a=lock(&s)?;assembly::delete_point(&mut a,&node,&id)?;snapshot(&a)}
#[tauri::command] fn fix_mate(s:State<'_,SharedState>,child:String,child_point:String,parent_point:String,flip:bool,offset_mm:f64)->Result<MachineSnapshot,String>{let mut a=lock(&s)?;assembly::fix(&mut a,child,child_point,parent_point,flip,offset_mm)?;snapshot(&a)}
#[tauri::command] fn auto_mate(s:State<'_,SharedState>,child:String,tolerance_mm:f64)->Result<MachineSnapshot,String>{let mut a=lock(&s)?;assembly::auto(&mut a,child,tolerance_mm)?;snapshot(&a)}
#[tauri::command] fn release_mate(s:State<'_,SharedState>,child:String)->Result<MachineSnapshot,String>{let mut a=lock(&s)?;a.fixed_mates.remove(&child).ok_or("This component has no fixed mate")?;snapshot(&a)}

#[tauri::command] fn attach_surfaces(s:State<'_,SharedState>,child:String,child_position:[f64;3],child_normal:[f64;3],parent_position:[f64;3],parent_normal:[f64;3])->Result<MachineSnapshot,String>{
 let mut a=lock(&s)?;assembly::attach_surfaces(&mut a,child,child_position,child_normal,parent_position,parent_normal)?;snapshot(&a)
}
#[tauri::command] fn lock_current_mate(s:State<'_,SharedState>,child:String)->Result<MachineSnapshot,String>{
 let mut a=lock(&s)?;assembly::lock_current(&mut a,child)?;snapshot(&a)
}
#[tauri::command]fn connect_references(s:State<'_,SharedState>,source:assembly::Endpoint,target:assembly::Endpoint,relation:String,persistent:bool,flip:bool,offset:f64,roll:f64)->Result<MachineSnapshot,String>{let mut a=lock(&s)?;assembly::connect(&mut a,source,target,relation,persistent,flip,offset,roll)?;snapshot(&a)}
#[tauri::command]fn save_connection_reference(s:State<'_,SharedState>,reference:assembly::Endpoint,id:String,kind:String)->Result<MachineSnapshot,String>{let mut a=lock(&s)?;assembly::save_reference(&mut a,reference,id,kind)?;snapshot(&a)}
fn main() {
    let context = tauri::generate_context!();
    // Keep this portable copy independent of the legacy shared WebView2 profile.
    // Do not remove the old profile or disturb other applications' browser processes.
    #[cfg(target_os = "windows")]
    {
        let exe = std::env::current_exe().expect("Cannot locate VMill executable");
        let profile = exe.parent().expect("VMill executable has no directory").join("vmill-webview2");
        std::fs::create_dir_all(&profile).expect("Cannot create VMill WebView2 profile beside executable");
        // Set before the runtime starts any threads; affects this process only.
        // An explicitly supplied profile override remains respected.
        if std::env::var_os("WEBVIEW2_USER_DATA_FOLDER").is_none() {
            std::env::set_var("WEBVIEW2_USER_DATA_FOLDER", profile);
        }
    }
    tauri::Builder::default()
        .manage(SharedState::new(material_demo::state()))
        .manage(stock_removal::RemovalService::default())
        .invoke_handler(tauri::generate_handler![stock_removal::stock_configure,stock_removal::stock_seek,stock_removal::stock_cancel,face_feature::apply_face_feature,sweep_axes,connect_references,save_connection_reference,recovered_controller::controller_preview,recovered_controller::controller_apply,recovered_controller::controller_advance,recovered_controller::controller_job,topsolid_import_log,import_topsolid_cam,update_topsolid_cam,cam_transfer_details,new_machine,configure_body,set_node_settings,reparent_component,duplicate_component,export_component_kit,import_component_kit,machine_snapshot,jog_axis,set_axis,invert_axis,index_turret,set_station_count,configure_axis,configure_turret,update_mount,reset_machine,load_nc,seek_nc,export_project,import_project,geometry_assets,import_step,clear_geometry,add_component,remove_component,align_component,set_cut,inspect_reference,load_demo_assembly,add_mate_point,delete_mate_point,fix_mate,auto_mate,release_mate,attach_surfaces,lock_current_mate])
        .run(context)
        .expect("VMill desktop application error");
}
#[cfg(test)]mod tests {
    use super::*;
    #[test]fn snapshot_has_real_rust_kinematics(){let s=AppState::new();let shot=snapshot(&s).unwrap();assert_eq!(shot.nodes.len(),18);assert!(shot.axes.iter().any(|a|a.letter=="C"));assert!(shot.axes.iter().any(|a|a.letter=="X"));}
    #[test]fn project_roundtrip_preserves_mount_and_axis(){let mut s=AppState::new();s.machine_mut().mount("headstock",Vec3(-260.,-80.,162.)).unwrap();s.machine_mut().set_axis("X",24.).unwrap();s.machine_mut().set_axis("C",450.).unwrap();let json=export(&s).unwrap();let mut next=AppState::new();import(&mut next,&json).unwrap();assert_eq!(next.machine().axes["X"].position,24.);assert_eq!(next.machine().axes["C"].position,450.);assert_eq!(next.machine().nodes["headstock"].mount.origin.0,-260.);}
    #[test]fn custom_settings_roundtrip(){let mut s=AppState::new();let mut c=axis_config(s.machine(),"X");c.unit=[0.,0.,1.];c.min=-900.;c.max=900.;apply_axis_config(s.machine_mut(),&c).unwrap();s.machine_mut().turret_layout.radius=150.;let mut next=AppState::new();import(&mut next,&export(&s).unwrap()).unwrap();assert_eq!(axis_config(next.machine(),"X").unit,[0.,0.,1.]);assert_eq!(next.machine().turret_layout.radius,150.);assert!(next.machine().industrial);}
    #[test]fn mixed_turret_roundtrip_and_contract(){let mut s=AppState::new();s.machine_mut().turret_layout.station_overrides.insert(3,StationOrientation::Radial);s.machine_mut().turret_layout.radial_radius=Some(182.);let json=export(&s).unwrap();let mut next=AppState::new();import(&mut next,&json).unwrap();assert_eq!(next.machine().turret_layout,s.machine().turret_layout);let shot=serde_json::to_value(snapshot(&next).unwrap()).unwrap();assert_eq!(shot["contract_version"],6);assert!(shot["axes"][0]["config"]["pivot"].is_array());}
    #[test]fn radial_holder_frame_and_offset_roundtrip(){
        let mut s=AppState::new();let m=s.machine_mut();m.turret_layout.station_overrides.insert(3,StationOrientation::Radial);
        sync_pockets(m).unwrap();let holder=Pose::translated(Vec3(0.,0.,25.));
        make_node(m,"holder-3".into(),"station-3".into(),holder).unwrap();m.index_station(3).unwrap();
        let expected=m.pose_of("holder-3").unwrap();let mut opened=AppState::new();import(&mut opened,&export(&s).unwrap()).unwrap();
        let actual=opened.machine().pose_of("holder-3").unwrap();assert!((expected.origin-actual.origin).len()<1e-8);assert!((expected.rotation.apply(Vec3(0.,0.,1.))-actual.rotation.apply(Vec3(0.,0.,1.))).len()<1e-8);assert_eq!(opened.machine().nodes["holder-3"].mount,holder);
    }
    #[test]fn reads_v3_layout_as_axial(){let mut s=AppState::new();let mut json:serde_json::Value=serde_json::from_str(&export(&s).unwrap()).unwrap();json["schema"]=serde_json::json!(3);let layout=json["turret_layout"].as_object_mut().unwrap();for k in ["orientation","radial_radius","radial_axial","station_overrides"]{layout.remove(k);}import(&mut s,&json.to_string()).unwrap();assert_eq!(s.machine().turret_layout.orientation,StationOrientation::Axial);}
    #[test]fn legacy_project_generates_c_and_missing_pockets(){let mut s=AppState::new();let mut json:serde_json::Value=serde_json::from_str(&export(&s).unwrap()).unwrap();json["schema"]=serde_json::json!(4);for key in ["axes","axis_configs"]{json[key].as_array_mut().unwrap().retain(|v|v["letter"].as_str()!=Some("C"));}json["mounts"].as_array_mut().unwrap().retain(|v|{let id=v["id"].as_str().unwrap();id!="workpiece"&&!id.starts_with("station-")});import(&mut s,&json.to_string()).unwrap();assert!(s.machine().axes.contains_key("C"));assert_eq!(s.machine().nodes.keys().filter(|k|k.starts_with("station-")).count(),8);}
    #[test]fn desktop_c_and_pockets_follow_independent_axes(){let mut s=AppState::new();let m=s.machine_mut();let chuck=m.pose_of("chuck").unwrap();let turret=m.pose_of("turret").unwrap();let first=m.pose_of("station-1").unwrap();m.set_axis("C",90.).unwrap();assert_eq!(turret,m.pose_of("turret").unwrap());assert_ne!(chuck.rotation,m.pose_of("chuck").unwrap().rotation);m.index_station(2).unwrap();assert!((m.pose_of("station-2").unwrap().origin-first.origin).len()<1e-8);assert_ne!(turret.rotation,m.pose_of("turret").unwrap().rotation);}
    #[test]fn pocket_count_preserves_children_and_refuses_occupied_removal(){let mut s=AppState::new();let m=s.machine_mut();make_node(m,"holder-8".into(),"station-8".into(),Pose::ID).unwrap();let mut reduced=m.clone();reduced.turret_station_count=6;assert!(sync_pockets(&mut reduced).is_err());m.nodes.remove("holder-8");m.turret_station_count=6;sync_pockets(m).unwrap();assert!(!m.nodes.contains_key("station-8"));assert!(m.nodes.contains_key("station-6"));}
    #[test]fn rejects_invalid_project_without_mutation(){let mut s=AppState::new();let before=snapshot(&s).unwrap().nodes.len();assert!(import(&mut s,"{\"schema\":7}").is_err());assert_eq!(snapshot(&s).unwrap().nodes.len(),before);}
    #[test]fn nc_seek_matches_endpoint(){let mut s=AppState::new();let p=parse("G21 G90\nG0 X60 Z80\nG1 X40 Z20 F180\nM30",s.machine()).unwrap();s.program=p.segments;let seg=s.program[1].clone();s.machine_mut().set_axis("X",seg.to_x).unwrap();s.machine_mut().set_axis("Z",seg.to_z).unwrap();assert_eq!(s.machine().axes["X"].position,40.);}
    #[test] fn mounted_tip_follows_axes_and_roundtrips(){let mut s=AppState::new();let m=s.machine_mut();make_node(m,"holder-1".into(),"station-1".into(),Pose::ID).unwrap();make_node(m,"tool-1".into(),"holder-1".into(),Pose::translated(Vec3(0.,0.,12.))).unwrap();s.cuts.insert("tool-1".into(),Cut{point:[0.,0.,60.],direction:[0.,0.,1.]});let p=tips(&s).unwrap()[0].point;s.machine_mut().jog("X",20.).unwrap();let q=tips(&s).unwrap()[0].point;assert!(( (cad::v(q)-cad::v(p)).len()-10.).abs()<1e-7);s.program=parse("G21 G90\nG0 X60 Z80\nG1 X40 Z20 F180\nM30",s.machine()).unwrap().segments;assert_eq!(cut_path(&s).unwrap().len(),3);s.machine_mut().index_station(2).unwrap();assert!(cut_path(&s).unwrap().is_empty());let saved=export(&s).unwrap();let mut reopened=AppState::new();import(&mut reopened,&saved).unwrap();assert_eq!(reopened.machine().nodes["tool-1"].parent.as_deref(),Some("holder-1"));assert_eq!(reopened.cuts["tool-1"].point,[0.,0.,60.]);}
    #[test] fn mate_roundtrip_and_locked_mount() {
        let mut s=AppState::new();make_node(s.machine_mut(),"holder-2".into(),"station-2".into(),Pose::ID).unwrap();
        assembly::add_point(&mut s,"holder-2".into(),"tip".into(),[5.,0.,0.],[0.,0.,0.],"pin".into()).unwrap();
        assembly::add_point(&mut s,"station-2".into(),"seat".into(),[12.,0.,0.],[0.,0.,0.],"socket".into()).unwrap();
        assembly::fix(&mut s,"holder-2".into(),"tip".into(),"seat".into(),false,3.).unwrap();
        let expected=s.machine().nodes["holder-2"].mount;assert!((expected.origin-Vec3(7.,0.,3.)).len()<1e-8);
        let doc=export(&s).unwrap();let mut loaded=AppState::new();import(&mut loaded,&doc).unwrap();
        assert!(loaded.fixed_mates.contains_key("holder-2"));assert_eq!(loaded.machine().nodes["holder-2"].mount,expected);
        let mut bad:serde_json::Value=serde_json::from_str(&doc).unwrap();bad["mounts"].as_array_mut().unwrap().iter_mut().find(|r|r["id"]=="holder-2").unwrap()["position"]=serde_json::json!([77.,0.,3.]);
        assert!(import(&mut loaded,&bad.to_string()).is_err());assert_eq!(loaded.machine().nodes["holder-2"].mount,expected);
    }
    #[test] #[ignore="requires installed native CAD provider"] fn native_example_references(){let (h,t)=demo_sources().unwrap();let p=cad::align(Pose::ID,t.display.reference("F1+F2").unwrap(),h.display.reference("F6+F7").unwrap(),false,0.).unwrap();assert!((p.origin-Vec3(0.,0.,12.)).len()<0.01);}

}

#[cfg(test)]
mod builder_v013_tests {
    use super::*;
    #[test]
    fn all_four_profiles_save_reopen_and_have_real_axes(){
        for profile in ["lathe-turret","lathe-head","mill-xyz","mill-xyza"] {
            let mut state=AppState::new_for(profile).unwrap();
            assert_eq!(state.profile,profile);
            let snapshot=snapshot(&state).unwrap();
            assert_eq!(snapshot.profile,profile);
            assert_eq!(snapshot.turret_count>0,profile=="lathe-turret");
            assert!(snapshot.axes.iter().any(|a|a.letter=="X"));
            assert!(snapshot.axes.iter().any(|a|a.letter=="Z"));
            if profile=="mill-xyza" {assert!(snapshot.axes.iter().any(|a|a.letter=="A"));}
            let json=export(&state).unwrap();
            let mut restored=AppState::new();import(&mut restored,&json).unwrap();
            assert_eq!(restored.profile,profile);
            restored.machine_mut().jog("X",10.).unwrap();
            assert!(restored.machine().validate().is_ok());
            state.node_settings.insert(snapshot.nodes[0].id.clone(),NodeSettings{pocket_offset:None,body:None,color:Some("#123456".into()),label:"Test name".into(),hidden:true,locked:false});
            let mut restored=AppState::new();import(&mut restored,&export(&state).unwrap()).unwrap();
            assert_eq!(restored.node_settings[&snapshot.nodes[0].id].label,"Test name");
            assert_eq!(contracts::snapshot(&restored).unwrap().nodes[0].color.as_deref(),Some("#123456"));
            let mut bad:serde_json::Value=serde_json::from_str(&export(&state).unwrap()).unwrap();bad["node_settings"][&snapshot.nodes[0].id]["color"]=serde_json::json!("bad");assert!(import(&mut restored,&bad.to_string()).is_err());
        }
    }
    #[test]
    fn portable_holder_tool_kit_is_non_destructive(){
        let mut state=AppState::new();
        let m=state.machine_mut();
        make_node(m,"holder-1".into(),"station-1".into(),Pose::translated(Vec3(1.,2.,3.))).unwrap();
        make_node(m,"tool-1".into(),"holder-1".into(),Pose::translated(Vec3(0.,0.,20.))).unwrap();
        assembly::lock_current(&mut state,"tool-1".into()).unwrap();
        state.node_settings.insert("holder-1".into(),NodeSettings{pocket_offset:None,body:None,color:None,label:"Holder A".into(),hidden:false,locked:false});
        let kit=kits::export(&state,"holder-1").unwrap();
        let next=kits::import(&state,"station-2",&kit).unwrap();
        assert!(next.machine().nodes.contains_key("holder-2"));
        assert!(next.machine().nodes.contains_key("tool-2"));
        assert!(next.fixed_mates.contains_key("tool-2"));
        assert!(next.machine().nodes.contains_key("holder-1"));
        assert_eq!(next.node_settings["holder-2"].label,"Holder A");
        let mut reopened=AppState::new();
        import(&mut reopened,&export(&next).unwrap()).unwrap();
        assert_eq!(reopened.machine().nodes["tool-2"].parent.as_deref(),Some("holder-2"));
        assert!(reopened.fixed_mates.contains_key("tool-2"));
        assert_eq!(reopened.node_settings["holder-2"].label,"Holder A");
        assert!(kits::import(&next,"station-2",&kit).is_err());
        assert!(kits::import(&state,"station-2","{not-json").is_err());
    }
    #[test]
    fn nested_components_reopen_even_when_child_id_sorts_before_parent(){
        let mut state=AppState::new();
        make_node(state.machine_mut(),"part-2".into(),"base".into(),Pose::translated(Vec3(10.,0.,0.))).unwrap();
        make_node(state.machine_mut(),"part-1".into(),"part-2".into(),Pose::translated(Vec3(0.,5.,0.))).unwrap();
        let json=export(&state).unwrap();
        let mut reopened=AppState::new();
        import(&mut reopened,&json).unwrap();
        assert_eq!(reopened.machine().nodes["part-1"].parent.as_deref(),Some("part-2"));
        let kit=kits::export(&reopened,"part-2").unwrap();
        let next=kits::import(&reopened,"base",&kit).unwrap();
        assert!(next.machine().nodes.len()>reopened.machine().nodes.len());
    }
    #[test]
    fn invalid_kit_never_changes_original(){
        let state=AppState::new();let before=state.machine().nodes.len();
        assert!(kits::import(&state,"station-1",r#"{"schema":1,"root":"part-1","nodes":[]}"#).is_err());
        assert_eq!(state.machine().nodes.len(),before);
    }
}
