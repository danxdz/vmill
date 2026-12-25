//! Playback of stored TopSolid milling toolpaths: three linear axes with indexed
//! table rotations (3+2). Simultaneous rotary cutting and drilling cycles are refused.
//!
//! A stored ToolPath record holds the tool point in its working frame. Link records
//! also hold the machine axis positions TopSolid computed for the same point. Those
//! pairs prove the axis binding, the axis directions, the rotary pivots and the
//! spindle reference before anything moves. A CAM that fails the proof stays still.
use super::native_playback::Plan;
use serde::Serialize;
use serde_json::Value;
use std::collections::{BTreeMap, BTreeSet};
use vmill_controller::{Frame, FrameChannel, Report};
use vmill_core::{Mat3, Pose, Vec3};
use vmill_machine::{JointType, Machine};

/// Largest accepted difference between a computed and a stored position (mm).
const TOLERANCE_MM: f64 = 0.01;
const ROTARY_DEG_S: f64 = 90.;
const CHORD_MM: f64 = 0.002;
const MAX_FRAMES: usize = 200_000;
/// Stored ToolPath events without motion of their own.
const PASSIVE: [i64; 17] = [2, 3, 4, 5, 6, 7, 8, 10, 11, 12, 16, 17, 18, 19, 21, 24, 47];
const TOOL_CHANGE: i64 = 13;
const FRAME_CHANGE: i64 = 14;
const PATH_END: i64 = 9;
const STATE: i64 = 1;
/// Machine links, start states and path ends carry explicit axis positions.
const MACHINE_STATE: [i64; 7] = [STATE, PATH_END, TOOL_CHANGE, 35, 39, 41, 43];
/// 30 link line, 46 arc, 48 profile end, 50 helix, 54 profile line.
const PATH: [i64; 5] = [30, 46, 48, 50, 54];

type State = BTreeMap<String, Value>;

fn rows<'a>(v: &'a Value, k: &str) -> impl Iterator<Item = &'a Value> {
    v[k].as_array().into_iter().flatten()
}
fn num(v: &Value) -> Option<f64> {
    v.as_f64().filter(|v| v.is_finite())
}
fn get(s: &State, k: &str) -> Option<f64> {
    s.get(k).and_then(num)
}
fn text<'a>(s: &'a State, k: &str) -> &'a str {
    s.get(k).and_then(Value::as_str).unwrap_or("")
}
fn triple(s: &State, keys: [&str; 3], scale: f64) -> Option<Vec3> {
    Some(Vec3(get(s, keys[0])? * scale, get(s, keys[1])? * scale, get(s, keys[2])? * scale))
}
fn goto(s: &State) -> Option<Vec3> {
    triple(s, ["GOTO_X", "GOTO_Y", "GOTO_Z"], 1000.)
}
fn shift(s: &State) -> Vec3 {
    triple(s, ["TOOLSHIFT_X", "TOOLSHIFT_Y", "TOOLSHIFT_Z"], 1000.).unwrap_or(Vec3::ZERO)
}
fn transpose(m: Mat3) -> Mat3 {
    let a = m.0;
    Mat3([[a[0][0], a[1][0], a[2][0]], [a[0][1], a[1][1], a[2][1]], [a[0][2], a[1][2], a[2][2]]])
}
fn inverse(p: Pose) -> Pose {
    let r = transpose(p.rotation);
    Pose { rotation: r, origin: r.apply(p.origin) * -1. }
}
fn same_pose(a: Pose, b: Pose) -> bool {
    let turned = a.rotation.0.iter().flatten().zip(b.rotation.0.iter().flatten()).any(|(a, b)| (a - b).abs() > 1e-6);
    !turned && (a.origin - b.origin).len() <= TOLERANCE_MM
}
fn one<T>(items: impl Iterator<Item = T>, what: &str) -> Result<T, String> {
    let mut all: Vec<T> = items.collect();
    if all.len() != 1 {
        return Err(format!("{what} is missing or ambiguous"));
    }
    Ok(all.remove(0))
}

/// Milling machines export no mill-turn APT and have three linear path axes.
pub(super) fn applies(p: &Value) -> bool {
    let has = |d: &str| rows(&p["trajectories"], "native_axes").any(|a| a["description"].as_str().map(|s| s.trim_end_matches('\'')) == Some(d));
    p["trajectories"]["native_apt"]["status"] != "exported" && has("X") && has("Y") && has("Z") && !has("Tourelle")
}

struct Bound {
    /// Native column, for example `Axe B@482`.
    field: String,
    /// VMill axis name.
    joint: String,
    letter: String,
    sign: f64,
}
struct Mapping {
    linear: Vec<Bound>,
    rotary: Vec<Bound>,
    spindle_group: String,
    part_group: String,
    /// Tool gauge point on the spindle, in the native document pose.
    gauge: Vec3,
    frames: BTreeMap<String, Pose>,
}
struct Pair {
    operation: usize,
    frame: String,
    point: Vec3,
    axis: Vec3,
    shift: Vec3,
    linear: Vec<f64>,
    rotary: Vec<f64>,
}

fn axis_field(a: &Value) -> Result<String, String> {
    Ok(format!("{}@{}", a["name"].as_str().ok_or("Missing native axis name")?, a["id"].as_u64().ok_or("Missing native axis id")?))
}
fn letter(a: &Value) -> String {
    a["description"].as_str().unwrap_or("").trim().trim_end_matches('\'').to_string()
}
fn ancestors(m: &Machine, id: &str) -> BTreeSet<String> {
    let mut out = BTreeSet::new();
    let mut next = Some(id.to_string());
    while let Some(id) = next {
        next = m.nodes.get(&id).and_then(|n| n.parent.clone());
        if !out.insert(id) {
            break;
        }
    }
    out
}
fn unit(letter: &str) -> Option<Vec3> {
    match letter {
        "X" | "A" => Some(Vec3(1., 0., 0.)),
        "Y" | "B" => Some(Vec3(0., 1., 0.)),
        "Z" | "C" => Some(Vec3(0., 0., 1.)),
        _ => None,
    }
}
/// Tool operations in program order; an environment activation has no tool.
fn operations(p: &Value) -> Result<Vec<&Value>, String> {
    let all: Vec<_> = rows(&p["trajectories"], "operations").filter(|o| o["tool_key"].as_str().is_some_and(|k| !k.is_empty())).collect();
    if all.is_empty() {
        return Err("No milling operation in this CAM".into());
    }
    if all.iter().any(|o| o["complete"] != true || rows(o, "errors").next().is_some()) {
        return Err("Native trajectory capture is incomplete".into());
    }
    Ok(all)
}
fn bind(p: &Value, m: &Machine) -> Result<Mapping, String> {
    let part = one(rows(&p["evidence"]["assembled_scene"], "parts"), "")
        .map_err(|_| "The finished part is not placed on the machine. Export the CAM again with the current Tools Manager")?;
    let part_group = part["group"].as_str().ok_or("Missing part group")?.to_string();
    let branch = ancestors(m, &part_group);
    let child = |axis: &str| m.nodes.values().find(|n| n.axis.as_deref() == Some(axis)).map(|n| n.id.clone());
    // The native spindle is named by the path itself.
    let mut spindles = BTreeSet::new();
    for o in operations(p)? {
        for r in rows(o, "records") {
            if let Some(s) = r["SPINDLE_AXIS"].as_str().filter(|s| s.contains('@')) {
                spindles.insert(s.to_string());
            }
        }
    }
    let spindle_field = one(spindles.into_iter(), "Native spindle axis")?;
    let spindle = one(
        m.axes.iter().filter(|(k, a)| matches!(a.joint, JointType::Rotary { .. }) && child(k).is_some_and(|n| !branch.contains(&n))).map(|(k, _)| k.clone()),
        "Spindle joint (rotating heads are not supported yet)",
    )?;
    let JointType::Rotary { unit: spindle_axis } = m.axes[&spindle].joint else { unreachable!() };
    if spindle_axis.0.abs() + spindle_axis.1.abs() > 1e-9 {
        return Err("Only vertical spindles are supported yet".into());
    }
    let (mut linear, mut rotary) = (vec![], vec![]);
    for a in rows(&p["trajectories"], "native_axes") {
        let field = axis_field(a)?;
        if field == spindle_field {
            continue;
        }
        let letter = letter(a);
        let direction = unit(&letter).ok_or_else(|| format!("Unsupported native axis {letter}"))?;
        let turning = a["kind"] == "Revolute";
        let joint = one(
            m.axes.iter().filter(|(k, v)| match v.joint {
                JointType::Linear { unit, physical_per_program } => !turning && physical_per_program == 1. && (unit.dot(direction).abs() - 1.).abs() < 1e-9,
                JointType::Rotary { unit } => turning && **k != spindle && (unit.dot(direction).abs() - 1.).abs() < 1e-9 && child(k).is_some_and(|n| branch.contains(&n)),
            }),
            &format!("Machine joint for native axis {letter}"),
        )?;
        let bound = Bound { field, joint: joint.0.clone(), letter, sign: 1. };
        if turning { rotary.push(bound) } else { linear.push(bound) }
    }
    linear.sort_by(|a, b| a.letter.cmp(&b.letter));
    if linear.iter().map(|b| b.letter.as_str()).collect::<Vec<_>>() != ["X", "Y", "Z"] {
        return Err("Milling playback needs one X, one Y and one Z axis".into());
    }
    let spindle_group = child(&spindle).ok_or("Spindle joint moves no component")?;
    Ok(Mapping { linear, rotary, spindle_group, part_group, gauge: m.pivot(&spindle), frames: BTreeMap::new() })
}
impl Mapping {
    fn values(&self, axes: &[Bound], s: &State, scale: f64) -> Option<Vec<f64>> {
        axes.iter().map(|a| get(s, &a.field).map(|v| v * scale)).collect()
    }
    /// Joint targets from native values (mm, degrees).
    fn targets(&self, linear: &[f64], rotary: &[f64]) -> Vec<(String, f64)> {
        self.linear.iter().zip(linear).chain(self.rotary.iter().zip(rotary)).map(|(a, v)| (a.joint.clone(), a.sign * v)).collect()
    }
    fn place(&self, m: &mut Machine, linear: &[f64], rotary: &[f64]) -> Result<(Pose, Pose), String> {
        for (k, v) in self.targets(linear, rotary) {
            let v = within(m, &k, v);
            m.set_axis(&k, v)?;
        }
        Ok((m.pose_of(&self.spindle_group)?, m.pose_of(&self.part_group)?))
    }
}
/// Absorb rounding at a travel limit, nothing more.
fn within(m: &Machine, axis: &str, v: f64) -> f64 {
    let a = &m.axes[axis];
    if v >= a.min - 0.001 && v <= a.max + 0.001 { v.clamp(a.min, a.max) } else { v }
}
fn pairs(map: &Mapping, ops: &[&Value]) -> Vec<Pair> {
    let mut out = vec![];
    for (operation, o) in ops.iter().enumerate() {
        let mut s = State::new();
        for r in rows(o, "records") {
            apply(&mut s, r);
            let event = r["EVENT"].as_i64();
            let explicit = map.linear.iter().any(|a| num(&r[&a.field]).is_some());
            if event == Some(TOOL_CHANGE) || !(explicit || event.is_some_and(|e| MACHINE_STATE.contains(&e))) {
                continue;
            }
            let (Some(point), Some(axis), Some(linear), Some(rotary)) =
                (goto(&s), triple(&s, ["TOOL_VX", "TOOL_VY", "TOOL_VZ"], 1.), map.values(&map.linear, &s, 1000.), map.values(&map.rotary, &s, 180. / std::f64::consts::PI))
            else {
                continue;
            };
            out.push(Pair { operation, frame: text(&s, "FRAME_NAME").into(), point, axis, shift: shift(&s), linear, rotary });
        }
    }
    out
}
fn apply(s: &mut State, r: &Value) {
    for (k, v) in r.as_object().into_iter().flatten() {
        s.insert(k.clone(), v.clone());
    }
}
/// Working frames that satisfy every stored pair, or None for wrong directions.
fn frames(map: &Mapping, m: &Machine, pairs: &[Pair]) -> Option<BTreeMap<String, Pose>> {
    let mut machine = m.clone();
    let mut out = BTreeMap::<String, Pose>::new();
    let mut placed = vec![];
    for q in pairs {
        let (spindle, part) = map.place(&mut machine, &q.linear, &q.rotary).ok()?;
        let back = inverse(part);
        let tip = back.transform(spindle.transform(map.gauge - q.shift));
        // While cutting, the frame axes are the machine axes.
        if q.axis.2 > 1. - 1e-9 && !out.contains_key(&q.frame) {
            out.insert(q.frame.clone(), Pose { rotation: back.rotation, origin: tip - back.rotation.apply(q.point) });
        }
        placed.push((tip, back.rotation.apply(Vec3(0., 0., 1.))));
    }
    for (q, (tip, up)) in pairs.iter().zip(placed) {
        if let Some(f) = out.get(&q.frame) {
            if (f.transform(q.point) - tip).len() > TOLERANCE_MM || (f.rotation.apply(q.axis) - up).len() > 1e-6 {
                return None;
            }
        }
    }
    Some(out)
}
fn verify(p: &Value, m: &Machine) -> Result<Mapping, String> {
    let t = &p["trajectories"];
    let revision = p["cam_document_id"].as_str().filter(|s| !s.is_empty()).ok_or("Missing native CAM revision")?;
    if t["cam_document_id"] != revision || t["units"]["distance"] != "m" || t["units"]["angle"] != "rad" || t["motion_frames"]["cam_document_id"] != revision || t["motion_frames"]["source_state_preserved"] != true {
        return Err("Native toolpath source, revision or units are not verified".into());
    }
    let mut map = bind(p, m)?;
    let ops = operations(p)?;
    origin(p, &map, &ops)?;
    let pairs = pairs(&map, &ops);
    if pairs.is_empty() {
        return Err("The toolpath holds no machine axis positions".into());
    }
    let count = map.linear.len() + map.rotary.len();
    let mut choices: Vec<u32> = (0..1u32 << count).collect();
    choices.sort_by_key(|c| c.count_ones());
    let mut found: Option<(u32, BTreeMap<String, Pose>)> = None;
    for c in choices {
        for (i, a) in map.linear.iter_mut().chain(map.rotary.iter_mut()).enumerate() {
            a.sign = if c >> i & 1 == 1 { -1. } else { 1. };
        }
        let Some(f) = frames(&map, m, &pairs) else { continue };
        let Some((first, _)) = &found else {
            found = Some((c, f));
            continue;
        };
        // Another direction also fits: harmless only for an axis that never leaves zero.
        for i in (0..count).filter(|i| (first ^ c) >> i & 1 == 1) {
            let moves = pairs.iter().any(|q| q.linear.iter().chain(&q.rotary).nth(i).is_some_and(|v| v.abs() > 1e-6));
            if moves {
                let name = map.linear.iter().chain(&map.rotary).nth(i).map(|a| a.letter.clone()).unwrap_or_default();
                return Err(format!("The direction of axis {name} cannot be proven from the stored positions"));
            }
        }
    }
    let (signs, frames) = found.ok_or("Stored machine positions do not match the imported machine")?;
    for (i, a) in map.linear.iter_mut().chain(map.rotary.iter_mut()).enumerate() {
        a.sign = if signs >> i & 1 == 1 { -1. } else { 1. };
    }
    map.frames = frames;
    Ok(map)
}
/// The stored machine position of the part origin puts the gauge point on that origin.
fn origin(p: &Value, map: &Mapping, ops: &[&Value]) -> Result<(), String> {
    let mut checked = false;
    for o in ops {
        let mut s = State::new();
        for r in rows(o, "records") {
            apply(&mut s, r);
        }
        let id = text(&s, "ORIGIN_NAME").rsplit('@').next().unwrap_or("").to_string();
        let known = one(rows(&p["trajectories"]["motion_frames"], "origins").filter(|o| o["key"].as_str().is_some_and(|k| !id.is_empty() && k.ends_with(&format!("#{id}")))), "Native part origin")?;
        let at: [f64; 3] = serde_json::from_value(known["frame"]["origin_mm"].clone()).map_err(|_| "Invalid native part origin")?;
        let mut gauge = map.gauge;
        for a in &map.linear {
            let (name, id) = a.field.rsplit_once('@').ok_or("Invalid native axis")?;
            let v = get(&s, &format!("{name}_ORIGIN@{id}")).ok_or("Missing native origin position")?;
            gauge = gauge + unit(&a.letter).unwrap_or(Vec3::ZERO) * (v * 1000.);
        }
        if (gauge - Vec3(at[0], at[1], at[2])).len() > TOLERANCE_MM {
            return Err("The spindle reference does not match the native part origin".into());
        }
        checked = true;
    }
    if checked { Ok(()) } else { Err("Native part origin is missing".into()) }
}

/// One tool as it sits in the spindle. Its library copy stays where the CAM has it.
pub(super) struct SpindleTool {
    pub source: String,
    pub node: String,
    pub parent: String,
    pub mount: Pose,
}
fn linked<'a>(p: &'a Value, op: &Value) -> Result<&'a Value, String> {
    let key = op["nc_operation_key"].as_str().ok_or("Missing NC operation identity")?;
    let cam = p["cam_document_id"].as_str().unwrap_or("");
    one(rows(p, "operations").filter(|x| x["native_point_usage"]["operation_element_id"].as_str().is_some_and(|id| key == format!("{cam}#{id}"))), "Operation identity")
}
fn title(op: &Value) -> String {
    op["name"].as_str().unwrap_or("").trim().to_string()
}
fn number(op: &Value) -> Result<i32, String> {
    op["t"].as_str().and_then(|s| s.parse().ok()).filter(|n| *n > 0).ok_or_else(|| "Invalid native tool number".into())
}
fn tools(p: &Value, m: &Machine, map: &Mapping) -> Result<Vec<SpindleTool>, String> {
    let ops = operations(p)?;
    let pairs = pairs(map, &ops);
    let mut out: Vec<SpindleTool> = vec![];
    let mut keys = BTreeMap::<i32, (String, Vec3)>::new();
    for (i, op) in ops.iter().enumerate() {
        let link = linked(p, op)?;
        let number = number(link)?;
        let key = op["tool_key"].as_str().unwrap_or("").to_string();
        let usage = &link["native_point_usage"];
        let active = one(rows(usage, "points"), "Active tool point")?;
        let point = &active["geometry"];
        // The exporter scans a limited number of records. The captured path is complete:
        // every cutting record must use this one point.
        let mut s = State::new();
        let mut used = BTreeSet::new();
        for r in rows(op, "records") {
            apply(&mut s, r);
            if r["EVENT"].as_i64().is_some_and(|e| PATH.contains(&e)) {
                used.insert(text(&s, "OFFSET_NAME").rsplit('@').next().unwrap_or("").to_string());
            }
        }
        let id = active["element_id"].as_str().unwrap_or("");
        if point["status"] != "native_geometry_checked" || point["tool_key"] != key.as_str() || id.is_empty() || used != BTreeSet::from([id.to_string()]) {
            return Err(format!("T{number}: the active point is not verified"));
        }
        let tip: [f64; 3] = serde_json::from_value(point["cam_xyz_mm"].clone()).map_err(|_| "Invalid active point")?;
        let a: Vec<f64> = serde_json::from_value(point["transform"].clone()).map_err(|_| "Invalid active point placement")?;
        if a.len() != 16 || (Vec3(a[2], a[6], a[10]) - Vec3(0., 0., 1.)).len() > 1e-6 {
            return Err(format!("T{number}: tilted or angled tools are not supported yet"));
        }
        let length = pairs.iter().rev().find(|q| q.operation == i && map.frames.contains_key(&q.frame)).ok_or("Missing native tool length")?.shift;
        let gauge = Vec3(tip[0], tip[1], tip[2]) + length;
        if let Some((old, at)) = keys.get(&number) {
            if *old != key || (*at - gauge).len() > TOLERANCE_MM {
                return Err(format!("T{number} is used for more than one tool or length"));
            }
            continue;
        }
        keys.insert(number, (key.clone(), gauge));
        let mounted = one(rows(&p["evidence"]["assembled_scene"], "tools").filter(|t| t["tool_key"] == key.as_str()), "Mounted tool")?;
        let group = mounted["group"].as_str().ok_or("Missing mounted tool group")?;
        let bodies: Vec<_> = m.nodes.values().filter(|n| n.parent.as_deref() == Some(group) && n.geometry_uri.is_some() && !n.id.starts_with("spindle-tool:")).collect();
        for (n, body) in bodies.iter().enumerate() {
            out.push(SpindleTool {
                source: body.id.clone(),
                node: format!("spindle-tool:{number}:{}", n + 1),
                parent: map.spindle_group.clone(),
                mount: Pose::translated(map.gauge - gauge).then(m.pose_of(&body.id)?),
            });
        }
    }
    Ok(out)
}
/// Tools for the spindle at import, in the native document pose.
pub(super) fn spindle_tools(p: &Value, m: &Machine) -> Result<Vec<SpindleTool>, String> {
    let map = verify(p, m)?;
    tools(p, m, &map)
}

#[derive(Serialize)]
pub(super) struct Segment {
    from: [f64; 3],
    to: [f64; 3],
    mode: &'static str,
    operation: usize,
}
#[derive(Serialize)]
pub(super) struct Path {
    /// Component that carries the part; points are in its native document pose.
    group: String,
    /// Operation names as the playback reports them; a segment refers to one by index.
    operations: Vec<String>,
    segments: Vec<Segment>,
}
struct Run {
    report: Report,
    source: String,
    segments: Vec<Segment>,
    limit: f64,
    clearance: BTreeMap<String, f64>,
}
struct Timeline<'a> {
    machine: &'a Machine,
    frames: Vec<Frame>,
    position: BTreeMap<String, f64>,
    time: f64,
    channel: FrameChannel,
    limit: f64,
}
impl Timeline<'_> {
    fn push(&mut self, targets: &[(String, f64)], seconds: f64) -> Result<(), String> {
        let seconds = seconds.max(0.0001);
        for (k, v) in targets {
            let v = within(self.machine, k, *v);
            let a = &self.machine.axes[k];
            if !v.is_finite() || v < a.min || v > a.max {
                return Err(format!("{}: {k} = {v:.3} is outside the machine travel {:.3} to {:.3}", self.channel.file, a.min, a.max));
            }
            if matches!(a.joint, JointType::Linear { .. }) {
                self.limit = self.limit.max((v - self.position[k]).abs() / seconds);
            }
            self.position.insert(k.clone(), v);
        }
        self.time += seconds;
        self.frames.push(Frame { time: self.time, positions: self.position.clone(), channels: vec![self.channel.clone()] });
        if self.frames.len() > MAX_FRAMES {
            return Err("Toolpath frame limit exceeded".into());
        }
        Ok(())
    }
}
fn length(a: &[f64], b: &[f64]) -> f64 {
    a.iter().zip(b).map(|(a, b)| (a - b).powi(2)).sum::<f64>().sqrt()
}
fn simulate(p: &Value, m: &Machine, map: &Mapping) -> Result<Run, String> {
    let ops = operations(p)?;
    let retract = m.axes[&map.linear[2].joint].clone();
    let mut lines = vec!["; TopSolid stored toolpath, coordinates in the working frame (mm)".to_string()];
    let mut segments = vec![];
    let mut warnings = vec!["Preview of the toolpath stored in TopSolid. The posted NC program, PLC and acceleration are not simulated.".to_string()];
    let mut tl = Timeline {
        machine: m,
        frames: vec![],
        position: m.axis_snapshot(),
        time: 0.,
        channel: FrameChannel { wcs: "Native part origin".into(), id: 1, file: "TopSolid toolpath".into(), line: 1, tool: 0, spindle: 0., coolant: false, motion: 0, feed: 0. },
        limit: 0.,
    };
    let mut linear: Option<Vec<f64>> = None;
    let mut rotary = vec![0.; map.rotary.len()];
    let mut highest = f64::NEG_INFINITY;
    let mut last_tool = String::new();
    for (index, op) in ops.into_iter().enumerate() {
        let link = linked(p, op)?;
        let name = title(link);
        let tool = number(link)?;
        let fail = |e: String| format!("{name}: {e}");
        lines.push(format!("; {name} T{tool}"));
        tl.channel.file = name.clone();
        tl.channel.line = lines.len();
        if last_tool.is_empty() || last_tool == op["tool_key"].as_str().unwrap_or("") {
            tl.channel.tool = if last_tool.is_empty() { 0 } else { tool };
        }
        last_tool = op["tool_key"].as_str().unwrap_or("").to_string();
        // The header moves before it states the rapid rate: use the operation's own.
        let rate = rows(op, "records").find_map(|r| num(&r["FEEDRATE_MAX"]).filter(|v| *v > 0.)).ok_or_else(|| fail("the native rapid rate is missing".into()))? * 1000.;
        let mut s = State::new();
        let mut clock = 0.;
        // Constant between frame point and slides for one frame, tool length and index pose.
        let mut offset: Option<([f64; 3], String)> = None;
        // The first record is a default header, not always the real start position.
        let (mut header, mut stale, mut assumed) = (true, false, false);
        for r in rows(op, "records") {
            let before = goto(&s);
            apply(&mut s, r);
            let event = match &r["EVENT"] {
                Value::Null => None,
                v => Some(v.as_i64().ok_or_else(|| fail("Invalid native path record".into()))?),
            };
            if s.get("CYCLE_TYPE").and_then(Value::as_str).is_some_and(|c| !c.is_empty() && c != "UNDEFINED") {
                return Err(fail("drilling, tapping and boring cycles cannot be played yet".into()));
            }
            let mut seconds = 0.;
            if let Some(t) = num(&r["TIME_GLOBAL"]) {
                if event != Some(STATE) && t > clock {
                    seconds = t - clock;
                }
                clock = t;
            }
            if event == Some(FRAME_CHANGE) {
                offset = None;
                continue;
            }
            let moves = ["GOTO_X", "GOTO_Y", "GOTO_Z"].iter().any(|k| num(&r[*k]).is_some());
            let explicit = map.linear.iter().chain(&map.rotary).any(|a| num(&r[&a.field]).is_some());
            if let Some(e) = event {
                if PASSIVE.contains(&e) {
                    if moves || explicit {
                        return Err(fail(format!("unexpected position in TopSolid event {e}")));
                    }
                    if seconds > 0. && linear.is_some() {
                        tl.push(&[], seconds)?;
                    }
                    continue;
                }
                if !MACHINE_STATE.contains(&e) && !PATH.contains(&e) {
                    return Err(fail(format!("TopSolid event {e} cannot be played yet")));
                }
            }
            let rapid = get(&s, "FEEDRATE_TYPE") != Some(2.);
            let fastest = get(&s, "FEEDRATE_MAX").filter(|v| *v > 0.).map_or(rate, |v| v * 1000.);
            let context = |rotary: &[f64]| format!("{}|{:?}|{:?}", text(&s, "FRAME_NAME"), shift(&s), rotary);
            if explicit || event.is_some_and(|e| MACHINE_STATE.contains(&e)) {
                if event != Some(STATE) {
                    header = false;
                }
                let (Some(to), Some(turn)) = (map.values(&map.linear, &s, 1000.), map.values(&map.rotary, &s, 180. / std::f64::consts::PI)) else {
                    if event == Some(STATE) && linear.is_none() {
                        continue; // First header, before TopSolid sets a position.
                    }
                    return Err(fail("a machine link has no complete axis position".into()));
                };
                if let Some(at) = &linear {
                    if event == Some(PATH_END) && length(at, &to) > TOLERANCE_MM {
                        return Err(fail(format!("the computed path ends {:.3} mm away from the native position", length(at, &to))));
                    }
                    if event == Some(STATE) && (length(at, &to) > TOLERANCE_MM || length(&rotary, &turn) > 1e-6) {
                        if header {
                            stale = true;
                            continue;
                        }
                        return Err(fail("the stored path is not continuous".into()));
                    }
                    if stale && !map.linear.iter().all(|a| num(&r[&a.field]).is_some()) {
                        // No stored link from the previous operation: the header holds the tool
                        // change position. Raise Z, turn, then travel at the clearance height.
                        assumed = true;
                        warnings.push(format!("{name}: TopSolid stores no link from the previous operation. VMill raises Z first; the real program may move differently."));
                        tl.channel.motion = 0;
                        tl.channel.feed = 0.;
                        lines.push("; link not stored in TopSolid: Z raised first".into());
                        tl.channel.line = lines.len();
                        let z = &map.linear[2].joint;
                        highest = highest.max(highest_link(op, map));
                        tl.push(&[(z.clone(), highest)], (highest - tl.position[z]).abs() / fastest)?;
                    }
                } else {
                    // Start: raise the tool, then go to the first native position.
                    tl.channel.motion = 0;
                    let up = tl.position[&map.linear[2].joint].max(map.linear[2].sign * to[2]).max(highest_link(op, map));
                    tl.push(&[(map.linear[2].joint.clone(), up)], 0.)?;
                }
                tl.channel.motion = 0;
                tl.channel.feed = 0.;
                let turned = linear.is_none() || length(&rotary, &turn) > 1e-9;
                if turned {
                    let targets = map.targets(&[], &turn);
                    let time = targets.iter().map(|(k, v)| (v - tl.position[k]).abs() / ROTARY_DEG_S).fold(0., f64::max);
                    if time > 0. {
                        lines.push(format!("G0 {}", map.rotary.iter().zip(&turn).map(|(a, v)| format!("{}{v:.3}", a.letter)).collect::<Vec<_>>().join(" ")));
                        tl.channel.line = lines.len();
                        tl.push(&targets, time)?;
                    }
                    rotary = turn;
                }
                let targets = map.targets(&to, &[]);
                if std::mem::take(&mut assumed) {
                    let across = targets[..2].iter().map(|(k, v)| (v - tl.position[k]).powi(2)).sum::<f64>().sqrt();
                    tl.push(&targets[..2], across / fastest)?;
                }
                let distance = targets.iter().map(|(k, v)| (v - tl.position[k]).powi(2)).sum::<f64>().sqrt();
                if distance > 1e-7 {
                    lines.push(format!("G0 machine X{:.3} Y{:.3} Z{:.3}", to[0], to[1], to[2]));
                    tl.channel.line = lines.len();
                    tl.push(&targets, if seconds > 1e-3 { seconds } else { distance / fastest })?;
                } else if seconds > 0. {
                    tl.push(&[], seconds)?;
                }
                if event == Some(TOOL_CHANGE) {
                    if tl.channel.tool != tool {
                        lines.push(format!("T{tool} M6"));
                        tl.channel.line = lines.len();
                        tl.channel.tool = tool;
                        tl.push(&[], 0.5)?;
                    }
                } else if let Some(g) = goto(&s) {
                    let now = [to[0] - g.0, to[1] - g.1, to[2] - g.2];
                    let context = context(&rotary);
                    if let Some((old, same)) = &offset {
                        if *same == context && length(old, &now) > TOLERANCE_MM {
                            return Err(fail("the frame position changes inside the operation".into()));
                        }
                    }
                    offset = Some((now, context));
                }
                stale = false;
                highest = highest.max(map.linear[2].sign * to[2]);
                linear = Some(to);
                continue;
            }
            if !moves {
                if seconds > 0. {
                    tl.push(&[], seconds)?;
                }
                continue;
            }
            let (Some(g0), Some(g1), Some((d, same)), Some(from)) = (before, goto(&s), &offset, &linear) else {
                return Err(fail("a path point has no machine reference".into()));
            };
            if *same != context(&rotary) {
                return Err(fail("the working frame changes without a machine position".into()));
            }
            if get(&s, "WORK_PLANE").is_some_and(|w| w != 1.) {
                return Err(fail("arcs outside the XY plane cannot be played yet".into()));
            }
            let mut points = vec![];
            let mode = get(&s, "INTERPO");
            let code = match mode {
                Some(m) if m == 1. || m == 2. => {
                    points.push(g1);
                    if rapid { 0 } else { 1 }
                }
                Some(m) if m == 3. || m == 4. => {
                    points = arc(&s, g0, g1, m == 3.).map_err(fail)?;
                    if m == 3. { 3 } else { 2 }
                }
                _ => return Err(fail("unknown path interpolation".into())),
            };
            let travel = {
                let mut at = g0;
                points.iter().map(|q| { let l = (*q - at).len(); at = *q; l }).sum::<f64>()
            };
            if travel > 1e-9 {
                let rate = if rapid { fastest } else { get(&s, "FEEDRATE").filter(|v| *v > 0.).ok_or_else(|| fail("a cutting move has no feed".into()))? * 1000. };
                let time = if seconds > 1e-6 { seconds } else { travel / rate };
                tl.channel.motion = code;
                tl.channel.feed = if rapid { 0. } else { travel / time * 60. };
                tl.channel.spindle = (get(&s, "RPM").unwrap_or(0.) * 60_000. / std::f64::consts::TAU).round() / 1000.;
                tl.channel.coolant = !matches!(text(&s, "COOLANT_TYPE"), "" | "OFF" | "NONE");
                lines.push(format!("G{code} X{:.3} Y{:.3} Z{:.3}{}{}", g1.0, g1.1, g1.2, if code > 1 { format!(" R{:.3}", get(&s, "RADIUS").unwrap_or(0.) * 1000.) } else { String::new() }, if rapid { String::new() } else { format!(" F{:.0}", tl.channel.feed) }));
                tl.channel.line = lines.len();
                let place = map.frames.get(text(&s, "FRAME_NAME")).ok_or_else(|| fail("the working frame is not verified".into()))?;
                let mut at = g0;
                let mut to = from.clone();
                for q in points {
                    let step = (q - at).len();
                    to = vec![q.0 + d[0], q.1 + d[1], q.2 + d[2]];
                    tl.push(&map.targets(&to, &[]), time * step / travel)?;
                    let (a, b) = (place.transform(at), place.transform(q));
                    segments.push(Segment { from: [a.0, a.1, a.2], to: [b.0, b.1, b.2], mode: if rapid { "rapid" } else { "feed" }, operation: index });
                    at = q;
                }
                linear = Some(to);
            }
        }
    }
    if tl.frames.is_empty() {
        return Err("The toolpath holds no motion".into());
    }
    let clearance = BTreeMap::from([(map.linear[2].joint.clone(), highest.clamp(retract.min, retract.max))]);
    let duration = tl.time;
    Ok(Run {
        report: Report {
            cut_primitives: None,
            frames: tl.frames,
            cut_samples: vec![],
            events: vec![],
            final_states: vec![],
            warnings,
            complete: true,
            duration,
            stop_reason: None,
        },
        source: lines.join("\n"),
        segments,
        limit: tl.limit,
        clearance,
    })
}
/// Highest stored link position of an operation, as a Z joint position (mm).
fn highest_link(op: &Value, map: &Mapping) -> f64 {
    let z = &map.linear[2];
    rows(op, "records").filter_map(|r| num(&r[&z.field])).map(|v| v * z.sign * 1000.).fold(f64::NEG_INFINITY, f64::max)
}
fn arc(s: &State, from: Vec3, to: Vec3, ccw: bool) -> Result<Vec<Vec3>, String> {
    let bad = || "an arc does not match its stored centre, radius or angle".to_string();
    let (cx, cy) = (get(s, "X_CENTER").ok_or_else(bad)? * 1000., get(s, "Y_CENTER").ok_or_else(bad)? * 1000.);
    let radius = get(s, "RADIUS").filter(|r| *r > 0.).ok_or_else(bad)? * 1000.;
    let sweep = get(s, "ANGLE").map(f64::abs).filter(|a| *a > 0. && *a < 10_000.).ok_or_else(bad)? * if ccw { 1. } else { -1. };
    let start = (from.1 - cy).atan2(from.0 - cx);
    let end = Vec3(cx + radius * (start + sweep).cos(), cy + radius * (start + sweep).sin(), to.2);
    if ((from.0 - cx).hypot(from.1 - cy) - radius).abs() > TOLERANCE_MM || (end - to).len() > TOLERANCE_MM {
        return Err(bad());
    }
    let step = (2. * (1. - (CHORD_MM / radius).min(1.)).acos()).clamp(0.02, 0.18);
    let count = (sweep.abs() / step).ceil().max(1.) as usize;
    Ok((1..=count)
        .map(|i| {
            if i == count {
                return to;
            }
            let q = i as f64 / count as f64;
            Vec3(cx + radius * (start + sweep * q).cos(), cy + radius * (start + sweep * q).sin(), from.2 + (to.2 - from.2) * q)
        })
        .collect())
}

/// Tool components by T number, for showing the right one in the spindle.
pub(super) fn tool_nodes(m: &Machine) -> BTreeMap<i32, Vec<String>> {
    let mut out = BTreeMap::<i32, Vec<String>>::new();
    for id in m.nodes.keys() {
        if let Some(n) = id.strip_prefix("spindle-tool:").and_then(|s| s.split(':').next()).and_then(|s| s.parse().ok()) {
            out.entry(n).or_default().push(id.clone());
        }
    }
    out
}
pub(super) fn build(p: &Value, machine: &Machine) -> Result<Plan, String> {
    let baseline = super::native_cam::playback_mechanism(p)?;
    let map = verify(p, &baseline)?;
    let present = tool_nodes(machine);
    for op in operations(p)? {
        let t = number(linked(p, op)?)?;
        if !present.contains_key(&t) {
            return Err(format!("T{t} has no geometry in the spindle"));
        }
    }
    // The placed tools must still be where the import proved them.
    let mut rest = machine.clone();
    for (k, a) in &baseline.axes {
        rest.set_axis(k, a.position)?;
    }
    for t in tools(p, &rest, &map)? {
        let kept = machine.nodes.get(&t.node).is_some_and(|n| n.parent.as_ref() == Some(&t.parent) && same_pose(n.mount, t.mount));
        if !kept {
            return Err("A tool was moved in the spindle or in the magazine. Open the TopSolid CAM again".into());
        }
    }
    let run = simulate(p, machine, &map)?;
    Ok(Plan {
        report: run.report,
        source: run.source,
        index_axes: map.rotary.iter().map(|a| a.joint.clone()).collect(),
        clearance: run.clearance,
        linear_limit_mm_s: run.limit,
    })
}
pub(super) fn path(p: &Value) -> Option<Path> {
    if !applies(p) {
        return None;
    }
    let machine = super::native_cam::playback_mechanism(p).ok()?;
    let map = verify(p, &machine).ok()?;
    let segments = simulate(p, &machine, &map).ok()?.segments;
    let operations = operations(p).ok()?.into_iter().map(|o| linked(p, o).map(title)).collect::<Result<_, _>>().ok()?;
    Some(Path { group: map.part_group, operations, segments })
}

#[cfg(test)]
mod tests;
#[cfg(test)]
mod full_geometry_validation {
    use super::super::state::AppState;
    use super::*;
    #[test]
    #[ignore = "requires an explicit milling CAM export and the portable OCCT runtime"]
    fn saved_milling_cam_plays_with_the_tool_on_the_part() {
        let source = std::fs::read_to_string(std::env::var("VMILL_CURRENT_CAM_FIXTURE").expect("milling package path")).unwrap();
        let mut s = AppState::default();
        super::super::native_cam::import(&mut s, &source).unwrap();
        let started = std::time::Instant::now();
        let plan = super::super::native_playback::build(&s).unwrap();
        let built = started.elapsed();
        let p = s.cam_package.clone().unwrap();
        let path = path(&p).unwrap();
        let nodes = tool_nodes(s.machine());
        let used: BTreeSet<_> = plan.report.frames.iter().map(|f| f.channels[0].tool).filter(|t| *t > 0).collect();
        assert_eq!(used, nodes.keys().copied().collect());
        assert!(plan.report.frames.windows(2).all(|w| w[1].time > w[0].time));
        let first = plan.report.frames.iter().find(|f| f.channels[0].motion > 0).unwrap();
        eprintln!(
            "MILLING frames {} duration {:.1} s limit {:.1} mm/s tools {used:?} clearance {:?} build {built:?} path segments {} first cut {:?} T{} {:?}",
            plan.report.frames.len(), plan.report.duration, plan.linear_limit_mm_s, plan.clearance, path.segments.len(), first.positions, first.channels[0].tool, first.channels[0].file
        );
    }
}
