use serde::{Serialize,Deserialize};
use std::{io::Write,process::{Command,Stdio},path::PathBuf};
use tauri::State;
use crate::{state::{SharedState,lock},contracts::{MachineSnapshot,snapshot},cad::{Source,Asset,CadProvider,OcctProvider}};
#[derive(Clone,Serialize,Deserialize)]pub(super) struct Feature{origin:[f64;3],u:[f64;3],v:[f64;3],profile:Vec<[f64;2]>,depth:f64,operation:String,#[serde(default)]constraints:Vec<crate::sketch::Constraint>}
fn validate(f:&Feature)->Result<(),String>{
 crate::contracts::finite(&f.origin)?;crate::contracts::finite(&f.u)?;crate::contracts::finite(&f.v)?;
 let u=crate::cad::v(f.u);let v=crate::cad::v(f.v);
 if (u.len()-1.).abs()>1e-5||(v.len()-1.).abs()>1e-5||u.dot(v).abs()>1e-5||!f.depth.is_finite()||f.depth.abs()<0.001||f.depth.abs()>10000.||!matches!(f.operation.as_str(),"add"|"cut")||!(3..=64).contains(&f.profile.len())||f.profile.iter().flatten().any(|v|!v.is_finite()||v.abs()>10000.){return Err("Invalid sketch plane, outline, operation or depth".into());}
 crate::sketch::validate(&f.profile,&f.constraints)?;
 let points=&f.profile;let n=points.len();
 let cross=|a:[f64;2],b:[f64;2],c:[f64;2]|(b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0]);
 for i in 0..n{let a=points[i];let b=points[(i+1)%n];if (a[0]-b[0]).hypot(a[1]-b[1])<1e-8{return Err("Duplicate outline point".into());}
  for j in i+1..n{if j==i+1||(i==0&&j==n-1){continue;}let c=points[j];let d=points[(j+1)%n];let overlap=(0..2).all(|k|a[k].min(b[k])<=c[k].max(d[k])+1e-10&&c[k].min(d[k])<=a[k].max(b[k])+1e-10);if overlap&&cross(a,b,c)*cross(a,b,d)<=1e-16&&cross(c,d,a)*cross(c,d,b)<=1e-16{return Err("Outline crosses itself".into());}}
 }
 let area:f64=(0..n).map(|i|{let a=points[i];let b=points[(i+1)%n];a[0]*b[1]-b[0]*a[1]}).sum();if area.abs()<1e-8{return Err("Outline needs an area".into());}Ok(())
}
fn runtime()->Result<(PathBuf,PathBuf),String>{
 let exe=std::env::current_exe().map_err(|e|e.to_string())?;let root=exe.ancestors().map(|p|p.join("apps/desktop/cad")).find(|p|p.join("face_feature.py").is_file()).unwrap_or_else(||PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../cad"));
 let mut candidates=Vec::new();if let Some(v)=std::env::var_os("VMILL_CAD_PYTHON"){candidates.push(PathBuf::from(v));}candidates.push(root.join(".venv/Scripts/python.exe"));candidates.push(root.join("runtime/python.exe"));
 for parent in exe.ancestors(){if let Ok(entries)=std::fs::read_dir(parent){for entry in entries.flatten(){if entry.file_name().to_string_lossy().starts_with("TopSolid_Tools_Manager"){for suffix in ["TopSolid_Tools_Manager/CadBackend/runtime/python.exe","CadBackend/runtime/python.exe"]{candidates.push(entry.path().join(suffix));}}}}}
 Ok((candidates.into_iter().find(|p|p.is_file()).ok_or("Portable OCCT runtime unavailable")?,root))
}
fn generate(request:serde_json::Value)->Result<Asset,String>{
 let(python,root)=runtime()?;let mut command=Command::new(python);command.arg(root.join("face_feature.py")).stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::piped());
 #[cfg(windows)]{use std::os::windows::process::CommandExt;command.creation_flags(0x08000000);}
 let mut child=command.spawn().map_err(|e|e.to_string())?;let mut input=child.stdin.take().ok_or("CAD stdin unavailable")?;if let Err(e)=input.write_all(request.to_string().as_bytes()){drop(input);let _=child.kill();let _=child.wait();return Err(e.to_string());}drop(input);let output=child.wait_with_output().map_err(|e|e.to_string())?;
 if !output.status.success(){return Err(String::from_utf8_lossy(&output.stderr).chars().take(2000).collect());}
 let text=String::from_utf8(output.stdout).map_err(|e|e.to_string())?;let value:serde_json::Value=serde_json::from_str(text.rsplit("VMILL_FEATURE_RESULT:").next().ok_or("CAD feature response missing")?).map_err(|e|e.to_string())?;
 let source=Source{name:"sketch-feature.step".into(),step:value["step"].as_str().ok_or("Missing feature STEP")?.into()};if source.step.len()>20_000_000{return Err("Feature STEP exceeds CAD asset limit".into());}let display=OcctProvider.import(&source)?;Ok(Asset{source,display})
}
#[tauri::command]
pub(super) async fn apply_face_feature(s:State<'_,SharedState>,id:String,feature:Feature)->Result<MachineSnapshot,String>{
 validate(&feature)?;
 let(request,stamp)={let a=lock(&s)?;if a.is_locked(&id){return Err("Unlock component first".into());}let body=a.node_settings.get(&id).and_then(|n|n.body.clone());if body.as_ref().is_some_and(|b|b.kind=="turret"){return Err("Edit generated turrets through Turret setup; sketch features support ordinary components".into());}let step=a.assets.get(&id).map(|a|a.source.step.clone());if body.is_none()&&step.is_none(){return Err("Select configured geometry or an imported solid".into());}
 let pockets:Vec<_>=a.machine().nodes.values().filter(|n|n.parent.as_deref()==Some(&id)&&crate::parametric::pocket(&n.id)).map(|n|serde_json::json!({"position":crate::contracts::vec(n.mount.origin),"rotation_deg":crate::contracts::euler_deg(n.mount.rotation)})).collect();
 let stamp=serde_json::to_string(&(&body,&step,&pockets)).map_err(|e|e.to_string())?;(serde_json::json!({"body":body,"step":step,"pockets":pockets,"feature":feature}),stamp)};
 let asset=tauri::async_runtime::spawn_blocking(move||generate(request)).await.map_err(|e|e.to_string())??;
 let mut a=lock(&s)?;if a.is_locked(&id){return Err("Component was locked during CAD generation".into());}let body=a.node_settings.get(&id).and_then(|n|n.body.clone());let step=a.assets.get(&id).map(|a|a.source.step.clone());let pockets:Vec<_>=a.machine().nodes.values().filter(|n|n.parent.as_deref()==Some(&id)&&crate::parametric::pocket(&n.id)).map(|n|serde_json::json!({"position":crate::contracts::vec(n.mount.origin),"rotation_deg":crate::contracts::euler_deg(n.mount.rotation)})).collect();if serde_json::to_string(&(&body,&step,&pockets)).map_err(|e|e.to_string())?!=stamp{return Err("Geometry changed during CAD generation; retry the feature".into());}
 if a.assets.iter().filter(|(k,_)|*k!=&id).map(|(_,v)|v.source.step.len()).sum::<usize>()+asset.source.step.len()>60_000_000{return Err("Project CAD size limit".into());}
 a.machine_mut().nodes.get_mut(&id).ok_or("Component removed during CAD generation")?.geometry_uri=Some(asset.source.name.clone());a.node_settings.entry(id.clone()).or_default().body=None;a.assets.insert(id.clone(),asset);a.cuts.remove(&id);if let Some(active)=&mut a.active_cuts{active.remove(&id);}a.program.clear();snapshot(&a)
}

#[cfg(test)]mod tests{
 use super::*;
 fn feature()->Feature{Feature{origin:[0.,0.,5.],u:[1.,0.,0.],v:[0.,1.,0.],profile:vec![[-2.,-2.],[2.,-2.],[2.,2.],[-2.,2.]],depth:2.,operation:"cut".into(),constraints:vec![]}}
 #[test]fn rejects_crossed_and_degenerate_outlines(){let mut f=feature();assert!(validate(&f).is_ok());f.profile=vec![[0.,0.],[2.,2.],[0.,2.],[2.,0.]];assert!(validate(&f).is_err());f.profile=vec![[0.,0.],[1.,0.],[2.,0.]];assert!(validate(&f).is_err());}
 #[test]fn rejects_nonorthogonal_planes_and_unsatisfied_dimensions(){let mut f=feature();f.v=[1.,0.,0.];assert!(validate(&f).is_err());f.v=[0.,1.,0.];f.constraints=vec![crate::sketch::Constraint::Length{a:0,b:1,value:20.}];assert!(validate(&f).is_err());}
}
