//! Desktop adapter. Computation stays separate from the machine transform authority.
use std::collections::BTreeMap;
use serde::Serialize;
use tauri::State;
use super::{state::{SharedState,lock},contracts::{MachineSnapshot,snapshot,axis_config}};
use vmill_controller::{Request,Report};
#[path="controller_tools.rs"]mod tools;
fn key(s:&super::state::AppState)->Result<String,String>{
    serde_json::to_string(&(s.profile.clone(),s.machine().name.clone(),s.machine().axes.keys().map(|k|axis_config(s.machine(),k)).collect::<Vec<_>>(),s.machine().nodes.values().map(|n|(&n.id,&n.parent,&n.axis,super::contracts::vec(n.mount.origin),n.mount.rotation.0)).collect::<Vec<_>>(),&s.cuts)).map_err(|e|e.to_string())
}
#[derive(Clone)]pub(super) struct NativeAuthorization{key:String,linear_limit_mm_s:f64,clearance:BTreeMap<String,f64>,index_axes:std::collections::BTreeSet<String>}
// Milling CAMs show only the tool that the path has in the spindle.
pub(super) fn show_spindle_tool(a:&mut super::state::AppState,tool:i32){
 for(number,ids)in super::native_milling::tool_nodes(a.machine()){for id in ids{if let Some(s)=a.node_settings.get_mut(&id){s.hidden=number!=tool;}}}
}
pub(super) fn native_ready(a:&super::state::AppState)->bool{a.native_playback.as_ref().is_some_and(|auth|key(a).is_ok_and(|k|k==auth.key))}
#[derive(Serialize)]pub(super) struct Preview {source:Option<String>,report:Report,machine_key:String,can_apply:bool,blocked_reason:Option<String>,tool_bindings:BTreeMap<String,String>,index_axes:std::collections::BTreeSet<String>}
#[tauri::command]
pub(super) async fn controller_preview(s:State<'_,SharedState>,mut request:Request)->Result<Preview,String>{
    {
      let mut a=lock(&s)?;
      a.prepared_playback=None;
      if a.cam_package.is_some(){
        a.native_playback=None;
        let plan=super::native_playback::build(&a)?;
        let machine_key=key(&a)?;
        a.native_playback=Some(NativeAuthorization{key:machine_key.clone(),linear_limit_mm_s:plan.linear_limit_mm_s,clearance:plan.clearance,index_axes:plan.index_axes.clone()});
        a.prepared_playback=Some(std::sync::Arc::new(PreparedPlayback{key:machine_key.clone(),frames:plan.report.frames.clone(),bindings:Default::default(),native:true}));
        return Ok(Preview{source:Some(plan.source),report:plan.report,machine_key,can_apply:true,blocked_reason:None,tool_bindings:Default::default(),index_axes:plan.index_axes});
      }
    }
    let(machine_key,machine,native,cuts)={let a=lock(&s)?;(key(&a)?,a.machine().clone(),a.cam_package.is_some(),a.cuts.clone())};
    let index_axes=tools::index_axes(&machine);let tool_bindings=tools::bindings(&request);let mapped=tool_bindings.clone();
    // Program coordinates remain unchanged; feed distance uses physical travel
    // (diameter-programmed lathe X is half its programmed delta).
    for channel in &mut request.channels {for axis in &mut channel.axes {
        if machine.axes.contains_key(&axis.target){axis.physical_per_program=axis_config(&machine,&axis.target).physical_per_program;}
    }}
    let (report,blocked_reason)=tauri::async_runtime::spawn_blocking(move||{
        let mut report=vmill_controller::simulate(&request)?;
        let mut reason=playback_blocker(&machine,native,&request,&report);
        if reason.is_none(){let mut candidate=machine.clone();let mut previous=None;for f in &report.frames{let selected=tools::selections(&f.channels,&mapped);if previous.as_ref()==Some(&selected){continue;}if let Err(e)=tools::apply(&mut candidate,&cuts,&selected){reason=Some(e);break;}previous=Some(selected);}}
        if reason.is_none(){tools::animate(&mut report,&machine,&cuts,&mapped)?;}
        Ok::<_,String>((report,reason))
    }).await.map_err(|e|e.to_string())??;
    if blocked_reason.is_none(){let mut a=lock(&s)?;if key(&a)?!=machine_key{return Err("Machine configuration changed during preparation".into());}a.prepared_playback=Some(std::sync::Arc::new(PreparedPlayback{key:machine_key.clone(),frames:report.frames.clone(),bindings:tool_bindings.clone(),native:false}));}
    Ok(Preview{source:None,report,machine_key,can_apply:blocked_reason.is_none(),blocked_reason,tool_bindings,index_axes})
}
// Validate the whole preview before enabling physical machine playback.
fn playback_blocker(machine:&vmill_machine::Machine,native:bool,request:&Request,report:&Report)->Option<String>{
    if native{return Some("Native CAM requires verified controller, channel, tool and work-offset mapping. Jogging remains available.".into());}
    if request.channels.iter().all(|c|c.axes.is_empty()){return Some("No controller axes configured".into());}
    for channel in &request.channels {for axis in &channel.axes {
        if axis.target.is_empty(){return Some(format!("Bind CH{} {} to a physical axis, or use a setup matching this machine",channel.id,axis.name));}
        if axis.target=="T"||axis.target.starts_with("CH"){return Some(format!("{} is not a continuous playback target",axis.target));}
        let target=match machine.axes.get(&axis.target){Some(a)=>a,None=>return Some(format!("Unknown physical axis {}",axis.target))};
        if matches!(target.joint,vmill_machine::JointType::Rotary{..})!=axis.rotary{return Some(format!("Axis kind mismatch for {}",axis.target));}
        if !machine.nodes.values().any(|n|n.axis.as_deref()==Some(axis.target.as_str())){return Some(format!("{} has no driven machine component",axis.target));}
    }}
    let mut candidate=machine.clone();
    for frame in &report.frames {for (axis,value) in &frame.positions {
        if let Err(e)=candidate.set_axis(axis,*value){return Some(format!("At {:.2} s: {}",frame.time,e));}
    }}
    None
}
#[tauri::command]
pub(super) fn controller_apply(s:State<'_,SharedState>,positions:BTreeMap<String,f64>,machine_key:String,tools:Option<Vec<tools::Selection>>,indexing:Option<BTreeMap<String,f64>>,elapsed_seconds:Option<f64>,speed:Option<f64>,positioning:Option<bool>,collision_monitoring:Option<bool>)->Result<MotionFrame,String>{
    let mut a=lock(&s)?;
    move_frame_checked(&mut a,positions,&machine_key,tools.as_deref(),indexing.as_ref(),elapsed_seconds.unwrap_or(1./60.),speed.unwrap_or(1.),positioning.unwrap_or(true),collision_monitoring.unwrap_or(false))
}
#[derive(Serialize)]pub(super) struct MotionFrame{machine:MachineSnapshot,reached:bool}
// Every public controller pose application is a bounded physical motion step.
// The raw frame helper below is retained for isolated preview validation/tests.
fn move_frame(a:&mut super::state::AppState,positions:BTreeMap<String,f64>,machine_key:&str,selections:Option<&[tools::Selection]>,indexing:Option<&BTreeMap<String,f64>>,elapsed:f64,speed:f64,positioning:bool)->Result<MotionFrame,String>{
 move_frame_checked(a,positions,machine_key,selections,indexing,elapsed,speed,positioning,false)
}
fn move_frame_checked(a:&mut super::state::AppState,positions:BTreeMap<String,f64>,machine_key:&str,selections:Option<&[tools::Selection]>,indexing:Option<&BTreeMap<String,f64>>,elapsed:f64,speed:f64,positioning:bool,checked:bool)->Result<MotionFrame,String>{
    if a.cam_package.is_some(){
      let auth=a.native_playback.clone().ok_or("Prepare native APT playback first")?;
      if auth.key!=machine_key||key(a)?!=machine_key{return Err("Machine configuration changed; prepare playback again".into());}
      let mut targets=positions;
      if let Some(indexing)=indexing{targets.extend(indexing.iter().map(|(k,v)|(k.clone(),*v)));}
      if targets.len()!=a.machine().axes.len(){return Err("Native motion requires a complete machine pose".into());}
      let mut check=a.machine().clone();for(k,v)in &targets{check.set_axis(k,*v)?;}check.validate()?;
      // Seek/reset/tool changes retract first, then index, then approach.
      let rotate=auth.index_axes.iter().any(|k|targets.get(k).is_some_and(|v|(v-a.machine().axes[k].position).abs()>1e-8));
      let mut stage=targets.clone();
      if rotate{
        let clear=auth.clearance.iter().all(|(k,v)|(a.machine().axes[k].position-v).abs()<1e-6);
        stage=a.machine().axes.iter().map(|(k,a)|(k.clone(),a.position)).collect();
        if !clear{stage.extend(auth.clearance.clone());}
        else{for k in &auth.index_axes{stage.insert(k.clone(),targets[k]);}}
      }
      let (stepped,_)=checked_motion_step_with_rate(a.machine(),&stage,elapsed,speed,positioning,checked,Some(auth.linear_limit_mm_s))?;
      let reached=targets.iter().all(|(k,v)|(stepped.axes[k].position-v).abs()<1e-8);
      if reached{if let Some(s)=selections.and_then(|s|s.first()){show_spindle_tool(a,s.slot);}}
      let machine=commit_motion(a,stepped,Some(Default::default()))?;
      return Ok(MotionFrame{machine,reached});
    }
    // Validate without copying imported meshes or the CAM package on every tick.
    let mut desired=super::state::AppState{machine:Some(a.machine().clone()),profile:a.profile.clone(),cuts:a.cuts.clone(),active_cuts:a.active_cuts.clone(),..Default::default()};
    apply_indexed_frame(&mut desired,positions,machine_key,selections,indexing)?;
    let targets=desired.machine().axes.iter().map(|(k,v)|(k.clone(),v.position)).collect();
    let (stepped,reached)=checked_motion_step(a.machine(),&targets,elapsed,speed,positioning,checked)?;
    let (machine,active)=if reached{(desired.machine.take().unwrap(),desired.active_cuts)}else{(stepped,Some(Default::default()))};
    let machine=commit_motion(a,machine,active)?;Ok(MotionFrame{machine,reached})
}
pub(super) fn commit_motion(a:&mut super::state::AppState,machine:vmill_machine::Machine,active:Option<std::collections::BTreeSet<String>>)->Result<MachineSnapshot,String>{
 let previous=a.machine.replace(machine);let old=std::mem::replace(&mut a.active_cuts,active);let result=snapshot(a);if result.is_err(){a.machine=previous;a.active_cuts=old;}result
}
// Keep the previous maximum physical spacing (0.5 mm / 0.36 degrees),
// without forcing a 2 ms time slice when the requested feed is much slower.
fn checked_motion_step(current:&vmill_machine::Machine,targets:&BTreeMap<String,f64>,elapsed:f64,speed:f64,positioning:bool,checked:bool)->Result<(vmill_machine::Machine,bool),String>{
 checked_motion_step_with_rate(current,targets,elapsed,speed,positioning,checked,None)
}
fn checked_motion_step_with_rate(current:&vmill_machine::Machine,targets:&BTreeMap<String,f64>,elapsed:f64,speed:f64,positioning:bool,checked:bool,linear_limit:Option<f64>)->Result<(vmill_machine::Machine,bool),String>{
 let(mut next,reached)=motion_step_with_rate(current,targets,elapsed,speed,positioning,linear_limit)?;
 if !checked{return Ok((next,reached));}
 let mut fraction:f64=1.;
 for(k,a)in &current.axes{let delta=(next.axes[k].position-a.position).abs();let(limit,scale)=match a.joint{vmill_machine::JointType::Linear{physical_per_program,..}=>(if positioning{0.1}else{0.5},physical_per_program.abs()),_=>(0.36,1.)};if delta*scale>limit{fraction=fraction.min(limit/(delta*scale));}}
 if fraction<1.{for(k,a)in &current.axes{let target=next.axes[k].position;next.set_axis(k,a.position+(target-a.position)*fraction)?;}next.validate()?;}
 Ok((next,reached&&fraction==1.))
}
pub(super) fn motion_step(current:&vmill_machine::Machine,targets:&BTreeMap<String,f64>,elapsed:f64,speed:f64,positioning:bool)->Result<(vmill_machine::Machine,bool),String>{
    motion_step_with_rate(current,targets,elapsed,speed,positioning,None)
}
fn motion_step_with_rate(current:&vmill_machine::Machine,targets:&BTreeMap<String,f64>,elapsed:f64,speed:f64,positioning:bool,linear_limit:Option<f64>)->Result<(vmill_machine::Machine,bool),String>{
    if !elapsed.is_finite()||elapsed<0.||!speed.is_finite()||speed<=0.||speed>1000.{return Err("Invalid motion timing or override".into());}
    // Validate the entire destination before moving any axis.
    let mut desired=current.clone();for(k,v)in targets{desired.set_axis(k,*v)?;}desired.validate()?;
    let indexed=tools::index_axes(current);
    let rotating=indexed.iter().any(|k|(desired.axes[k].position-current.axes[k].position).abs()>1e-8);
    let mut duration:f64=0.;
    for(k,target)in targets{if rotating&&!indexed.contains(k){continue;}let axis=&current.axes[k];let scale=match axis.joint{vmill_machine::JointType::Linear{physical_per_program,..}=>physical_per_program.abs(),_=>1.};let rate=if matches!(axis.joint,vmill_machine::JointType::Rotary{..}){180.}else if positioning{50.}else{linear_limit.unwrap_or(250.)};duration=duration.max((target-axis.position).abs()*scale/rate);}
    let fraction=if duration<1e-12{1.}else{(elapsed.min(0.05)*speed/duration).min(1.)};
    let mut next=current.clone();for(k,target)in targets{if rotating&&!indexed.contains(k){continue;}let before=current.axes[k].position;next.set_axis(k,before+(target-before)*fraction)?;}
    let reached=targets.iter().all(|(k,v)|(next.axes[k].position-v).abs()<1e-8);next.validate()?;Ok((next,reached))
}
fn apply_frame(a:&mut super::state::AppState,positions:BTreeMap<String,f64>,machine_key:&str)->Result<MachineSnapshot,String>{
    apply_tool_frame(a,positions,machine_key,None)
}
fn apply_tool_frame(a:&mut super::state::AppState,positions:BTreeMap<String,f64>,machine_key:&str,selections:Option<&[tools::Selection]>)->Result<MachineSnapshot,String>{
    apply_indexed_frame(a,positions,machine_key,selections,None)
}
fn apply_indexed_frame(a:&mut super::state::AppState,positions:BTreeMap<String,f64>,machine_key:&str,selections:Option<&[tools::Selection]>,indexing:Option<&BTreeMap<String,f64>>)->Result<MachineSnapshot,String>{
    if a.cam_package.is_some(){return Err("Native CAM playback still requires validated controller, channel, tool and work-offset mapping. Controller preview remains available.".into());}
    if key(&a)?!=machine_key{return Err("Machine configuration changed; regenerate controller preview".into());}
    let mut machine=a.machine().clone();
    for(name,value)in positions{if name=="T"||name.starts_with("CH"){return Err("Frame contains an unbound axis or indexed turret".into());}machine.set_axis(&name,value)?;}
    let active=match selections{Some(s)=>Some(tools::apply(&mut machine,&a.cuts,s)?),None=>a.active_cuts.clone()};
    if let Some(indexing)=indexing{
        let allowed=tools::index_axes(&machine);
        for(axis,value)in indexing{
            if !allowed.contains(axis){return Err("Unknown turret indexing axis".into());}
            if active.as_ref().is_some_and(|s|!s.is_empty())&&(machine.axes[axis].position-value).abs()>1e-6{return Err("Cutting point cannot be active during turret rotation".into());}
            machine.set_axis(axis,*value)?;
        }
    }
    machine.validate()?;let previous=a.machine.replace(machine);let old=std::mem::replace(&mut a.active_cuts,active);
    let result=snapshot(&a);if result.is_err(){a.machine=previous;a.active_cuts=old;}result
}
#[tauri::command]
pub(super) fn controller_job(job:String,files:BTreeMap<String,String>)->Result<Vec<vmill_controller::backup::Selection>,String>{
    if job.len()>1_000_000||files.values().map(|s|s.len()).sum::<usize>()>10_000_000{return Err("backup text size limit".into());}
    vmill_controller::backup::select_job(&job,&files)
}
#[cfg(test)]mod tests{
    use super::*;
    #[test]fn frame_failure_is_atomic_and_stale_configuration_is_rejected(){let mut s=super::super::state::AppState::new();let before=s.machine().axes["X"].position;let k=key(&s).unwrap();assert!(apply_frame(&mut s,BTreeMap::from([("X".into(),before+1.0),("ZZ".into(),0.0)]),&k).is_err());assert_eq!(s.machine().axes["X"].position,before);s.machine_mut().name="Changed".into();assert!(apply_frame(&mut s,BTreeMap::new(),&k).is_err());}
    #[test]fn native_mapping_blocker_is_preserved(){let mut s=super::super::state::AppState::new();s.cam_package=Some(serde_json::json!({}));let k=key(&s).unwrap();assert!(apply_frame(&mut s,BTreeMap::new(),&k).err().unwrap().contains("Native CAM"));}

    fn lathe_request(s:&super::super::state::AppState)->Request {
        Request{continue_stops:false,channels:vec![vmill_controller::ChannelSpec{id:1,source:"G21 G90\nG1 X20 Z10 F600\nM30".into(),axes:["X","Z"].iter().map(|name|{
            let a=&s.machine().axes[*name];vmill_controller::AxisSpec{name:(*name).into(),target:(*name).into(),min:a.min,max:a.max,position:a.position,rotary:false,physical_per_program:1.0}
        }).collect(),tools:vec![],offsets:BTreeMap::new(),tool_change:"direct".into()}],files:BTreeMap::new(),macros:BTreeMap::new(),max_seconds:30.}
    }
    #[test]fn ctx400_sample_moves_slides_without_moving_chuck_or_tailstock(){
     let mut s=super::super::state::AppState::new_for("ctx400").unwrap();let mut request=lathe_request(&s);request.channels[0].source="G21 G90\nG1 X322 Z657 F600\nG1 X372 Z757\nM30".into();let report=vmill_controller::simulate(&request).unwrap();assert!(report.complete);assert!(playback_blocker(s.machine(),false,&request,&report).is_none());let k=key(&s).unwrap();let chuck=s.machine().pose_of("chuck").unwrap();let tail=s.machine().pose_of("tailstock").unwrap();let start=s.machine().pose_of("turret").unwrap();let mut moved=false;
     for f in &report.frames{apply_frame(&mut s,f.positions.clone(),&k).unwrap();moved|=(s.machine().pose_of("turret").unwrap().origin-start.origin).len()>1.;assert_eq!(s.machine().pose_of("chuck").unwrap(),chuck);assert_eq!(s.machine().pose_of("tailstock").unwrap(),tail);}assert!(moved);assert_eq!(s.machine().axes["X"].position,372.);assert_eq!(s.machine().axes["Z"].position,757.);
    }
    #[test]fn bound_controller_frame_moves_native_component_poses(){
        let mut s=super::super::state::AppState::new();let request=lathe_request(&s);let report=vmill_controller::simulate(&request).unwrap();
        assert!(playback_blocker(s.machine(),false,&request,&report).is_none());
        let before=s.machine().pose_of("turret").unwrap().origin;let k=key(&s).unwrap();
        apply_frame(&mut s,report.frames.last().unwrap().positions.clone(),&k).unwrap();
        assert_eq!(s.machine().axes["X"].position,20.);assert_eq!(s.machine().axes["Z"].position,10.);
        let after=s.machine().pose_of("turret").unwrap().origin;assert!((after-before).len()>1.);
    }
    #[test]fn playback_diagnoses_unbound_kind_and_travel_before_moving(){
        let s=super::super::state::AppState::new();let mut request=lathe_request(&s);let mut report=vmill_controller::simulate(&request).unwrap();
        request.channels[0].axes[0].target.clear();assert!(playback_blocker(s.machine(),false,&request,&report).unwrap().contains("Bind CH1 X"));
        request.channels[0].axes[0].target="X".into();request.channels[0].axes[0].rotary=true;assert!(playback_blocker(s.machine(),false,&request,&report).unwrap().contains("kind mismatch"));
        request.channels[0].axes[0].rotary=false;report.frames.last_mut().unwrap().positions.insert("X".into(),s.machine().axes["X"].max+1.);
        assert!(playback_blocker(s.machine(),false,&request,&report).unwrap().contains("travel limit"));
        assert!(playback_blocker(s.machine(),true,&request,&report).unwrap().contains("Native CAM"));
    }

    fn mounted_tools()->super::super::state::AppState{
        let mut s=super::super::state::AppState::new();
        for station in [1,3]{
            let m=s.machine_mut();super::super::make_node(m,format!("holder-{station}"),format!("station-{station}"),vmill_core::Pose::ID).unwrap();
            super::super::make_node(m,format!("tool-{station}"),format!("holder-{station}"),vmill_core::Pose::translated(vmill_core::Vec3(0.,0.,20.))).unwrap();
            s.cuts.insert(format!("tool-{station}"),super::super::tooling::Cut{point:[0.,0.,40.],direction:[0.,0.,1.]});
        }s
    }
    #[test]fn mapped_tool_indexes_real_pocket_and_activates_only_its_cutting_point(){
        let mut s=mounted_tools();let k=key(&s).unwrap();let select=|slot,tip:&str|tools::Selection{channel:1,slot,tip:Some(tip.into())};
        apply_tool_frame(&mut s,BTreeMap::from([("X".into(),12.)]),&k,Some(&[select(25,"tool-3")])).unwrap();
        assert_eq!(s.machine().turret_active,3);let tips=super::super::tooling::tips(&s).unwrap();assert_eq!(tips.iter().filter(|t|t.active).map(|t|t.id.as_str()).collect::<Vec<_>>(),vec!["tool-3"]);
        apply_tool_frame(&mut s,BTreeMap::new(),&k,Some(&[select(7,"tool-1")])).unwrap();assert_eq!(s.machine().turret_active,1);
        apply_tool_frame(&mut s,BTreeMap::new(),&k,Some(&[tools::Selection{channel:1,slot:0,tip:None}])).unwrap();assert!(super::super::tooling::tips(&s).unwrap().iter().all(|t|!t.active));
        let saved=super::super::project::export(&s).unwrap();let mut reopened=super::super::state::AppState::new();super::super::project::import(&mut reopened,&saved).unwrap();assert!(super::super::tooling::tips(&reopened).unwrap().iter().all(|t|!t.active));
    }
    #[test]fn missing_mount_shared_carrier_and_stale_points_fail_without_axis_or_index_mutation(){
        let mut s=mounted_tools();let k=key(&s).unwrap();let before=s.machine().axes["X"].position;
        let bad=tools::Selection{channel:1,slot:1,tip:Some("missing".into())};
        assert!(apply_tool_frame(&mut s,BTreeMap::from([("X".into(),20.)]),&k,Some(&[bad])).is_err());assert_eq!(s.machine().axes["X"].position,before);assert_eq!(s.machine().turret_active,1);
        let picks=[tools::Selection{channel:1,slot:1,tip:Some("tool-1".into())},tools::Selection{channel:2,slot:2,tip:Some("tool-3".into())}];
        assert!(apply_tool_frame(&mut s,BTreeMap::new(),&k,Some(&picks)).err().unwrap().contains("same tool carrier"));
        s.cuts.get_mut("tool-1").unwrap().point[2]+=1.;assert!(apply_tool_frame(&mut s,BTreeMap::new(),&k,None).err().unwrap().contains("configuration changed"));
    }

    #[test]fn complete_tool_demo_reopens_and_replays_both_pockets_and_unload(){
        let text=include_str!("../../../../examples/tool-changes-lathe.vmill.json");let value:serde_json::Value=serde_json::from_str(text).unwrap();
        let request:Request=serde_json::from_value(value["controller_setup"].clone()).unwrap();let mut s=super::super::state::AppState::new();super::super::project::import(&mut s,text).unwrap();
        let report=vmill_controller::simulate(&request).unwrap();assert!(report.complete);let bindings=tools::bindings(&request);let k=key(&s).unwrap();
        let mut pockets=std::collections::BTreeSet::new();for frame in &report.frames{apply_tool_frame(&mut s,frame.positions.clone(),&k,Some(&tools::selections(&frame.channels,&bindings))).unwrap();if frame.channels[0].tool!=0{pockets.insert(s.machine().turret_active);}}
        assert_eq!(pockets,std::collections::BTreeSet::from([1,3]));assert!(super::super::tooling::tips(&s).unwrap().iter().all(|t|!t.active));
    }

    #[test]fn timed_turret_rotation_holds_slides_and_disables_cutting_until_indexed(){
        let text=include_str!("../../../../examples/tool-changes-lathe.vmill.json");let value:serde_json::Value=serde_json::from_str(text).unwrap();
        let request:Request=serde_json::from_value(value["controller_setup"].clone()).unwrap();let mut s=super::super::state::AppState::new();super::super::project::import(&mut s,text).unwrap();
        let mut report=vmill_controller::simulate(&request).unwrap();let original=report.duration;let bindings=tools::bindings(&request);let k=key(&s).unwrap();
        tools::animate(&mut report,s.machine(),&s.cuts,&bindings).unwrap();assert!((report.duration-original-1.).abs()<1e-8);
        for pair in report.frames.windows(2){if (pair[0].positions["T"]-pair[1].positions["T"]).abs()>1e-8{for axis in ["X","Z"]{assert_eq!(pair[0].positions[axis],pair[1].positions[axis]);}}}
        let mut intermediate=0;let mut held=None;let mut previous_time=-1.;let mut reached=std::collections::BTreeSet::new();
        for frame in &report.frames{
            assert!(frame.time>=previous_time);previous_time=frame.time;
            let mut positions=frame.positions.clone();let angle=positions.remove("T").unwrap();
            apply_indexed_frame(&mut s,positions.clone(),&k,Some(&tools::selections(&frame.channels,&bindings)),Some(&BTreeMap::from([("T".into(),angle)]))).unwrap();
            if angle< -1e-6&&angle> -90.+1e-6{
                intermediate+=1;assert!(super::super::tooling::tips(&s).unwrap().iter().all(|t|!t.active));
                if let Some(ref previous)=held{assert_eq!(previous,&positions);}held=Some(positions);
            }else{held=None;}
            if frame.channels[0].tool!=0{reached.insert(s.machine().turret_active);}
        }
        assert!(intermediate>10);assert_eq!(reached,std::collections::BTreeSet::from([1,3]));
        assert!(super::super::tooling::tips(&s).unwrap().iter().all(|t|!t.active));
        let invalid=apply_indexed_frame(&mut s,BTreeMap::new(),&k,Some(&[tools::Selection{channel:1,slot:3,tip:Some("tool-3".into())}]),Some(&BTreeMap::from([("T".into(),-45.)])));
        assert!(invalid.err().unwrap().contains("cannot be active"));assert_eq!(s.machine().axes["T"].position,0.);
    }

    #[test]fn physical_inversion_preserves_pose_reverses_positive_motion_and_roundtrips(){
        for letter in ["X","Z","C","T"]{
            let mut s=super::super::state::AppState::new();s.machine_mut().set_axis("X",20.).unwrap();s.machine_mut().set_axis("C",25.).unwrap();s.machine_mut().index_station(3).unwrap();
            let before=s.machine().clone();s.machine_mut().invert_axis(letter).unwrap();
            for id in before.nodes.keys(){let a=before.pose_of(id).unwrap();let b=s.machine().pose_of(id).unwrap();assert!((a.origin-b.origin).len()<1e-8);for i in 0..3{for j in 0..3{assert!((a.rotation.0[i][j]-b.rotation.0[i][j]).abs()<1e-8);}}}
            let old=&before.axes[letter];let mirrored=&s.machine().axes[letter];assert_eq!(mirrored.min,-old.max);assert_eq!(mirrored.max,-old.min);assert_eq!(mirrored.position,-old.position);
            let text=super::super::project::export(&s).unwrap();let mut reopened=super::super::state::AppState::new();super::super::project::import(&mut reopened,&text).unwrap();assert_eq!(super::super::contracts::axis_config(reopened.machine(),letter).unit,super::super::contracts::axis_config(s.machine(),letter).unit);
            if letter=="T"{s.machine_mut().index_carrier_station("upper",5).unwrap();assert_eq!(s.machine().axes["T"].position,180.);assert_eq!(s.machine().turret_active,5);}
            s.machine_mut().invert_axis(letter).unwrap();assert_eq!(s.machine().axes[letter].min,old.min);
        }
        let mut original=super::super::state::AppState::new();let mut reversed=original.machine().clone();reversed.invert_axis("X").unwrap();original.machine_mut().set_axis("X",10.).unwrap();reversed.set_axis("X",10.).unwrap();let start=super::super::state::AppState::new();let p=start.machine().pose_of("cross").unwrap().origin;let a=original.machine().pose_of("cross").unwrap().origin-p;let b=reversed.pose_of("cross").unwrap().origin-p;assert!((a+b).len()<1e-8);
    }
}


#[cfg(test)]mod motion_regressions{
 use super::*;use crate::state::AppState;
 #[test]fn far_controller_targets_advance_bounded_steps_not_teleport(){let mut s=AppState::new();let k=key(&s).unwrap();let target=BTreeMap::from([("X".into(),200.),("Z".into(),200.)]);let before=s.machine().axes["Z"].position;let r=move_frame(&mut s,target,&k,None,None,0.02,1.,true).unwrap();assert!(!r.reached);assert!(s.machine().axes["Z"].position>before);assert!(s.machine().axes["Z"].position-before<=1.+1e-8);}
 #[test]fn stepping_reaches_target_exactly_and_reset_sweeps_back(){let mut m=AppState::new().machine().clone();let targets=BTreeMap::from([("X".into(),20.),("Z".into(),10.)]);let mut count=0;loop{let(next,done)=motion_step(&m,&targets,0.02,1.,true).unwrap();m=next;count+=1;if done{break;}assert!(count<100);}assert!(count>1);assert_eq!(m.axes["X"].position,20.);let(next,done)=motion_step(&m,&BTreeMap::from([("X".into(),0.),("Z".into(),0.)]),0.02,1.,true).unwrap();assert!(!done);assert!(next.axes["X"].position>0.&&next.axes["X"].position<20.);}
 #[test]fn long_stalls_are_capped_and_diameter_scaling_is_physical(){let m=AppState::new().machine().clone();let(next,done)=motion_step(&m,&BTreeMap::from([("X".into(),200.)]),1000.,1.,true).unwrap();assert!(!done);assert!((next.axes["X"].position-5.).abs()<1e-8);}
 #[test]fn invalid_destination_or_timing_has_no_partial_mutation(){let mut s=AppState::new();let k=key(&s).unwrap();let before=crate::project::export(&s).unwrap();assert!(move_frame(&mut s,BTreeMap::from([("X".into(),20.),("Z".into(),1e9)]),&k,None,None,0.02,1.,true).is_err());assert_eq!(before,crate::project::export(&s).unwrap());for(dt,rate)in[(-1.,1.),(f64::NAN,1.),(0.01,0.),(0.01,1001.)]{assert!(motion_step(s.machine(),&BTreeMap::new(),dt,rate,true).is_err());}}
 #[test]fn zero_time_is_stationary_and_override_controls_step_length(){let m=AppState::new().machine().clone();let t=BTreeMap::from([("Z".into(),100.)]);let(zero,done)=motion_step(&m,&t,0.,1.,true).unwrap();assert!(!done);assert_eq!(zero.axes["Z"].position,m.axes["Z"].position);let(a,_)=motion_step(&m,&t,0.01,1.,true).unwrap();let(b,_)=motion_step(&m,&t,0.01,2.,true).unwrap();assert!((b.axes["Z"].position-2.*a.axes["Z"].position).abs()<1e-8);}
 #[test]fn turret_reposition_holds_slides_until_rotation_finishes(){let m=AppState::new().machine().clone();let t=BTreeMap::from([("T".into(),-90.),("Z".into(),100.)]);let(next,done)=motion_step(&m,&t,0.02,1.,true).unwrap();assert!(!done);assert!(next.axes["T"].position<0.&&next.axes["T"].position> -90.);assert_eq!(next.axes["Z"].position,m.axes["Z"].position);}

    #[test]fn native_playback_sweeps_retracts_indexes_and_rejects_stale_configuration(){
      let mut s=super::super::native_playback::tests::state();
      let plan=super::super::native_playback::build(&s).unwrap();let key=key(&s).unwrap();
      let initial=s.machine().axes["Z"].position;
      let target=plan.report.frames[0].positions.clone();
      assert!(move_frame(&mut s,target.clone(),&key,None,None,0.02,1.,true).is_err());
      s.native_playback=Some(NativeAuthorization{key:key.clone(),linear_limit_mm_s:plan.linear_limit_mm_s,clearance:plan.clearance,index_axes:plan.index_axes});
      let result=move_frame(&mut s,target.clone(),&key,None,None,0.02,1.,true).unwrap();
      assert!(!result.reached);assert!((s.machine().axes["Z"].position-initial).abs()<=1.00001);
      for frame in &plan.report.frames{
        let mut reached=false;
        for _ in 0..500{if move_frame(&mut s,frame.positions.clone(),&key,None,None,0.05,10.,true).unwrap().reached{reached=true;break;}}
        assert!(reached,"Native frame did not converge");
      }
      assert!((s.machine().axes["Pivot 1"].position-180.).abs()<1e-6);
      let before=s.machine().axis_snapshot();s.machine_mut().name="Changed".into();
      assert!(move_frame(&mut s,target,&key,None,None,0.02,1.,true).is_err());assert_eq!(s.machine().axis_snapshot(),before);
    }
}

#[cfg(test)]mod checked_step_tests{
 use super::*;
 #[test]fn slow_feed_can_advance_a_render_interval_without_relaxing_rapid_spacing(){
 let m=crate::state::AppState::new().machine().clone();let z=m.axes["Z"].position;
 let (feed,done)=checked_motion_step(&m,&BTreeMap::from([("Z".into(),z+0.1)]),0.02,1.,false,true).unwrap();assert!(done);assert!((feed.axes["Z"].position-z-0.1).abs()<1e-8);
 let(rapid,done)=checked_motion_step(&m,&BTreeMap::from([("Z".into(),z+100.)]),0.05,10.,false,true).unwrap();assert!(!done);assert!((rapid.axes["Z"].position-z-0.5).abs()<1e-8);
 let(reset,done)=checked_motion_step(&m,&BTreeMap::from([("Z".into(),z+100.)]),0.05,10.,true,true).unwrap();assert!(!done);assert!((reset.axes["Z"].position-z-0.1).abs()<1e-8);
 }
 #[test]fn rotary_spacing_remains_bounded(){let m=crate::state::AppState::new().machine().clone();let(a,done)=checked_motion_step(&m,&BTreeMap::from([("T".into(),-90.)]),0.05,10.,false,true).unwrap();assert!(!done);assert!((a.axes["T"].position+0.36).abs()<1e-8);}
}

#[cfg(test)]mod playback_throughput {
 #[test]#[ignore = "manual playback throughput diagnostic"]
 fn native_motion_snapshot_throughput(){
  let mut s=super::super::native_playback::tests::state();
  let plan=super::super::native_playback::build(&s).unwrap();
  let key=super::key(&s).unwrap();
  s.native_playback=Some(super::NativeAuthorization{key:key.clone(),linear_limit_mm_s:plan.linear_limit_mm_s,clearance:plan.clearance,index_axes:plan.index_axes});
  let started=std::time::Instant::now();let mut bytes=0;
  for f in &plan.report.frames{
   let result=super::move_frame_checked(&mut s,f.positions.clone(),&key,None,None,0.02,1.,false,false).unwrap();
   bytes+=serde_json::to_vec(&result).unwrap().len();
  }
  eprintln!("Native motion + snapshot + JSON: {} calls in {:.3}s; {} bytes",plan.report.frames.len(),started.elapsed().as_secs_f64(),bytes);
 }
}

#[cfg(test)]mod native_rate_regression{
 #[test]fn native_rapid_is_not_clipped_to_the_old_generic_250_mm_s(){
  let m=crate::state::AppState::new().machine().clone();let targets=std::collections::BTreeMap::from([("Z".into(),8.)]);
  let (_,generic_done)=super::motion_step(&m,&targets,0.02,1.,false).unwrap();assert!(!generic_done);
  let (native,done)=super::motion_step_with_rate(&m,&targets,0.02,1.,false,Some(400.)).unwrap();assert!(done);assert!((native.axes["Z"].position-8.).abs()<1e-8);
 }
}

// Prepared path authority: process motion boundaries in Rust, serialize only the
// displayed pose. Collision-monitored playback uses the separate checked path.
#[derive(Clone)]
pub(super) struct PreparedPlayback{key:String,frames:Vec<vmill_controller::Frame>,bindings:BTreeMap<String,String>,native:bool}
#[derive(Serialize)]
pub(super) struct AdvanceFrame{machine:MachineSnapshot,time:f64,processed:usize}
fn sample_prepared(plan:&PreparedPlayback,time:f64)->vmill_controller::Frame{
 let i=plan.frames.partition_point(|f|f.time<=time).saturating_sub(1);
 let mut a=plan.frames[i].clone();
 if let Some(b)=plan.frames.get(i+1){let dt=b.time-a.time;if dt>0.{let q=((time-a.time)/dt).clamp(0.,1.);for(k,v)in &mut a.positions{*v+= (b.positions.get(k).copied().unwrap_or(*v)-*v)*q;}}}
 a.time=time;a
}
fn advance_prepared(a:&mut super::state::AppState,machine_key:&str,from:f64,to:f64,monitored:bool)->Result<AdvanceFrame,String>{
 if monitored{return Err("Fast preview cannot replace monitored collision steps".into());}
 let plan=a.prepared_playback.clone().ok_or("Prepare playback first")?;
 if plan.key!=machine_key||key(a)?!=machine_key{return Err("Machine configuration changed; prepare playback again".into());}
 let first=plan.frames.first().ok_or("Empty prepared timeline")?.time;
 let last=plan.frames.last().unwrap().time;
 if !from.is_finite()||!to.is_finite()||from<first-1e-8||to<from||to>last+1e-8{return Err("Invalid prepared playback interval".into());}
 if plan.native&&!native_ready(a){return Err("Native playback authorization changed".into());}
 let expected=sample_prepared(&plan,from);
 if expected.positions.iter().any(|(k,v)|a.machine().axes.get(k).is_none_or(|axis|(axis.position-v).abs()>1e-5)){return Err("Machine moved outside the prepared path; restart from current position".into());}
 let begin=plan.frames.partition_point(|f|f.time<=from);
 let end=plan.frames.partition_point(|f|f.time<=to);
 let stop=end.min(begin+4096);
 let target=if stop<end{plan.frames[stop-1].time}else{to};
 let mut candidate=a.machine().clone();let mut active=a.active_cuts.clone();let mut previous=None;
 let final_frame=sample_prepared(&plan,target);
 for f in plan.frames[begin..stop].iter().chain(std::iter::once(&final_frame)){
  if !plan.native{let selection=tools::selections(&f.channels,&plan.bindings);if previous.as_ref()!=Some(&selection){active=Some(tools::apply(&mut candidate,&a.cuts,&selection)?);previous=Some(selection);}}
  candidate.set_axes(f.positions.iter().map(|(k,v)|(k.as_str(),*v)))?;
 }
 candidate.validate()?;
 if plan.native{active=Some(Default::default());if let Some(c)=final_frame.channels.first(){show_spindle_tool(a,c.tool);}}
 let machine=commit_motion(a,candidate,active)?;
 Ok(AdvanceFrame{machine,time:target,processed:stop-begin+1})
}
#[tauri::command]
pub(super) fn controller_advance(s:State<'_,SharedState>,machine_key:String,from_time:f64,to_time:f64,collision_monitoring:bool)->Result<AdvanceFrame,String>{
 let mut a=lock(&s)?;advance_prepared(&mut a,&machine_key,from_time,to_time,collision_monitoring)
}

#[cfg(test)]mod batch_tests{
 use super::*;
 fn prepared_demo()->super::super::state::AppState{
  let mut a=super::super::material_demo::state();
  let request:Request=serde_json::from_str(include_str!("../../../../examples/material-removal.vmill-nc.json")).unwrap();
  let report=vmill_controller::simulate(&request).unwrap();assert!(report.complete);
  assert!(playback_blocker(a.machine(),false,&request,&report).is_none());
  let k=key(&a).unwrap();a.prepared_playback=Some(std::sync::Arc::new(PreparedPlayback{key:k,frames:report.frames,bindings:tools::bindings(&request),native:false}));a
 }
 #[test]fn material_example_roundtrips_with_correct_tool_frame_and_visible_bodies(){
  let a=prepared_demo();for settings in a.node_settings.values(){if let Some(b)=&settings.body{super::super::parametric::validate(b).unwrap();}}
  let cut=super::super::tooling::tips(&a).unwrap();assert_eq!(cut[0].point,[-46.,-30.,8.]);
  let request:Request=serde_json::from_str(include_str!("../../../../examples/material-removal.vmill-nc.json")).unwrap();
  let report=vmill_controller::simulate(&request).unwrap();assert!(!report.cut_samples.is_empty());
  // Validate sampled removal coordinates against the actual machine cutting tip.
  for sample in report.cut_samples.iter().step_by(173) {
   let frame=report.frames.iter().find(|f|(f.time-sample.time).abs()<1e-8).unwrap();
   let mut actual=super::super::material_demo::state();actual.machine_mut().set_axes(frame.positions.iter().map(|(k,v)|(k.as_str(),*v))).unwrap();
   let tip=super::super::tooling::tips(&actual).unwrap().into_iter().find(|t|t.id=="tool-demo").unwrap();
   for i in 0..3{assert!((tip.point[i]-sample.tip[i]).abs()<1e-8,"cut sample and rendered tool tip differ");}
  }
  let mut doc:serde_json::Value=serde_json::from_str(&super::super::project::export(&a).unwrap()).unwrap();
  doc["controller_setup"]=serde_json::from_str(include_str!("../../../../examples/material-removal.vmill-nc.json")).unwrap();
  doc["stock_example"]=serde_json::json!({"size":[80,60,20],"center":[0,0,-10],"cell":0.25});
  let mut restored=super::super::state::AppState::new();super::super::project::import(&mut restored,&doc.to_string()).unwrap();assert_eq!(restored.profile,"mill-demo");assert_eq!(super::super::tooling::tips(&restored).unwrap()[0].point,cut[0].point);
  if let Ok(path)=std::env::var("VMILL_MATERIAL_EXAMPLE_OUTPUT"){std::fs::write(path,serde_json::to_string_pretty(&doc).unwrap()).unwrap();}
  if let Ok(path)=std::env::var("VMILL_MATERIAL_SAMPLES_OUTPUT"){std::fs::write(path,serde_json::to_string(&report.cut_samples).unwrap()).unwrap();}
 }
 #[test]fn editing_demo_z_recompiles_the_path_and_cut_samples(){
  let original:Request=serde_json::from_str(include_str!("../../../../examples/material-removal.vmill-nc.json")).unwrap();
  for depth in [-4.,-8.,-12.] {
   let mut request=original.clone();request.channels[0].source=format!("G21 G17 G90 G94\nT1\nS3000 M3\nG0 X-46 Y-30 Z8\nG1 Z{} F600\nG1 X46 F2400\nG0 Z8\nM30",depth);
   let report=vmill_controller::simulate(&request).unwrap();assert!(report.complete);
   assert!(report.frames.iter().any(|f|(f.positions["Z"]-depth).abs()<1e-8));
   let samples:Vec<_>=report.cut_samples.iter().filter(|s|s.motion==1&&s.tip[0]>-30.&&s.tip[0]<30.).collect();
   assert!(!samples.is_empty());assert!(samples.iter().all(|s|(s.tip[2]-depth).abs()<1e-8));
  }
 }
 #[test]fn batch_follows_time_and_refuses_collision_bypass_or_displaced_starts(){
  let mut a=prepared_demo();let k=key(&a).unwrap();let end=a.prepared_playback.as_ref().unwrap().frames.last().unwrap().time;
  assert!(advance_prepared(&mut a,&k,0.,end,true).is_err());
  let first=advance_prepared(&mut a,&k,0.,1.,false).unwrap();assert_eq!(first.time,1.);
  let want=sample_prepared(a.prepared_playback.as_ref().unwrap(),1.);for(k,v)in want.positions{assert!((a.machine().axes[&k].position-v).abs()<1e-8);}
  a.machine_mut().jog("X",1.).unwrap();assert!(advance_prepared(&mut a,&k,1.,2.,false).is_err());
 }
 #[test]fn native_batch_keeps_authorized_final_pose(){
  let mut a=super::super::native_playback::tests::state();let plan=super::super::native_playback::build(&a).unwrap();let k=key(&a).unwrap();
  let first=plan.report.frames[0].clone();let last=plan.report.frames.last().unwrap().clone();
  a.machine_mut().set_axes(first.positions.iter().map(|(k,v)|(k.as_str(),*v))).unwrap();
  a.native_playback=Some(NativeAuthorization{key:k.clone(),linear_limit_mm_s:plan.linear_limit_mm_s,clearance:plan.clearance,index_axes:plan.index_axes});
  a.prepared_playback=Some(std::sync::Arc::new(PreparedPlayback{key:k.clone(),frames:plan.report.frames,bindings:Default::default(),native:true}));
  let begin=std::time::Instant::now();let mut t=first.time;let mut calls=0;
  while t<last.time{let result=advance_prepared(&mut a,&k,t,last.time,false).unwrap();serde_json::to_vec(&result).unwrap();t=result.time;calls+=1;}
  for(k,v)in last.positions{assert!((a.machine().axes[&k].position-v).abs()<1e-8);}
  eprintln!("Native batch: {:.3} simulated s in {:.6} wall s, {} snapshots",last.time-first.time,begin.elapsed().as_secs_f64(),calls);
 }
 #[test]fn batch_processes_long_timeline_without_one_snapshot_per_sample(){
  let mut a=prepared_demo();let k=key(&a).unwrap();let mut frames=a.prepared_playback.as_ref().unwrap().frames[..1].to_vec();
  let template=frames[0].clone();frames.clear();
  for i in 0..=20000{let mut f=template.clone();f.time=i as f64*0.02;f.positions.insert("Z".into(),8.+(i as f64/100.).sin()*5.);frames.push(f);}
  a.prepared_playback=Some(std::sync::Arc::new(PreparedPlayback{key:k.clone(),frames,bindings:Default::default(),native:false}));
  let begin=std::time::Instant::now();let mut t=0.;let mut calls=0;let mut processed=0;
  while t<400.{let result=advance_prepared(&mut a,&k,t,400.,false).unwrap();serde_json::to_vec(&result).unwrap();t=result.time;processed+=result.processed;calls+=1;}
  let wall=begin.elapsed().as_secs_f64();assert_eq!(calls,5);assert!(processed>=20000);
  eprintln!("Batch benchmark: 400 simulated s / {wall:.6} wall s = {:.0}x; {calls} snapshots, {processed} boundaries",400./wall);
 }
}
