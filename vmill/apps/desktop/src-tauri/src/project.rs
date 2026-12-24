//! Project serialization and transactional import.
use serde::{Serialize,Deserialize};
use std::collections::BTreeMap;
use vmill_core::{Vec3,Mat3,Pose};
use vmill_machine::Node;
use super::{state::{AppState,desktop_machine,sync_pockets,NodeSettings},contracts::{AxisConfig,LayoutRecord,axis_config,apply_axis_config,euler_deg,vec,finite},tooling::{Cut,dynamic},cad::{self,Source,Asset,CadProvider,OcctProvider},assembly::{self,MatePoint,FixedMate}};
#[derive(Serialize,Deserialize)]
struct MountRecord { id:String,position:[f64;3],rotation_deg:[f64;3], #[serde(default)] parent:Option<String> }
#[derive(Serialize,Deserialize)]
struct AxisRecord { letter:String,position:f64 }
#[derive(Serialize,Deserialize)]
struct Project { #[serde(default)] turret_position:Option<f64>,schema:u32, #[serde(default)] name:Option<String>, #[serde(default="default_profile")] profile:String, #[serde(default)] node_settings:BTreeMap<String,NodeSettings>, mounts:Vec<MountRecord>,axes:Vec<AxisRecord>,turret_count:u32,turret_active:u32, #[serde(default)] assets:BTreeMap<String,Source>, #[serde(default)] cuts:BTreeMap<String,Cut>, #[serde(default)] active_cuts:Option<std::collections::BTreeSet<String>>, #[serde(default)] industrial:bool, #[serde(default)] axis_configs:Vec<AxisConfig>, #[serde(default)] turret_layout:Option<LayoutRecord>, #[serde(default)] mate_points:Vec<MatePoint>, #[serde(default)] fixed_mates:Vec<FixedMate> }
fn default_profile()->String{"lathe-turret".into()}
pub(super) fn export(s:&AppState) -> Result<String,String> {
    if s.cam_package.is_some(){return super::native_cam::export(s);}
    let m=s.machine();
    let project=Project {turret_position:m.axes.get("T").map(|a|a.position),schema:7,name:Some(m.name.clone()),profile:s.profile.clone(),node_settings:s.node_settings.clone(),mate_points:s.mate_points.values().cloned().collect(),fixed_mates:s.fixed_mates.values().cloned().collect(),mounts:m.nodes.values().map(|n|MountRecord{id:n.id.clone(),position:vec(n.mount.origin),rotation_deg:euler_deg(n.mount.rotation),parent:n.parent.clone()}).collect(),
        axes:m.axes.values().filter(|a|a.letter!="T").map(|a|AxisRecord{letter:a.letter.clone(),position:a.position}).collect(),turret_count:m.turret_station_count,turret_active:m.turret_active,assets:s.assets.iter().map(|(k,v)|(k.clone(),v.source.clone())).collect(),cuts:s.cuts.clone(),active_cuts:s.active_cuts.clone(),industrial:m.industrial,axis_configs:m.axes.keys().map(|k|axis_config(m,k)).collect(),turret_layout:Some((&m.turret_layout).into())};
    serde_json::to_string_pretty(&project).map_err(|e|e.to_string())
}
pub(super) fn import(s:&mut AppState,source:&str) -> Result<(),String> {
    if source.len()>180_000_000{return Err("project exceeds 180 MB".into());}
    let header:serde_json::Value=serde_json::from_str(source).map_err(|e|e.to_string())?;
    if header["schema"]=="vmill-controller/1" || (header["schema"].is_null() && header["channels"].is_array()) {
        return Err("This is a controller setup, not a machine project. Open it through Controller NC > Open setup, or the updated main Open button.".into());
    }
    if header["format"]=="vmill.project/0.6" {return super::legacy_browser::import(s,&header);}
    if header["format"].as_str().is_some_and(|v|v.starts_with("vmill.project/")){return Err("Unsupported legacy browser project format".into());}
    if header["schema"]=="vmill-cam/1"{return super::native_cam::import(s,source);}
    if source.len()>80_000_000 {return Err("project exceeds 80 MB".into());}
    if !header["mounts"].is_array(){return Err("This JSON is not a desktop machine project: mounts is absent. Legacy browser files must identify format vmill.project/0.6.".into());}
    let p:Project=serde_json::from_str(source).map_err(|e|e.to_string())?;
    if ![1,2,3,4,5,6,7].contains(&p.schema) {return Err("unsupported project schema".into());}
    if p.schema<7 && p.profile!="lathe-turret" {return Err("Legacy project profile mismatch".into());}
    if (matches!(p.profile.as_str(),"lathe-turret"|"ctx400") && !(2..=32).contains(&p.turret_count)) ||
       (!matches!(p.profile.as_str(),"lathe-turret"|"ctx400") && (p.turret_count!=0 || p.turret_active!=0)) {return Err("Invalid turret count for profile".into());}
    if p.mounts.len()>1000{return Err("Project component limit".into());}
    let mut m=desktop_machine(&p.profile,p.industrial)?;
    if let Some(name)=p.name {if name.is_empty()||name.len()>160||name.chars().any(char::is_control){return Err("Invalid machine name".into());}m.name=name;}
    if matches!(p.profile.as_str(),"lathe-turret"|"ctx400") {
        m.turret_station_count=p.turret_count;
        let t=m.axes.get_mut("T").ok_or("turret axis missing")?;
        t.min=-360.0+360.0/p.turret_count as f64;
    }
    if let Some(layout)=p.turret_layout {m.turret_layout=layout.try_into()?;}
    if matches!(p.profile.as_str(),"lathe-turret"|"ctx400") {sync_pockets(&mut m)?;}
    // Set saved positions before validating custom limits (home and position both must fit).
    for record in &p.axes {if record.letter=="T"{return Err("T stored as station".into());}let a=m.axes.get_mut(&record.letter).ok_or("Unknown saved axis")?;a.position=record.position;}
    // Validate each axis against its saved travel, not the other axes' preset limits.
    for c in &p.axis_configs {if let Some(a)=m.axes.get_mut(&c.letter){a.min=c.min;a.max=c.max;a.home=c.home;}}
    for c in &p.axis_configs {apply_axis_config(&mut m,c)?;}
    if matches!(p.profile.as_str(),"lathe-turret"|"ctx400") {
      let t=&m.axes["T"];let reverse=matches!(&t.joint,vmill_machine::JointType::Rotary{unit} if unit.2<0.);let end=360.-360./p.turret_count as f64;if t.min!=if reverse{0.}else{-end}||t.max!=if reverse{end}else{0.}||t.home!=0.{return Err("Invalid saved turret index range".into());}
    }
    // Imported reusable assemblies can contain multiple nested free parts.
    // Restore parent nodes first, independently of the order of saved records.
    let mut pending=p.mounts;
    while !pending.is_empty() {
        let before=pending.len();
        let mut deferred=Vec::new();
        for record in pending {
            finite(&record.position)?;finite(&record.rotation_deg)?;
            if !m.nodes.contains_key(&record.id) {
                if p.schema<2 || (!dynamic(&record.id) && !super::parametric::derived(&record.id)) || record.parent.is_none(){return Err(format!("unknown saved component {}",record.id));}
                if !m.nodes.contains_key(record.parent.as_ref().ok_or("Missing saved parent")?) {
                    deferred.push(record);continue;
                }
                m.add_node(Node{id:record.id.clone(),parent:record.parent.clone(),mount:Pose::ID,axis:None,geometry_uri:None})?;
            }
            let n=m.nodes.get_mut(&record.id).ok_or("missing component")?;
            // Preset nodes must retain the topology defined by their machine profile.
            // Only independent saved components may introduce new parent relations.
            if p.schema>=7 && n.parent!=record.parent {
              let connected=n.axis.is_none()&&!super::parametric::pocket(&record.id)&&p.fixed_mates.iter().any(|mate|mate.child==record.id&&Some(&mate.parent)==record.parent.as_ref());
              if !connected{return Err("Saved component parent does not match machine topology".into());}n.parent=record.parent.clone();
            }
            n.mount=Pose{origin:Vec3(record.position[0],record.position[1],record.position[2]),rotation:Mat3::euler_deg(record.rotation_deg[0],record.rotation_deg[1],record.rotation_deg[2])?};
        }
        if deferred.len()==before {return Err("Saved component has a missing parent or a cycle".into());}
        pending=deferred;
    }
    for record in p.axes {
        if record.letter=="T" {return Err("T stored as turret station, not axis position".into());}
        m.set_axis(&record.letter,record.position)?;
    }
    if matches!(p.profile.as_str(),"lathe-turret"|"ctx400") {sync_pockets(&mut m)?;m.index_station(p.turret_active)?;}
    for n in m.nodes.values(){for prefix in ["station-","holder-","tool-"]{if let Some(station)=n.id.strip_prefix(prefix).and_then(|s|s.parse::<u32>().ok()){if station==0||station>m.turret_station_count{return Err("Station outside turret range".into());}let expected=match prefix{"station-"=>"turret".to_string(),"holder-"=>format!("station-{station}"),_=>format!("holder-{station}")};if n.parent.as_deref()!=Some(expected.as_str()){return Err("Invalid station attachment".into());}}}}
    super::parametric::sync(&mut m,&p.node_settings)?;
    if let Some(position)=p.turret_position{m.set_axis("T",position)?;}
    m.validate()?;
    if p.assets.values().map(|v|v.step.len()).sum::<usize>()>60_000_000{return Err("Project CAD source limit is 60 MB".into());}
    let mut assets=BTreeMap::new();
    for (id,source) in p.assets {let n=m.nodes.get_mut(&id).ok_or("CAD asset has no component")?;let display=OcctProvider.import(&source)?;n.geometry_uri=Some(source.name.clone());assets.insert(id,Asset{source,display});}
    for (id,cut) in &p.cuts {if !id.starts_with("tool-")||!m.nodes.contains_key(id){return Err("Invalid tool record".into());}finite(&cut.point)?;cad::v(cut.direction).normalized()?;}
    if p.mate_points.len()>2000||p.fixed_mates.len()>1000{return Err("Too many assembly constraints".into());}
    let mut pts=BTreeMap::new();for point in p.mate_points {let key=(point.node.clone(),point.id.clone());if pts.insert(key,point).is_some(){return Err("Duplicate mate point".into());}}
    let mut mates=BTreeMap::new();for mate in p.fixed_mates {if mates.insert(mate.child.clone(),mate).is_some(){return Err("Duplicate fixed mate".into());}}
    assembly::check(&m,&pts,&mates)?;
    if p.node_settings.len()>1000 {return Err("Too many node settings".into());}
    for (id,info) in &p.node_settings {
      if info.color.as_ref().is_some_and(|c|!super::state::valid_color(c)) || !m.nodes.contains_key(id) || info.label.len()>72 || info.label.chars().any(char::is_control) {return Err("Invalid node label or settings".into());}
    }
    if p.active_cuts.as_ref().is_some_and(|ids|ids.iter().any(|id|!p.cuts.contains_key(id))){return Err("Active cutting point is missing".into());}
    s.cam_package=None;
    s.profile=p.profile;s.node_settings=p.node_settings;
    s.machine=Some(m);s.assets=assets;s.cuts=p.cuts;s.active_cuts=p.active_cuts;s.mate_points=pts;s.fixed_mates=mates;s.program.clear();Ok(())
}

#[cfg(test)]mod document_dispatch_tests{
 use super::*;
 #[test]fn controller_file_has_actionable_error_and_preserves_machine(){
  for source in [r#"{"channels":[],"files":{},"macros":{}}"#,r#"{"schema":"vmill-controller/1","channels":[],"files":{},"macros":{}}"#]{
   let mut s=AppState::new();let before=export(&s).unwrap();
   assert!(import(&mut s,source).err().unwrap().contains("controller setup"));
   assert_eq!(export(&s).unwrap(),before);
  }
 }
}
