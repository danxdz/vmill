//! Bounded APT playback for native two-slide lathes. Axis offsets are measured
//! from paired native FRAME/joint coordinates, never from tool names or stations.
use super::state::AppState;
use serde_json::Value;
use std::collections::{BTreeMap, BTreeSet};
use vmill_controller::{Frame, FrameChannel, Report};
fn rows<'a>(v: &'a Value, k: &str) -> impl Iterator<Item = &'a Value> {
    v[k].as_array().into_iter().flatten()
}
fn num(v: &Value) -> Option<f64> {
    v.as_f64().filter(|v| v.is_finite())
}
fn nums(s: &str) -> Result<Vec<f64>, String> {
    s.split(',')
        .map(|x| {
            x.trim()
                .parse::<f64>()
                .ok()
                .filter(|v| v.is_finite())
                .ok_or_else(|| format!("Invalid APT number {x}"))
        })
        .collect()
}
fn xyz(s: &str) -> Result<[f64; 3], String> {
    let a = nums(s)?;
    match a.len() {
        3 => Ok([a[1], a[2], a[0]]),
        6 if a[3].abs() + a[4].abs() + a[5].abs() > 0.9 => Ok([a[0], a[1], a[2]]),
        _ => Err("Unsupported APT position layout".into()),
    }
}
fn near(a: [f64; 3], b: [f64; 3]) -> bool {
    a.iter().zip(b).all(|(x, y)| (x - y).abs() < 0.001)
}
fn statement_lines(text: &str) -> Vec<String> {
    let mut out = vec![];
    let mut pending = String::new();
    for l in text.lines().map(str::trim).filter(|l| !l.is_empty()) {
        pending.push_str(l.trim_end_matches('$'));
        if !l.ends_with('$') {
            out.push(std::mem::take(&mut pending));
        }
    }
    if !pending.is_empty() {
        out.push(pending);
    }
    out
}
#[derive(Clone)]
struct Block {
    tool: i32,
    lines: Vec<(usize, String)>,
    points: Vec<[f64; 3]>,
}
#[derive(Clone)]
struct Operation {
    key: String,
    tool: i32,
    offset: [f64; 2],
    anchor: [f64; 3],
    end: [f64; 3],
    angle: f64,
    header: BTreeMap<String, f64>,
    home: BTreeMap<String, f64>,
    rpm_max: f64,
    rapid_mm_s: f64,
}
pub(super) struct Plan {
    pub report: Report,
    pub source: String,
    pub index_axes: BTreeSet<String>,
    pub clearance: BTreeMap<String, f64>,
    pub linear_limit_mm_s: f64,
}
fn field(a: &Value, frame: bool) -> Result<String, String> {
    Ok(format!(
        "{}{}@{}",
        a["name"].as_str().ok_or("Missing native axis name")?,
        if frame { "_FRAME" } else { "" },
        a["id"].as_u64().ok_or("Missing native axis id")?
    ))
}
fn unique<'a>(items: impl Iterator<Item = &'a Value>) -> Result<&'a Value, String> {
    let x: Vec<_> = items.collect();
    if x.len() != 1 {
        return Err("Native axis/operation mapping is missing or ambiguous".into());
    }
    Ok(x[0])
}
fn ancestor(m: &vmill_machine::Machine, child: &str, parent: &str) -> bool {
    let mut id = child;
    for _ in 0..100 {
        if id == parent {
            return true;
        }
        let Some(next) = m.nodes.get(id).and_then(|n| n.parent.as_deref()) else {
            return false;
        };
        id = next;
    }
    false
}
fn native_operations(
    p: &Value,
    m: &vmill_machine::Machine,
) -> Result<(Vec<Operation>, String, String, String), String> {
    let native = unique(rows(&p["machine"], "machines"))?;
    let axis = |description: &str| {
        unique(rows(&p["trajectories"], "native_axes").filter(|a| a["description"] == description))
    };
    let xa = axis("X")?;
    let za = axis("Z")?;
    let ta = axis("Tourelle")?;
    let mut names = vec![];
    for (a, dir) in [(xa, [1., 0., 0.]), (za, [0., 0., 1.])] {
        if a["kind"] != "Prismatic" {
            return Err("Native slide axis kind mismatch".into());
        }
        let j = unique(rows(native, "joints").filter(|j| {
            j["kind"] == "Prismatic"
                && j["direction"].as_array().is_some_and(|v| {
                    v.iter()
                        .zip(dir)
                        .all(|(x, y)| num(x).is_some_and(|x| (x - y).abs() < 1e-8))
                })
                && j["groups"][1].as_str().is_some_and(|g| {
                    rows(&p["evidence"]["assembled_scene"], "tools")
                        .all(|t| t["group"].as_str().is_some_and(|t| ancestor(m, t, g)))
                })
        }))
        .map_err(|e| format!("Tool slide: {e}"))?;
        let name = j["name"].as_str().ok_or("Missing slide name")?;
        let child = j["groups"][1].as_str().ok_or("Missing slide group")?;
        if m.nodes.get(child).and_then(|n| n.axis.as_deref()) != Some(name) {
            return Err("Native slide tree direction changed".into());
        }
        let c = super::contracts::axis_config(m, name);
        if c.unit != dir || c.physical_per_program != 1. {
            return Err("Native slide configuration changed".into());
        }
        names.push(name.to_string());
    }
    let mut ops = vec![];
    let mut turret_name = None;
    for op in rows(&p["trajectories"], "operations") {
        if op["complete"] != true || rows(op, "errors").next().is_some() {
            return Err("Native trajectory capture is incomplete".into());
        }
        let key = op["nc_operation_key"]
            .as_str()
            .ok_or("Missing NC operation identity")?;
        let linked = unique(rows(p, "operations").filter(|x| {
            x["native_point_usage"]["operation_element_id"]
                .as_str()
                .is_some_and(|id| {
                    key == format!("{}#{id}", p["cam_document_id"].as_str().unwrap_or(""))
                })
        }))?;
        let usage = &linked["native_point_usage"];
        if usage["document_id"] != p["cam_document_id"]
            || usage["complete"] != true
            || rows(usage, "points").count() != 1
        {
            return Err("Native active point is incomplete or ambiguous".into());
        }
        let tool = linked["t"]
            .as_str()
            .and_then(|s| s.parse::<i32>().ok())
            .ok_or("Invalid native tool number")?;
        let mounted = unique(
            rows(&p["evidence"]["assembled_scene"], "tools")
                .filter(|t| t["tool_key"] == op["tool_key"]),
        )?;
        let mut branch = mounted["group"]
            .as_str()
            .ok_or("Missing mounted tool group")?;
        let mut found = None;
        for _ in 0..100 {
            let n = m
                .nodes
                .get(branch)
                .ok_or("Mounted tool is not in mechanism")?;
            if let Some(a) = &n.axis {
                if matches!(m.axes[a].joint, vmill_machine::JointType::Rotary { .. }) {
                    if found.is_some() {
                        return Err("Multiple rotary tool joints need a solver".into());
                    }
                    found = Some(a.clone());
                }
            }
            if let Some(parent) = n.parent.as_deref() {
                branch = parent
            } else {
                break;
            }
        }
        let name = found.ok_or("Missing turret joint")?;
        if turret_name.as_ref().is_some_and(|s| s != &name) {
            return Err("Multiple native turrets are not yet supported".into());
        }
        turret_name = Some(name);
        let mut state = BTreeMap::<String, Value>::new();
        let mut offset = [None, None];
        let mut anchor = [0.; 3];
        let mut header = None;
        let mut end = None;
        let mut angle = None;
        let mut rpm_max = 0.;
        let mut rapid_mm_s:Option<f64> = None;
        let mut home = BTreeMap::new();
        let mut fixed = BTreeMap::<String, f64>::new();
        for r in rows(op, "records") {
            for (k, v) in r.as_object().ok_or("Invalid native path record")? {
                state.insert(k.clone(), v.clone());
            }
            if r["EVENT"] != 13 {
                for (k, v) in &fixed {
                    if num(&r[k]).is_some_and(|q| (q - v).abs() > 1e-8) {
                        return Err(format!(
                            "Native rotary/auxiliary cutting motion needs a solver: {k}"
                        ));
                    }
                }
            }
            if r["EVENT"] == 13 {
                for a in rows(&p["trajectories"], "native_axes").filter(|a| {
                    ["C", "Z2", "Tourelle"]
                        .iter()
                        .any(|d| a["description"] == *d)
                }) {
                    let k = field(a, false)?;
                    let v = num(state.get(&k).unwrap_or(&Value::Null))
                        .ok_or("Missing native fixed-axis pose")?;
                    fixed.insert(k, v);
                }
                let mut h = BTreeMap::new();
                for (i, a) in [xa, za].iter().enumerate() {
                    h.insert(
                        names[i].clone(),
                        num(state.get(&field(a, false)?).unwrap_or(&Value::Null))
                            .ok_or("Missing tool-change slide pose")?
                            * 1000.,
                    );
                }
                for a in rows(&p["trajectories"], "native_axes")
                    .filter(|a| a["description"] == "C" || a["description"] == "Z2")
                {
                    let rotary = a["description"] == "C";
                    let keys: Vec<_> = m
                        .axes
                        .iter()
                        .filter(|(k, v)| {
                            **k != names[0]
                                && **k != names[1]
                                && Some(*k) != turret_name.as_ref()
                                && matches!(v.joint, vmill_machine::JointType::Rotary { .. })
                                    == rotary
                        })
                        .map(|(k, _)| k.clone())
                        .collect();
                    if keys.len() != 1 {
                        return Err("Native spindle/tailstock mapping is ambiguous".into());
                    }
                    let value = num(state.get(&field(a, false)?).unwrap_or(&Value::Null))
                        .ok_or("Missing native spindle/tailstock pose")?;
                    h.insert(
                        keys[0].clone(),
                        if rotary {
                            value.to_degrees()
                        } else {
                            value * 1000.
                        },
                    );
                }
                header = Some(h);
                angle =
                    num(state.get(&field(ta, false)?).unwrap_or(&Value::Null)).map(f64::to_degrees);
            }
            if let Some(v) = num(&r["FEEDRATE_MAX"]).filter(|v| *v > 0.) {
                // Stored ToolPath rates are SI m/s, independent of APT feed mode.
                let rate=v*1000.;rapid_mm_s=Some(rapid_mm_s.map_or(rate,|old|old.min(rate)));
            }
            if let Some(v) = num(&r["RPM_MAX"]) {
                rpm_max = v * 60. / std::f64::consts::TAU;
            }
            for (i, a) in [xa, za].iter().enumerate() {
                let f = field(a, true)?;
                let q = field(a, false)?;
                if let (Some(f), Some(q)) =
                    (num(&r[&f]), num(state.get(&q).unwrap_or(&Value::Null)))
                {
                    let d = (q - f) * 1000.;
                    if offset[i].is_some_and(|old: f64| (old - d).abs() > 0.001) {
                        return Err("Native FRAME to joint offset changes inside operation".into());
                    }
                    offset[i] = Some(d);
                    anchor[if i == 0 { 0 } else { 2 }] = f * 1000.;
                }
                let machine = format!("{}_MACHINE@{}", a["name"].as_str().unwrap(), a["id"]);
                if let Some(v) = num(&r[&machine]) {
                    home.insert(names[i].clone(), v * 1000.);
                }
            }
            if r["EVENT"] == 9 {
                let mut e = [0.; 3];
                for (i, a) in [xa, za].iter().enumerate() {
                    e[if i == 0 { 0 } else { 2 }] =
                        num(state.get(&field(a, false)?).unwrap_or(&Value::Null))
                            .ok_or("Missing native cutting end")?
                            * 1000.
                            - offset[i].ok_or("No paired native FRAME coordinate")?;
                }
                end = Some(e);
            }
        }
        ops.push(Operation {
            key: key.into(),
            tool,
            offset: [
                offset[0].ok_or("Missing X correspondence")?,
                offset[1].ok_or("Missing Z correspondence")?,
            ],
            anchor,
            end: end.ok_or("Missing native cutting end")?,
            angle: angle.ok_or("Missing native turret index")?,
            header: header.ok_or("Missing native header pose")?,
            home,
            rpm_max,
            rapid_mm_s:rapid_mm_s.ok_or("Native FEEDRATE_MAX missing; machine rapid limit is unknown")?,
        });
    }
    if ops.is_empty() {
        return Err("No native operations".into());
    }
    Ok((
        ops,
        names[0].clone(),
        names[1].clone(),
        turret_name.ok_or("No turret joint")?,
    ))
}
struct Timeline<'a> {
    machine: &'a vmill_machine::Machine,
    frames: Vec<Frame>,
    position: BTreeMap<String, f64>,
    time: f64,
    channel: FrameChannel,
    x: String,
    z: String,
    offset: [f64; 2],
    feed: f64,
    per_rev: bool,
    spindle: f64,
    css: bool,
    rpm_max: f64,
    rapid_mm_s: f64,
}
impl Timeline<'_> {
    fn push(&mut self, mut target: BTreeMap<String, f64>, seconds: f64) -> Result<(), String> {
        if !seconds.is_finite() || seconds < 0. {
            return Err("Invalid motion duration".into());
        }
        let mut candidate = self.machine.clone();
        for (k, v) in &mut target {
            let a = &candidate.axes[k];
            if *v >= a.min - 0.001 && *v <= a.max + 0.001 {
                *v = v.clamp(a.min, a.max);
            }
            candidate.set_axis(k, *v).map_err(|e| {
                format!(
                    "{} line {} target {k}={v}: {e}",
                    self.channel.file, self.channel.line
                )
            })?;
        }
        candidate.validate()?;
        self.time += seconds.max(0.0001);
        self.position = target;
        self.frames.push(Frame {
            time: self.time,
            positions: self.position.clone(),
            channels: vec![self.channel.clone()],
        });
        if self.frames.len() > 50000 {
            return Err("APT motion frame limit exceeded".into());
        }
        Ok(())
    }
    fn rapid_pose(&mut self,target:BTreeMap<String,f64>)->Result<(),String>{
        let seconds=target.iter().map(|(k,v)|{
            let rate=if matches!(self.machine.axes[k].joint,vmill_machine::JointType::Rotary{..}){90.}else{self.rapid_mm_s};
            (v-self.position[k]).abs()/rate
        }).fold(0.,f64::max);
        self.channel.motion=0;self.channel.feed=0.;self.push(target,seconds)
    }
    fn pose(&mut self, point: [f64; 3], rapid: bool) -> Result<(), String> {
        if point[1].abs() > 0.1 {
            return Err("Lateral APT motion requires a Y-axis solver".into());
        }
        let mut to = self.position.clone();
        to.insert(self.x.clone(), point[0] + self.offset[0]);
        to.insert(self.z.clone(), point[2] + self.offset[1]);
        let before = [
            self.position[&self.x] - self.offset[0],
            self.position[&self.z] - self.offset[1],
        ];
        let distance = ((point[0] - before[0]).powi(2) + (point[2] - before[1]).powi(2)).sqrt();
        let rpm = if self.css {
            (self.spindle * 1000.
                / (std::f64::consts::TAU * ((point[0] + before[0]) / 2.).abs().max(0.01)))
            .min(self.rpm_max)
        } else {
            self.spindle
        };
        let rate = if rapid {
            self.rapid_mm_s
        } else if self.per_rev {
            self.feed * rpm / 60.
        } else {
            self.feed / 60.
        }.min(self.rapid_mm_s);
        if distance > 1e-8 && (!rate.is_finite() || rate <= 0.) {
            return Err("Missing APT feed/spindle for cutting move".into());
        }
        self.channel.spindle = rpm;
        self.channel.feed = if rapid {
            0.
        } else if self.per_rev {
            (self.feed * rpm).min(self.rapid_mm_s*60.)
        } else {
            self.feed.min(self.rapid_mm_s*60.)
        };
        self.channel.motion = if rapid { 0 } else { 1 };
        self.push(
            to,
            if distance < 1e-8 {
                0.0001
            } else {
                distance / rate
            },
        )
    }
}
/// Playback evidence belongs to the imported mechanism; edits to it need a new import.
fn unchanged_mechanism(p: &Value, machine: &vmill_machine::Machine) -> Result<(), String> {
    let baseline = super::native_cam::playback_mechanism(p)?;
    for (k, n) in &baseline.nodes {
        let current = machine.nodes.get(k).ok_or("Native component removed")?;
        if current.parent != n.parent
            || current.axis != n.axis
            || (current.mount.origin - n.mount.origin).len() > 1e-7
            || current
                .mount
                .rotation
                .0
                .iter()
                .flatten()
                .zip(n.mount.rotation.0.iter().flatten())
                .any(|(a, b)| (a - b).abs() > 1e-8)
        {
            return Err("Native component placement changed; update the CAM mapping".into());
        }
    }
    for (k, a) in &baseline.axes {
        if !machine.axes.contains_key(k) {
            return Err(format!("Native axis removed: {k}"));
        }
        let before = super::contracts::axis_config(&baseline, k);
        let after = super::contracts::axis_config(machine, k);
        if before
            .unit
            .iter()
            .zip(after.unit)
            .any(|(a, b)| (a - b).abs() > 1e-8)
            || before
                .pivot
                .iter()
                .zip(after.pivot)
                .any(|(a, b)| (a - b).abs() > 1e-7)
            || before.physical_per_program != after.physical_per_program
            || !machine.axes.contains_key(k)
        {
            return Err(format!("Native axis configuration changed: {}", a.letter));
        }
    }
    Ok(())
}
pub(super) fn build(s: &AppState) -> Result<Plan, String> {
    let p = s.cam_package.as_ref().ok_or("No native CAM")?;
    if super::native_milling::applies(p) {
        unchanged_mechanism(p, s.machine())?;
        return super::native_milling::build(p, s.machine());
    }
    let apt = &p["trajectories"]["native_apt"];
    let revision = p["cam_document_id"]
        .as_str()
        .filter(|s| !s.is_empty())
        .ok_or("Missing native CAM revision")?;
    if apt["cam_document_id"] != revision
        || apt["source_state_preserved"] != true
        || apt["status"] != "exported"
        || !apt["exporter"]
            .as_str()
            .is_some_and(|x| x.ends_with("TopSolid_Apt_IBMmillturn.ini"))
        || p["trajectories"]["cam_document_id"] != revision
        || p["trajectories"]["units"]["distance"] != "m"
        || p["trajectories"]["units"]["angle"] != "rad"
        || p["trajectories"]["motion_frames"]["cam_document_id"] != revision
        || p["trajectories"]["motion_frames"]["source_state_preserved"] != true
    {
        return Err("Native APT source/revision/units are not verified".into());
    }
    let machine = s.machine();
    unchanged_mechanism(p, machine)?;
    let (ops, x, z, turret) = native_operations(p, machine)?;
    let source = rows(apt, "files")
        .map(|f| f["text"].as_str().ok_or("Missing embedded APT"))
        .collect::<Result<Vec<_>, _>>()?
        .join("\n");
    let mut blocks: Vec<Block> = vec![];
    for (i, l) in statement_lines(&source).into_iter().enumerate() {
        if l.starts_with("TOOLNO/") {
            let args: Vec<_> = l[7..].split(',').collect();
            let tool = args
                .get(2)
                .and_then(|n| n.parse::<i32>().ok())
                .ok_or("Unsupported APT tool definition")?;
            blocks.push(Block {
                tool,
                lines: vec![],
                points: vec![],
            });
        }
        if let Some(b) = blocks.last_mut() {
            if l.starts_with("GOTO/") || l.starts_with("FROM/") {
                b.points.push(xyz(l.split_once('/').unwrap().1)?);
            }
            b.lines.push((i + 1, l));
        }
    }
    if blocks.len() != ops.len() {
        return Err("APT/native operation count differs".into());
    }
    let mut assigned = BTreeSet::new();
    let mut selected = vec![];
    for op in &ops {
        let matches: Vec<_> = blocks
            .iter()
            .enumerate()
            .filter(|(_, b)| {
                b.tool == op.tool
                    && b.points.iter().any(|v| {
                        (v[0] - op.anchor[0]).abs() < 0.001 && (v[2] - op.anchor[2]).abs() < 0.001
                    })
                    && b.points.iter().any(|v| {
                        (v[0] - op.end[0]).abs() < 0.001 && (v[2] - op.end[2]).abs() < 0.001
                    })
            })
            .map(|(i, _)| i)
            .collect();
        if matches.len() != 1 || !assigned.insert(matches[0]) {
            return Err(format!(
                "APT operation correspondence is not unique: {}",
                op.key
            ));
        }
        selected.push(matches[0]);
    }
    let mut tl = Timeline {
        machine,
        frames: vec![],
        position: machine
            .axes
            .iter()
            .map(|(k, a)| (k.clone(), a.position))
            .collect(),
        time: 0.,
        channel: FrameChannel {
            wcs: "Native part origin".into(),
            id: 1,
            file: "TopSolid APT".into(),
            line: 0,
            tool: 0,
            spindle: 0.,
            coolant: false,
            motion: 0,
            feed: 0.,
        },
        x: x.clone(),
        z: z.clone(),
        offset: [0.; 2],
        feed: 0.,
        per_rev: false,
        spindle: 0.,
        css: false,
        rpm_max: 0.,
        rapid_mm_s:ops[0].rapid_mm_s,
    };
    let mut clearance = BTreeMap::new();
    for axis in [&x, &z] {
        let values: Vec<_> = ops
            .iter()
            .filter_map(|o| o.home.get(axis).copied())
            .collect();
        let Some(v) = values.first().copied() else {
            return Err("Native tool-change clearance is missing".into());
        };
        if values.iter().any(|x| (x - v).abs() > 0.001) {
            return Err("Multiple native clearance positions need explicit sequencing".into());
        }
        clearance.insert(axis.clone(), v);
    }
    // First pose retracts before any turret rotation, including after a displaced jog.
    let mut clear = tl.position.clone();
    clear.extend(clearance.clone());
    tl.rapid_pose(clear)?;
    for (op, bi) in ops.iter().zip(selected) {
        tl.offset = op.offset;
        tl.rpm_max = op.rpm_max;
        tl.rapid_mm_s = op.rapid_mm_s;
        tl.channel.tool = op.tool;
        tl.channel.file = op.key.clone();
        tl.channel.coolant = true;
        let mut header = tl.position.clone();
        header.extend(op.header.clone());
        if (header[&turret] - op.angle).abs() > 1e-7 {
            let mut retract = tl.position.clone();
            retract.extend(clearance.clone());
            tl.rapid_pose(retract)?;
            let mut indexed = tl.position.clone();
            indexed.insert(turret.clone(), op.angle);
            let duration = (indexed[&turret] - tl.position[&turret]).abs() / 90.;
            tl.push(indexed, duration)?;
        }
        header.insert(turret.clone(), op.angle);
        tl.rapid_pose(header)?;
        let mut rapid = false;
        let mut tangent = None;
        let mut cycle: Option<Vec<String>> = None;
        for (line, l) in &blocks[bi].lines {
            tl.channel.line = *line;
            let (cmd, arg) = l.split_once('/').unwrap_or((l, ""));
            match cmd {
                "TOOLNO" => {
                    let a: Vec<_> = arg.split(',').collect();
                    tl.feed = a.get(8).and_then(|s| s.parse().ok()).unwrap_or(0.);
                    tl.per_rev = a.get(9) == Some(&"MMPR");
                }
                "SPINDL" => {
                    let a: Vec<_> = arg.split(',').collect();
                    if a.first() == Some(&"OFF") {
                        tl.spindle = 0.;
                    } else {
                        tl.spindle = a[0].parse().map_err(|_| "Invalid APT spindle")?;
                        tl.css = a.get(1) == Some(&"SFM");
                    }
                }
                "FEDRAT" => {
                    let a: Vec<_> = arg.split(',').collect();
                    tl.feed = a[0].parse().map_err(|_| "Invalid APT feed")?;
                    tl.per_rev = a.get(1) == Some(&"MMPR");
                }
                "RAPID" => rapid = true,
                "FROM" => {
                    let a = xyz(arg)?;
                    tl.pose(a, true)?;
                }
                "GOTO" => {
                    let a = xyz(arg)?;
                    if let Some(c) = &cycle {
                        if c[0] != "DRILL" || c.len() < 9 {
                            return Err("Unsupported APT drilling cycle".into());
                        }
                        let depth: f64 = c[1].parse().map_err(|_| "Invalid cycle depth")?;
                        let safety: f64 = c[2].parse().map_err(|_| "Invalid cycle safety")?;
                        let dwell: f64 = c[4].parse().map_err(|_| "Invalid cycle dwell")?;
                        if depth <= 0. || safety < 0. || dwell != 0. {
                            return Err("Unsupported cycle depth/safety/dwell".into());
                        }
                        let a6 = nums(arg)?;
                        if a6.len() != 6
                            || (a6[3].abs() + a6[4].abs()) > 1e-7
                            || (a6[5] - 1.).abs() > 1e-7
                        {
                            return Err("Only axial native drilling cycles are supported".into());
                        }
                        tl.feed = c[6].parse().map_err(|_| "Invalid cycle feed")?;
                        tl.per_rev = false;
                        tl.spindle = c[7].parse().map_err(|_| "Invalid cycle RPM")?;
                        tl.css = false;
                        tl.pose([a[0], a[1], a[2] + safety], true)?;
                        tl.pose([a[0], a[1], a[2] - depth], false)?;
                        tl.pose([a[0], a[1], a[2] + safety], true)?;
                    } else {
                        tl.pose(a, rapid)?;
                    }
                    rapid = false;
                }
                "INDIRV" => {
                    let a = nums(arg)?;
                    if a.len() != 3 {
                        return Err("Invalid arc tangent".into());
                    }
                    tangent = Some([a[0], a[1], a[2]]);
                }
                "TLON,GOFWD" => {
                    let c = arg
                        .split_once("(CIRCLE/")
                        .and_then(|(_, s)| s.split_once(')'))
                        .map(|(s, _)| s)
                        .ok_or("Unsupported APT circle")?;
                    let cv = nums(c)?;
                    let e = arg
                        .split_once("(LINE/")
                        .and_then(|(_, s)| s.split_once(')'))
                        .map(|(s, _)| s)
                        .ok_or("Missing APT arc endpoint")?;
                    let ev = nums(e)?;
                    if cv.len() != 4 || ev.len() != 6 {
                        return Err("Invalid APT arc definition".into());
                    }
                    let center = [cv[1], cv[2], cv[0]];
                    let end = [ev[4], ev[5], ev[3]];
                    if !near(center, [ev[1], ev[2], ev[0]]) {
                        return Err("APT arc centers disagree".into());
                    }
                    let start = [
                        tl.position[&x] - op.offset[0],
                        center[1],
                        tl.position[&z] - op.offset[1],
                    ];
                    let r =
                        ((start[0] - center[0]).powi(2) + (start[2] - center[2]).powi(2)).sqrt();
                    let re = ((end[0] - center[0]).powi(2) + (end[2] - center[2]).powi(2)).sqrt();
                    if (r - cv[3]).abs() > 0.002 || (re - r).abs() > 0.002 || r < 0.001 {
                        return Err("APT arc radius/endpoint mismatch".into());
                    }
                    let t = tangent.take().ok_or("Missing APT arc entry tangent")?;
                    let rx = start[0] - center[0];
                    let rz = start[2] - center[2];
                    if (rx * t[0] + rz * t[2]).abs() > 0.002 || t[1].abs() > 1e-6 {
                        return Err("APT tangent is not perpendicular to radius".into());
                    }
                    let cross = rx * t[2] - rz * t[0];
                    if cross.abs() < 1e-8 {
                        return Err("Ambiguous APT arc traversal".into());
                    }
                    let a0 = rz.atan2(rx);
                    let a1 = (end[2] - center[2]).atan2(end[0] - center[0]);
                    let sweep = if cross > 0. {
                        (a1 - a0).rem_euclid(std::f64::consts::TAU)
                    } else {
                        -(a0 - a1).rem_euclid(std::f64::consts::TAU)
                    };
                    let long = arg.contains("2,INTOF");
                    if (sweep.abs() > std::f64::consts::PI + 0.001) != long {
                        return Err("APT arc short/long traversal mismatch".into());
                    }
                    let steps = (sweep.abs() / 0.04).ceil().max(1.) as usize;
                    for i in 1..=steps {
                        let a = a0 + sweep * i as f64 / steps as f64;
                        let point = if i == steps {
                            end
                        } else {
                            [center[0] + r * a.cos(), center[1], center[2] + r * a.sin()]
                        };
                        tl.pose(point, false)?;
                    }
                }
                "CYCLE" => {
                    if arg == "OFF" {
                        cycle = None
                    } else {
                        cycle = Some(arg.split(',').map(str::to_string).collect());
                    }
                }
                "GOHOME" => {
                    let mut q = tl.position.clone();
                    for a in arg.split(',') {
                        let key = match a {
                            "XAXIS" => &x,
                            "ZAXIS" => &z,
                            _ => return Err("Unsupported native home axis".into()),
                        };
                        q.insert(
                            key.clone(),
                            *op.home
                                .get(key)
                                .or_else(|| clearance.get(key))
                                .ok_or("Missing native home target")?,
                        );
                    }
                    tl.rapid_pose(q)?;
                    rapid = false;
                }
                "ORIGIN" => {
                    if !arg.ends_with(",54") {
                        return Err("APT changes to an unverified origin".into());
                    }
                }
                "MULTAX" if arg != "OFF" => {
                    return Err("Native multiaxis APT needs a kinematic solver".into())
                }
                "PPRINT" | "LOADTL" | "CUTTER" | "CUTCOM" | "MULTAX" | "AUTOPS" | "END"
                | "CLPRNT" => {}
                _ => return Err(format!("Unsupported APT command at line {line}: {cmd}")),
            }
        }
    }
    let duration = tl.time;
    Ok(Plan{report:Report{cut_primitives:None,frames:tl.frames,cut_samples:vec![],events:vec![],final_states:vec![],warnings:vec!["Native APT machine-motion preview; production NC and PLC behavior remain separate.".into()],complete:true,duration,stop_reason:None},source,linear_limit_mm_s:ops.iter().map(|o|o.rapid_mm_s).fold(0.,f64::max),index_axes:machine.axes.iter().filter(|(_,a)|matches!(a.joint,vmill_machine::JointType::Rotary{..})).map(|(k,_)|k.clone()).collect(),clearance})
}

#[cfg(test)]
pub(super) mod tests {
    use super::*;
    pub(crate) fn state() -> AppState {
        use super::super::cad::{CadProvider, Display, Source};
        struct Empty;
        impl CadProvider for Empty {
            fn import(&self, _: &Source) -> Result<Display, String> {
                unreachable!()
            }
        }
        let mut p: Value = serde_json::from_str(include_str!(
            "../../../../qa/native-playback-ctx-fixture.json"
        ))
        .unwrap();
        p["schema"] = Value::from("vmill-cam/1");
        p["assets"] = serde_json::json!([]);
        for group in p["machine"]["machines"][0]["groups"]
            .as_array_mut()
            .unwrap()
        {
            group["members"] = serde_json::json!([]);
        }
        let mut s = AppState::default();
        super::super::native_cam::import_with(&mut s, &p.to_string(), &Empty).unwrap();
        s
    }
    #[test]
    fn native_apt_known_distance_feed_calibration(){
        let mut generic=AppState::new();generic.machine_mut().axes.get_mut("Z").unwrap().max=1000.;let machine=generic.machine();
        for distance in [100.,500.]{for feed in [600.,3000.,6000.,10000.,24000.]{
            for per_rev in [false,true]{
                let mut timeline=Timeline{machine,frames:vec![],position:machine.axis_snapshot(),time:0.,
                    channel:FrameChannel{wcs:String::new(),id:1,file:String::new(),line:0,tool:0,spindle:0.,coolant:false,motion:0,feed:0.},
                    x:"X".into(),z:"Z".into(),offset:[0.;2],feed:if per_rev{feed/3000.}else{feed},per_rev,
                    spindle:3000.,css:false,rpm_max:5000.,rapid_mm_s:400.};
                timeline.pose([0.,0.,distance],false).unwrap();
                let expected=distance/feed*60.;assert!((timeline.time-expected).abs()<1e-8,"{distance} mm at {feed} mm/min: {} s",timeline.time);
                assert!((timeline.position["Z"]-distance).abs()<1e-8);
            }
        }}
    }
    #[test]
    fn native_limits_and_feed_units_determine_move_time(){
        let generic=AppState::new();let machine=generic.machine();
        let make=|feed,per_rev|Timeline{
            machine,frames:vec![],position:machine.axis_snapshot(),time:0.,
            channel:FrameChannel{wcs:String::new(),id:1,file:String::new(),line:0,tool:0,spindle:0.,coolant:false,motion:0,feed:0.},
            x:"X".into(),z:"Z".into(),offset:[0.;2],feed,per_rev,spindle:3000.,css:false,rpm_max:5000.,rapid_mm_s:400.
        };
        let mut per_min=make(600.,false);per_min.pose([0.,0.,10.],false).unwrap();
        let mut per_rev=make(0.2,true);per_rev.pose([0.,0.,10.],false).unwrap();
        assert!((per_min.time-1.).abs()<1e-8);assert!((per_rev.time-1.).abs()<1e-8);
        assert!((per_rev.frames.last().unwrap().channels[0].feed-600.).abs()<1e-8);
        let mut rapid=make(600.,false);rapid.pose([0.,0.,10.],true).unwrap();assert!((rapid.time-0.025).abs()<1e-8);
        let mut limited=make(600.,false);limited.rapid_mm_s=5.;limited.pose([0.,0.,10.],false).unwrap();assert!((limited.time-2.).abs()<1e-8);
        let mut s=state();let plan=build(&s).unwrap();assert!((plan.linear_limit_mm_s-400.).abs()<1e-8);
        for op in s.cam_package.as_mut().unwrap()["trajectories"]["operations"].as_array_mut().unwrap(){for row in op["records"].as_array_mut().unwrap(){if num(&row["FEEDRATE_MAX"]).is_some(){row["FEEDRATE_MAX"]=serde_json::json!(0.8);}}}
        let faster=build(&s).unwrap();assert!((faster.linear_limit_mm_s-800.).abs()<1e-8);assert!(faster.report.duration<plan.report.duration);
    }
    #[test]
    fn ctx_plays_seven_operations_with_native_turret_poses_arcs_and_both_drills() {
        let s = state();
        let plan = build(&s).unwrap();
        let f = &plan.report.frames;
        assert!(f.len() > 300);
        assert!(plan.report.complete);
        assert!(plan.report.duration > 30.);
        let tools: BTreeSet<_> = f
            .iter()
            .map(|x| x.channels[0].tool)
            .filter(|x| *x > 0)
            .collect();
        assert_eq!(tools, BTreeSet::from([1, 4, 7, 8, 10, 11]));
        for target in [-90., 0., 90., 60., 150., 180.] {
            assert!(f
                .iter()
                .any(|f| (f.positions["Pivot 1"] - target).abs() < 1e-6));
        }
        assert!(f
            .iter()
            .any(|f| f.channels[0].tool == 1 && (f.positions["Z"] - 327.95).abs() < 0.001));
        assert!(f
            .iter()
            .any(|f| f.channels[0].tool == 11 && (f.positions["Z"] - 296.95).abs() < 0.001));
        let last = f.last().unwrap();
        assert!((last.positions["X"] - 372.).abs() < 0.001);
        assert!((last.positions["Z"] - 355.).abs() < 0.001);
        assert!(f.windows(2).all(|w| w[1].time > w[0].time));
        for frame in f {
            let mut m = s.machine().clone();
            for (k, v) in &frame.positions {
                m.set_axis(k, *v).unwrap();
            }
            m.evaluate(&m.axis_snapshot()).unwrap();
        }
    }
    #[test]
    fn native_source_and_geometry_changes_cannot_silently_enable_playback() {
        let mut s = state();
        s.cam_package.as_mut().unwrap()["trajectories"]["native_apt"]["cam_document_id"] =
            Value::from("stale");
        assert!(build(&s).is_err());
        let mut s = state();
        s.machine_mut().axes.get_mut("X").unwrap().joint = vmill_machine::JointType::Linear {
            unit: vmill_core::Vec3(-1., 0., 0.),
            physical_per_program: 1.,
        };
        assert!(build(&s).is_err());
        let mut s = state();
        s.machine_mut().axes.get_mut("X").unwrap().min = 300.;
        assert!(build(&s).is_err());
        let mut s = state();
        s.machine_mut().axes.remove("X");
        assert!(build(&s).is_err());
        let mut s = state();
        let p = s.cam_package.as_mut().unwrap();
        let key = field(
            rows(&p["trajectories"], "native_axes")
                .find(|a| a["description"] == "C")
                .unwrap(),
            false,
        )
        .unwrap();
        let records = p["trajectories"]["operations"][0]["records"]
            .as_array_mut()
            .unwrap();
        let header = records.iter().position(|r| r["EVENT"] == 13).unwrap();
        records[header + 1][key] = Value::from(1.0);
        assert!(build(&s).is_err());
    }
    #[test]
    fn corrupted_arcs_and_unsupported_cycles_are_rejected() {
        for (from, to) in [
            (
                "INDIRV/0.0000000,0.0000000,-1.0000000",
                "INDIRV/1.0000000,0.0000000,0.0000000",
            ),
            ("CYCLE/DRILL", "CYCLE/DEEP"),
        ] {
            let mut s = state();
            let text = &mut s.cam_package.as_mut().unwrap()["trajectories"]["native_apt"]["files"]
                [0]["text"];
            *text = Value::from(text.as_str().unwrap().replace(from, to));
            assert!(build(&s).is_err());
        }
    }
}

#[cfg(test)]
mod full_geometry_validation {
    use super::*;
    #[test]
    #[ignore = "requires the portable OCCT runtime"]
    fn saved_ctx_cad_members_follow_the_native_timeline() {
        let source = std::fs::read_to_string(
            std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
                .join("../../../examples/ctx400-op10.vmill.json"),
        )
        .unwrap();
        let mut s = AppState::default();
        super::super::native_cam::import(&mut s, &source).unwrap();
        assert!(s.assets.len() >= 26);
        let plan = build(&s).unwrap();
        let before = s.machine().clone();
        let mut moved = BTreeSet::new();
        for f in &plan.report.frames {
            for (k, v) in &f.positions {
                s.machine_mut().set_axis(k, *v).unwrap();
            }
            for id in s.assets.keys() {
                let a = before.pose_of(id).unwrap();
                let b = s.machine().pose_of(id).unwrap();
                if (a.origin - b.origin).len() > 0.01 {
                    moved.insert(id.clone());
                }
            }
        }
        assert!(
            moved.len() >= 6,
            "Mounted CAD members did not follow joint motion"
        );
        assert!((s.machine().axes["Z"].position - 355.).abs() < 0.001);
        assert!((s.machine().axes["Pivot 1"].position - 180.).abs() < 0.001);
        eprintln!(
            "Native CTX CAD integration: {} frames, {} moving CAD members, {:.2} s source timeline",
            plan.report.frames.len(),
            moved.len(),
            plan.report.duration
        );
    }
}
