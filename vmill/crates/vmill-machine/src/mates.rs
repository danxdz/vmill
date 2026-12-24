//! Reusable rigid connector-pose mathematics, independent of machine type or CAD provider.
//! A rigid mate aligns a child's local connector to its parent's local connector.
use vmill_core::{Mat3, Pose, Vec3};

pub fn inverse_pose(p:Pose)->Pose {
    let m=p.rotation.0;
    let r=Mat3([[m[0][0],m[1][0],m[2][0]],[m[0][1],m[1][1],m[2][1]],[m[0][2],m[1][2],m[2][2]]]);
    Pose{origin:r.apply(p.origin * -1.0), rotation:r}
}
pub fn fixed_mount(child_point:Pose,parent_point:Pose,flip:bool,offset_mm:f64)->Result<Pose,String>{
    if !offset_mm.is_finite() || offset_mm.abs()>100000.0 {return Err("Invalid mate offset".into());}
    let reversed=if flip {Pose{origin:Vec3::ZERO,rotation:Mat3::euler_deg(180.0,0.0,0.0)?}}else{Pose::ID};
    let target=parent_point.then(reversed).then(Pose::translated(Vec3(0.0,0.0,offset_mm)));
    Ok(target.then(inverse_pose(child_point)))
}
#[cfg(test)] mod tests {
 use super::*;
 fn near(a:Vec3,b:Vec3){assert!((a-b).len()<1e-8,"{:?} != {:?}",a,b);}
 #[test] fn local_connector_aligns_and_offsets(){
    let p=Pose{origin:Vec3(100.,20.,5.),rotation:Mat3::euler_deg(0.,0.,90.).unwrap()};
    let c=Pose{origin:Vec3(3.,0.,10.),rotation:Mat3::euler_deg(0.,30.,0.).unwrap()};
    let m=fixed_mount(c,p,false,0.).unwrap();near(m.then(c).origin,p.origin);
    near(m.then(c).rotation.apply(Vec3(1.,0.,0.)),p.rotation.apply(Vec3(1.,0.,0.)));
    let d=fixed_mount(c,p,true,4.).unwrap();near(d.then(c).origin,p.transform(Vec3(0.,0.,-4.)));
 }
 #[test] fn no_nonfinite_offset(){assert!(fixed_mount(Pose::ID,Pose::ID,false,f64::NAN).is_err());}
}
