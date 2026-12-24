//! Desktop application state and synchronization.
use std::{collections::BTreeMap,sync::{Mutex,MutexGuard}};
use tauri::State;
use vmill_machine::Machine;
use vmill_machine::{Node,IndexedTurret};
use vmill_machine_lathe::{create,create_legacy,with_c_axis};
use serde::{Serialize,Deserialize};
use vmill_nc::Segment;
use super::{cad::Asset,tooling::Cut,assembly::{MatePoint,FixedMate}};
#[derive(Clone,Debug,Default,Serialize,Deserialize)]
pub(super) struct NodeSettings {
    #[serde(default)] pub(super) pocket_offset: Option<super::parametric::PocketPose>,
    #[serde(default)] pub(super) body: Option<super::parametric::Body>,
    #[serde(default)] pub(super) color: Option<String>,
    #[serde(default)] pub(super) label: String,
    #[serde(default)] pub(super) hidden: bool,
    #[serde(default)] pub(super) locked: bool,
}
pub(super) fn valid_color(value:&str)->bool { value.len()==7 && value.starts_with('#') && value.as_bytes()[1..].iter().all(u8::is_ascii_hexdigit) }
#[derive(Clone,Default)]
pub(super) struct AppState {
    pub(super) prepared_playback: Option<std::sync::Arc<super::recovered_controller::PreparedPlayback>>,
    pub(super) native_playback: Option<super::recovered_controller::NativeAuthorization>,
    pub(super) cam_package: Option<serde_json::Value>,
    pub(super) machine: Option<Machine>,
    pub(super) profile: String,
    pub(super) node_settings: BTreeMap<String,NodeSettings>,
    pub(super) program: Vec<Segment>,
    pub(super) assets: BTreeMap<String,Asset>,
    pub(super) cuts: BTreeMap<String,Cut>,
    pub(super) active_cuts:Option<std::collections::BTreeSet<String>>,
    pub(super) mate_points: BTreeMap<(String,String),MatePoint>,
    pub(super) fixed_mates: BTreeMap<String,FixedMate>,
}
impl AppState {
    pub(super) fn new() -> Self { Self::new_for("lathe-turret").expect("valid desktop preset") }
    pub(super) fn new_for(profile:&str) -> Result<Self,String> { let machine=desktop_machine(profile,true)?;let node_settings=if profile=="ctx400"{super::ctx400::settings(&machine)}else if profile=="mill-demo"{super::material_demo::settings(&machine)}else{BTreeMap::new()};Ok(Self { prepared_playback:None, native_playback:None, cam_package:None, machine: Some(machine),profile:profile.into(),node_settings, program: vec![], assets:BTreeMap::new(),cuts:if profile=="mill-demo"{BTreeMap::from([("tool-demo".into(),super::tooling::Cut{point:[0.;3],direction:[0.,0.,1.]})])}else{BTreeMap::new()},active_cuts:None,mate_points:BTreeMap::new(),fixed_mates:BTreeMap::new() }) }
    pub(super) fn is_locked(&self,id:&str)->bool{self.node_settings.get(id).is_some_and(|v|v.locked)}
    pub(super) fn machine(&self) -> &Machine { self.machine.as_ref().expect("lathe preset initialized") }
    pub(super) fn machine_mut(&mut self) -> &mut Machine { self.machine.as_mut().expect("lathe preset initialized") }
}
pub(super) type SharedState = Mutex<AppState>;
pub(super) fn lock<'a>(s: &'a State<'_, SharedState>) -> Result<MutexGuard<'a, AppState>, String> {
    s.lock().map_err(|_| "machine state lock unavailable".to_string())
}

/// Desktop adapter for the legacy single-turret project schema. Pockets are generated nodes.
pub(super) fn desktop_lathe(industrial:bool)->Result<Machine,String>{
    with_c_axis(if industrial {create()} else {create_legacy()})
}
pub(super) fn sync_pockets(m:&mut Machine)->Result<(),String>{
    let count=m.turret_station_count;
    m.turret_layout.validate_for_count(count)?;
    let obsolete:Vec<String>=m.nodes.keys().filter(|id|id.strip_prefix("station-").and_then(|s|s.parse::<u32>().ok()).is_some_and(|i|i>count)).cloned().collect();
    for id in &obsolete {
        if m.nodes[id].geometry_uri.is_some() || m.nodes.values().any(|n|n.parent.as_deref()==Some(id.as_str())) {return Err(format!("Pocket {id} is occupied; remove its assembly before reducing count"));}
    }
    for id in obsolete {m.nodes.remove(&id);}
    let mut mounts=std::collections::BTreeSet::new();
    for i in 1..=count {
        let id=format!("station-{i}");let pose=m.station_pose(i)?;
        if let Some(n)=m.nodes.get_mut(&id){if n.parent.as_deref()!=Some("turret")||n.axis.is_some(){return Err("Invalid pocket parent or axis".into());}n.mount=pose;}else{m.add_node(Node{id:id.clone(),parent:Some("turret".into()),mount:pose,axis:None,geometry_uri:None})?;}
        mounts.insert(id);
    }
    let c=m.resources.carriers.get_mut("upper").ok_or("Missing desktop carrier")?;
    c.mounts=mounts;c.turret=Some(IndexedTurret{station_count:count,layout:m.turret_layout.clone()});
    Ok(())
}

/// All desktop profiles use the same generic native kinematics graph.
pub(super) fn desktop_machine(profile:&str,industrial:bool)->Result<Machine,String>{
    match profile {
        "ctx400"=>super::ctx400::machine(),
        "lathe-turret"=>desktop_lathe(industrial),
        "lathe-head"=>vmill_machine_lathe::create_milling_head(),
        "mill-demo"=>super::material_demo::machine(),
        "mill-xyz"=>vmill_machine_mill::create(None),
        "mill-xyza"=>vmill_machine_mill::create_3_plus_1(),
        _=>Err("Unsupported machine profile".into()),
    }
}
