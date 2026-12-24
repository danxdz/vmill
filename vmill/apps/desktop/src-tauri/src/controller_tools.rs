use std::collections::{BTreeMap,BTreeSet};
use serde::{Serialize,Deserialize};
use vmill_machine::Machine;
use crate::tooling::Cut;

#[derive(Clone,PartialEq,Eq,Serialize,Deserialize)]
pub(crate) struct Selection{pub channel:u32,pub slot:i32,pub tip:Option<String>}
fn mount(m:&Machine,id:&str)->Result<(String,Option<u32>),String>{
 let mut cursor=Some(id);let mut ancestors=BTreeSet::new();
 while let Some(node)=cursor{if !ancestors.insert(node.to_string()){return Err("Tool mount cycle".into());}cursor=m.nodes.get(node).ok_or("Missing tool component")?.parent.as_deref();}
 let carrier=m.resources.carriers.iter().find(|(_,c)|c.mounts.iter().any(|n|ancestors.contains(n))).ok_or("Cutting point must belong to a tool-carrier mount")?;
 let station=ancestors.iter().find_map(|n|n.strip_prefix("station-").and_then(|n|n.parse::<u32>().ok()));
 if carrier.1.turret.is_some()&&station.is_none(){return Err("Turret tool has no indexed pocket".into());}
 Ok((carrier.0.clone(),station))
}
pub(super) fn apply(m:&mut Machine,cuts:&BTreeMap<String,Cut>,selections:&[Selection])->Result<BTreeSet<String>,String>{
 let mut channels=BTreeSet::new();let mut occupied=BTreeMap::new();let mut active=BTreeSet::new();let mut candidate=m.clone();
 for s in selections{
  if !channels.insert(s.channel)||s.slot<0{return Err("Invalid or repeated tool channel".into());}
  if s.slot==0{if s.tip.is_some(){return Err("T0 must not select a cutting point".into());}continue;}
  let tip=s.tip.as_deref().filter(|s|!s.is_empty()).ok_or_else(||format!("Map CH{} T{} to a mounted cutting point",s.channel,s.slot))?;
  let cut=cuts.get(tip).ok_or_else(||format!("Cutting point missing for {tip}"))?;
  crate::contracts::finite(&cut.point)?;crate::cad::v(cut.direction).normalized()?;
  let(carrier,station)=mount(&candidate,tip)?;
  if occupied.insert(carrier.clone(),tip.to_string()).is_some(){return Err("Multiple channels require the same tool carrier; resource scheduling is not implemented".into());}
  if let Some(station)=station{candidate.index_carrier_station(&carrier,station)?;}
  active.insert(tip.to_string());
 }
 candidate.validate()?;*m=candidate;Ok(active)
}
pub(super) fn bindings(request:&vmill_controller::Request)->BTreeMap<String,String>{
 request.channels.iter().flat_map(|c|c.tools.iter().filter(|t|!t.tip.is_empty()).map(move|t|(format!("{}:{}",c.id,t.slot),t.tip.clone()))).collect()
}
pub(super) fn selections(channels:&[vmill_controller::FrameChannel],bindings:&BTreeMap<String,String>)->Vec<Selection>{
 channels.iter().map(|c|Selection{channel:c.id,slot:c.tool,tip:if c.tool==0{None}else{bindings.get(&format!("{}:{}",c.id,c.tool)).cloned()}}).collect()
}

pub(super) fn index_axes(m:&Machine)->BTreeSet<String>{
 m.resources.carriers.values().filter(|c|c.turret.is_some()).filter_map(|c|c.indexing_axis.clone()).collect()
}
// Preview indexing rate only: 180 degrees/second, with slides held during indexing.
// Travel-bounded angles deliberately do not wrap through an unconfigured axis limit.
pub(super) fn animate(report:&mut vmill_controller::Report,m:&Machine,cuts:&BTreeMap<String,Cut>,bindings:&BTreeMap<String,String>)->Result<(),String>{
 let axes=index_axes(m);if axes.is_empty(){return Ok(());}
 let mut candidate=m.clone();let mut delay=0.;let mut changes=Vec::new();let mut previous=None;
 let mut held=report.frames.first().map(|f|f.positions.clone()).unwrap_or_default();
 let mut output:Vec<vmill_controller::Frame>=Vec::new();
 for mut frame in std::mem::take(&mut report.frames){
  let selected=selections(&frame.channels,bindings);
  let before:BTreeMap<_,_>=axes.iter().map(|k|(k.clone(),candidate.axes[k].position)).collect();
  if previous.as_ref()!=Some(&selected){apply(&mut candidate,cuts,&selected)?;previous=Some(selected);}
  let after:BTreeMap<_,_>=axes.iter().map(|k|(k.clone(),candidate.axes[k].position)).collect();
  let duration=axes.iter().map(|k|(after[k]-before[k]).abs()/180.).fold(0.,f64::max);
  let original=frame.time;
  if duration>1e-8{
   let steps=(duration/0.02).ceil() as usize;
   let start=output.last().map(|f|f.time).unwrap_or(original+delay);
   for step in 0..=steps{
    let fraction=step as f64/steps as f64;let mut transition=frame.clone();transition.time=start+fraction*duration;
    transition.positions=held.clone();
    for k in &axes{transition.positions.insert(k.clone(),before[k]+(after[k]-before[k])*fraction);}
    for c in &mut transition.channels{c.tool=0;c.motion=0;}
    output.push(transition);
   }
   changes.push((original,duration));delay+=duration;
  }
  held=frame.positions.clone();frame.time+=delay;
  frame.positions.extend(after);output.push(frame);
 }
 for event in &mut report.events{event.time+=changes.iter().filter(|(t,_)|*t<=event.time).map(|(_,d)|d).sum::<f64>();}
 for sample in &mut report.cut_samples{sample.time+=changes.iter().filter(|(t,_)|*t<=sample.time).map(|(_,d)|d).sum::<f64>();}
 report.duration+=delay;report.frames=output;Ok(())
}
