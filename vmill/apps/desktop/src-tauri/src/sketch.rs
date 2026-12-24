use serde::{Serialize,Deserialize};
#[derive(Clone,Debug,Serialize,Deserialize)]
#[serde(tag="kind",rename_all="lowercase")]
pub(super) enum Constraint {Horizontal{a:usize,b:usize},Vertical{a:usize,b:usize},Length{a:usize,b:usize,value:f64},Fixed{a:usize,point:[f64;2]}}
pub(super) fn validate(points:&[[f64;2]],rules:&[Constraint])->Result<(),String>{
 if rules.len()>256{return Err("Too many sketch constraints".into());}
 for r in rules{let (a,b)=match r{Constraint::Horizontal{a,b}|Constraint::Vertical{a,b}|Constraint::Length{a,b,..}=>(*a,Some(*b)),Constraint::Fixed{a,..}=>(*a,None)};let p=points.get(a).ok_or("Missing sketch point")?;
  let error=if let Some(b)=b{if a==b{return Err("Constraint needs distinct points".into());}let q=points.get(b).ok_or("Missing sketch point")?;match r{Constraint::Horizontal{..}=>(q[1]-p[1]).abs(),Constraint::Vertical{..}=>(q[0]-p[0]).abs(),Constraint::Length{value,..}=>{if !value.is_finite()||*value<=0.||*value>20000.{return Err("Invalid driving length".into());}(q[0]-p[0]).hypot(q[1]-p[1])-value},_=>0.}}
  else if let Constraint::Fixed{point,..}=r{if !point.iter().all(|v|v.is_finite()){return Err("Invalid locked point".into());}(p[0]-point[0]).hypot(p[1]-point[1])}else{0.};
  if !error.is_finite()||error.abs()>1e-5{return Err("Sketch does not satisfy its driving constraints".into());}
 }Ok(())
}
