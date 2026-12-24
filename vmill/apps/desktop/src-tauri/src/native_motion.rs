//! Check a native approach against the actual placed point and joint graph.
//! This is correspondence evidence, not permission to execute a complete path.
use serde_json::{json, Value};
use std::collections::{BTreeMap, BTreeSet};
fn rows<'a>(v: &'a Value, k: &str) -> impl Iterator<Item = &'a Value> {
    v[k].as_array().into_iter().flatten()
}
fn number(v: &Value) -> Option<f64> {
    v.as_f64().filter(|x| x.is_finite())
}
fn vec3(v: &Value) -> Option<[f64; 3]> {
    let a = v.as_array()?;
    if a.len() != 3 {
        return None;
    }
    Some([number(&a[0])?, number(&a[1])?, number(&a[2])?])
}
fn dot(a: [f64; 3], b: [f64; 3]) -> f64 {
    a.iter().zip(b).map(|(x, y)| x * y).sum()
}
fn error(a: [f64; 3], b: [f64; 3]) -> f64 {
    a.iter()
        .zip(b)
        .map(|(x, y)| (x - y).powi(2))
        .sum::<f64>()
        .sqrt()
}
fn frame(v: &Value) -> Option<([f64; 3], [[f64; 3]; 3])> {
    let origin = vec3(&v["origin_mm"])?;
    let basis = [vec3(&v["x"])?, vec3(&v["y"])?, vec3(&v["z"])?];
    for i in 0..3 {
        for j in 0..3 {
            if (dot(basis[i], basis[j]) - if i == j { 1. } else { 0. }).abs() > 1e-6 {
                return None;
            }
        }
    }
    let [x, y, z] = basis;
    let cross = [
        x[1] * y[2] - x[2] * y[1],
        x[2] * y[0] - x[0] * y[2],
        x[0] * y[1] - x[1] * y[0],
    ];
    if dot(cross, z) < 1. - 1e-6 {
        return None;
    }
    Some((origin, basis))
}
// Match the same directed tree traversal used by the native machine importer.
fn tree(machine: &Value) -> Option<BTreeMap<String, (String, Value, f64)>> {
    let ground = machine["ground"].as_str()?;
    let mut seen = BTreeSet::from([ground.to_string()]);
    let mut parents = BTreeMap::new();
    let mut pending: Vec<Value> = rows(machine, "joints").cloned().collect();
    while !pending.is_empty() {
        let before = pending.len();
        let mut deferred = vec![];
        for j in pending {
            let a = j["groups"][0].as_str()?;
            let b = j["groups"][1].as_str()?;
            let first = seen.contains(a);
            let second = seen.contains(b);
            if first && second {
                return None;
            }
            if !first && !second {
                deferred.push(j);
                continue;
            }
            if j["status"] != "native_read" {
                return None;
            }
            let (parent, child, sign) = if first { (a, b, 1.) } else { (b, a, -1.) };
            parents.insert(child.to_string(), (parent.to_string(), j.clone(), sign));
            seen.insert(child.to_string());
        }
        if deferred.len() == before {
            return None;
        }
        pending = deferred;
    }
    Some(parents)
}
fn chain<'a>(
    tree: &'a BTreeMap<String, (String, Value, f64)>,
    group: &str,
    ground: &str,
) -> Option<Vec<(&'a Value, f64)>> {
    let mut group = group;
    let mut path = vec![];
    let mut seen = BTreeSet::new();
    while group != ground {
        if !seen.insert(group) {
            return None;
        }
        let (parent, joint, sign) = tree.get(group)?;
        path.push((joint, *sign));
        group = parent;
    }
    Some(path)
}
fn approach(
    p: &Value,
    frames: &Value,
    operation: &Value,
    machine: &Value,
    tree: &BTreeMap<String, (String, Value, f64)>,
) -> Result<Value, String> {
    let revision = p["cam_document_id"]
        .as_str()
        .ok_or("Missing CAM revision")?;
    let nc = operation["nc_operation_key"]
        .as_str()
        .ok_or("Missing native NC identity")?;
    let links: Vec<_> = rows(frames, "operations")
        .filter(|o| o["nc_key"] == nc)
        .collect();
    if links.len() != 1 {
        return Err("Native operation association is missing or ambiguous".into());
    }
    let link = links[0];
    let setups: Vec<_> = rows(frames, "wcs")
        .filter(|w| w["key"] == link["wcs"])
        .collect();
    if setups.len() != 1 {
        return Err("Native WCS association is missing or ambiguous".into());
    }
    let origins: Vec<_> = rows(frames, "origins")
        .filter(|o| o["key"] == setups[0]["origin"] && o["part"] == link["part"])
        .collect();
    if origins.len() != 1 {
        return Err("Native part origin is missing or ambiguous".into());
    }
    let origin = origins[0];
    let (offset, basis) = frame(&origin["frame"]).ok_or("Invalid native origin frame")?;
    let ops: Vec<_> = rows(p, "operations")
        .filter(|o| {
            o["native_point_usage"]["operation_element_id"]
                .as_str()
                .is_some_and(|id| format!("{revision}#{id}") == nc)
        })
        .collect();
    if ops.len() != 1 {
        return Err("Driven point operation association is ambiguous".into());
    }
    let usage = &ops[0]["native_point_usage"];
    if usage["complete"] != true || usage["document_id"] != revision {
        return Err("Driven point evidence is incomplete or stale".into());
    }
    let points: Vec<_> = rows(usage, "points").collect();
    if points.len() != 1 {
        return Err("Exactly one active point is required for this check".into());
    }
    let geometry = &points[0]["geometry"];
    if geometry["status"] != "native_geometry_checked"
        || geometry["cam_document_id"] != revision
        || geometry["tool_key"] != link["tool"]
        || geometry["point_key"] != points[0]["key"]
        || geometry["units"] != "mm"
    {
        return Err("Placed active-point geometry is unresolved".into());
    }
    let point = vec3(&geometry["cam_xyz_mm"]).ok_or("Invalid placed active point")?;
    let groups: Vec<_> = rows(&p["evidence"]["assembled_scene"], "tools")
        .filter(|t| t["tool_key"] == link["tool"])
        .collect();
    if groups.len() != 1 {
        return Err("Exact native mounted tool group is required".into());
    }
    let ground = machine["ground"].as_str().ok_or("Missing native ground")?;
    let tool_chain = chain(
        tree,
        groups[0]["group"].as_str().ok_or("Missing tool group")?,
        ground,
    )
    .ok_or("Disconnected tool group")?;
    let part_chain = chain(
        tree,
        origin["group"].as_str().ok_or("Missing origin group")?,
        ground,
    )
    .ok_or("Disconnected origin group")?;
    let prismatic: Vec<_> = tool_chain
        .iter()
        .filter(|(j, _)| j["kind"] == "Prismatic")
        .collect();
    if prismatic.len() != 2 {
        return Err("This check requires a two-slide tool chain".into());
    }
    let mut bindings = vec![];
    for (label, index) in [("X", 0), ("Z", 2)] {
        let axes: Vec<_> = rows(&p["trajectories"], "native_axes")
            .filter(|a| a["description"] == label && a["kind"] == "Prismatic")
            .collect();
        if axes.len() != 1 {
            return Err("Native frame-coordinate axis is ambiguous".into());
        }
        let axis = axes[0];
        let candidates: Vec<_> = prismatic
            .iter()
            .filter(|(j, s)| {
                vec3(&j["direction"]).is_some_and(|v| error(v.map(|x| x * s), basis[index]) < 1e-6)
            })
            .collect();
        if candidates.len() != 1 {
            return Err("No unique positively aligned slide in native tool chain".into());
        }
        let (joint, sign) = **candidates[0];
        if part_chain.iter().any(|(j, _)| j["key"] == joint["key"]) {
            return Err("Slide also moves the native part origin".into());
        }
        let name = axis["name"].as_str().ok_or("Missing native CL axis name")?;
        let id = axis["id"].as_u64().ok_or("Missing native CL axis ID")?;
        bindings.push((
            axis,
            joint,
            sign,
            index,
            format!("{name}@{id}"),
            format!("{name}_FRAME@{id}"),
        ));
    }
    let mut scalars = BTreeMap::<String, f64>::new();
    let mut coordinates = BTreeMap::<usize, f64>::new();
    for (record, row) in rows(operation, "records").enumerate() {
        for axis in rows(&p["trajectories"], "native_axes") {
            let name = format!("{}@{}", axis["name"].as_str().unwrap_or(""), axis["id"]);
            if let Some(value) = row.get(&name) {
                if let Some(value) = number(value) {
                    scalars.insert(name, value);
                } else {
                    scalars.remove(&name);
                }
            }
        }
        for (_, _, _, index, _, field) in &bindings {
            if let Some(value) = row.get(field) {
                if let Some(value) = number(value) {
                    coordinates.insert(*index, value * 1000.);
                } else {
                    coordinates.remove(index);
                }
            }
        }
        if coordinates.len() != 2 {
            continue;
        }
        // The initial placed point is usable only with both rotary branches unchanged.
        let rotary_axes: Vec<_> = rows(&p["trajectories"], "native_axes")
            .filter(|a| a["kind"] == "Revolute")
            .collect();
        let rotary_joints: BTreeSet<_> = tool_chain
            .iter()
            .chain(part_chain.iter())
            .filter(|(j, _)| j["kind"] == "Revolute")
            .filter_map(|(j, _)| j["key"].as_str())
            .collect();
        let rotary_ok = rotary_axes.len() == rotary_joints.len()
            && rotary_axes.iter().all(|a| {
                scalars
                    .get(&format!("{}@{}", a["name"].as_str().unwrap_or(""), a["id"]))
                    .is_some_and(|v| v.abs() < 1e-8)
            });
        if !rotary_ok
            || tool_chain.iter().chain(part_chain.iter()).any(|(j, _)| {
                j["kind"] == "Revolute" && number(&j["initial"]).is_none_or(|v| v.abs() > 1e-8)
            })
        {
            continue;
        }
        let mut actual = point;
        let mut desired = offset;
        let mut targets = vec![];
        let mut valid = true;
        for (axis, joint, sign, index, field, _) in &bindings {
            let Some(value) = scalars.get(field).copied().map(|v| v * 1000.) else {
                valid = false;
                break;
            };
            let (Some(initial), Some(min), Some(max), Some(direction)) = (
                number(&joint["initial"]),
                number(&joint["minimum"]),
                number(&joint["maximum"]),
                vec3(&joint["direction"]),
            ) else {
                valid = false;
                break;
            };
            if value < min - 1e-6 || value > max + 1e-6 {
                valid = false;
                break;
            }
            for k in 0..3 {
                actual[k] += direction[k] * sign * (value - initial);
                desired[k] += basis[*index][k] * coordinates[index];
            }
            targets.push(json!({"native_axis_key":axis["key"],"joint_key":joint["key"],"joint_name":joint["name"],"value_mm":value,"frame_value_mm":coordinates[index]}));
        }
        if !valid {
            continue;
        }
        let residual = error(actual, desired);
        if residual <= 0.001 {
            return Ok(
                json!({"status":"approach_checked","nc_operation_key":nc,"record":record,"point_key":points[0]["key"],"origin_key":origin["key"],"candidate_joint_targets":targets,"placed_point_mm":actual,"native_frame_point_mm":desired,"residual_mm":residual,"tolerance_mm":0.001,"scope":"one unindexed approach endpoint; not an entire operation","playback_ready":false}),
            );
        }
    }
    Err("No approach endpoint passes native point/frame/slide correspondence".into())
}
pub(super) fn analyze(p: &Value) -> Value {
    let frames = &p["trajectories"]["motion_frames"];
    if frames.is_null() {
        return json!({"status":"capture_required","checked_approaches":0,"operations":[],"playback_ready":false});
    }
    let valid = p["cam_document_id"].as_str().is_some_and(|s| !s.is_empty())
        && frames["schema"] == "vmill-native-motion-frames/1"
        && frames["cam_document_id"] == p["cam_document_id"]
        && p["trajectories"]["cam_document_id"] == p["cam_document_id"]
        && frames["source_state_preserved"] == true
        && frames["errors"].as_array().is_some_and(Vec::is_empty)
        && p["trajectories"]["units"]["distance"] == "m"
        && p["trajectories"]["units"]["angle"] == "rad"
        && p["machine"]["units"] == "mm";
    if !valid {
        return json!({"status":"unverified_source","checked_approaches":0,"operations":[],"playback_ready":false});
    }
    let machines: Vec<_> = rows(&p["machine"], "machines").collect();
    if machines.len() != 1 {
        return json!({"status":"unverified_mechanism","checked_approaches":0,"operations":[],"playback_ready":false});
    }
    let Some(tree) = tree(machines[0]) else {
        return json!({"status":"unverified_mechanism","checked_approaches":0,"operations":[],"playback_ready":false});
    };
    let operations:Vec<_>=rows(&p["trajectories"],"operations").map(|o|approach(p,frames,o,machines[0],&tree).unwrap_or_else(|reason|json!({"nc_operation_key":o["nc_operation_key"],"status":"unresolved","reason":reason,"playback_ready":false}))).collect();
    let checked = operations
        .iter()
        .filter(|o| o["status"] == "approach_checked")
        .count();
    json!({"schema":"vmill-native-approach-check/1","checked_approaches":checked,"operations":operations,"full_axis_binding_validated":false,"playback_ready":false})
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]#[ignore="requires explicit saved CAM and output path; no TopSolid calls"]
    fn write_path_scene_fixture(){
      use super::super::{native_cam,cad::{CadProvider,Source,Display},state::AppState};
      struct Geometry;impl CadProvider for Geometry{fn import(&self,_:&Source)->Result<Display,String>{Ok(Display{schema:1,provider:"fixture".into(),faces:vec![],feature_edges:vec![],edges:vec![],vertices:vec![],solid_count:1,warnings:vec![]})}}
      let p:Value=serde_json::from_str(&std::fs::read_to_string(std::env::var("VMILL_CURRENT_CAM_FIXTURE").unwrap()).unwrap()).unwrap();let mut state=AppState::default();native_cam::import_with(&mut state,&p.to_string(),&Geometry).unwrap();
      let n=&p["trajectories"]["native_apt"];
      let data=json!({"cam_document_id":p["cam_document_id"],"operations":p["operations"],"trajectories":{"motion_frames":p["trajectories"]["motion_frames"],"native_apt":{"cam_document_id":n["cam_document_id"],"source_state_preserved":n["source_state_preserved"],"status":n["status"],"exporter":n["exporter"]}},"apt_mapping":super::super::native_apt::analyze(&p),"native_motion":analyze(&p)});
      let output=json!({"machine":super::super::contracts::snapshot(&state).unwrap(),"data":data});std::fs::write(std::env::var("VMILL_PATH_SCENE_FIXTURE_OUTPUT").unwrap(),serde_json::to_string(&output).unwrap()).unwrap();
    }
    fn fixture() -> Value {
        serde_json::from_str(include_str!(
            "../../../../qa/native-motion-op10-fixture.json"
        ))
        .unwrap()
    }
    #[test]
    fn real_drill_approach_matches_native_point_and_joint_geometry() {
        let r = analyze(&fixture());
        assert_eq!(r["checked_approaches"], 1);
        let op = r["operations"]
            .as_array()
            .unwrap()
            .iter()
            .find(|o| o["status"] == "approach_checked")
            .unwrap();
        assert!(op["residual_mm"].as_f64().unwrap() < 1e-6);
        let targets = &op["candidate_joint_targets"];
        assert!((targets[0]["value_mm"].as_f64().unwrap() - 155.).abs() < 1e-6);
        assert!((targets[1]["value_mm"].as_f64().unwrap() - 370.25).abs() < 1e-6);
        assert_eq!(r["playback_ready"], false);
    }
    #[test]
    fn stale_missing_or_shifted_frames_do_not_validate() {
        let mut p = fixture();
        p["trajectories"]["motion_frames"]["cam_document_id"] = json!("other");
        assert_eq!(analyze(&p)["checked_approaches"], 0);
        let mut p = fixture();
        p["trajectories"]["motion_frames"]["origins"][0]["frame"]["origin_mm"][2] = json!(196.25);
        assert_eq!(analyze(&p)["checked_approaches"], 0);
        let mut p = fixture();
        p["trajectories"]["motion_frames"] = Value::Null;
        assert_eq!(analyze(&p)["status"], "capture_required");
    }
    #[test]
    fn active_point_and_axis_geometry_are_required() {
        let mut p = fixture();
        p["operations"][2]["native_point_usage"]["points"][0]["geometry"] = Value::Null;
        assert_eq!(analyze(&p)["checked_approaches"], 0);
        let mut p = fixture();
        p["machine"]["machines"][0]["joints"][1]["direction"] = json!([-1., 0., 0.]);
        assert_eq!(analyze(&p)["checked_approaches"], 0);
    }
    #[test]
    fn missing_rotary_state_and_out_of_travel_targets_do_not_validate() {
        let mut p = fixture();
        p["trajectories"]["native_axes"]
            .as_array_mut()
            .unwrap()
            .retain(|a| a["kind"] != "Revolute");
        assert_eq!(analyze(&p)["checked_approaches"], 0);
        let mut p = fixture();
        p["machine"]["machines"][0]["joints"][1]["minimum"] = json!(160.);
        assert_eq!(analyze(&p)["checked_approaches"], 0);
    }
    #[test]
    fn separately_exported_native_drill_apt_matches_the_checked_approach() {
        let p = fixture();
        let apt = &p["trajectories"]["native_apt"];
        assert_eq!(apt["operation_keys"].as_array().unwrap().len(), 1);
        assert_eq!(
            apt["operation_keys"][0],
            p["trajectories"]["operations"][2]["operation_key"]
        );
        let r = analyze(&p);
        let checked = r["operations"]
            .as_array()
            .unwrap()
            .iter()
            .find(|o| o["status"] == "approach_checked")
            .unwrap();
        let origin =
            vec3(&p["trajectories"]["motion_frames"]["origins"][0]["frame"]["origin_mm"]).unwrap();
        let actual = vec3(&checked["placed_point_mm"]).unwrap();
        let apt = super::super::native_apt::analyze(&p);
        assert_eq!(apt["source_verified"], true);
        assert!(apt["files"][0]["events"]
            .as_array()
            .unwrap()
            .iter()
            .filter(|e| e["kind"] == "position")
            .any(
                |e| vec3(&e["detail"]["to"]["part_position"]).is_some_and(|point| error(
                    std::array::from_fn(|i| point[i] + origin[i]),
                    actual
                ) < 0.001)
            ));
    }
}
