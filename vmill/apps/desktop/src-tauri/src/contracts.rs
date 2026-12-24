//! Versioned machine DTOs, snapshots and axis configuration.
use serde::{Serialize,Deserialize};
use std::collections::BTreeMap;
use vmill_core::{Vec3,Mat3};
use vmill_machine::{Machine,JointType,TurretLayout,StationOrientation};
use super::{cad,state::{AppState,NodeSettings},tooling::{Tip,tips,cut_path},assembly::{MatePoint,FixedMate}};
pub(super) fn vec(v: Vec3) -> [f64; 3] { [v.0, v.1, v.2] }
pub(super) fn mat(m: Mat3) -> [[f64; 3]; 3] { m.0 }
pub(super) fn finite(values: &[f64]) -> Result<(), String> {
    if values.iter().all(|x| x.is_finite()) { Ok(()) } else { Err("non-finite numeric value".into()) }
}
pub(super) fn euler_deg(m: Mat3) -> [f64;3] {
    // Inverse of Rz * Ry * Rx. Gimbal lock fallback uses zero Z rotation.
    let r = m.0;
    let cy = (r[0][0] * r[0][0] + r[1][0] * r[1][0]).sqrt();
    let (x,y,z) = if cy > 1e-9 {
        (r[2][1].atan2(r[2][2]), (-r[2][0]).atan2(cy), r[1][0].atan2(r[0][0]))
    } else {
        ((-r[1][2]).atan2(r[1][1]), (-r[2][0]).atan2(cy), 0.0)
    };
    [x.to_degrees(), y.to_degrees(), z.to_degrees()]
}
#[derive(Serialize)]
pub(super) struct AxisSnapshot { pub(super) letter: String, pub(super) position: f64, pub(super) min: f64, pub(super) max: f64, pub(super) home: f64, pub(super) config:AxisConfig }
#[derive(Clone,Serialize,Deserialize)]
pub(super) struct AxisConfig {pub(super) letter:String,pub(super) unit:[f64;3],pub(super) pivot:[f64;3],pub(super) min:f64,pub(super) max:f64,pub(super) home:f64,pub(super) physical_per_program:f64,pub(super) kind:String}
pub(super) fn axis_config(m:&Machine,letter:&str)->AxisConfig {
 let a=&m.axes[letter];let (unit,scale,kind)=match &a.joint {JointType::Linear{unit,physical_per_program}=>(*unit,*physical_per_program,"linear"),JointType::Rotary{unit}=>(*unit,1.,"rotary")};
 AxisConfig{letter:letter.into(),unit:vec(unit),pivot:vec(m.pivot(letter)),min:a.min,max:a.max,home:a.home,physical_per_program:scale,kind:kind.into()}
}
#[derive(Clone,Debug,Serialize,Deserialize)]
pub(super) struct LayoutRecord {#[serde(default)] pub(super) pocket_cut:bool, #[serde(default="default_pocket_diameter")] pub(super) pocket_diameter:f64, #[serde(default="default_pocket_depth")] pub(super) pocket_depth:f64,pub(super) radius:f64,pub(super) axial:f64,pub(super) phase_deg:f64,pub(super) body_radius:f64,pub(super) body_depth:f64,pub(super) station_width:f64,
 #[serde(default="default_orientation")] pub(super) orientation:String, #[serde(default)] pub(super) radial_radius:Option<f64>, #[serde(default)] pub(super) radial_axial:f64, #[serde(default)] pub(super) station_overrides:BTreeMap<u32,String>}
fn default_pocket_diameter()->f64{30.}
fn default_pocket_depth()->f64{70.}
pub(super) fn default_orientation()->String{"axial".into()}
impl From<&TurretLayout> for LayoutRecord{fn from(l:&TurretLayout)->Self{Self{pocket_cut:l.pocket_cut,pocket_diameter:l.pocket_diameter,pocket_depth:l.pocket_depth,radius:l.radius,axial:l.axial,phase_deg:l.phase_deg,body_radius:l.body_radius,body_depth:l.body_depth,station_width:l.station_width,orientation:l.orientation.as_str().into(),radial_radius:l.radial_radius,radial_axial:l.radial_axial,station_overrides:l.station_overrides.iter().map(|(k,v)|(*k,v.as_str().into())).collect()}}}
impl TryFrom<LayoutRecord> for TurretLayout{type Error=String;fn try_from(l:LayoutRecord)->Result<Self,String>{let layout=Self{pocket_cut:l.pocket_cut,pocket_diameter:l.pocket_diameter,pocket_depth:l.pocket_depth,radius:l.radius,axial:l.axial,phase_deg:l.phase_deg,body_radius:l.body_radius,body_depth:l.body_depth,station_width:l.station_width,orientation:StationOrientation::parse(&l.orientation)?,radial_radius:l.radial_radius,radial_axial:l.radial_axial,station_overrides:l.station_overrides.iter().map(|(k,v)|Ok((*k,StationOrientation::parse(v)?))).collect::<Result<_,String>>()?};layout.validate()?;Ok(layout)}}
#[derive(Serialize)] pub(super) struct StationMarker {pub(super) number:u32,pub(super) position:[f64;3],pub(super) rotation_deg:[f64;3]}
pub(super) fn apply_axis_config(m:&mut Machine,c:&AxisConfig)->Result<(),String>{
 finite(&[c.min,c.max,c.home,c.physical_per_program])?;finite(&c.unit)?;finite(&c.pivot)?;
 let unit=cad::v(c.unit).normalized()?;
 let a=m.axes.get_mut(&c.letter).ok_or("Unknown axis")?;
 match &mut a.joint {
 JointType::Linear{unit:u,physical_per_program:scale}=>{if c.kind!="linear"||c.physical_per_program<=0.||c.physical_per_program>100.||c.pivot!=[0.,0.,0.]{return Err("Invalid linear axis settings".into());}*u=unit;*scale=c.physical_per_program;a.min=c.min;a.max=c.max;a.home=c.home;},
 JointType::Rotary{unit:u}=>{if c.kind!="rotary"||(c.letter=="T"&&(unit-*u).len()>1e-8&&(unit+*u).len()>1e-8)||c.physical_per_program!=1.||c.min>=c.max||c.home<c.min||c.home>c.max||c.min< -1000000000.||c.max>1000000000.{return Err("Invalid rotary direction, travel or home".into());}
     *u=unit;a.min=c.min;a.max=c.max;a.home=c.home;
     m.rotary_pivots.insert(c.letter.clone(),cad::v(c.pivot));}
 }
 m.validate()
}

#[derive(Serialize)]
pub(super) struct NodeSnapshot {
    pub(super) id: String, pub(super) parent: Option<String>, pub(super) axis: Option<String>, pub(super) geometry_uri: Option<String>,
    pub(super) body:Option<super::parametric::Body>, pub(super) color:Option<String>, pub(super) label:String, pub(super) hidden:bool, pub(super) locked:bool,
    pub(super) position: [f64;3], pub(super) rotation_deg: [f64;3], pub(super) world_position: [f64;3], pub(super) world_rotation: [[f64;3];3],
}
#[derive(Serialize)]
pub(super) struct MachineSnapshot { pub(super) mounting_contacts:Vec<[String;2]>, pub(super) cam_transfer:Option<super::native_cam::Summary>, pub(super) contract_version:u32,pub(super) profile:String, pub(super) name: String, pub(super) axes: Vec<AxisSnapshot>, pub(super) nodes: Vec<NodeSnapshot>, pub(super) turret_count: u32, pub(super) turret_active: u32, pub(super) nc_moves: usize, pub(super) tips:Vec<Tip>, pub(super) cut_path:Vec<[f64;3]>, pub(super) geometry_scale:f64, pub(super) turret_layout:LayoutRecord, pub(super) station_markers:Vec<StationMarker>,pub(super) mate_points:Vec<MatePoint>,pub(super) fixed_mates:Vec<FixedMate> }
pub(super) fn snapshot(s: &AppState) -> Result<MachineSnapshot, String> {
    let m = s.machine();
    let poses = m.evaluate(&m.axis_snapshot())?;
    let axes = m.axes.values().map(|a| AxisSnapshot { letter:a.letter.clone(),position:a.position,min:a.min,max:a.max,home:a.home,config:axis_config(m,&a.letter) }).collect();
    let mut nodes = Vec::new();
    for n in m.nodes.values() {
        let p = *poses.get(&n.id).ok_or("missing evaluated node pose")?;
        let settings=s.node_settings.get(&n.id).cloned().unwrap_or_else(NodeSettings::default);
        nodes.push(NodeSnapshot {id:n.id.clone(),parent:n.parent.clone(),axis:n.axis.clone(),geometry_uri:n.geometry_uri.clone(),body:settings.body,color:settings.color,label:if settings.label.is_empty()&&super::parametric::derived(&n.id){format!("Pocket {}",n.id.rsplit(':').next().unwrap_or(""))}else{settings.label},hidden:settings.hidden,locked:settings.locked,
            position:vec(n.mount.origin),rotation_deg:euler_deg(n.mount.rotation),world_position:vec(p.origin),world_rotation:mat(p.rotation)});
    }
    let station_markers=(1..=m.turret_station_count).map(|number|{let p=m.station_pose(number)?;Ok(StationMarker{number,position:vec(p.origin),rotation_deg:euler_deg(p.rotation)})}).collect::<Result<Vec<_>,String>>()?;
    Ok(MachineSnapshot {mounting_contacts:super::ctx400::mounting_contacts(s),cam_transfer:super::native_cam::summary(s),contract_version:6,profile:s.profile.clone(),mate_points:s.mate_points.values().cloned().collect(),fixed_mates:s.fixed_mates.values().cloned().collect(),name:m.name.clone(),axes,nodes,turret_count:m.turret_station_count,turret_active:m.turret_active,nc_moves:s.program.len(),tips:tips(s)?,cut_path:cut_path(s)?,geometry_scale:m.geometry_scale(),turret_layout:(&m.turret_layout).into(),station_markers})
}
