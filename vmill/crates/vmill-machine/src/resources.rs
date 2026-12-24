//! Machine-neutral topology and resource identity. No NC scheduling here.
use std::collections::{BTreeMap, BTreeSet};
use crate::{JointType,Machine,TurretLayout};
use vmill_core::Pose;

#[derive(Clone,Copy,Debug,Default,PartialEq,Eq)]
pub enum SpindleMode { #[default] Stopped, Speed, Position }
#[derive(Clone,Copy,Debug,Default,PartialEq,Eq)]
pub enum SpinDirection { #[default] Clockwise, CounterClockwise }
#[derive(Clone,Debug,Default)]
pub struct Spindle { pub node:String, pub axis:Option<String>, pub rpm:f64, pub mode:SpindleMode, pub direction:SpinDirection }
/// Per-carrier layout; current index is represented by its own joint state.
#[derive(Clone,Debug)]
pub struct IndexedTurret {pub station_count:u32,pub layout:TurretLayout}
#[derive(Clone,Debug,Default)]
pub struct ToolCarrier {pub node:String,pub indexing_axis:Option<String>,pub spindle:Option<String>,pub mounts:BTreeSet<String>,pub turret:Option<IndexedTurret>}
#[derive(Clone,Debug,Default)]
pub struct ToolInstance {pub node:String,pub carrier:String,pub mount:String}
#[derive(Clone,Debug,Default)]
pub struct Fixture {pub node:String,pub spindle:Option<String>}
#[derive(Clone,Debug,Default)]
pub struct Workpiece {pub node:String,pub fixture:String}
/// Resource references only. Multiple channels may reference one shared spindle.
#[derive(Clone,Debug,Default)]
pub struct Channel {pub axes:BTreeSet<String>,pub carriers:BTreeSet<String>,pub spindles:BTreeSet<String>}
#[derive(Clone,Debug,Default)]
pub struct MachineResources {
    pub spindles:BTreeMap<String,Spindle>,pub carriers:BTreeMap<String,ToolCarrier>,
    pub fixtures:BTreeMap<String,Fixture>,pub tools:BTreeMap<String,ToolInstance>,
    pub workpieces:BTreeMap<String,Workpiece>,pub channels:BTreeMap<String,Channel>,
}
fn is_descendant(m:&Machine,node:&str,ancestor:&str)->bool {
    let mut p=Some(node);let mut seen=BTreeSet::new();
    while let Some(id)=p { if !seen.insert(id){return false;} let Some(n)=m.nodes.get(id) else {return false;};if id==ancestor{return true;}p=n.parent.as_deref(); }
    false
}
fn rotary_on(m:&Machine,axis:&str,node:&str)->bool {
    matches!(m.axes.get(axis).map(|a| &a.joint),Some(JointType::Rotary{..}))
        && m.nodes.get(node).and_then(|n| n.axis.as_deref())==Some(axis)
}
impl MachineResources {
    pub fn validate(&self,m:&Machine)->Result<(),String>{
        for (id,s) in &self.spindles {
            if id.is_empty() || !m.nodes.contains_key(&s.node) || !s.rpm.is_finite() || s.rpm<0. ||
                (s.mode==SpindleMode::Position && s.axis.is_none()) ||
                (s.mode!=SpindleMode::Speed && s.rpm!=0.) ||
                s.axis.as_deref().is_some_and(|a|!rotary_on(m,a,&s.node)) { return Err(format!("{id}: invalid spindle")); }
        }
        for (id,c) in &self.carriers {
            if id.is_empty() || !m.nodes.contains_key(&c.node) || c.indexing_axis.as_deref().is_some_and(|a|!rotary_on(m,a,&c.node)) ||
                c.spindle.as_ref().is_some_and(|s| !self.spindles.get(s).is_some_and(|s|is_descendant(m,&s.node,&c.node))) ||
                c.mounts.iter().any(|n|!is_descendant(m,n,&c.node)) {return Err(format!("{id}: invalid tool carrier"));}
            if let Some(t)=&c.turret {
                t.layout.validate_for_count(t.station_count)?;
                if !(2..=32).contains(&t.station_count) { return Err(format!("{id}: invalid turret count")); }
                let axis=c.indexing_axis.as_deref().ok_or("indexed turret requires axis")?;
                let a=m.axes.get(axis).ok_or("missing turret axis")?;
                match &a.joint { JointType::Rotary{unit} if unit.0.abs()<1e-8&&unit.1.abs()<1e-8&&(unit.2.abs()-1.).abs()<1e-8=>(),_=>return Err(format!("{id}: turret layout requires local Z index axis")) }
            }
        }
        let mut occupied=BTreeSet::new();
        for (id,t) in &self.tools {
            if id.is_empty() || !self.carriers.get(&t.carrier).is_some_and(|c|c.mounts.contains(&t.mount)) ||
                !is_descendant(m,&t.node,&t.mount) || !occupied.insert((&t.carrier,&t.mount)) {return Err(format!("{id}: invalid or occupied tool mount"));}
        }
        for (id,f) in &self.fixtures {
            if id.is_empty() || !m.nodes.contains_key(&f.node) || f.spindle.as_ref().is_some_and(|s|!self.spindles.get(s).is_some_and(|s|is_descendant(m,&f.node,&s.node))) {return Err(format!("{id}: invalid fixture"));}
        }
        for (id,w) in &self.workpieces {
            if id.is_empty() || !self.fixtures.get(&w.fixture).is_some_and(|f|is_descendant(m,&w.node,&f.node)) {return Err(format!("{id}: invalid workpiece mount"));}
        }
        for (id,c) in &self.channels {
            if id.is_empty() || c.axes.iter().any(|a|!m.axes.contains_key(a)) || c.carriers.iter().any(|a|!self.carriers.contains_key(a)) || c.spindles.iter().any(|a|!self.spindles.contains_key(a)) {return Err(format!("{id}: invalid channel resource reference"));}
        }
        Ok(())
    }
}

impl Machine {
    pub fn carrier_station_pose(&self,carrier:&str,station:u32)->Result<Pose,String>{
        let c=self.resources.carriers.get(carrier).ok_or("unknown carrier")?;
        let t=c.turret.as_ref().ok_or("carrier is not an indexed turret")?;
        let axis=c.indexing_axis.as_deref().ok_or("missing index axis")?;
        t.layout.station_pose(t.station_count,station,self.pivot(axis))
    }
    pub fn index_carrier_station(&mut self,carrier:&str,station:u32)->Result<(),String>{
        self.validate()?;
        let c=self.resources.carriers.get(carrier).ok_or("unknown carrier")?;
        let t=c.turret.as_ref().ok_or("carrier is not an indexed turret")?;
        let axis=c.indexing_axis.clone().ok_or("missing index axis")?;
        let count=t.station_count;
        let sign=match &self.axes[&axis].joint{JointType::Rotary{unit}=>unit.2.signum(),_=>1.};
        let angle=TurretLayout::index_angle(count,station)?*sign;
        self.set_axis(&axis,angle)?;
        // Keep the legacy desktop adapter coherent when a carrier uses T.
        if axis=="T" && count==self.turret_station_count { self.turret_active=station; }
        Ok(())
    }
}
