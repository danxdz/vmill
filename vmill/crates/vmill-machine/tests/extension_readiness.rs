use vmill_core::{Mat3,Pose,Vec3};
use vmill_machine::{Axis,Machine,JointType,Node,TurretLayout,IndexedTurret,Spindle,ToolCarrier,Fixture,ToolInstance,Workpiece,Channel,SpindleMode};
fn add(m:&mut Machine,id:&str,parent:Option<&str>,mount:Pose,axis:Option<&str>){m.add_node(Node{id:id.into(),parent:parent.map(str::to_owned),mount,axis:axis.map(str::to_owned),geometry_uri:None}).unwrap();}
fn linear(m:&mut Machine,id:&str,unit:Vec3){m.add_axis(Axis{letter:id.into(),min:-1000.,max:1000.,home:0.,position:0.,joint:JointType::Linear{unit,physical_per_program:1.}}).unwrap();}
fn rotary(m:&mut Machine,id:&str,unit:Vec3,pivot:Vec3,continuous:bool){m.add_axis(Axis{letter:id.into(),min:-360.,max:360.,home:0.,position:0.,joint:JointType::Rotary{unit}}).unwrap();m.rotary_pivots.insert(id.into(),pivot);if continuous{m.continuous_axes.insert(id.into());}}
fn near(a:Vec3,b:Vec3){assert!((a-b).len()<1e-8,"{a:?} != {b:?}")}
fn near_pose(a:Pose,b:Pose){near(a.origin,b.origin);for u in [Vec3(1.,0.,0.),Vec3(0.,1.,0.),Vec3(0.,0.,1.)]{near(a.rotation.apply(u),b.rotation.apply(u));}}
fn rx(a:f64,p:Vec3)->Vec3{let (s,c)=a.to_radians().sin_cos();Vec3(p.0,c*p.1-s*p.2,s*p.1+c*p.2)}
fn rz(a:f64,p:Vec3)->Vec3{let (s,c)=a.to_radians().sin_cos();Vec3(c*p.0-s*p.1,s*p.0+c*p.1,p.2)}
fn five_axis(layout:&str)->Machine{
 let mut m=Machine::default();
 for (id,u) in [("X",Vec3(1.,0.,0.)),("Y",Vec3(0.,1.,0.)),("Z",Vec3(0.,0.,1.))]{linear(&mut m,id,u);}
 rotary(&mut m,"A",Vec3(1.,0.,0.),Vec3(0.,0.,20.),false);rotary(&mut m,"C",Vec3(0.,0.,1.),Vec3(10.,0.,0.),true);
 add(&mut m,"base",None,Pose::ID,None);add(&mut m,"x",Some("base"),Pose::ID,Some("X"));add(&mut m,"y",Some("x"),Pose::ID,Some("Y"));add(&mut m,"z",Some("y"),Pose::ID,Some("Z"));
 match layout {
 "table-table"=>{add(&mut m,"a",Some("base"),Pose::ID,Some("A"));add(&mut m,"c",Some("a"),Pose::translated(Vec3(0.,0.,40.)),Some("C"));add(&mut m,"part",Some("c"),Pose::translated(Vec3(30.,0.,15.)),None);add(&mut m,"tip",Some("z"),Pose::translated(Vec3(0.,0.,100.)),None);},
 "head-head"=>{add(&mut m,"a",Some("z"),Pose::ID,Some("A"));add(&mut m,"c",Some("a"),Pose::translated(Vec3(0.,0.,40.)),Some("C"));add(&mut m,"tip",Some("c"),Pose::translated(Vec3(30.,0.,15.)),None);add(&mut m,"part",Some("base"),Pose::translated(Vec3(0.,0.,100.)),None);},
 "head-table"=>{add(&mut m,"a",Some("z"),Pose::ID,Some("A"));add(&mut m,"tip",Some("a"),Pose::translated(Vec3(0.,0.,100.)),None);add(&mut m,"c",Some("base"),Pose::translated(Vec3(0.,0.,40.)),Some("C"));add(&mut m,"part",Some("c"),Pose::translated(Vec3(30.,0.,15.)),None);},
 _=>unreachable!()}
 m
}
#[test]fn five_axis_layouts_compare_to_independent_math(){
 for layout in ["table-table","head-head","head-table"] {
  let m=five_axis(layout);let home=m.axis_snapshot();
  for (a,c) in [(0.,0.),(90.,90.),(37.,128.),(-25.,359.),(52.,361.)]{
   let mut q=home.clone();for (id,v) in [("X",12.),("Y",34.),("Z",56.),("A",a),("C",c)]{q.insert(id.into(),v);}
   let poses=m.evaluate(&q).unwrap();let slide=Vec3(12.,34.,56.);let ap=Vec3(0.,0.,20.);let cp=Vec3(10.,0.,0.);
   let c_origin=Vec3(0.,0.,40.)+cp+rz(c,Vec3(30.,0.,15.)-cp);
   let nested=ap+rx(a,c_origin-ap);
   let (part,tip)=match layout {"table-table"=>(nested,slide+Vec3(0.,0.,100.)),"head-head"=>(Vec3(0.,0.,100.),slide+nested),_=>(c_origin,slide+ap+rx(a,Vec3(0.,0.,100.)-ap))};
   near(poses["part"].origin,part);near(poses["tip"].origin,tip);
   let rel=m.relative_pose("part","tip",&q).unwrap();near_pose(poses["part"].then(rel),poses["tip"]);
   let expected_dir=match layout {"table-table"=>Vec3(0.,0.,1.),"head-head"=>rx(a,rz(c,Vec3(0.,0.,1.))),_=>rx(a,Vec3(0.,0.,1.))};
   near(poses["tip"].rotation.apply(Vec3(0.,0.,1.)),expected_dir);
   assert_eq!(m.axis_snapshot(),home);
  }
 }
}
#[test]fn continuous_state_does_not_wrap_and_atomic_updates_fail_closed(){let mut m=five_axis("table-table");m.set_axes([("X",40.),("C",359.)]).unwrap();let pre=m.axis_snapshot();assert!(m.set_axes([("X",45.),("A",999.)]).is_err());assert_eq!(m.axis_snapshot(),pre);assert!(m.set_axes([("X",1.),("X",2.)]).is_err());assert_eq!(m.axis_snapshot(),pre);let p=m.pose_of("part").unwrap();m.set_axis("C",361.).unwrap();assert_eq!(m.axes["C"].position,361.);assert!((m.pose_of("part").unwrap().origin-p.origin).len()<2.);let mut q=m.axis_snapshot();q.remove("Y");assert!(m.evaluate(&q).is_err());}
#[test]fn parent_local_pivot_and_rotated_frame(){let mut m=Machine::default();rotary(&mut m,"B",Vec3(0.,0.,1.),Vec3(20.,0.,0.),false);let parent=Pose{origin:Vec3(100.,20.,50.),rotation:Mat3::euler_deg(90.,0.,0.).unwrap()};add(&mut m,"root",None,parent,None);add(&mut m,"joint",Some("root"),Pose::ID,Some("B"));add(&mut m,"tip",Some("joint"),Pose::translated(Vec3(30.,0.,0.)),None);m.set_axis("B",90.).unwrap();near(m.pose_of("tip").unwrap().origin,Vec3(120.,20.,60.));near(m.pose_of("joint").unwrap().transform(Vec3(20.,0.,0.)),Vec3(120.,20.,50.));}
fn advanced_turn()->Machine{
 let mut m=Machine::default();add(&mut m,"base",None,Pose::ID,None);
 for (id,u) in [("X1",Vec3(0.,1.,0.)),("Y1",Vec3(0.,0.,1.)),("Z1",Vec3(1.,0.,0.)),("X2",Vec3(0.,-1.,0.)),("Z2",Vec3(1.,0.,0.)),("ZS",Vec3(1.,0.,0.))]{linear(&mut m,id,u);}
 for (id,u,cont) in [("C1",Vec3(1.,0.,0.),true),("C2",Vec3(1.,0.,0.),true),("B1",Vec3(0.,1.,0.),false),("T2",Vec3(0.,0.,1.),false),("T3",Vec3(0.,0.,1.),false)]{rotary(&mut m,id,u,Vec3::ZERO,cont);}
 add(&mut m,"main",Some("base"),Pose::ID,Some("C1"));add(&mut m,"chuck-main",Some("main"),Pose::ID,None);add(&mut m,"part",Some("chuck-main"),Pose::translated(Vec3(100.,20.,0.)),None);
 add(&mut m,"sub-slide",Some("base"),Pose::translated(Vec3(600.,0.,0.)),Some("ZS"));add(&mut m,"sub",Some("sub-slide"),Pose::ID,Some("C2"));add(&mut m,"chuck-sub",Some("sub"),Pose::ID,None);
 let mut parent="base";for (node,axis) in [("z1","Z1"),("x1","X1"),("y1","Y1"),("head","B1")]{add(&mut m,node,Some(parent),Pose::ID,Some(axis));parent=node;}
 add(&mut m,"mill-spindle",Some("head"),Pose::ID,None);add(&mut m,"mount1",Some("mill-spindle"),Pose::ID,None);add(&mut m,"tip1",Some("mount1"),Pose::translated(Vec3(0.,0.,100.)),None);
 add(&mut m,"z2",Some("base"),Pose::ID,Some("Z2"));add(&mut m,"x2",Some("z2"),Pose::translated(Vec3(0.,-200.,0.)),Some("X2"));
 for (id,axis,mount) in [("turret2","T2","mount2"),("turret3","T3","mount3")]{add(&mut m,id,Some("x2"),Pose::ID,Some(axis));let p=TurretLayout::default().station_pose(8,1,Vec3::ZERO).unwrap();add(&mut m,mount,Some(id),p,None);m.resources.carriers.insert(id.into(),ToolCarrier{node:id.into(),indexing_axis:Some(axis.into()),turret:Some(IndexedTurret{station_count:8,layout:TurretLayout::default()}),mounts:[mount.into()].into_iter().collect(),..ToolCarrier::default()});}
 for (id,node,axis) in [("main","main",Some("C1")),("sub","sub",Some("C2")),("mill","mill-spindle",None)]{m.resources.spindles.insert(id.into(),Spindle{node:node.into(),axis:axis.map(str::to_owned),..Spindle::default()});}
 m.resources.carriers.insert("upper".into(),ToolCarrier{node:"head".into(),spindle:Some("mill".into()),mounts:["mount1".into()].into_iter().collect(),..ToolCarrier::default()});m.resources.tools.insert("tool1".into(),ToolInstance{node:"tip1".into(),carrier:"upper".into(),mount:"mount1".into()});
 for (id,node,spindle) in [("main-fixture","chuck-main","main"),("sub-fixture","chuck-sub","sub")]{m.resources.fixtures.insert(id.into(),Fixture{node:node.into(),spindle:Some(spindle.into())});}
 m.resources.workpieces.insert("part1".into(),Workpiece{node:"part".into(),fixture:"main-fixture".into()});
 for (id,axes,carriers,spindles) in [("ch1",vec!["X1","Y1","Z1","B1","C1"],vec!["upper"],vec!["main","mill"]),("ch2",vec!["X2","Z2","T2","T3","C1","C2","ZS"],vec!["turret2","turret3"],vec!["main","sub"]) ] {m.resources.channels.insert(id.into(),Channel{axes:axes.into_iter().map(str::to_owned).collect(),carriers:carriers.into_iter().map(str::to_owned).collect(),spindles:spindles.into_iter().map(str::to_owned).collect()});}
 m
}
#[test]fn multiturn_independent_branches_and_shared_resource_identity(){let mut m=advanced_turn();m.validate().unwrap();let baseline=m.evaluate(&m.axis_snapshot()).unwrap();m.set_axes([("B1",90.),("Z1",50.),("C1",90.),("ZS",-100.)]).unwrap();m.index_carrier_station("turret2",3).unwrap();assert_eq!(m.axes["T2"].position,-90.);let p=m.evaluate(&m.axis_snapshot()).unwrap();near(p["tip1"].origin,Vec3(150.,0.,0.));near(p["part"].origin,Vec3(100.,0.,20.));near(p["sub"].origin,Vec3(500.,0.,0.));near_pose(p["mount3"],baseline["mount3"]);assert_eq!(m.axes["T3"].position,0.);assert_eq!(m.axes["C2"].position,0.);assert!(m.resources.channels["ch1"].spindles.contains("main"));assert!(m.resources.channels["ch2"].spindles.contains("main"));m.resources.spindles.get_mut("mill").unwrap().rpm=1000.;m.resources.spindles.get_mut("mill").unwrap().mode=SpindleMode::Speed;assert!(m.validate().is_ok());m.resources.channels.get_mut("ch2").unwrap().axes.insert("unknown".into());assert!(m.validate().is_err());}
#[test]fn invalid_mounts_refs_and_cycles_are_rejected(){let mut m=five_axis("head-table");m.nodes.get_mut("tip").unwrap().mount.rotation=Mat3([[1.,0.,0.],[0.,2.,0.],[0.,0.,1.]]);assert!(m.validate().is_err());let mut m=five_axis("head-table");m.nodes.get_mut("base").unwrap().parent=Some("tip".into());assert!(m.evaluate(&m.axis_snapshot()).is_err());let mut m=advanced_turn();m.resources.tools.get_mut("tool1").unwrap().mount="mount2".into();assert!(m.validate().is_err());}
