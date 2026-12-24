//! Versioned native CAD-provider bridge. Only a fixed, bundled script is executed.
use serde::{Deserialize,Serialize};
use std::{io::Write, path::{Path,PathBuf},process::{Command,Stdio}};
use vmill_core::{Mat3,Pose,Vec3};
pub type Triple=[f64;3];
#[derive(Clone,Serialize,Deserialize)] pub struct Face {pub id:String,pub kind:String,pub center:Triple,pub origin:Option<Triple>,pub direction:Option<Triple>,pub radius:Option<f64>,pub positions:Vec<Triple>,#[serde(default)] pub normals:Vec<Triple>,#[serde(default)] pub color:Option<String>,pub indices:Vec<u32>}
#[derive(Clone,Serialize,Deserialize)] pub struct Edge {pub id:String,pub kind:String,pub origin:Option<Triple>,pub direction:Option<Triple>,pub points:Vec<Triple>}
#[derive(Clone,Serialize,Deserialize)] pub struct Vertex {pub id:String,pub point:Triple}
#[derive(Clone,Serialize,Deserialize)] pub struct Display {pub schema:u32,pub provider:String,pub faces:Vec<Face>,#[serde(default)] pub feature_edges:Vec<Triple>,pub edges:Vec<Edge>,pub vertices:Vec<Vertex>,pub solid_count:usize,pub warnings:Vec<String>}
#[derive(Clone,Serialize,Deserialize)] pub struct Source {pub name:String,pub step:String}
#[derive(Clone)] pub struct Asset {pub source:Source,pub display:Display}
/// A kernel-independent rich selection snapshot. Future SolidCore adapter implements this trait.
pub trait CadProvider {fn import(&self,source:&Source)->Result<Display,String>;}
#[derive(Serialize,Deserialize)] struct CachedDisplay {step:String,display:Display}
/// Portable Python with OCCT, shared by STEP import and sketch features.
/// `topsolid-import.json` names the Tools Manager folder that contains it.
pub(super) fn python_runtime(exe:&Path,root:&Path)->Result<PathBuf,String>{
  let mut candidates=Vec::new();
  if let Some(p)=std::env::var_os("VMILL_CAD_PYTHON"){candidates.push(PathBuf::from(p));}
  candidates.push(root.join(if cfg!(windows){".venv/Scripts/python.exe"}else{".venv/bin/python"}));
  candidates.push(root.join("runtime/python.exe"));
  if let Ok(manager)=super::topsolid_export::manager_for(exe){candidates.push(manager.join("CadBackend/runtime/python.exe"));}
  if cfg!(windows){for parent in exe.ancestors(){if let Ok(entries)=std::fs::read_dir(parent){for entry in entries.flatten(){
      if entry.file_name().to_string_lossy().starts_with("TopSolid_Tools_Manager"){
          candidates.push(entry.path().join("TopSolid_Tools_Manager/CadBackend/runtime/python.exe"));
          candidates.push(entry.path().join("CadBackend/runtime/python.exe"));
      }
  }}}}
  candidates.into_iter().find(|p|p.is_file()).ok_or("Portable STEP runtime unavailable. Install CadBackend/runtime in the Tools Manager folder named by topsolid-import.json, or set VMILL_CAD_PYTHON.".into())
}
pub struct OcctProvider;
impl CadProvider for OcctProvider {
 fn import(&self,source:&Source)->Result<Display,String>{
  if source.step.is_empty() || source.step.len()>20_000_000 {return Err("STEP size must be 1 byte to 20 MB".into());}
  if source.step.starts_with(super::legacy_primitives::PREFIX){return super::legacy_primitives::display(&source.step);}
  let exe=std::env::current_exe().map_err(|e|e.to_string())?;
  let root=exe.ancestors().map(|p|p.join("apps/desktop/cad")).find(|p|p.join("step_provider.py").is_file())
      .unwrap_or_else(||PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("..").join("cad"));
  let python=python_runtime(&exe,&root)?;
  // Exact-source checked cache avoids re-tessellating STEP on each Open/Save.
  use std::hash::{Hash,Hasher};
  let mut hash=std::collections::hash_map::DefaultHasher::new();
  source.step.hash(&mut hash);python.hash(&mut hash);
  std::fs::read(root.join("step_provider.py")).map_err(|e|e.to_string())?.hash(&mut hash);
  // Always use the matching bundled PartVeo backend; the portable Python may come from an older Tools Manager installation.
  let shared_backend=root.clone();
  if let Ok(bytes)=std::fs::read(shared_backend.join("step_render_mesh.py")){bytes.hash(&mut hash);}
  let cache_dir=root.join("cache");let cache=cache_dir.join(format!("{:016x}.json",hash.finish()));
  if std::fs::metadata(&cache).is_ok_and(|m|m.len()<=120_000_000){
      if let Ok(bytes)=std::fs::read(&cache){if let Ok(saved)=serde_json::from_slice::<CachedDisplay>(&bytes){
          if saved.step==source.step&&saved.display.schema==1&&!saved.display.faces.is_empty(){return Ok(saved.display);}
      }}
  }
  let mut command=Command::new(python);command.env("VMILL_RENDER_BACKEND",&shared_backend);command.arg(root.join("step_provider.py")).stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::piped());
  #[cfg(windows)] {use std::os::windows::process::CommandExt;command.creation_flags(0x08000000);}
  let mut child=command.spawn().map_err(|e|format!("CAD provider: {e}"))?;
  let mut stdin=child.stdin.take().ok_or("CAD input unavailable")?;
  if let Err(e)=stdin.write_all(source.step.as_bytes()){drop(stdin);let _=child.kill();let _=child.wait();return Err(e.to_string());}drop(stdin);
  let output=child.wait_with_output().map_err(|e|e.to_string())?;
  if !output.status.success(){return Err(format!("STEP import failed: {}",String::from_utf8_lossy(&output.stderr).chars().take(2000).collect::<String>()));}
  if output.stdout.len()>100_000_000{return Err("CAD response too large".into());}
  let d:Display=serde_json::from_slice(&output.stdout).map_err(|e|format!("CAD provider response: {e}"))?;
  if d.schema!=1||d.faces.is_empty(){return Err("Unsupported/empty CAD response".into());}
  if std::fs::create_dir_all(&cache_dir).is_ok(){
      if let Ok(bytes)=serde_json::to_vec(&CachedDisplay{step:source.step.clone(),display:d.clone()}){
          let temporary=cache.with_extension(format!("{}.part",std::process::id()));
          if std::fs::write(&temporary,bytes).is_ok(){let _=std::fs::rename(&temporary,&cache);let _=std::fs::remove_file(&temporary);}
      }
  }
  Ok(d)
 }
}
pub fn v(p:Triple)->Vec3{Vec3(p[0],p[1],p[2])}
pub fn arr(p:Vec3)->Triple{[p.0,p.1,p.2]}
#[derive(Clone,Copy)] pub struct Reference {pub point:Vec3,pub direction:Option<Vec3>}
impl Display {
 pub fn reference(&self,id:&str)->Result<Reference,String>{
  if let Some((axis,plane))=id.split_once('+'){
   if !self.faces.iter().any(|x|x.id==axis&&x.kind=="cylinder")&&!self.edges.iter().any(|x|x.id==axis&&(x.kind=="line"||x.kind=="circle")){return Err("First reference must be a cylinder, line or circular axis".into());}
   let a=self.reference(axis)?;let p=self.faces.iter().find(|x|x.id==plane&&x.kind=="plane").ok_or("Second reference must be a plane")?;
   let d=a.direction.ok_or("First reference needs an axis")?.normalized()?;
   let n=v(p.direction.ok_or("Plane has no normal")?).normalized()?;
   let origin=v(p.origin.ok_or("Plane has no origin")?);let den=d.dot(n);
   if den.abs()<1e-10{return Err("Axis parallel to plane: no unique intersection".into());}
   return Ok(Reference{point:a.point+d*((origin-a.point).dot(n)/den),direction:Some(d)});
  }
  if let Some(x)=self.faces.iter().find(|x|x.id==id){return Ok(Reference{point:v(x.origin.unwrap_or(x.center)),direction:x.direction.map(v)});}
  if let Some(x)=self.edges.iter().find(|x|x.id==id){return Ok(Reference{point:v(x.origin.or_else(||x.points.first().copied()).ok_or("Empty edge")?),direction:x.direction.map(v)});}
  if let Some(x)=self.vertices.iter().find(|x|x.id==id){return Ok(Reference{point:v(x.point),direction:None});}
  Err(format!("Unknown CAD reference {id}"))
 }
}
fn cross(a:Vec3,b:Vec3)->Vec3{Vec3(a.1*b.2-a.2*b.1,a.2*b.0-a.0*b.2,a.0*b.1-a.1*b.0)}
pub fn align(old:Pose,source:Reference,target:Reference,reverse:bool,roll:f64)->Result<Pose,String>{
 if !roll.is_finite(){return Err("Invalid roll".into());}
 let mut r=old.rotation;
 if let (Some(sd),Some(td))=(source.direction,target.direction){
  let a=r.apply(sd).normalized()?;let b=(td*if reverse{-1.}else{1.}).normalized()?;let dot=a.dot(b).clamp(-1.,1.);let c=cross(a,b);
  if c.len()>1e-10{r=Mat3::axis_angle(c,dot.acos())?.multiply(r);}else if dot<0.{let helper=if a.0.abs()<0.9{Vec3(1.,0.,0.)}else{Vec3(0.,1.,0.)};r=Mat3::axis_angle(cross(a,helper),std::f64::consts::PI)?.multiply(r);}
  r=Mat3::axis_angle(b,roll.to_radians())?.multiply(r);
 }else if roll!=0.{return Err("Roll requires two directional references".into());}
 Ok(Pose{origin:target.point-r.apply(source.point),rotation:r})
}
#[cfg(test)]mod tests{use super::*;
 #[test]fn snap_point_and_axis(){let s=Reference{point:Vec3(2.,0.,0.),direction:Some(Vec3(1.,0.,0.))};let t=Reference{point:Vec3(4.,5.,6.),direction:Some(Vec3(0.,0.,1.))};let p=align(Pose::ID,s,t,false,0.).unwrap();assert!((p.transform(s.point)-t.point).len()<1e-9);assert!((p.rotation.apply(s.direction.unwrap())-t.direction.unwrap()).len()<1e-9);}
 #[test]fn opposite_alignment(){let s=Reference{point:Vec3::ZERO,direction:Some(Vec3(0.,0.,1.))};let p=align(Pose::ID,s,s,true,0.).unwrap();assert!((p.rotation.apply(Vec3(0.,0.,1.))-Vec3(0.,0.,-1.)).len()<1e-9);}
}

#[cfg(test)] mod runtime_tests{
 use super::*;
 #[test]fn runtime_is_found_through_the_configured_tools_manager(){
  if std::env::var_os("VMILL_CAD_PYTHON").is_some()||std::env::var_os("VMILL_TOOLS_MANAGER").is_some(){return;}
  let base=std::env::temp_dir().join(format!("vmill-runtime-{}",std::process::id()));
  let manager=base.join("tools-manager/TopSolid_Tools_Manager");let runtime=manager.join("CadBackend/runtime");
  std::fs::create_dir_all(&runtime).unwrap();std::fs::create_dir_all(base.join("vmill/target/debug")).unwrap();
  std::fs::write(manager.join("Export-VMillCAM.ps1"),"").unwrap();
  std::fs::write(base.join("vmill/topsolid-import.json"),r#"{"tools_manager":"../tools-manager/TopSolid_Tools_Manager"}"#).unwrap();
  let exe=base.join("vmill/target/debug/vmill-desktop");let root=base.join("vmill/apps/desktop/cad");
  let missing=python_runtime(&exe,&root);std::fs::write(runtime.join("python.exe"),"").unwrap();let found=python_runtime(&exe,&root);
  let expected=std::fs::canonicalize(runtime.join("python.exe")).unwrap();let actual=found.and_then(|p|std::fs::canonicalize(p).map_err(|e|e.to_string()));
  std::fs::remove_dir_all(&base).unwrap();
  assert!(missing.unwrap_err().contains("topsolid-import.json"));assert_eq!(actual.unwrap(),expected);
 }
}
