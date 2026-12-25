//! Invented 3+2 machine and toolpath: no customer data. Stored axis positions are
//! computed from the machine itself, as TopSolid does, so a wrong binding shows.
use super::*;
use serde_json::json;
use vmill_machine::{Axis, Node};

const GAUGE: Vec3 = Vec3(100., 50., 400.);
const LENGTH: f64 = 120.;
/// Native B turns against the VMill joint, as on the DMU type of table.
const B_SIGN: f64 = -1.;

fn node(m: &mut Machine, id: &str, parent: Option<&str>, axis: Option<&str>, mount: Pose, solid: bool) {
    m.add_node(Node { id: id.into(), parent: parent.map(Into::into), mount, axis: axis.map(Into::into), geometry_uri: solid.then(|| "asset".into()) }).unwrap();
}
fn machine() -> Machine {
    let mut m = Machine { name: "test mill".into(), ..Default::default() };
    let linear = |unit| JointType::Linear { unit, physical_per_program: 1. };
    for (k, joint, limit) in [
        ("J1", linear(Vec3(1., 0., 0.)), 500.),
        ("J2", linear(Vec3(0., 1., 0.)), 500.),
        ("J3", linear(Vec3(0., 0., 1.)), 500.),
        ("J4", JointType::Rotary { unit: Vec3(0., 0., 1.) }, 360.),
        ("J5", JointType::Rotary { unit: Vec3(0., 1., 0.) }, 120.),
        ("J6", JointType::Rotary { unit: Vec3(0., 0., 1.) }, 360.),
    ] {
        m.add_axis(Axis { letter: k.into(), min: -limit, max: limit, home: 0., position: 0., joint }).unwrap();
    }
    m.rotary_pivots = BTreeMap::from([("J4".into(), GAUGE), ("J5".into(), Vec3(20., 0., 30.)), ("J6".into(), Vec3(20., 0., 30.))]);
    node(&mut m, "bed", None, None, Pose::ID, true);
    node(&mut m, "x", Some("bed"), Some("J1"), Pose::ID, true);
    node(&mut m, "y", Some("x"), Some("J2"), Pose::ID, true);
    node(&mut m, "z", Some("y"), Some("J3"), Pose::ID, true);
    node(&mut m, "spindle", Some("z"), Some("J4"), Pose::ID, true);
    node(&mut m, "cradle", Some("bed"), Some("J5"), Pose::ID, true);
    node(&mut m, "table", Some("cradle"), Some("J6"), Pose::ID, true);
    node(&mut m, "part-slot", Some("table"), None, Pose::ID, false);
    // Each tool body has its origin on the tool tip.
    for (n, tip) in [(1, Vec3(-300., 10., 200.)), (2, Vec3(-300., 90., 200.))] {
        node(&mut m, &format!("slot-{n}"), Some("bed"), None, Pose::ID, false);
        node(&mut m, &format!("body-{n}"), Some(&format!("slot-{n}")), None, Pose::translated(tip), true);
    }
    m.validate().unwrap();
    m
}
/// One stored position: machine axes for a tool tip on `point` of the working frame.
struct Setup {
    frame: &'static str,
    /// Working frame origin in the part.
    at: Vec3,
    b: f64,
    c: f64,
}
const FLAT: Setup = Setup { frame: "G54@71", at: Vec3(10., 5., 60.), b: 0., c: 0. };
const SIDE: Setup = Setup { frame: "Side@72", at: Vec3(35., -5., 48.), b: 90., c: -90. };
impl Setup {
    fn world(&self, m: &Machine, point: Vec3) -> Vec3 {
        let mut m = m.clone();
        m.set_axis("J5", B_SIGN * self.b).unwrap();
        m.set_axis("J6", self.c).unwrap();
        m.pose_of("part-slot").unwrap().transform(self.at) + point
    }
    /// The same tool position written in the first frame, with the table already turned.
    fn in_first_frame(&self, m: &Machine, point: Vec3) -> Value {
        let mut turned = m.clone();
        turned.set_axis("J5", B_SIGN * self.b).unwrap();
        turned.set_axis("J6", self.c).unwrap();
        let back = inverse(turned.pose_of("part-slot").unwrap());
        let axis = back.rotation.apply(Vec3(0., 0., 1.));
        let mut out = to(back.transform(self.world(m, point)) - FLAT.at);
        out.as_object_mut().unwrap().extend(json!({"FRAME_NAME": FLAT.frame, "TOOL_VX": axis.0, "TOOL_VY": axis.1, "TOOL_VZ": axis.2}).as_object().unwrap().clone());
        out
    }
    fn axes(&self, m: &Machine, point: Vec3) -> Value {
        let a = self.world(m, point) + Vec3(0., 0., LENGTH) - GAUGE;
        json!({"Axe X@1": a.0 / 1000., "Axe Y@2": a.1 / 1000., "Axe Z@3": a.2 / 1000., "Axe B@4": self.b.to_radians(), "Axe C@5": self.c.to_radians()})
    }
}
fn record(event: i64, time: f64, parts: &[Value]) -> Value {
    let mut out = json!({"EVENT": event, "TIME_GLOBAL": time});
    for v in parts {
        out.as_object_mut().unwrap().extend(v.as_object().unwrap().clone());
    }
    out
}
fn to(p: Vec3) -> Value {
    json!({"GOTO_X": p.0 / 1000., "GOTO_Y": p.1 / 1000., "GOTO_Z": p.2 / 1000.})
}
const HEIGHTS: [(f64, f64); 2] = [(50., 40.), (50., 40.)];
// Positions in the record list below.
const HEADER: usize = 0;
const CHANGE: usize = 1;
const LINK: usize = 2;
const LINE: usize = 6;
const ARC: usize = 7;
const LIFT: usize = 8;
const END: usize = 9;
/// Link in the first frame, change to the working frame, down to depth, a straight cut,
/// a counter-clockwise quarter arc, and up again.
fn records(m: &Machine, s: &Setup, tool: usize, (first, last): (f64, f64)) -> Vec<Value> {
    let (high, low, cut, end) = (Vec3(0., 0., first), Vec3(0., 0., -2.), Vec3(30., 0., -2.), Vec3(40., 10., -2.));
    let up = Vec3(40., 10., last);
    let start = s.in_first_frame(m, high);
    let fixed = json!({
        "ORIGIN_NAME": "Origin@90", "OFFSET_NAME": format!("Tip@{}", 50 + tool), "SPINDLE_AXIS": "Spindle@6",
        "TOOLSHIFT_X": 0., "TOOLSHIFT_Y": 0., "TOOLSHIFT_Z": LENGTH / 1000.,
        "FEEDRATE_TYPE": 1, "FEEDRATE_MAX": 0.5, "FEEDRATE": 0.01, "INTERPO": 1, "WORK_PLANE": 1, "RPM": 100. * std::f64::consts::PI, "COOLANT_TYPE": "FLOOD",
        "Axe X_ORIGIN@1": (10. - GAUGE.0) / 1000., "Axe Y_ORIGIN@2": (5. - GAUGE.1) / 1000., "Axe Z_ORIGIN@3": (60. - GAUGE.2) / 1000.,
    });
    vec![
        record(1, 0., &[fixed, start.clone(), s.axes(m, high)]),
        record(13, 0., &[start.clone(), s.axes(m, high)]),
        record(35, 0.5, &[start, s.axes(m, high)]),
        record(14, 0.5, &[to(high), working_frame(s)]),
        record(39, 0.5, &[to(high), s.axes(m, high)]),
        record(30, 1., &[to(low)]),
        record(54, 4., &[to(cut), json!({"FEEDRATE_TYPE": 2})]),
        record(46, 6., &[to(end), json!({"INTERPO": 3, "X_CENTER": 0.030, "Y_CENTER": 0.010, "RADIUS": 0.010, "ANGLE": std::f64::consts::FRAC_PI_2})]),
        record(30, 7., &[to(up), json!({"INTERPO": 1, "FEEDRATE_TYPE": 1})]),
        record(9, 7., &[s.axes(m, up)]),
    ]
}
fn working_frame(s: &Setup) -> Value {
    json!({"FRAME_NAME": s.frame, "TOOL_VX": 0., "TOOL_VY": 0., "TOOL_VZ": 1.})
}
fn package(m: &Machine) -> Value {
    package_at(m, HEIGHTS)
}
fn package_at(m: &Machine, heights: [(f64, f64); 2]) -> Value {
    let operation = |tool: usize, name: &str| {
        let y = [0., 10., 90.][tool];
        json!({"name": name, "t": tool.to_string(), "native_point_usage": {"operation_element_id": (200 + tool).to_string(), "points": [{"element_id": (50 + tool).to_string(), "geometry": {
            "status": "native_geometry_checked", "tool_key": format!("tool-{tool}"), "cam_xyz_mm": [-300., y, 200.], "transform": [1., 0., 0., 0., 0., 1., 0., 0., 0., 0., 1., 0., 0., 0., 0., 1.]}}]}})
    };
    let trajectory = |tool: usize, records: Vec<Value>| json!({"tool_key": format!("tool-{tool}"), "nc_operation_key": format!("cam#{}", 200 + tool), "complete": true, "errors": [], "records": records});
    let axis = |id: u32, name: &str, letter: &str, kind: &str| json!({"id": id, "name": name, "description": letter, "kind": kind});
    json!({
        "cam_document_id": "cam",
        "operations": [operation(1, "Face"), operation(2, "Side")],
        "evidence": {"assembled_scene": {"parts": [{"group": "part-slot"}], "tools": [{"tool_key": "tool-1", "group": "slot-1"}, {"tool_key": "tool-2", "group": "slot-2"}]}},
        "trajectories": {
            "cam_document_id": "cam", "units": {"distance": "m", "angle": "rad"}, "native_apt": {"status": "unavailable"},
            "motion_frames": {"cam_document_id": "cam", "source_state_preserved": true, "origins": [{"key": "cam#90", "frame": {"origin_mm": [10., 5., 60.]}}]},
            "native_axes": [axis(1, "Axe X", "X", "Prismatic"), axis(2, "Axe Y", "Y", "Prismatic"), axis(3, "Axe Z", "Z'", "Prismatic"), axis(4, "Axe B", "B", "Revolute"), axis(5, "Axe C", "C", "Revolute"), axis(6, "Spindle", "S", "Revolute")],
            "operations": [trajectory(1, records(m, &FLAT, 1, heights[0])), trajectory(2, records(m, &SIDE, 2, heights[1]))],
        },
    })
}
fn run(p: &Value, m: &Machine) -> Result<Run, String> {
    let map = verify(p, m)?;
    simulate(p, m, &map)
}
fn refused(p: &Value, m: &Machine, expected: &str) {
    let error = run(p, m).err().expect("must be refused");
    assert!(error.contains(expected), "{error}");
}
fn edit(p: &mut Value, operation: usize, record: usize) -> &mut Value {
    &mut p["trajectories"]["operations"][operation]["records"][record]
}

#[test]
fn tool_tip_follows_the_stored_path_on_an_indexed_table() {
    let mut m = machine();
    let p = package(&m);
    assert!(applies(&p));
    let map = verify(&p, &m).unwrap();
    assert_eq!(map.rotary.iter().map(|a| (a.letter.as_str(), a.joint.as_str(), a.sign)).collect::<Vec<_>>(), [("B", "J5", -1.), ("C", "J6", 1.)]);
    let run = simulate(&p, &m, &map).unwrap();
    for t in tools(&p, &m, &map).unwrap() {
        assert_eq!(t.parent, "spindle");
        node(&mut m, &t.node, Some("spindle"), None, t.mount, true);
    }
    // The body origin is the tool tip. Compare it with the path in the machine.
    for (tool, setup) in [(1, &FLAT), (2, &SIDE)] {
        let cuts: Vec<_> = run.report.frames.iter().filter(|f| f.channels[0].tool == tool && f.channels[0].motion > 0).collect();
        let tip = |f: &Frame| {
            let mut m = m.clone();
            m.set_axes(f.positions.iter().map(|(k, v)| (k.as_str(), *v))).unwrap();
            m.pose_of(&format!("spindle-tool:{tool}:1")).unwrap().origin
        };
        assert!((tip(cuts[0]) - setup.world(&m, Vec3(30., 0., -2.))).len() < 1e-6);
        assert!((tip(cuts.last().unwrap()) - setup.world(&m, Vec3(40., 10., -2.))).len() < 1e-6);
        let centre = setup.world(&m, Vec3(30., 10., -2.));
        assert!(cuts.len() > 8 && cuts[1..].iter().all(|f| ((tip(f) - centre).len() - 10.).abs() < 1e-6));
        assert!(cuts[1..].iter().all(|f| f.channels[0].motion == 3));
        assert_eq!(cuts[0].channels[0].spindle, 3000.);
        assert!((cuts[0].channels[0].feed - 600.).abs() < 1e-6);
        assert!((cuts[0].positions["J5"] - B_SIGN * setup.b).abs() < 1e-9 && (cuts[0].positions["J6"] - setup.c).abs() < 1e-9);
    }
    assert!(run.report.frames.windows(2).all(|w| w[1].time > w[0].time));
    // The drawn path is on the part, whatever the table does.
    let last = run.segments.iter().rfind(|s| s.operation == 0 && s.mode == "feed").unwrap();
    assert!(last.to.iter().zip([50., 15., 58.]).all(|(a, b)| (a - b).abs() < 1e-6), "{:?}", last.to);
}
#[test]
fn turning_cams_keep_their_own_playback() {
    let mut p = package(&machine());
    p["trajectories"]["native_apt"]["status"] = "exported".into();
    assert!(!applies(&p));
    let mut p = package(&machine());
    p["trajectories"]["native_axes"][3]["description"] = "Tourelle".into();
    assert!(!applies(&p));
}
#[test]
fn a_machine_that_differs_from_the_stored_positions_stays_still() {
    let p = package(&machine());
    let mut m = machine();
    m.rotary_pivots.insert("J5".into(), Vec3(20., 0., 30.05));
    refused(&p, &m, "do not match");
    let mut m = machine();
    m.rotary_pivots.insert("J4".into(), GAUGE + Vec3(0., 0., 0.05));
    refused(&p, &m, "spindle reference");
}
#[test]
fn an_axis_direction_without_proof_is_refused() {
    let m = machine();
    // No position in a frame that both operations share: nothing shows which way B turns.
    let mut p = package(&m);
    for r in [HEADER, LINK] {
        let record = edit(&mut p, 1, r).as_object_mut().unwrap();
        record.extend(to(Vec3(0., 0., 50.)).as_object().unwrap().clone());
        record.extend(working_frame(&SIDE).as_object().unwrap().clone());
    }
    refused(&p, &m, "direction of axis B cannot be proven");
}
#[test]
fn unverified_sources_are_refused() {
    let m = machine();
    let mut p = package(&m);
    p["trajectories"]["units"]["distance"] = "mm".into();
    refused(&p, &m, "units are not verified");
    let mut p = package(&m);
    p["trajectories"]["cam_document_id"] = "older".into();
    refused(&p, &m, "revision");
    let mut p = package(&m);
    p["trajectories"]["operations"][1]["complete"] = false.into();
    refused(&p, &m, "incomplete");
    let mut p = package(&m);
    p["evidence"]["assembled_scene"]["parts"] = json!([]);
    refused(&p, &m, "finished part");
}
#[test]
fn motion_that_is_not_understood_is_refused() {
    let m = machine();
    for (field, value, expected) in [("CYCLE_TYPE", json!("DRILL"), "cycles"), ("WORK_PLANE", json!(2), "XY plane"), ("INTERPO", json!(9), "interpolation"), ("EVENT", json!(99), "event 99")] {
        let mut p = package(&m);
        edit(&mut p, 0, LINE)[field] = value;
        refused(&p, &m, expected);
    }
    let mut p = package(&m);
    edit(&mut p, 0, ARC)["RADIUS"] = 0.0101.into();
    refused(&p, &m, "arc");
    // The end that TopSolid stored is the last word.
    let mut p = package(&m);
    edit(&mut p, 0, LIFT)["GOTO_X"] = 0.0405.into();
    edit(&mut p, 0, END)["GOTO_X"] = 0.040.into();
    refused(&p, &m, "ends 0.500 mm away");
    // Outside the travel.
    let mut short = machine();
    short.axes.get_mut("J3").unwrap().min = -231.;
    refused(&package(&m), &short, "outside the machine travel");
}
#[test]
fn a_missing_link_raises_the_tool_first_and_says_so() {
    let m = machine();
    let warned = |r: &Run| r.report.warnings.iter().any(|w| w.starts_with("Side: TopSolid stores no link"));
    assert!(!warned(&run(&package(&m), &m).unwrap()));
    // Without a stored position the change from the first to the second operation is unknown.
    let mut p = package(&m);
    *edit(&mut p, 1, CHANGE) = record(13, 0., &[]);
    let r = run(&p, &m).unwrap();
    assert!(warned(&r));
    let start = r.report.frames.iter().position(|f| f.channels[0].file == "Side").unwrap();
    let moved = |i: usize| -> Vec<&str> {
        let (a, b) = (&r.report.frames[i - 1].positions, &r.report.frames[i].positions);
        a.keys().filter(|k| (a[*k] - b[*k]).abs() > 1e-9).map(String::as_str).collect()
    };
    let steps: Vec<_> = (start..start + 4).map(moved).collect();
    assert_eq!(steps, [vec!["J3"], vec!["J5", "J6"], vec!["J1", "J2"], vec!["J3"]]);
    // Turn and travel above every stored position of both operations.
    let links = [(&FLAT, HEIGHTS[0].0), (&SIDE, HEIGHTS[1].0)].map(|(s, z)| s.world(&m, Vec3(0., 0., z)).2 + LENGTH - GAUGE.2);
    assert!((start..start + 3).all(|i| (r.report.frames[i].positions["J3"] - links[0].max(links[1])).abs() < 1e-9));
}
#[test]
fn every_tool_needs_one_verified_active_point() {
    let m = machine();
    let check = |p: &Value| verify(p, &m).and_then(|map| tools(p, &m, &map).map(|t| t.len()));
    assert_eq!(check(&package(&m)).unwrap(), 2);
    let mut p = package(&m);
    edit(&mut p, 0, ARC)["OFFSET_NAME"] = "Corner@99".into();
    assert!(check(&p).unwrap_err().contains("T1: the active point"));
    let mut p = package(&m);
    p["operations"][1]["native_point_usage"]["points"][0]["geometry"]["transform"] = json!([0., 0., 1., 0., 0., 1., 0., 0., -1., 0., 0., 0., 0., 0., 0., 1.]);
    assert!(check(&p).unwrap_err().contains("tilted"));
}
#[test]
fn only_the_tool_in_use_shows_in_the_spindle() {
    use super::super::{recovered_controller::show_spindle_tool, state::{AppState, NodeSettings}};
    let mut m = machine();
    let p = package(&m);
    let placed = spindle_tools(&p, &m).unwrap();
    let mut settings = BTreeMap::new();
    for t in &placed {
        node(&mut m, &t.node, Some(&t.parent), None, t.mount, true);
        settings.insert(t.node.clone(), NodeSettings { hidden: true, ..Default::default() });
    }
    let mut a = AppState { machine: Some(m), node_settings: settings, ..Default::default() };
    for (tool, shown) in [(1, vec!["spindle-tool:1:1"]), (2, vec!["spindle-tool:2:1"]), (0, vec![])] {
        show_spindle_tool(&mut a, tool);
        assert_eq!(a.node_settings.iter().filter(|(_, s)| !s.hidden).map(|(k, _)| k.as_str()).collect::<Vec<_>>(), shown);
    }
}
