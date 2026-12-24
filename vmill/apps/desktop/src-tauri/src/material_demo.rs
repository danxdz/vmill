//! Synthetic, redistributable XYZ milling example; all dimensions in mm.
use std::collections::BTreeMap;
use vmill_core::{Pose,Vec3};
use vmill_machine::Node;
use super::state::{AppState,NodeSettings};
pub(super) fn machine()->Result<vmill_machine::Machine,String>{
 let mut m=vmill_machine_mill::create(None)?;m.name="Milling - material removal example".into();
 for(id,parent,pos)in [("base",None,[0.,0.,0.]),("x-slide",Some("base"),[0.,0.,0.]),("y-slide",Some("x-slide"),[0.,0.,0.]),("z-slide",Some("y-slide"),[0.,0.,0.]),("table",Some("base"),[0.,0.,-27.]),("column",Some("base"),[0.,85.,60.]),("spindle",Some("z-slide"),[0.,0.,0.]),("tool-mount",Some("spindle"),[0.,0.,0.]),("tool-tip",Some("tool-mount"),[0.,0.,0.]),("fixture",Some("table"),[0.,0.,0.]),("workpiece",Some("fixture"),[0.,0.,27.])]{
  let n=m.nodes.get_mut(id).unwrap();n.parent=parent.map(str::to_owned);n.mount=Pose::translated(Vec3(pos[0],pos[1],pos[2]));
 }
 m.add_node(Node{id:"tool-demo".into(),parent:Some("tool-mount".into()),mount:Pose::ID,axis:None,geometry_uri:None})?;
 m.set_axes([("X",-46.),("Y",-30.),("Z",8.)])?;m.validate()?;Ok(m)
}
pub(super) fn settings(m:&vmill_machine::Machine)->BTreeMap<String,NodeSettings>{
 let mut out=BTreeMap::new();
 for(id,label,kind,size,center,color)in [
 ("base","Machine bed","box",[160.,140.,12.],[0.,0.,-40.],"#687985"),
 ("table","Table","box",[125.,95.,10.],[0.,0.,0.],"#a4afb6"),
 ("column","Column","box",[100.,24.,140.],[0.,0.,0.],"#9cabb4"),
 ("spindle","Spindle","cylinder",[28.,28.,35.],[0.,0.,47.5],"#7e919d"),
 ("tool-demo","D12 flat end mill","cylinder",[12.,12.,30.],[0.,0.,15.],"#c6ad58"),
 ("workpiece","Workpiece","box",[80.,60.,20.],[0.,0.,-10.],"#cbd2d7")]{
  out.insert(id.into(),NodeSettings{label:label.into(),color:Some(color.into()),body:Some(super::parametric::Body{pocket_origin:None,constraints:vec![],profile:vec![],kind:kind.into(),size,center,rotation_deg:[0.;3],count:32,layout:(&m.turret_layout).into()}),..Default::default()});
 }
 for id in ["x-slide","y-slide","z-slide","fixture","tool-mount","tool-tip"]{out.insert(id.into(),NodeSettings{label:id.into(),hidden:true,..Default::default()});}
 // Hidden ancestors would hide the cutter too; axis carriers are invisible tiny bodies.
 for id in ["x-slide","y-slide","z-slide","tool-mount","fixture"]{out.insert(id.into(),NodeSettings{label:id.into(),body:Some(super::parametric::Body{pocket_origin:None,constraints:vec![],profile:vec![],kind:"box".into(),size:[0.1;3],center:[0.;3],rotation_deg:[0.;3],count:8,layout:(&m.turret_layout).into()}),..Default::default()});}
 out
}
pub(super) fn state()->AppState{AppState::new_for("mill-demo").expect("valid material example")}
