//! Milling reference profile using the same generic Machine evaluator as lathe.
use vmill_core::{Pose,Vec3};
use vmill_machine::{Axis,JointType,Node,Machine,Spindle,ToolCarrier,Fixture,Workpiece,ToolInstance,Channel};
use vmill_plugin_api::{PluginDescriptor,PluginKind,API_MAJOR};
pub fn descriptor()->PluginDescriptor{PluginDescriptor{id:"machine.mill-xyz-a",kind:PluginKind::Machine,api_major:API_MAJOR,version:"0.12.0",description:"Reference XYZ mill with optional configured rotary table"}}
fn add(m:&mut Machine,id:&str,parent:Option<&str>,pose:Pose,axis:Option<&str>)->Result<(),String>{m.add_node(Node{id:id.into(),parent:parent.map(str::to_owned),mount:pose,axis:axis.map(str::to_owned),geometry_uri:None})}
/// Synthetic envelope, not a measured OEM machine. None = 3-axis; Some = 3+1.
/// The rotary unit and pivot are expressed in the table's local frame (mm).
pub fn create(rotary:Option<(Vec3,Vec3)>)->Result<Machine,String>{
    let mut m=Machine{name:"Reference XYZ mill".into(),..Machine::default()};
    for (id,unit) in [("X",Vec3(1.,0.,0.)),("Y",Vec3(0.,1.,0.)),("Z",Vec3(0.,0.,1.))] {
        m.add_axis(Axis{letter:id.into(),min:-300.,max:300.,home:0.,position:0.,joint:JointType::Linear{unit,physical_per_program:1.}})?;
    }
    add(&mut m,"base",None,Pose::ID,None)?;
    add(&mut m,"x-slide",Some("base"),Pose::ID,Some("X"))?;
    add(&mut m,"y-slide",Some("x-slide"),Pose::ID,Some("Y"))?;
    add(&mut m,"table",Some("y-slide"),Pose::translated(Vec3(0.,0.,100.)),None)?;
    let parent=if let Some((unit,pivot))=rotary {
        m.add_axis(Axis{letter:"A".into(),min:-360.,max:360.,home:0.,position:0.,joint:JointType::Rotary{unit:unit.normalized()?}})?;
        m.rotary_pivots.insert("A".into(),pivot);m.continuous_axes.insert("A".into());
        add(&mut m,"rotary",Some("table"),Pose::ID,Some("A"))?;m.name="Reference XYZ+A mill".into();"rotary"
    }else{"table"};
    add(&mut m,"fixture",Some(parent),Pose::translated(Vec3(0.,0.,40.)),None)?;
    add(&mut m,"workpiece",Some("fixture"),Pose::translated(Vec3(0.,0.,25.)),None)?;
    add(&mut m,"column",Some("base"),Pose::translated(Vec3(0.,0.,500.)),None)?;
    add(&mut m,"z-slide",Some("column"),Pose::ID,Some("Z"))?;
    add(&mut m,"spindle",Some("z-slide"),Pose::rotated(Vec3(1.,0.,0.),std::f64::consts::PI)?,None)?;
    add(&mut m,"tool-mount",Some("spindle"),Pose::ID,None)?;
    add(&mut m,"tool-tip",Some("tool-mount"),Pose::translated(Vec3(0.,0.,100.)),None)?;
    m.resources.spindles.insert("milling".into(),Spindle{node:"spindle".into(),..Spindle::default()});
    m.resources.carriers.insert("head".into(),ToolCarrier{node:"spindle".into(),spindle:Some("milling".into()),mounts:["tool-mount".into()].into_iter().collect(),..ToolCarrier::default()});
    m.resources.tools.insert("tool-1".into(),ToolInstance{node:"tool-tip".into(),carrier:"head".into(),mount:"tool-mount".into()});
    m.resources.fixtures.insert("fixture".into(),Fixture{node:"fixture".into(),spindle:None});
    m.resources.workpieces.insert("part".into(),Workpiece{node:"workpiece".into(),fixture:"fixture".into()});
    m.resources.channels.insert("channel-1".into(),Channel{axes:m.axes.keys().cloned().collect(),carriers:["head".into()].into_iter().collect(),spindles:["milling".into()].into_iter().collect()});
    m.validate()?;Ok(m)
}
pub fn create_3_plus_1()->Result<Machine,String>{create(Some((Vec3(1.,0.,0.),Vec3::ZERO)))}
#[cfg(test)]mod tests{
    use super::*;
    #[test]fn three_axis_uses_same_graph(){let mut m=create(None).unwrap();assert_eq!(m.axes.len(),3);let p=m.pose_of("workpiece").unwrap();m.set_axes([("X",10.),("Y",20.),("Z",30.)]).unwrap();assert!((m.pose_of("workpiece").unwrap().origin-p.origin-Vec3(10.,20.,0.)).len()<1e-9);assert!((m.pose_of("tool-tip").unwrap().origin-Vec3(0.,0.,430.)).len()<1e-9);}
    #[test]fn four_axis_rotates_part_not_tool(){let mut m=create_3_plus_1().unwrap();let tool=m.pose_of("tool-tip").unwrap();for (a,p) in [(0.,Vec3(0.,0.,165.)),(90.,Vec3(0.,-65.,100.)),(180.,Vec3(0.,0.,35.)),(270.,Vec3(0.,65.,100.)),(450.,Vec3(0.,-65.,100.))]{m.set_axis("A",a).unwrap();assert!((m.pose_of("workpiece").unwrap().origin-p).len()<1e-8);assert_eq!(m.pose_of("tool-tip").unwrap(),tool);assert_eq!(m.axes["A"].position,a);}}
}
