//! Native CAM transfer. No controller assumptions or inferred tool mounts.
use std::collections::{BTreeMap,BTreeSet};
use serde::{Deserialize,Serialize};
use serde_json::{Value,json};
use vmill_core::{Mat3,Pose,Vec3};
use vmill_machine::{Machine,Node,Axis,JointType};
use super::{state::{AppState,NodeSettings},cad::{Source,Asset,CadProvider,OcctProvider}};

#[derive(Deserialize)] struct Evidence {schema:String,units:String,angles:String,machines:Vec<NativeMachine>}
#[derive(Deserialize)] struct NativeMachine {name:String,ground:String,groups:Vec<Group>,joints:Vec<Joint>,#[serde(default)] errors:Vec<String>}
#[derive(Deserialize)] struct Group {key:String,name:String,members:Vec<Member>}
#[derive(Deserialize)] struct Member {key:String,#[serde(default)] asset:String,transform:Option<[f64;16]>,status:String}
#[derive(Deserialize)] struct Joint {key:String,name:String,kind:String,status:String,groups:Vec<String>,direction:Option<[f64;3]>,pivot_mm:Option<[f64;3]>,initial:Option<f64>,minimum:Option<f64>,maximum:Option<f64>}
#[derive(Deserialize)] struct Geometry {id:String,name:String,step:String,#[serde(default)]label:String}
#[derive(Serialize)] pub(super) struct Summary {apt_playback_ready:bool,cam:String,tools:usize,operations:usize,assets:usize,blockers:Vec<String>,simulation_ready:bool}
fn rows(v:&Value,key:&str)->usize{v.get(key).and_then(Value::as_array).map_or(0,Vec::len)}
pub(super) fn summary(s:&AppState)->Option<Summary>{s.cam_package.as_ref().map(|p|Summary{apt_playback_ready:super::recovered_controller::native_ready(s),cam:p["cam"].as_str().unwrap_or("TopSolid CAM").into(),tools:rows(p,"tools"),operations:rows(p,"operations"),assets:rows(p,"assets"),blockers:p["blockers"].as_array().into_iter().flatten().filter_map(|x|x.as_str().map(str::to_owned)).collect(),simulation_ready:false})}
fn label(s:&str)->String{s.chars().filter(|c|!c.is_control()).take(72).collect()}
fn inverse(p:Pose)->Pose{let a=p.rotation.0;let r=Mat3([[a[0][0],a[1][0],a[2][0]],[a[0][1],a[1][1],a[2][1]],[a[0][2],a[1][2],a[2][2]]]);Pose{rotation:r,origin:r.apply(p.origin)*-1.}}
fn pose(a:[f64;16])->Result<Pose,String>{
    if !a.iter().all(|v|v.is_finite())||a[12..]!=[0.,0.,0.,1.]{return Err("Invalid native occurrence matrix".into());}
    let r=[[a[0],a[1],a[2]],[a[4],a[5],a[6]],[a[8],a[9],a[10]]];
    for i in 0..3{for j in 0..3{let dot:f64=(0..3).map(|k|r[i][k]*r[j][k]).sum();if (dot-if i==j{1.}else{0.}).abs()>1e-6{return Err("Native occurrence matrix is not a rigid rotation".into());}}}
    let det=r[0][0]*(r[1][1]*r[2][2]-r[1][2]*r[2][1])-r[0][1]*(r[1][0]*r[2][2]-r[1][2]*r[2][0])+r[0][2]*(r[1][0]*r[2][1]-r[1][1]*r[2][0]);
    if (det-1.).abs()>1e-6{return Err("Native occurrence matrix contains a reflection".into());}
    Ok(Pose{origin:Vec3(a[3],a[7],a[11]),rotation:Mat3(r)})
}
fn node(id:String,parent:Option<String>,mount:Pose,axis:Option<String>)->Node{Node{id,parent,mount,axis,geometry_uri:None}}

fn mechanism(e:Evidence)->Result<(Machine,BTreeMap<String,NodeSettings>,BTreeMap<String,String>,Vec<String>),String>{
    if e.schema!="vmill-native-mechanism/1"||e.units!="mm"||e.angles!="deg"{return Err("Unsupported native machine units/schema".into());}
    if e.machines.len()!=1{return Err("CAM transfer must contain exactly one native machine".into());}
    let n=e.machines.into_iter().next().ok_or("Missing native machine")?;
    if n.groups.is_empty()||n.groups.len()>500||n.joints.len()>500{return Err("Invalid native mechanism size".into());}
    if !n.errors.is_empty(){return Err(format!("Native mechanism extraction incomplete: {}",n.errors.join("; ")));}
    let mut m=Machine{name:n.name,..Machine::default()};
    let mut settings=BTreeMap::new();let mut geometry=BTreeMap::new();let mut warnings=Vec::new();
    let keys:BTreeSet<_>=n.groups.iter().map(|g|g.key.clone()).collect();
    if keys.len()!=n.groups.len()||!keys.contains(&n.ground){return Err("Duplicate groups or missing native ground".into());}
    let joint_keys:BTreeSet<_>=n.joints.iter().map(|j|&j.key).collect();
    if joint_keys.len()!=n.joints.len(){return Err("Duplicate native joint identity".into());}
    for j in &n.joints{if j.status!="native_read"||!matches!(j.kind.as_str(),"Rigid"|"Prismatic"|"Revolute")||j.groups.len()!=2||j.groups[0]==j.groups[1]||j.groups.iter().any(|g|!keys.contains(g)){return Err(format!("Unsupported or incomplete native joint {}",j.name));}}
    m.add_node(node(n.ground.clone(),None,Pose::ID,None))?;
    let mut seen=BTreeSet::from([n.ground.clone()]);let mut pending:Vec<_>=n.joints.iter().collect();
    while !pending.is_empty(){
        let before=pending.len();let mut deferred=Vec::new();
        for j in pending{
            let first=seen.contains(&j.groups[0]);let second=seen.contains(&j.groups[1]);
            if first&&second{return Err("Native mechanism contains a closed loop; constrained solver required".into());}
            if !first&&!second{deferred.push(j);continue;}
            let (parent,child,sign)=if first{(&j.groups[0],&j.groups[1],1.)}else{(&j.groups[1],&j.groups[0],-1.)};
            let mut mount=Pose::ID;let mut axis=None;
            if j.kind!="Rigid"{
                let id=if !j.name.is_empty()&&!m.axes.contains_key(&j.name){j.name.clone()}else{j.key.clone()};
                let v=j.direction.ok_or("Native joint direction missing")?;
                let unit=(Vec3(v[0],v[1],v[2])*sign).normalized()?;
                let home=j.initial.ok_or("Native joint initial value missing")?;
                let min=j.minimum.ok_or("Native joint minimum missing")?;let max=j.maximum.ok_or("Native joint maximum missing")?;
                let joint=if j.kind=="Prismatic"{mount=Pose::translated(unit*(-home));JointType::Linear{unit,physical_per_program:1.}}
                else{let p=j.pivot_mm.ok_or("Native rotary pivot missing")?;let pivot=Vec3(p[0],p[1],p[2]);let r=Mat3::axis_angle(unit,home.to_radians())?;mount=inverse(Pose{rotation:r,origin:pivot-r.apply(pivot)});m.rotary_pivots.insert(id.clone(),pivot);JointType::Rotary{unit}};
                // Native source geometry is in the initial document pose. Cancel the
                // initial joint offset so importing never applies the home twice.
                m.add_axis(Axis{letter:id.clone(),min,max,home,position:home,joint})?;axis=Some(id);
            }
            m.add_node(node(child.clone(),Some(parent.clone()),mount,axis))?;seen.insert(child.clone());
        }
        if deferred.len()==before{return Err("Native mechanism is disconnected from ground".into());}pending=deferred;
    }
    if seen!=keys{return Err("Rigid groups are disconnected from native ground".into());}
    for g in n.groups{
        settings.insert(g.key.clone(),NodeSettings{pocket_offset:None,body:None,color:None,label:label(&g.name),locked:true,hidden:false});
        for member in g.members{
            if member.asset.is_empty(){if member.status!="non_geometry"{warnings.push(format!("Geometry unavailable: {}",member.key));}continue;}
            let p=pose(member.transform.ok_or("Native member transform missing")?)?;
            m.add_node(node(member.key.clone(),Some(g.key.clone()),p,None))?;
            settings.insert(member.key.clone(),NodeSettings{pocket_offset:None,body:None,color:None,label:label(&member.asset),locked:true,hidden:false});geometry.insert(member.key,member.asset);
        }
    }
    m.validate()?;Ok((m,settings,geometry,warnings))
}
pub(super) fn playback_mechanism(p:&Value)->Result<Machine,String>{let evidence:Evidence=serde_json::from_value(p["machine"].clone()).map_err(|e|e.to_string())?;Ok(mechanism(evidence)?.0)}
pub(super) fn import(s:&mut AppState,source:&str)->Result<(),String>{import_with(s,source,&OcctProvider)}
pub(super) fn import_with(s:&mut AppState,source:&str,provider:&dyn CadProvider)->Result<(),String>{
    if source.len()>180_000_000{return Err("CAM transfer exceeds 180 MB".into());}
    let mut package:Value=serde_json::from_str(source).map_err(|e|e.to_string())?;
    if package["schema"]!="vmill-cam/1"{return Err("Unsupported CAM transfer schema".into());}
    let evidence:Evidence=serde_json::from_value(package["machine"].clone()).map_err(|e|format!("Native machine: {e}"))?;
    let (mut m,mut settings,bindings,mut warnings)=mechanism(evidence)?;
    let records:Vec<Geometry>=serde_json::from_value(package["assets"].clone()).map_err(|e|e.to_string())?;
    if records.len()>1000||records.iter().map(|g|g.step.len()).sum::<usize>()>150_000_000{return Err("CAM geometry source limit exceeded".into());}
    let mut names:BTreeMap<String,String>=package["geometry"].as_array().into_iter().flatten().filter_map(|g|Some((g["id"].as_str()?.to_owned(),g["label"].as_str()?.to_owned()))).collect();
    for record in &records{if !record.label.is_empty(){names.entry(record.id.clone()).or_insert_with(||record.label.clone());}}
    let mut sources=BTreeMap::new();
    for g in records{if g.id.is_empty()||sources.insert(g.id.clone(),Source{name:g.name,step:g.step}).is_some(){return Err("Duplicate/empty CAM asset identity".into());}}
    let mut asset_nodes:BTreeMap<String,Vec<String>>=BTreeMap::new();let mut displays=BTreeMap::new();let mut assets=BTreeMap::new();let mut used=BTreeSet::new();
    for (node_id,asset_id) in bindings{
        let src=sources.get(&asset_id).ok_or_else(||format!("Native member references missing asset {asset_id}"))?;
        if !displays.contains_key(&asset_id){displays.insert(asset_id.clone(),provider.import(src)?);}
        m.nodes.get_mut(&node_id).ok_or("Missing member")?.geometry_uri=Some(src.name.clone());
        asset_nodes.entry(asset_id.clone()).or_default().push(node_id.clone());
        if let Some(name)=names.get(&asset_id){if let Some(setting)=settings.get_mut(&node_id){setting.label=label(name);}}
        assets.insert(node_id,Asset{source:src.clone(),display:displays[&asset_id].clone()});used.insert(asset_id);
    }
    // Milling CAMs keep every tool in the magazine. Prepare a hidden copy at its proven
    // place in the spindle; playback shows the one in use.
    if super::native_milling::applies(&package){match super::native_milling::spindle_tools(&package,&m){
        Ok(tools)=>for t in tools{
            let mut n=node(t.node.clone(),Some(t.parent),t.mount,None);n.geometry_uri=m.nodes[&t.source].geometry_uri.clone();m.add_node(n)?;
            let mut setting=settings[&t.source].clone();setting.hidden=true;settings.insert(t.node.clone(),setting);
            assets.insert(t.node.clone(),assets[&t.source].clone());
            for ids in asset_nodes.values_mut(){if ids.contains(&t.source){ids.push(t.node.clone());}}
        },
        Err(e)=>warnings.push(format!("Milling path cannot be played: {e}")),
    }}
    // Keep unbound tool/setup geometry in a hidden source library. It has no
    // inferred physical attachment and cannot accidentally appear at machine zero.
    let library="cam-source-library".to_string();m.add_node(node(library.clone(),None,Pose::ID,None))?;
    settings.insert(library.clone(),NodeSettings{pocket_offset:None,body:None,color:None,label:"CAM sources — mounting pending".into(),hidden:true,locked:true});
    for (i,(id,src)) in sources.iter().filter(|(id,_)|!used.contains(*id)).enumerate(){
        let key=format!("cam-source-{}",i+1);m.add_node(node(key.clone(),Some(library.clone()),Pose::ID,None))?;
        m.nodes.get_mut(&key).unwrap().geometry_uri=Some(src.name.clone());
        settings.insert(key.clone(),NodeSettings{pocket_offset:None,body:None,color:None,label:label(names.get(id).map(String::as_str).unwrap_or(id)),hidden:false,locked:true});
        asset_nodes.entry(id.clone()).or_default().push(key.clone());
        assets.insert(key,Asset{source:src.clone(),display:provider.import(src)?});
    }
    warnings.push("Native initial pose and jog direction need comparison with TopSolid".into());
    let assembled=&package["evidence"]["assembled_scene"];
    if rows(assembled,"tools")!=rows(&package,"tools")||rows(assembled,"parts")!=rows(&package["native_setup"],"parts"){
        warnings.push("Some tool/holder or part attachments remain unresolved".into());
    }
    if let Some(saved)=package.get("vmill_state"){
        if let Some(configs)=saved.get("axis_configs"){
         let configs:Vec<super::contracts::AxisConfig>=serde_json::from_value(configs.clone()).map_err(|e|e.to_string())?;
         for c in &configs{let a=m.axes.get_mut(&c.letter).ok_or("Unknown saved native axis")?;a.min=c.min;a.max=c.max;a.home=c.home;}
         // Set positions first so edited travel limits validate at the saved pose.
         if let Some(positions)=saved["axes"].as_object(){for(id,v)in positions{m.set_axis(id,v.as_f64().ok_or("Invalid axis position")?)?;}}
         for c in &configs{super::contracts::apply_axis_config(&mut m,c)?;}
        }
        if let Some(positions)=saved["axes"].as_object(){for (id,value) in positions{m.set_axis(id,value.as_f64().ok_or("Invalid saved native axis value")?)?;}}
        if let Some(value)=saved.get("settings"){let info:BTreeMap<String,NodeSettings>=serde_json::from_value(value.clone()).map_err(|e|e.to_string())?;super::parametric::sync(&mut m,&info)?;}
        if let Some(mounts)=saved["mounts"].as_object(){for(id,value)in mounts{let a:[f64;16]=serde_json::from_value(value.clone()).map_err(|e|e.to_string())?;m.nodes.get_mut(id).ok_or("Unknown saved native member")?.mount=pose(a)?;}}
        if let Some(value)=saved.get("settings"){let info:BTreeMap<String,NodeSettings>=serde_json::from_value(value.clone()).map_err(|e|e.to_string())?;for(id,v)in info{if v.color.as_ref().is_some_and(|c|!super::state::valid_color(c))||!m.nodes.contains_key(&id)||v.label.chars().any(char::is_control)||v.label.chars().count()>72{return Err("Invalid saved native settings".into());}settings.insert(id,v);}}
    }
    m.validate()?;
    let mut blockers:Vec<String>=package["blockers"].as_array().into_iter().flatten().filter_map(|v|v.as_str().map(str::to_owned)).collect();blockers.extend(warnings);blockers.sort();blockers.dedup();
    package["asset_nodes"]=json!(asset_nodes);
    package["blockers"]=json!(blockers);package["simulation_ready"]=json!(false);
    *s=AppState{machine:Some(m),profile:"native-cam".into(),node_settings:settings,assets,cam_package:Some(package),..AppState::default()};Ok(())
}
pub(super) fn export(s:&AppState)->Result<String,String>{
    let mut p=s.cam_package.clone().ok_or("Native package missing")?;let m=s.machine();
    let axes:BTreeMap<_,_>=m.axes.iter().map(|(id,a)|(id.clone(),a.position)).collect();
    let mounts:BTreeMap<_,_>=m.nodes.iter().map(|(id,n)|{let r=n.mount.rotation.0;let t=n.mount.origin;(id.clone(),[r[0][0],r[0][1],r[0][2],t.0,r[1][0],r[1][1],r[1][2],t.1,r[2][0],r[2][1],r[2][2],t.2,0.,0.,0.,1.])}).collect();
    let configs:Vec<_>=m.axes.keys().map(|id|super::contracts::axis_config(m,id)).collect();
    p["vmill_state"]=json!({"axis_configs":configs,"axes":axes,"mounts":mounts,"settings":s.node_settings});
    serde_json::to_string(&p).map_err(|e|e.to_string())
}

#[cfg(test)] mod tests{
    use super::*;
    struct NoCad;
    impl CadProvider for NoCad{fn import(&self,_:&Source)->Result<super::super::cad::Display,String>{Err("Unexpected CAD import".into())}}
    fn package()->Value{json!({"schema":"vmill-cam/1","cam":"native test","cam_document_id":"cam-revision","machine":{"schema":"vmill-native-mechanism/1","units":"mm","angles":"deg","machines":[{"name":"Machine","ground":"ground","groups":[{"key":"ground","name":"Ground","members":[]},{"key":"slide","name":"Slide","members":[]}],"joints":[{"key":"joint","name":"X1","kind":"Prismatic","status":"native_read","groups":["ground","slide"],"direction":[1,0,0],"initial":246,"minimum":0,"maximum":400}]}]},"assets":[],"tools":[{"reference":"native-ref","manufacturer":"Maker","native_stickout":59.17}],"operations":[{"native_point_usage":{"name":"Point pilote 18 Bout"}}],"evidence":{"fixture":"native-id"},"blockers":[]})}

    #[test]fn parametric_native_body_pockets_and_axis_configuration_roundtrip(){
     let mut s=AppState::default();import_with(&mut s,&package().to_string(),&NoCad).unwrap();
     let body=super::super::parametric::Body{pocket_origin:None,constraints:vec![],profile:vec![],kind:"turret".into(),size:[200.,200.,60.],center:[10.,20.,30.],rotation_deg:[0.,90.,0.],count:10,layout:(&s.machine().turret_layout).into()};s.node_settings.get_mut("slide").unwrap().body=Some(body);
     let settings=s.node_settings.clone();super::super::parametric::sync(s.machine_mut(),&settings).unwrap();let id="parametric-pocket:slide:10";assert!(s.machine().nodes.contains_key(id));
     let mut c=super::super::contracts::axis_config(s.machine(),"X1");c.max=500.;super::super::contracts::apply_axis_config(s.machine_mut(),&c).unwrap();s.machine_mut().set_axis("X1",450.).unwrap();let before=s.machine().pose_of(id).unwrap();
     let text=export(&s).unwrap();let mut next=AppState::default();import_with(&mut next,&text,&NoCad).unwrap();assert_eq!(next.machine().axes["X1"].max,500.);assert_eq!(next.machine().pose_of(id).unwrap(),before);assert_eq!(next.node_settings["slide"].body.as_ref().unwrap().count,10);
     let mut invalid:Value=serde_json::from_str(&text).unwrap();invalid["vmill_state"]["settings"]["slide"]["body"]["count"]=json!(0);assert!(import_with(&mut next,&invalid.to_string(),&NoCad).is_err());assert_eq!(next.machine().pose_of(id).unwrap(),before);
    }
    #[test]fn setup_and_stock_identities_and_asset_node_lookup_survive_reopen(){
        struct DummyCad;impl CadProvider for DummyCad{fn import(&self,_:&Source)->Result<super::super::cad::Display,String>{Ok(super::super::cad::Display{schema:1,provider:"fixture".into(),faces:vec![],feature_edges:vec![],edges:vec![],vertices:vec![],solid_count:1,warnings:vec![]})}}
        let mut p=package();let id="a-very-long-native-design-reference-identity-that-exceeds-the-renderer-label-length-limit";
        p["assets"]=json!([{"id":id,"name":"part.step","step":"fixture","group":"FinishedParts","label":"Part 1"}]);
        p["geometry"]=json!([{"id":id,"finished_part_evidence":{"part_key":"native-part-1"}}]);p["native_setup"]=json!({"parts":[{"native_key":"native-part-1","result_stock":{"source_document_id":"stock-doc"}}]});
        let mut s=AppState::default();import_with(&mut s,&p.to_string(),&DummyCad).unwrap();let pack=s.cam_package.as_ref().unwrap();let node=pack["asset_nodes"][id][0].as_str().unwrap();assert!(s.assets.contains_key(node));assert!(s.machine().nodes.contains_key(node));assert_eq!(s.node_settings[node].label,"Part 1");
        let node=node.to_string();s.node_settings.get_mut(&node).unwrap().color=Some("#abcdef".into());let saved=export(&s).unwrap();let mut reopened=AppState::default();import_with(&mut reopened,&saved,&DummyCad).unwrap();assert_eq!(reopened.node_settings[&node].color.as_deref(),Some("#abcdef"));let next=reopened.cam_package.unwrap();assert_eq!(next["geometry"],p["geometry"]);assert_eq!(next["native_setup"],p["native_setup"]);assert!(next["asset_nodes"][id][0].is_string());
    }

    #[test]#[ignore="requires explicit current CAM export; never calls TopSolid"]fn live_current_cam_readonly_import(){
        let path=std::env::var("VMILL_CURRENT_CAM_FIXTURE").expect("current package path");let source=std::fs::read_to_string(path).unwrap();let mut state=AppState::default();import(&mut state,&source).unwrap();
        super::super::contracts::snapshot(&state).unwrap();let package=state.cam_package.as_ref().unwrap();let saved:Value=serde_json::from_str(&export(&state).unwrap()).unwrap();assert_eq!(saved["native_setup"],package["native_setup"]);assert_eq!(saved["geometry"],package["geometry"]);assert!(!state.machine().nodes.is_empty());
        let mut reopened=AppState::default();import(&mut reopened,&serde_json::to_string(&saved).unwrap()).unwrap();
        let resaved:Value=serde_json::from_str(&export(&reopened).unwrap()).unwrap();
        for key in ["assets","tools","operations","native_setup","geometry","trajectories","mounting","cam_document_id","vmill_state"]{assert_eq!(resaved[key],saved[key],"Save/reopen changed {key}");}
        assert_eq!(reopened.machine().nodes.len(),state.machine().nodes.len());
        println!("CURRENT_CAM_IMPORT {}",json!({"cam":package["cam"],"axes":state.machine().axes.len(),"nodes":state.machine().nodes.len(),"rendered_assets":state.assets.len(),"tools":rows(package,"tools"),"operations":rows(package,"operations"),"parts":package["native_setup"]["parts"].as_array().map(|p|p.len()),"result_stock":package["evidence"]["Workshop-result-stock.json"],"stock_status":package["native_setup"]["parts"][0]["result_stock"]["geometry_status"],"blockers":package["blockers"]}));
    }
    #[test]#[ignore="requires explicit assembled CAM fixture; never calls TopSolid"]fn assembled_cam_tools_follow_turret_and_part_follows_spindle(){
        let source=std::fs::read_to_string(std::env::var("VMILL_CURRENT_CAM_FIXTURE").unwrap()).unwrap();let mut s=AppState::default();import(&mut s,&source).unwrap();
        let p=s.cam_package.as_ref().unwrap();let report=&p["evidence"]["assembled_scene"];
        let tool_assets:Vec<String>=report["tools"].as_array().unwrap().iter().map(|t|t["asset"].as_str().unwrap().into()).collect();assert_eq!(tool_assets.len(),6);
        assert_eq!(report["suppressed_assemblies"].as_array().unwrap().len(),3);
        let tools:Vec<String>=tool_assets.iter().map(|id|p["asset_nodes"][id][0].as_str().unwrap().into()).collect();
        let part=p["asset_nodes"][report["parts"][0]["asset"].as_str().unwrap()][0].as_str().unwrap().to_string();
        let before:Vec<_>=tools.iter().map(|id|s.machine().pose_of(id).unwrap()).collect();let part_before=s.machine().pose_of(&part).unwrap();
        s.machine_mut().jog("X",-10.).unwrap();
        for (i,id) in tools.iter().enumerate(){assert!((s.machine().pose_of(id).unwrap().origin-before[i].origin).len()>9.999);}
        assert_eq!(s.machine().pose_of(&part).unwrap(),part_before);
        let prior:Vec<_>=tools.iter().map(|id|s.machine().pose_of(id).unwrap()).collect();s.machine_mut().jog("Pivot 1",10.).unwrap();
        for (i,id) in tools.iter().enumerate(){assert_ne!(s.machine().pose_of(id).unwrap().rotation,prior[i].rotation);}
        assert_eq!(s.machine().pose_of(&part).unwrap(),part_before);
        let tool_before=s.machine().pose_of(&tools[0]).unwrap();s.machine_mut().jog("Drehen 2",10.).unwrap();
        assert_ne!(s.machine().pose_of(&part).unwrap().rotation,part_before.rotation);assert_eq!(s.machine().pose_of(&tools[0]).unwrap(),tool_before);
        let saved=export(&s).unwrap();let mut reopened=AppState::default();import(&mut reopened,&saved).unwrap();assert_eq!(reopened.machine().pose_of(&part).unwrap(),s.machine().pose_of(&part).unwrap());
        println!("ASSEMBLED_CAM_MOTION verified: 6 tools follow X and turret; part follows spindle; source assemblies suppressed; save/reopen preserved");
    }
    #[test]fn occurrence_matrix_rejects_scale_shear_and_reflection(){
        let valid=[0.,-1.,0.,12.,1.,0.,0.,24.,0.,0.,1.,36.,0.,0.,0.,1.];assert!(pose(valid).is_ok());
        let mut bad=valid;bad[1]=-2.;assert!(pose(bad).is_err());
        let mut bad=valid;bad[0]=0.2;assert!(pose(bad).is_err());
        let mut bad=valid;bad[10]=-1.;assert!(pose(bad).is_err());
        let mut bad=valid;bad[3]=f64::NAN;assert!(pose(bad).is_err());
    }
    #[test]fn native_home_is_not_applied_twice(){let mut s=AppState::default();import_with(&mut s,&package().to_string(),&NoCad).unwrap();assert!(s.machine().pose_of("slide").unwrap().origin.len()<1e-8);s.machine_mut().jog("X1",10.).unwrap();assert!((s.machine().pose_of("slide").unwrap().origin-Vec3(10.,0.,0.)).len()<1e-8);}
    #[test]fn native_reverse_edge_changes_motion_sign(){let mut p=package();p["machine"]["machines"][0]["joints"][0]["groups"]=json!(["slide","ground"]);let mut s=AppState::default();import_with(&mut s,&p.to_string(),&NoCad).unwrap();s.machine_mut().jog("X1",10.).unwrap();assert!((s.machine().pose_of("slide").unwrap().origin-Vec3(-10.,0.,0.)).len()<1e-8);}
    #[test]fn native_rejects_closed_loop_without_mutating(){let mut p=package();let j=p["machine"]["machines"][0]["joints"][0].clone();let mut j2=j.clone();j2["key"]=json!("other");p["machine"]["machines"][0]["joints"]=json!([j,j2]);let mut s=AppState::new();let old=s.machine().name.clone();assert!(import_with(&mut s,&p.to_string(),&NoCad).unwrap_err().contains("closed loop"));assert_eq!(s.machine().name,old);assert!(s.cam_package.is_none());}
    #[test]fn native_roundtrip_retains_refs_points_evidence_and_jog(){let p=package();let mut s=AppState::default();import_with(&mut s,&p.to_string(),&NoCad).unwrap();s.machine_mut().jog("X1",10.).unwrap();let saved=export(&s).unwrap();let mut reopened=AppState::default();import_with(&mut reopened,&saved,&NoCad).unwrap();assert_eq!(reopened.machine().axes["X1"].position,256.);let r=reopened.cam_package.unwrap();for key in ["tools","operations","evidence","cam_document_id"]{assert_eq!(r[key],p[key]);}assert_eq!(r["simulation_ready"],false);}
    #[test]fn native_rejects_wrong_units_and_missing_geometry(){let mut s=AppState::default();let mut p=package();p["machine"]["units"]=json!("m");assert!(import_with(&mut s,&p.to_string(),&NoCad).is_err());let mut p=package();p["machine"]["machines"][0]["groups"][0]["members"]=json!([{"key":"part","asset":"missing","transform":[1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1],"status":"native_occurrence_read"}]);assert!(import_with(&mut s,&p.to_string(),&NoCad).unwrap_err().contains("missing asset"));assert!(s.machine.is_none());}
    #[test] #[ignore="requires explicit VMILL_NATIVE_CAM_FIXTURE and existing portable CAD runtime"]
    fn live_native_cam_package(){let path=std::env::var("VMILL_NATIVE_CAM_FIXTURE").expect("fixture path");let source=std::fs::read_to_string(path).unwrap();let mut state=AppState::default();import(&mut state,&source).unwrap();assert_eq!(state.profile,"native-cam");assert_eq!(state.machine().axes.len(),9);assert_eq!(state.assets.len(),16);assert_eq!(state.machine().nodes.len(),28);super::super::contracts::snapshot(&state).unwrap();let initial=state.machine().pose_of("19_59d27e7f-b5c8-4871-abdf-4207bf3622b8&65537_80698_31_0#320").unwrap();assert!(initial.origin.len()<1e-6);state.machine_mut().jog("X1",1.).unwrap();assert!((state.machine().pose_of("19_59d27e7f-b5c8-4871-abdf-4207bf3622b8&65537_80698_31_0#320").unwrap().origin-initial.origin).len()>0.99);let text=export(&state).unwrap();let mut restored=AppState::default();import(&mut restored,&text).unwrap();assert_eq!(restored.machine().axes["X1"].position,247.);}
    #[test] #[ignore="requires explicit VMILL_NATIVE_CAM_FIXTURE with the complete CAM export"]
    fn live_full_cam_transfer(){let source=std::fs::read_to_string(std::env::var("VMILL_NATIVE_CAM_FIXTURE").unwrap()).unwrap();let mut state=AppState::default();import(&mut state,&source).unwrap();assert_eq!(state.machine().axes.len(),9);assert_eq!(state.assets.len(),25);assert_eq!(state.machine().nodes.len(),37);let p=state.cam_package.as_ref().unwrap();assert_eq!(rows(p,"tools"),4);assert_eq!(rows(p,"operations"),4);assert_eq!(p["nc"]["controller"],"VirtualNC");assert_eq!(p["nc"]["status"],"no_posted_nc");for tool in p["tools"].as_array().unwrap(){assert!(!tool["name"].as_str().unwrap().contains("error"));}for op in p["operations"].as_array().unwrap(){assert_eq!(op["native_point_usage"]["complete"],true);assert_eq!(op["native_point_usage"]["points"].as_array().unwrap().len(),1);}super::super::contracts::snapshot(&state).unwrap();let saved=export(&state).unwrap();let mut restored=AppState::default();import(&mut restored,&saved).unwrap();assert!(restored.cam_package.as_ref().unwrap()["tools"]==p["tools"],"Native tools changed during save/reopen");assert!(restored.cam_package.as_ref().unwrap()["operations"]==p["operations"],"Native operations changed during save/reopen");assert!(restored.cam_package.as_ref().unwrap()["evidence"]==p["evidence"],"Native evidence changed during save/reopen");assert!(restored.cam_package.as_ref().unwrap()["trajectories"]==p["trajectories"],"Native CL records changed during save/reopen");assert!(!summary(&restored).unwrap().simulation_ready);}
}
