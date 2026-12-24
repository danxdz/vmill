//! Refresh a saved CAM using native identity and a three-way merge of local edits.
//! The exporter still scans live metadata; verified STEP caches remain authoritative.
use std::collections::{BTreeMap,BTreeSet};
use std::cell::Cell;
use serde::Serialize;
use serde_json::{Value,json};
use super::{state::AppState,cad::{Asset,CadProvider,Display,Source},native_cam};

struct ReuseCad<'a>{assets:&'a BTreeMap<String,Asset>,fallback:&'a dyn CadProvider,reused:Cell<usize>,imported:Cell<usize>}
impl CadProvider for ReuseCad<'_>{
 fn import(&self,source:&Source)->Result<Display,String>{
  if let Some(asset)=self.assets.values().find(|a|a.source.step==source.step){self.reused.set(self.reused.get()+1);return Ok(asset.display.clone());}
  self.imported.set(self.imported.get()+1);self.fallback.import(source)
 }
}
#[derive(Default,Serialize,Debug)]
pub(super) struct Changes{added:usize,changed:usize,removed:usize}
#[derive(Serialize,Debug)]
pub(super) struct Report{tools:Changes,operations:Changes,parameters:Changes,geometry:Changes,pub(super) reused_displays:usize,pub(super) imported_displays:usize}
impl Report{pub(super) fn line(&self)->String{format!("Update: tools +{} / {} changed / -{}; operations +{} / {} changed / -{}; parameters +{} / {} changed / -{}; geometry +{} / {} changed / -{}; {} displays reused, {} imported",self.tools.added,self.tools.changed,self.tools.removed,self.operations.added,self.operations.changed,self.operations.removed,self.parameters.added,self.parameters.changed,self.parameters.removed,self.geometry.added,self.geometry.changed,self.geometry.removed,self.reused_displays,self.imported_displays)}}
fn indexed(v:&Value,key:impl Fn(&Value)->Option<String>)->Result<BTreeMap<String,Value>,String>{
 let mut out=BTreeMap::new();for row in v.as_array().into_iter().flatten(){let id=key(row).filter(|k|!k.is_empty()).ok_or("Update cancelled: a native record has no identity")?;if out.insert(id,row.clone()).is_some(){return Err("Update cancelled: duplicate native record identity".into());}}Ok(out)
}
fn string(v:&Value)->Option<String>{v.as_str().filter(|s|!s.is_empty()).map(str::to_owned)}
fn tool_key(v:&Value)->Option<String>{
 let carrier=v["native_metadata"]["MountingCarrier"].as_str().unwrap_or("");
 let slot=string(&v["native_metadata"]["LogicalPosition"]).or_else(||string(&v["t"]))?;
 Some(format!("{carrier}/{slot}"))
}
fn operation_key(v:&Value)->Option<String>{string(&v["native_point_usage"]["operation_element_id"])}
fn delta(old:BTreeMap<String,Value>,new:BTreeMap<String,Value>)->Changes{Changes{added:new.keys().filter(|k|!old.contains_key(*k)).count(),removed:old.keys().filter(|k|!new.contains_key(*k)).count(),changed:new.iter().filter(|(k,v)|old.get(*k).is_some_and(|p|p!=*v)).count()}}
fn parameters(p:&Value)->Result<BTreeMap<String,Value>,String>{
 let mut out=BTreeMap::new();for tool in p["tools"].as_array().into_iter().flatten(){let prefix=tool_key(tool).ok_or("Tool parameter owner has no native identity")?;
  for row in tool["cam_parameter_rows"].as_array().into_iter().flatten(){let id=string(&row["ParameterId"]).ok_or("Parameter has no native identity")?;let id=format!("{prefix}/{id}");if out.insert(id,row.clone()).is_some(){return Err("Duplicate native parameter identity".into());}}
 }Ok(out)
}
// Missing and explicit null are kept distinct: removing a source item must not
// silently discard a locally edited item. Arrays (poses/profiles) are atomic.
fn merge(base:Option<&Value>,local:Option<&Value>,fresh:Option<&Value>,path:&str)->Result<Option<Value>,String>{
 if local==base{return Ok(fresh.cloned());}if fresh==base||local==fresh{return Ok(local.cloned());}
 if let (Some(Value::Object(b)),Some(Value::Object(l)),Some(Value::Object(n)))=(base,local,fresh){
  let keys:BTreeSet<_>=b.keys().chain(l.keys()).chain(n.keys()).collect();let mut result=serde_json::Map::new();
  for key in keys{if let Some(value)=merge(b.get(key),l.get(key),n.get(key),&format!("{path}/{key}"))?{result.insert(key.clone(),value);}}
  return Ok(Some(Value::Object(result)));
 }
 Err(format!("Update conflict at {path}: both TopSolid and VMill changed this value. Project retained; open the CAM separately to compare."))
}
fn normalized_state(p:&Value)->Result<Value,String>{
 let mut state=p["vmill_state"].clone();
 if let Some(configs)=state.get("axis_configs"){
  state["axis_configs"]=serde_json::to_value(indexed(configs,|r|string(&r["letter"]))?).map_err(|e|e.to_string())?;
 }Ok(state)
}
fn ensure_identity(old:&Value,fresh:&Value)->Result<(),String>{
 let id=old["cam_document_id"].as_str().filter(|s|!s.is_empty()).ok_or("Saved CAM has no native document identity")?;
 if fresh["schema"]!="vmill-cam/1"||fresh["cam_document_id"].as_str()!=Some(id){return Err("Update cancelled: the open TopSolid CAM/revision is different from this project. Use Open TopSolid CAM for another document.".into());}Ok(())
}
pub(super) fn refresh(current:&AppState,source:&str,fallback:&dyn CadProvider)->Result<(AppState,Report),String>{
 if source.len()>180_000_000{return Err("CAM transfer exceeds 180 MB".into());}
 let old=current.cam_package.as_ref().ok_or("Open a saved native CAM project before updating")?;
 let mut fresh:Value=serde_json::from_str(source).map_err(|e|e.to_string())?;ensure_identity(old,&fresh)?;
 let report_tools=delta(indexed(&old["tools"],tool_key)?,indexed(&fresh["tools"],tool_key)?);
 let report_operations=delta(indexed(&old["operations"],operation_key)?,indexed(&fresh["operations"],operation_key)?);
 let report_parameters=delta(parameters(old)?,parameters(&fresh)?);
 let report_geometry=delta(indexed(&old["assets"],|r|string(&r["id"]))?,indexed(&fresh["assets"],|r|string(&r["id"]))?);
 let provider=ReuseCad{assets:&current.assets,fallback,reused:Cell::new(0),imported:Cell::new(0)};
 let mut baseline_package=old.clone();baseline_package.as_object_mut().ok_or("Invalid saved CAM")?.remove("vmill_state");
 fresh.as_object_mut().ok_or("Invalid CAM update")?.remove("vmill_state");
 let mut baseline=AppState::default();native_cam::import_with(&mut baseline,&baseline_package.to_string(),&provider)?;
 // Added/reparented parts, local STEP replacements and connection edits need a
 // topology-aware merge. Refuse rather than dropping these local edits.
 if !current.cuts.is_empty()||!current.mate_points.is_empty()||!current.fixed_mates.is_empty()||current.machine().nodes.keys().ne(baseline.machine().nodes.keys())||current.machine().nodes.iter().any(|(id,n)|baseline.machine().nodes.get(id).is_none_or(|b|n.parent!=b.parent||n.axis!=b.axis))||current.assets.iter().any(|(id,a)|baseline.assets.get(id).is_none_or(|b|a.source.step!=b.source.step))||current.assets.len()!=baseline.assets.len(){
  return Err("Update cancelled: local assembly or STEP edits require manual comparison. Project retained; open the CAM separately.".into());
 }
 let mut next=AppState::default();native_cam::import_with(&mut next,&fresh.to_string(),&provider)?;
 // Library node names are generated inventory indices, not native occurrence
 // identities. Never transfer an edited library item to a different source.
 for(id,original)in &baseline.node_settings{if id.starts_with("cam-source-"){
  let edited=serde_json::to_value(current.node_settings.get(id)).ok()!=serde_json::to_value(Some(original)).ok()||current.machine().nodes.get(id).map(|n|n.mount)!=baseline.machine().nodes.get(id).map(|n|n.mount);
  if edited&&baseline.assets.get(id).map(|a|(&a.source.name,&a.source.step))!=next.assets.get(id).map(|a|(&a.source.name,&a.source.step)){return Err("Update conflict: an edited source-library item changed identity. Project retained.".into());}
 }}
 let imported=provider.imported.get();let reused=next.assets.values().filter(|a|current.assets.values().any(|old|old.source.step==a.source.step)).count();
 let base:Value=serde_json::from_str(&native_cam::export(&baseline)?).map_err(|e|e.to_string())?;
 let local:Value=serde_json::from_str(&native_cam::export(current)?).map_err(|e|e.to_string())?;
 let remote:Value=serde_json::from_str(&native_cam::export(&next)?).map_err(|e|e.to_string())?;
 let mut merged=merge(Some(&normalized_state(&base)?),Some(&normalized_state(&local)?),Some(&normalized_state(&remote)?),"project")?.ok_or("Merged state missing")?;
 let configs:Vec<Value>=merged["axis_configs"].as_object().ok_or("Merged axis configuration missing")?.values().cloned().collect();merged["axis_configs"]=json!(configs);
 let mut saved=remote;saved["vmill_state"]=merged;
 // Reuse newly built meshes during validation; a changed STEP is imported once.
 let validator=ReuseCad{assets:&next.assets,fallback,reused:Cell::new(0),imported:Cell::new(0)};
 let mut validated=AppState::default();native_cam::import_with(&mut validated,&saved.to_string(),&validator)?;
 Ok((validated,Report{tools:report_tools,operations:report_operations,parameters:report_parameters,geometry:report_geometry,reused_displays:reused,imported_displays:imported}))
}

#[cfg(test)]mod tests{
 use super::*;
 struct FakeCad{calls:Cell<usize>}
 impl CadProvider for FakeCad{fn import(&self,_:&Source)->Result<Display,String>{self.calls.set(self.calls.get()+1);Ok(Display{schema:1,provider:"test".into(),faces:vec![],feature_edges:vec![],edges:vec![],vertices:vec![],solid_count:1,warnings:vec![]})}}
 fn fixture()->Value{json!({"schema":"vmill-cam/1","cam_document_id":"cam","machine":{"schema":"vmill-native-mechanism/1","units":"mm","angles":"deg","machines":[{"name":"Machine","ground":"ground","groups":[{"key":"ground","name":"Ground","members":[]},{"key":"slide","name":"Slide","members":[{"key":"member","asset":"tool-a","transform":[1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1],"status":"native_read"}]}],"joints":[{"key":"j","name":"X","kind":"Prismatic","status":"native_read","groups":["ground","slide"],"direction":[1,0,0],"initial":10,"minimum":0,"maximum":100}]}]},"assets":[{"id":"tool-a","name":"tool.step","step":"old"}],"tools":[{"t":"1","cam_parameter_rows":[{"ParameterId":"p1","InvariantValue":"10"}]}],"operations":[{"native_point_usage":{"operation_element_id":"op1"},"f":"0.2"}],"native_setup":{"parts":[]},"evidence":{"assembled_scene":{"tools":[{}],"parts":[]}},"blockers":[]})}
 #[test]fn refresh_applies_new_inventory_params_and_reuses_all_unchanged_geometry(){
  let cad=FakeCad{calls:Cell::new(0)};let p=fixture();let mut s=AppState::default();native_cam::import_with(&mut s,&p.to_string(),&cad).unwrap();cad.calls.set(0);
  s.node_settings.get_mut("member").unwrap().color=Some("#aabbcc".into());s.machine_mut().jog("X",2.).unwrap();
  let mut fresh=p.clone();fresh["tools"][0]["cam_parameter_rows"][0]["InvariantValue"]=json!("20");fresh["tools"].as_array_mut().unwrap().push(json!({"t":"2"}));fresh["operations"][0]["f"]=json!("0.3");fresh["operations"].as_array_mut().unwrap().push(json!({"native_point_usage":{"operation_element_id":"op2"}}));
  let(next,report)=refresh(&s,&fresh.to_string(),&cad).unwrap();assert_eq!(cad.calls.get(),0);assert_eq!((report.tools.added,report.tools.changed,report.operations.added,report.operations.changed,report.parameters.changed),(1,1,1,1,1));assert_eq!(next.machine().axes["X"].position,12.);assert_eq!(next.node_settings["member"].color.as_deref(),Some("#aabbcc"));assert_eq!(s.cam_package.as_ref().unwrap()["operations"][0]["f"],"0.2");
 }
 #[test]fn changed_step_imports_once_and_local_conflicts_leave_project_intact(){
  let cad=FakeCad{calls:Cell::new(0)};let p=fixture();let mut s=AppState::default();native_cam::import_with(&mut s,&p.to_string(),&cad).unwrap();cad.calls.set(0);
  let mut fresh=p.clone();fresh["assets"][0]["step"]=json!("changed");let(next,report)=refresh(&s,&fresh.to_string(),&cad).unwrap();assert_eq!(cad.calls.get(),1);assert_eq!(report.geometry.changed,1);assert_eq!(next.assets["member"].source.step,"changed");
  s.node_settings.get_mut("slide").unwrap().label="My slide".into();let saved=native_cam::export(&s).unwrap();let mut fresh=p.clone();fresh["machine"]["machines"][0]["groups"][1]["name"]=json!("New native slide");assert!(refresh(&s,&fresh.to_string(),&cad).err().unwrap().contains("conflict"));assert_eq!(native_cam::export(&s).unwrap(),saved);
 }
 #[test]fn locally_replaced_step_and_removed_edited_nodes_are_not_silently_discarded(){
  let cad=FakeCad{calls:Cell::new(0)};let p=fixture();let mut s=AppState::default();native_cam::import_with(&mut s,&p.to_string(),&cad).unwrap();s.assets.get_mut("member").unwrap().source.step="local".into();assert!(refresh(&s,&p.to_string(),&cad).err().unwrap().contains("local assembly or STEP"));
  native_cam::import_with(&mut s,&p.to_string(),&cad).unwrap();s.node_settings.get_mut("slide").unwrap().label="mine".into();let mut fresh=p.clone();fresh["machine"]["machines"][0]["groups"].as_array_mut().unwrap().pop();fresh["machine"]["machines"][0]["joints"]=json!([]);assert!(refresh(&s,&fresh.to_string(),&cad).is_err());assert!(s.machine().nodes.contains_key("slide"));
 }
 #[test]fn edited_generated_library_node_cannot_transfer_to_another_source(){
  let cad=FakeCad{calls:Cell::new(0)};let mut p=fixture();p["machine"]["machines"][0]["groups"][1]["members"]=json!([]);let mut s=AppState::default();native_cam::import_with(&mut s,&p.to_string(),&cad).unwrap();s.node_settings.get_mut("cam-source-1").unwrap().color=Some("#aabbcc".into());let mut fresh=p.clone();fresh["assets"][0]["id"]=json!("other-source");fresh["assets"][0]["step"]=json!("different");assert!(refresh(&s,&fresh.to_string(),&cad).err().unwrap().contains("source-library item changed identity"));assert_eq!(s.node_settings["cam-source-1"].color.as_deref(),Some("#aabbcc"));
 }
 #[test]fn field_merge_preserves_local_color_and_new_native_label(){
  let b=json!({"color":null,"label":"old","body":null});let l=json!({"color":"#abcdef","label":"old","body":null});let n=json!({"color":null,"label":"new","body":null});
  assert_eq!(merge(Some(&b),Some(&l),Some(&n),"node").unwrap().unwrap(),json!({"color":"#abcdef","label":"new","body":null}));
 }
 #[test]fn conflicts_and_removed_locally_edited_values_are_rejected(){let b=json!(10);let l=json!(12);let n=json!(13);assert!(merge(Some(&b),Some(&l),Some(&n),"mount").is_err());assert!(merge(Some(&b),Some(&l),None,"mount").is_err());assert_eq!(merge(Some(&b),Some(&b),None,"mount").unwrap(),None);}
 #[test]fn unrelated_document_and_duplicate_identity_rejected(){let p=json!({"cam_document_id":"one"});assert!(ensure_identity(&p,&json!({"schema":"vmill-cam/1","cam_document_id":"two"})).is_err());assert!(indexed(&json!([{"id":"a"},{"id":"a"}]),|r|string(&r["id"])).is_err());}
 #[test]fn inventory_delta_tracks_added_removed_and_parameters(){let b=indexed(&json!([{"id":"a","value":1},{"id":"b"}]),|r|string(&r["id"])).unwrap();let n=indexed(&json!([{"id":"a","value":2},{"id":"c"}]),|r|string(&r["id"])).unwrap();let c=delta(b,n);assert_eq!((c.added,c.changed,c.removed),(1,1,1));}
 #[test]#[ignore="requires explicit saved CTX fixture, never calls TopSolid"]fn saved_ctx_refresh_reuses_cad_and_keeps_edits(){
  struct NoCad;impl CadProvider for NoCad{fn import(&self,_:&Source)->Result<Display,String>{Err("Unchanged geometry should not invoke CAD".into())}}
  let source=std::fs::read_to_string(std::env::var("VMILL_CURRENT_CAM_FIXTURE").unwrap()).unwrap();let mut state=AppState::default();native_cam::import(&mut state,&source).unwrap();
  let id=state.machine().nodes.keys().next().unwrap().clone();state.node_settings.get_mut(&id).unwrap().color=Some("#abcdef".into());state.machine_mut().jog("X",-1.).unwrap();
  let mut changed:Value=serde_json::from_str(&source).unwrap();changed["operations"][0]["f"]=json!("0.31");changed["tools"][0]["manufacturer"]=json!("updated supplier");
  let (next,report)=refresh(&state,&changed.to_string(),&NoCad).unwrap();assert_eq!(report.imported_displays,0);assert_eq!(report.reused_displays,next.assets.len());assert_eq!(report.tools.changed,1);assert_eq!(report.operations.changed,1);assert_eq!(next.node_settings[&id].color.as_deref(),Some("#abcdef"));assert_eq!(next.machine().axes["X"].position,state.machine().axes["X"].position);
  let saved=native_cam::export(&next).unwrap();let provider=ReuseCad{assets:&next.assets,fallback:&NoCad,reused:Cell::new(0),imported:Cell::new(0)};let mut reopened=AppState::default();native_cam::import_with(&mut reopened,&saved,&provider).unwrap();assert_eq!(reopened.node_settings[&id].color.as_deref(),Some("#abcdef"));assert_eq!(reopened.cam_package.as_ref().unwrap()["operations"][0]["f"],"0.31");
  assert_eq!(state.cam_package.as_ref().unwrap()["tools"][0]["manufacturer"],json!(""));
 }
}
