//! Native reference profiles; existing desktop create() remains unchanged.
use vmill_core::{Pose,Vec3,Mat3};
use vmill_machine::{Axis,JointType,Node,Machine,IndexedTurret,Spindle,ToolCarrier,Fixture,Workpiece,ToolInstance,Channel};
fn node(m:&mut Machine,id:&str,parent:&str,pose:Pose,axis:Option<&str>)->Result<(),String>{
    m.add_node(Node{id:id.into(),parent:Some(parent.into()),mount:pose,axis:axis.map(str::to_owned),geometry_uri:None})
}
fn rotary(m:&mut Machine,id:&str,node:&str,unit:Vec3,continuous:bool)->Result<(),String>{
    m.add_axis(Axis{letter:id.into(),min:-360.,max:360.,home:0.,position:0.,joint:JointType::Rotary{unit}})?;
    if continuous {m.continuous_axes.insert(id.into());}
    m.nodes.get_mut(node).ok_or("missing spindle node")?.axis=Some(id.into());Ok(())
}
/// X/Z (diameter command preserved), indexed tool turret and a controlled C spindle.
pub fn create_c_axis()->Result<Machine,String>{
    with_c_axis(super::create())
}
/// Upgrade either desktop lathe preset without changing its dimensions.
pub fn with_c_axis(mut m:Machine)->Result<Machine,String>{
    rotary(&mut m,"C","spindle",Vec3(0.,0.,1.),true)?;
    node(&mut m,"workpiece","chuck",Pose::ID,None)?;
    m.resources.spindles.insert("main".into(),Spindle{node:"spindle".into(),axis:Some("C".into()),..Spindle::default()});
    m.resources.fixtures.insert("chuck".into(),Fixture{node:"chuck".into(),spindle:Some("main".into())});
    m.resources.workpieces.insert("part".into(),Workpiece{node:"workpiece".into(),fixture:"chuck".into()});
    let mut carrier=ToolCarrier{node:"turret".into(),indexing_axis:Some("T".into()),turret:Some(IndexedTurret{station_count:m.turret_station_count,layout:m.turret_layout.clone()}),..ToolCarrier::default()};
    for i in 1..=m.turret_station_count {let id=format!("station-{i}");let pose=m.station_pose(i)?;node(&mut m,&id,"turret",pose,None)?;carrier.mounts.insert(id);}
    m.resources.carriers.insert("upper".into(),carrier);
    m.resources.channels.insert("channel-1".into(),Channel{axes:["X","Z","C","T"].into_iter().map(str::to_owned).collect(),carriers:["upper".into()].into_iter().collect(),spindles:["main".into()].into_iter().collect()});
    m.validate()?;Ok(m)
}
/// Same base and X/Z+C axes, with upper milling spindle instead of a turret.
/// B/Y axes can be inserted as additional nodes without changing the FK engine.
pub fn create_milling_head()->Result<Machine,String>{
    let mut m=create_c_axis()?;m.name="Reference XZ+C milling-head lathe".into();
    m.nodes.retain(|id,_|id!="turret"&&!id.starts_with("station-"));
    m.axes.remove("T");m.rotary_pivots.remove("T");m.turret_station_count=0;m.turret_active=0;
    m.turret_layout=Default::default();m.resources.carriers.clear();
    node(&mut m,"milling-head","turret-frame",Pose::translated(Vec3(0.,0.,30.)),None)?;
    node(&mut m,"milling-spindle","milling-head",Pose::ID,None)?;
    node(&mut m,"tool-mount","milling-spindle",Pose::ID,None)?;
    node(&mut m,"tool-tip","tool-mount",Pose{origin:Vec3(0.,0.,100.),rotation:Mat3::ID},None)?;
    m.resources.spindles.insert("milling".into(),Spindle{node:"milling-spindle".into(),..Spindle::default()});
    m.resources.carriers.insert("upper".into(),ToolCarrier{node:"milling-head".into(),spindle:Some("milling".into()),mounts:["tool-mount".into()].into_iter().collect(),..ToolCarrier::default()});
    m.resources.tools.insert("tool-1".into(),ToolInstance{node:"tool-tip".into(),carrier:"upper".into(),mount:"tool-mount".into()});
    let c=m.resources.channels.get_mut("channel-1").ok_or("missing channel")?;c.axes.remove("T");c.spindles.insert("milling".into());
    m.validate()?;Ok(m)
}
#[cfg(test)]mod tests{
    use super::*;
    #[test]fn c_rotation_preserves_turret_and_rotates_part(){let mut m=create_c_axis().unwrap();let tool=m.pose_of("turret").unwrap();let p=m.pose_of("workpiece").unwrap();m.set_axis("C",90.).unwrap();assert_eq!(m.pose_of("turret").unwrap(),tool);let now=m.pose_of("workpiece").unwrap();assert!((now.origin-p.origin).len()<1e-8);assert!((now.rotation.apply(Vec3(1.,0.,0.))-p.rotation.apply(Vec3(0.,1.,0.))).len()<1e-8);}
    #[test]fn milling_head_requires_no_turret(){let mut m=create_milling_head().unwrap();let part=m.pose_of("workpiece").unwrap();let tool=m.pose_of("tool-tip").unwrap();m.jog("Z",10.).unwrap();assert!(!m.nodes.contains_key("turret"));assert_eq!(m.pose_of("workpiece").unwrap(),part);assert!((m.pose_of("tool-tip").unwrap().origin-tool.origin-Vec3(10.,0.,0.)).len()<1e-8);assert!(m.validate().is_ok());}
}
