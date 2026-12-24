//! Explicit migration of the bundled vmill.project/0.6 browser format.
use std::collections::{BTreeMap,BTreeSet};
use serde_json::{Value,json};
use super::{state::AppState,contracts::axis_config};
fn triple(v:&Value)->Result<[f64;3],String>{let a=v.as_array().filter(|a|a.len()==3).ok_or("Legacy mount requires three coordinates")?;let mut p=[0.;3];for(i,v)in a.iter().enumerate(){p[i]=v.as_f64().filter(|x|x.is_finite()&&x.abs()<=100000.).ok_or("Invalid legacy mount coordinate")?;}Ok(p)}
pub(super) fn convert(data:&Value)->Result<String,String>{
    if data["format"]!="vmill.project/0.6"||data["schema"]!=1{return Err("Unsupported browser project version".into());}
    let machine=&data["machine"];
    if machine["units"]!="mm"||machine["version"]!=6{return Err("Browser project requires millimetres and machine version 6".into());}
    if data["meshAssets"].as_object().is_some_and(|m|!m.is_empty()){return Err("Browser meshAssets cannot be converted to STEP automatically; import the original STEP assets".into());}
    if data["modules"]["machine"].as_str().is_some_and(|s|s!="machine.lathe-slant45"){return Err("Unsupported legacy browser machine module".into());}
    let count=machine["turret"]["stationCount"].as_u64().filter(|n|(2..=32).contains(n)).ok_or("Invalid legacy station count")?;
    let station=machine["turret"]["activeStation"].as_u64().filter(|n|*n>=1&&*n<=count).ok_or("Invalid legacy active station")?;
    let components=machine["components"].as_array().filter(|v|!v.is_empty()&&v.len()<=500).ok_or("Legacy project requires 1..500 components")?;
    let aliases=BTreeMap::from([("base","base"),("headstock","headstock"),("spindle","spindle"),("chuck","chuck"),("saddle","saddle"),("cross","cross"),("turretBase","turret-support"),("turretFrame","turret-frame"),("turretDisk","turret"),("stock","workpiece")]);
    let mut ids=BTreeMap::new();let mut part=1;
    for c in components{let id=c["id"].as_str().filter(|s|!s.is_empty()).ok_or("Legacy component missing ID")?;let dest=aliases.get(id).map(|s|s.to_string()).unwrap_or_else(||{let id=format!("part-{part}");part+=1;id});if ids.insert(id.to_string(),dest).is_some(){return Err("Duplicate legacy component ID".into());}}
    for id in aliases.keys(){if !ids.contains_key(*id){return Err(format!("Legacy slant-bed project is missing component {id}"));}}
    let mut mounts=vec![];let mut assets=BTreeMap::new();let mut settings=BTreeMap::new();
    for c in components {
        let old=c["id"].as_str().unwrap();let id=&ids[old];
        let parent=match c["parent"].as_str(){Some(parent)=>Some(ids.get(parent).ok_or_else(||format!("Legacy component {old}: missing parent {parent}"))?.clone()),None if c["parent"].is_null()=>None,_=>return Err("Invalid legacy parent".into())};
        let mut position=triple(&c["pos"])?;let rotation=triple(&c["rot"])?;
        if !machine["objectOffsets"][old].is_null(){let offset=triple(&machine["objectOffsets"][old])?;for i in 0..3{position[i]+=offset[i];}}
        mounts.push(json!({"id":id,"parent":parent,"position":position,"rotation_deg":rotation}));
        if !c["geom"].is_null(){assets.insert(id.clone(),super::legacy_primitives::source(old,&c["geom"],&c["color"])?);}
        let label=c["name"].as_str().unwrap_or(old);settings.insert(id.clone(),json!({"label":label,"hidden":false,"locked":false}));
    }
    let preset=super::state::desktop_machine("lathe-turret",false)?;
    let mut configurations=vec![];let mut axes=vec![];
    if machine["axes"].as_object().map(|a|a.keys().cloned().collect::<BTreeSet<_>>())!=Some(["X".to_string(),"Z".to_string()].into_iter().collect()){return Err("Legacy browser adapter supports the original X/Z axis definitions only".into());}
    for name in ["X","Z"]{let old=&machine["axes"][name];let number=|key:&str|old[key].as_f64().filter(|v|v.is_finite()).ok_or_else(||format!("Legacy axis {name}: invalid {key}"));let mut config=axis_config(&preset,name);config.min=number("min")?;config.max=number("max")?;config.home=number("home")?;config.physical_per_program=number("scale")?;
        // Browser getPose applies X in saddle-local Y, not the stored world vector.
        config.unit=if name=="X"{[0.,1.,0.]}else{triple(&old["axis"])?};
        configurations.push(config);axes.push(json!({"letter":name,"position":number("value")?}));
    }
    let mut t=axis_config(&preset,"T");t.min=-360.0+360.0/count as f64;t.max=0.;t.home=0.;configurations.push(t);
    for s in machine["turret"]["stations"].as_array().into_iter().flatten(){let n=s["number"].as_u64().ok_or("Invalid station number")?;if n==0||n>count{return Err("Station outside legacy turret count".into());}settings.insert(format!("station-{n}"),json!({"label":format!("Station {n} · {}",s["type"].as_str().unwrap_or("empty")),"hidden":false,"locked":false}));}
    let layout=super::contracts::LayoutRecord::from(&preset.turret_layout);
    let result=json!({"schema":7,"profile":"lathe-turret","name":machine["name"],"industrial":false,"mounts":mounts,"axes":axes,"axis_configs":configurations,"turret_count":count,"turret_active":station,"assets":assets,"node_settings":settings,"turret_layout":layout});
    serde_json::to_string(&result).map_err(|e|e.to_string())
}
pub(super) fn import(state:&mut AppState,data:&Value)->Result<(),String>{let converted=convert(data)?;let mut next=AppState::new();super::project::import(&mut next,&converted)?;*state=next;Ok(())}

#[cfg(test)]mod tests{
    use super::*;use vmill_core::{Mat3,Vec3};
    fn fixture()->Value{serde_json::from_str(include_str!(concat!(env!("CARGO_MANIFEST_DIR"),"/../../../examples/lathe-project-v06.json"))).unwrap()}
    #[test]fn exact_bundled_791_line_file_opens_with_all_geometry_and_roundtrips(){let p=fixture();let mut s=AppState::new();import(&mut s,&p).unwrap();assert_eq!(s.assets.len(),p["machine"]["components"].as_array().unwrap().len());assert_eq!(s.machine().turret_station_count,8);assert_eq!(s.assets["turret"].display.provider,"legacy-browser-primitive");super::super::contracts::snapshot(&s).unwrap();let saved=super::super::project::export(&s).unwrap();let mut restored=AppState::new();super::super::project::import(&mut restored,&saved).unwrap();assert_eq!(restored.assets.len(),s.assets.len());assert_eq!(restored.machine().pose_of("turret").unwrap(),s.machine().pose_of("turret").unwrap());}
    #[test]fn offsets_diameter_and_saddle_rotation_follow_old_getpose(){let mut p=fixture();p["machine"]["axes"]["X"]["value"]=json!(20);p["machine"]["axes"]["Z"]["value"]=json!(10);p["machine"]["objectOffsets"]["base"]=json!([3,4,5]);let mut s=AppState::new();import(&mut s,&p).unwrap();let saddle=s.machine().pose_of("saddle").unwrap();assert!((saddle.origin-Vec3(133.,54.,126.)).len()<1e-8);let cross=s.machine().pose_of("cross").unwrap();let expected=saddle.origin+Mat3::euler_deg(45.,0.,0.).unwrap().apply(Vec3(0.,10.,45.));assert!((cross.origin-expected).len()<1e-8);}
    #[test]fn unsupported_geometry_and_bad_graph_leave_existing_machine_intact(){for corrupt in ["geometry","parent"]{let mut p=fixture();if corrupt=="geometry"{p["machine"]["components"][0]["geom"]["type"]=json!("mesh");}else{p["machine"]["components"][0]["parent"]=json!("missing");}let mut s=AppState::new();let before=super::super::project::export(&s).unwrap();assert!(import(&mut s,&p).is_err());assert_eq!(super::super::project::export(&s).unwrap(),before);}}
    #[test]fn all_component_world_poses_match_original_browser_engine(){let expected:Value=serde_json::from_str(include_str!(concat!(env!("CARGO_MANIFEST_DIR"),"/../../../qa/fixtures/legacy-browser-poses.json"))).unwrap();let mut p=fixture();p["machine"]["axes"]["X"]["value"]=expected["axes"]["X"].clone();p["machine"]["axes"]["Z"]["value"]=expected["axes"]["Z"].clone();p["machine"]["objectOffsets"]["base"]=expected["baseOffset"].clone();p["machine"]["turret"]["activeStation"]=expected["station"].clone();let mut s=AppState::new();import(&mut s,&p).unwrap();for(id,asset)in &s.assets{let old=asset.source.name.strip_suffix(".vmill-primitive.json").unwrap();let want=&expected["poses"][old];let pose=s.machine().pose_of(id).unwrap();for i in 0..3{assert!((super::super::contracts::vec(pose.origin)[i]-want["p"][i].as_f64().unwrap()).abs()<1e-8,"{old} position");for j in 0..3{assert!((pose.rotation.0[i][j]-want["r"][i][j].as_f64().unwrap()).abs()<1e-8,"{old} rotation");}}}}
}
