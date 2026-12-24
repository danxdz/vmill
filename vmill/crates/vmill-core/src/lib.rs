//! Stable geometry-independent mathematical types. World units: millimetres, angles: radians.
use std::ops::{Add, Mul, Sub};

#[derive(Clone, Copy, Debug, PartialEq, Default)]
pub struct Vec3(pub f64, pub f64, pub f64);
impl Vec3 {
    pub const ZERO: Self = Self(0.0, 0.0, 0.0);
    pub fn dot(self, rhs: Self) -> f64 { self.0*rhs.0+self.1*rhs.1+self.2*rhs.2 }
    pub fn len(self) -> f64 { self.dot(self).sqrt() }
    pub fn normalized(self) -> Result<Self,String> {
        let l=self.len();
        if !l.is_finite() || l <= 1e-12 { return Err("invalid/zero axis".into()); }
        Ok(self*(1.0/l))
    }
    pub fn finite(self) -> bool { [self.0,self.1,self.2].iter().all(|x|x.is_finite()) }
}
impl Add for Vec3 { type Output=Self; fn add(self,r:Self)->Self { Self(self.0+r.0,self.1+r.1,self.2+r.2) } }
impl Sub for Vec3 { type Output=Self; fn sub(self,r:Self)->Self { Self(self.0-r.0,self.1-r.1,self.2-r.2) } }
impl Mul<f64> for Vec3 { type Output=Self; fn mul(self,r:f64)->Self { Self(self.0*r,self.1*r,self.2*r) } }

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Mat3(pub [[f64;3];3]);
impl Mat3 {
    pub const ID: Self = Self([[1.,0.,0.],[0.,1.,0.],[0.,0.,1.]]);
    pub fn apply(self,v:Vec3)->Vec3 { let m=self.0; Vec3(m[0][0]*v.0+m[0][1]*v.1+m[0][2]*v.2, m[1][0]*v.0+m[1][1]*v.1+m[1][2]*v.2, m[2][0]*v.0+m[2][1]*v.1+m[2][2]*v.2) }
    pub fn multiply(self,b:Self)->Self { let mut o=[[0.;3];3]; for (i,row) in o.iter_mut().enumerate() { for (j,val) in row.iter_mut().enumerate() { *val=(0..3).map(|k|self.0[i][k]*b.0[k][j]).sum(); }} Self(o) }
    pub fn axis_angle(axis:Vec3,angle_rad:f64)->Result<Self,String> {
        if !angle_rad.is_finite() { return Err("nonfinite angle".into()); }
        let Vec3(x,y,z)=axis.normalized()?; let c=angle_rad.cos();let s=angle_rad.sin();let t=1.-c;
        Ok(Self([[t*x*x+c,t*x*y-s*z,t*x*z+s*y],[t*x*y+s*z,t*y*y+c,t*y*z-s*x],[t*x*z-s*y,t*y*z+s*x,t*z*z+c]]))
    }
    pub fn euler_deg(x:f64,y:f64,z:f64)->Result<Self,String> {
        let r=std::f64::consts::PI/180.;
        Ok(Self::axis_angle(Vec3(0.,0.,1.),z*r)?.multiply(Self::axis_angle(Vec3(0.,1.,0.),y*r)?).multiply(Self::axis_angle(Vec3(1.,0.,0.),x*r)?))
    }
}
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Pose { pub origin: Vec3, pub rotation: Mat3 }
impl Pose {
    pub const ID:Self=Self{origin:Vec3::ZERO,rotation:Mat3::ID};
    pub fn translated(v:Vec3)->Self { Self{origin:v,..Self::ID} }
    pub fn rotated(axis:Vec3,rad:f64)->Result<Self,String>{ Ok(Self{rotation:Mat3::axis_angle(axis,rad)?,..Self::ID}) }
    pub fn then(self,child:Self)->Self { Self{origin:self.transform(child.origin), rotation:self.rotation.multiply(child.rotation)} }
    pub fn transform(self,point:Vec3)->Vec3 { self.origin+self.rotation.apply(point) }
}

#[derive(Clone,Debug,PartialEq,Eq)]
pub struct ObjectRef {pub id:String,pub geometry_uri:Option<String>}

#[cfg(test)]
mod tests { use super::*;
    fn near(a:Vec3,b:Vec3)->bool{(a-b).len()<1e-9}
    #[test] fn rotation_and_nested_transform(){let a=Pose::rotated(Vec3(0.,0.,1.),std::f64::consts::FRAC_PI_2).unwrap();let b=Pose::translated(Vec3(10.,0.,0.));assert!(near(a.then(b).origin,Vec3(0.,10.,0.)));}
    #[test] fn invalid_axis(){assert!(Mat3::axis_angle(Vec3::ZERO,0.).is_err());assert!(Mat3::axis_angle(Vec3(1.,0.,0.),f64::NAN).is_err());}
}
