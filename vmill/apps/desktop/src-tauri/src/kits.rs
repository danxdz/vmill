//! Portable component kits, explicit file export/import; no hidden global state.
//! A kit is an assembly rooted at a part, holder or tool; native geometry and
//! persistent mates move with it. Import is transactional and non-destructive.
use std::collections::{BTreeMap,BTreeSet};
use serde::{Serialize,Deserialize};
use vmill_core::{Pose,Vec3,Mat3};
use vmill_machine::Node;
use super::{state::{AppState,NodeSettings},assembly::{self,MatePoint,FixedMate},cad::{Source,Asset,OcctProvider,CadProvider},tooling::Cut,contracts::{euler_deg,finite}};

#[derive(Clone,Serialize,Deserialize)]
struct KitNode {
    id:String, parent:Option<String>,position:[f64;3],rotation_deg:[f64;3],
    #[serde(default)] asset:Option<Source>,#[serde(default)] settings:NodeSettings,
    #[serde(default)] cut:Option<Cut>,
}
#[derive(Serialize,Deserialize)]
struct Kit { schema:u32,root:String,nodes:Vec<KitNode>,#[serde(default)] mate_points:Vec<MatePoint>,#[serde(default)] fixed_mates:Vec<FixedMate> }
fn exported_role(id:&str)->bool { ["part-","holder-","tool-"].iter().any(|prefix|id.strip_prefix(prefix).and_then(|s|s.parse::<u32>().ok()).is_some()) }
fn subtree(m:&vmill_machine::Machine,root:&str)->BTreeSet<String>{
    let mut out=BTreeSet::from([root.to_string()]);
    loop {let old=out.len();for n in m.nodes.values(){if n.parent.as_ref().is_some_and(|p|out.contains(p)){out.insert(n.id.clone());}}if old==out.len(){break;}}
    out
}
pub(super) fn export(s:&AppState,root:&str)->Result<String,String>{
    if !exported_role(root) || !s.machine().nodes.contains_key(root){return Err("Select a part, holder or tool to save as a component kit".into());}
    let ids=subtree(s.machine(),root);
    if ids.len()>100{return Err("Assembly is too large for a component kit".into());}
    if ids.iter().any(|id|!exported_role(id)){return Err("Component kit contains a machine joint or generated pocket".into());}
    let nodes=ids.iter().map(|id|{
        let n=&s.machine().nodes[id];
        KitNode{id:id.clone(),parent:if id==root{None}else{n.parent.clone()},position:[n.mount.origin.0,n.mount.origin.1,n.mount.origin.2],rotation_deg:euler_deg(n.mount.rotation),asset:s.assets.get(id).map(|a|a.source.clone()),settings:s.node_settings.get(id).cloned().unwrap_or_default(),cut:s.cuts.get(id).cloned()}
    }).collect();
    let points=s.mate_points.values().filter(|p|ids.contains(&p.node)).cloned().collect();
    let mates=s.fixed_mates.values().filter(|m|ids.contains(&m.child)&&ids.contains(&m.parent)).cloned().collect();
    serde_json::to_string_pretty(&Kit{schema:1,root:root.into(),nodes,mate_points:points,fixed_mates:mates}).map_err(|e|e.to_string())
}
fn next_part(m:&vmill_machine::Machine,used:&mut BTreeSet<String>)->Result<String,String>{
    for i in 1..=999 {let id=format!("part-{i}");if !m.nodes.contains_key(&id)&&used.insert(id.clone()){return Ok(id);}}
    Err("Component limit reached".into())
}
pub(super) fn import(s:&AppState,parent:&str,json:&str)->Result<AppState,String>{
    if json.len()>60_000_000{return Err("Component kit exceeds 60 MB".into());}
    let kit:Kit=serde_json::from_str(json).map_err(|e|e.to_string())?;
    if kit.schema!=1||kit.nodes.is_empty()||kit.nodes.len()>100||kit.mate_points.len()>400||kit.fixed_mates.len()>100{return Err("Unsupported or oversized component kit".into());}
    if !s.machine().nodes.contains_key(parent){return Err("Select an existing parent or pocket".into());}
    let mut next=s.clone();let mut machine=next.machine().clone();
    let count=kit.nodes.len();
    let originals: BTreeMap<String,KitNode>=kit.nodes.into_iter().map(|n|(n.id.clone(),n)).collect();
    if originals.len()!=count{return Err("Duplicate component IDs in kit".into());}
    if originals.len()==0 || originals.len()>100 || !originals.contains_key(&kit.root) || originals.values().any(|n|!exported_role(&n.id)) {return Err("Invalid component kit tree".into());}
    // A holder/tool kit retains its machining role only when inserted in a corresponding pocket/holder.
    let root_role=kit.root.split('-').next().unwrap_or("");
    let target_station=if root_role=="holder"{parent.strip_prefix("station-")}
        else if root_role=="tool"{parent.strip_prefix("holder-")}
        else{None};
    if root_role!="part" && target_station.is_none(){return Err("Select a pocket for a holder kit, or a holder for a tool kit".into());}
    let station=if let Some(i)=target_station{let n=i.parse::<u32>().map_err(|_|"Invalid station")?;if n==0||n>machine.turret_station_count{return Err("Invalid station".into())};Some(n)}else{None};
    let mut ids=BTreeMap::<String,String>::new();let mut reserved=BTreeSet::new();
    // Allocate the named holder/tool positions first; never overwrite an occupied pocket.
    for old in originals.keys(){
        let role=old.split('-').next().unwrap_or("");
        let new=match (role,station){
            ("holder",Some(n))=>format!("holder-{n}"),
            ("tool",Some(n))=>format!("tool-{n}"),
            _=>next_part(&machine,&mut reserved)?,
        };
        if machine.nodes.contains_key(&new)||!reserved.insert(new.clone()) && !new.starts_with("part-"){return Err(format!("Target component {new} already exists"));}
        ids.insert(old.clone(),new);
    }
    // Validate tree before any import to avoid silent child reassignment.
    for n in originals.values(){
        if n.id==kit.root {if n.parent.is_some(){return Err("Kit root must not have a parent".into());}}
        else if !n.parent.as_ref().is_some_and(|p|originals.contains_key(p)){return Err("Kit has missing parent".into());}
    }
    if machine.nodes.len()+ids.len()>1000{return Err("Machine component limit".into());}
    if originals.values().any(|n|n.settings.body.as_ref().is_some_and(|b|super::parametric::validate(b).is_err()) || n.settings.color.as_ref().is_some_and(|c|!super::state::valid_color(c)) || n.settings.label.len()>72 || n.settings.label.chars().any(char::is_control)){return Err("Invalid component label".into());}
    // Topological insertion: parents are installed before their descendants.
    let mut todo=originals;
    while !todo.is_empty(){
        let before=todo.len();
        let keys=todo.keys().cloned().collect::<Vec<_>>();
        for old in keys {
            let n=&todo[&old];
            let target_parent=if old==kit.root{parent.to_string()}else{ids[n.parent.as_ref().ok_or("Missing kit parent")?].clone()};
            if !machine.nodes.contains_key(&target_parent){continue;}
            finite(&n.position)?;finite(&n.rotation_deg)?;
            let id=ids[&old].clone();
            let pose=Pose{origin:Vec3(n.position[0],n.position[1],n.position[2]),rotation:Mat3::euler_deg(n.rotation_deg[0],n.rotation_deg[1],n.rotation_deg[2])?};
            machine.add_node(Node{id:id.clone(),parent:Some(target_parent),axis:None,geometry_uri:n.asset.as_ref().map(|a|a.name.clone()),mount:pose})?;
            if let Some(cut)=&n.cut{if id.starts_with("tool-"){next.cuts.insert(id.clone(),cut.clone());}}
            if n.settings.body.is_some() || n.settings.color.is_some() || !n.settings.label.is_empty() || n.settings.hidden || n.settings.locked{next.node_settings.insert(id.clone(),n.settings.clone());}
            if let Some(source)=&n.asset{
                let display=OcctProvider.import(source)?;
                next.assets.insert(id.clone(),Asset{source:source.clone(),display});
            }
            todo.remove(&old);
        }
        if before==todo.len(){return Err("Kit contains a cycle or unresolved parent".into());}
    }
    for mut p in kit.mate_points{
        let id=ids.get(&p.node).ok_or("Unknown kit connector owner")?.clone();p.node=id.clone();
        if next.mate_points.insert((id,p.id.clone()),p).is_some(){return Err("Duplicate kit mate point".into());}
    }
    for mut mate in kit.fixed_mates{
        mate.child=ids.get(&mate.child).ok_or("Unknown kit mate child")?.clone();
        mate.parent=ids.get(&mate.parent).ok_or("Unknown kit mate parent")?.clone();
        if next.fixed_mates.insert(mate.child.clone(),mate).is_some(){return Err("Duplicate kit mate".into());}
    }
    if next.assets.values().map(|v|v.source.step.len()).sum::<usize>()>60_000_000{return Err("Project CAD source limit is 60 MB".into());}
    machine.validate()?;assembly::check(&machine,&next.mate_points,&next.fixed_mates)?;
    next.machine=Some(machine);next.program.clear();Ok(next)
}
