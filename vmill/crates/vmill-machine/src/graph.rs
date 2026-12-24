//! Shared, deterministic forward kinematics (mm and degrees at the boundary).
//! No assumptions about axis names, carrier count or machine type.
use std::collections::{BTreeMap, BTreeSet};
use vmill_core::{Mat3, Pose, Vec3};
use crate::{Axis, JointType, Machine};

/// Complete, unwrapped commanded joint state. Keys are stable axis IDs.
pub type AxisSnapshot = BTreeMap<String, f64>;
/// World-space rigid pose of each component at one joint-state snapshot.
pub type PoseSnapshot = BTreeMap<String, Pose>;

fn valid_rotation(r: Mat3) -> bool {
    let m = r.0;
    let rows = [Vec3(m[0][0], m[0][1], m[0][2]), Vec3(m[1][0], m[1][1], m[1][2]), Vec3(m[2][0], m[2][1], m[2][2])];
    let det = m[0][0]*(m[1][1]*m[2][2]-m[1][2]*m[2][1])
        - m[0][1]*(m[1][0]*m[2][2]-m[1][2]*m[2][0])
        + m[0][2]*(m[1][0]*m[2][1]-m[1][1]*m[2][0]);
    rows.iter().all(|r| r.finite() && (r.dot(*r)-1.).abs()<1e-8)
        && rows[0].dot(rows[1]).abs()<1e-8 && rows[0].dot(rows[2]).abs()<1e-8
        && rows[1].dot(rows[2]).abs()<1e-8 && (det-1.).abs()<1e-8
}
fn validate_pose(p: Pose) -> Result<(), String> {
    if !p.origin.finite() || !valid_rotation(p.rotation) { return Err("invalid rigid pose".into()); }
    Ok(())
}
fn inverse(p: Pose) -> Pose {
    let m=p.rotation.0;
    let r=Mat3([[m[0][0],m[1][0],m[2][0]],[m[0][1],m[1][1],m[2][1]],[m[0][2],m[1][2],m[2][2]]]);
    Pose { rotation:r, origin:r.apply(p.origin)*(-1.) }
}
impl Machine {
    pub fn axis_snapshot(&self) -> AxisSnapshot {
        self.axes.iter().map(|(id,a)|(id.clone(),a.position)).collect()
    }
    /// Travel checks are against the unwrapped position. Continuous rotary joints
    /// skip min/max (finite display bounds are still retained for legacy clients).
    fn check_position(&self, id: &str, a: &Axis, value: f64) -> Result<(),String> {
        let continuous=self.continuous_axes.contains(id);
        if continuous && !matches!(&a.joint, JointType::Rotary{..}) { return Err(format!("{id}: continuous linear joint")); }
        if !value.is_finite() || !a.min.is_finite() || !a.max.is_finite() || a.min>a.max || (!continuous && (value<a.min || value>a.max)) {
            return Err(format!("{id} travel limit {}..{}",a.min,a.max));
        }
        Ok(())
    }
    /// Validate the entire requested batch before mutating any axis. Missing axes
    /// retain their state; duplicates are rejected rather than silently overridden.
    pub fn set_axes<'a>(&mut self, updates: impl IntoIterator<Item=(&'a str,f64)>) -> Result<(),String> {
        let mut pending=BTreeMap::new();
        for (id,value) in updates {
            let a=self.axes.get(id).ok_or_else(||format!("unknown axis {id}"))?;
            self.check_position(id,a,value)?;
            if pending.insert(id.to_owned(),value).is_some() {return Err(format!("duplicate axis update {id}"));}
        }
        for (id,value) in pending { self.axes.get_mut(&id).ok_or("axis disappeared")?.position=value; }
        Ok(())
    }
    pub fn validate_graph(&self) -> Result<(),String> {
        for id in &self.continuous_axes {
            if !matches!(self.axes.get(id).map(|a| &a.joint),Some(JointType::Rotary{..})) { return Err(format!("{id}: invalid continuous axis")); }
        }
        for (id,p) in &self.rotary_pivots {
            if !p.finite() || p.len()>100000. || !matches!(self.axes.get(id).map(|a|&a.joint),Some(JointType::Rotary{..})) {return Err(format!("{id}: invalid rotary pivot"));}
        }
        for (id,a) in &self.axes {
            if id.is_empty() || a.letter!=*id { return Err(format!("{id}: axis ID mismatch")); }
            self.check_position(id,a,a.home)?;
            self.check_position(id,a,a.position)?;
            match &a.joint {
                JointType::Linear{unit,physical_per_program}=>{unit.normalized()?;if !physical_per_program.is_finite() || *physical_per_program==0. {return Err(format!("{id}: invalid axis scale"));}},
                JointType::Rotary{unit}=>{unit.normalized()?;}
            }
        }
        for (id,n) in &self.nodes {
            if id.is_empty() || n.id!=*id { return Err(format!("{id}: node ID mismatch")); }
            validate_pose(n.mount)?;
            if let Some(a)=&n.axis { if !self.axes.contains_key(a) {return Err(format!("{id}: unknown axis {a}"));} }
            // Validate all ancestor references and reject cycles without recursion.
            let mut cursor=Some(id.as_str()); let mut seen=BTreeSet::new();
            while let Some(key)=cursor {
                if !seen.insert(key) {return Err(format!("{id}: parent cycle"));}
                cursor=self.nodes.get(key).ok_or_else(||format!("{id}: missing parent {key}"))?.parent.as_deref();
            }
        }
        Ok(())
    }
    /// Joint values are specified in the reference node's local frame. A rotary
    /// offset rotates around the mounted local pivot, not the world origin.
    fn local_pose(&self,id:&str,state:&AxisSnapshot) -> Result<Pose,String> {
        let n=self.nodes.get(id).ok_or_else(||format!("unknown node {id}"))?;
        validate_pose(n.mount)?;
        let offset=if let Some(axis_id)=&n.axis {
            let a=self.axes.get(axis_id).ok_or_else(||format!("unknown axis {axis_id}"))?;
            let value=*state.get(axis_id).ok_or_else(||format!("missing state for {axis_id}"))?;
            self.check_position(axis_id,a,value)?;
            match &a.joint {
                JointType::Linear{unit,physical_per_program}=>{
                    if !physical_per_program.is_finite() || *physical_per_program==0. {return Err("invalid linear scale".into());}
                    Pose::translated(unit.normalized()?*(value*(*physical_per_program)))
                },
                JointType::Rotary{unit}=>{
                    let pivot=self.pivot(axis_id);
                    if !pivot.finite() || pivot.len()>100000. {return Err("invalid rotary pivot".into());}
                    // Retain unwrapped state; reduce angle only for trigonometry.
                    let r=Mat3::axis_angle(*unit,value.rem_euclid(360.).to_radians())?;
                    Pose{rotation:r,origin:pivot-r.apply(pivot)}
                }
            }
        } else { Pose::ID };
        let pose=n.mount.then(offset); validate_pose(pose)?; Ok(pose)
    }
    fn resolve_at(&self,id:&str,state:&AxisSnapshot,cache:&mut PoseSnapshot)->Result<Pose,String>{
        let mut chain:Vec<&str>=Vec::new();let mut seen=BTreeSet::new();let mut cursor=Some(id);
        while let Some(key)=cursor {
            if cache.contains_key(key){break;}
            if !seen.insert(key){return Err("machine parent cycle".into());}
            let n=self.nodes.get(key).ok_or_else(||format!("missing machine node {key}"))?;
            chain.push(key); cursor=n.parent.as_deref();
        }
        let mut world=if let Some(key)=cursor {*cache.get(key).ok_or("missing cached pose")?} else {Pose::ID};
        for key in chain.into_iter().rev(){world=world.then(self.local_pose(key,state)?);validate_pose(world)?;cache.insert(key.to_owned(),world);}
        Ok(world)
    }
    /// Existing single-node API and advanced snapshot evaluation use the SAME evaluator.
    pub fn pose_of(&self,id:&str)->Result<Pose,String>{self.resolve_at(id,&self.axis_snapshot(),&mut BTreeMap::new())}
    /// Pure evaluation of one COMPLETE arbitrary joint state (does not mutate Machine).
    pub fn evaluate(&self,state:&AxisSnapshot)->Result<PoseSnapshot,String>{
        self.validate()?;
        if state.len()!=self.axes.len() { return Err("incomplete or extra joint state".into()); }
        for (id,a) in &self.axes { let value=*state.get(id).ok_or_else(||format!("missing joint state {id}"))?;self.check_position(id,a,value)?; }
        let mut cache=BTreeMap::new();
        for id in self.nodes.keys(){self.resolve_at(id,state,&mut cache)?;}
        Ok(cache)
    }
    /// Coordinates of `target` expressed in `reference`'s frame.
    pub fn relative_pose(&self,reference:&str,target:&str,state:&AxisSnapshot)->Result<Pose,String>{
        let poses=self.evaluate(state)?;
        let a=*poses.get(reference).ok_or("unknown reference frame")?;
        let b=*poses.get(target).ok_or("unknown target frame")?;
        let result=inverse(a).then(b); validate_pose(result)?; Ok(result)
    }
}
